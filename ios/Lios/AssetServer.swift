// SPDX-License-Identifier: MIT
// Lios: the app's web assets, served to its own WKWebView over HTTP/1.1 on
// loopback.
//
// The runtime is a page that fetches a 12.7 MB wasm module, compiles it while
// it streams (WebAssembly.instantiateStreaming needs the application/wasm
// type), reads a distro image lazily with Range requests, and imports the
// SDK's own chunks by relative URL. A file: URL gives WebKit none of that;
// WKURLSchemeHandler gives it no streaming compile and an origin whose fetch
// rules differ from a page's. http://127.0.0.1 is a secure context, so the
// page gets the SDK's browser path unchanged (redirects, Range, workers,
// IndexedDB) and nothing leaves the device.
//
// Every URL carries a per-launch token (/s/<token>/...) so another app on the
// device cannot read this one's container through the same loopback.

import Foundation
import Network

final class AssetServer {
	/// The URL prefix all paths must start with; random per launch.
	let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()

	private let queue = DispatchQueue(label: "lios.assets")
	private var listener: NWListener?
	/// A resource root by URL prefix. The longest matching prefix wins.
	private var roots: [(prefix: String, dir: URL)] = []
	/// Live connections, so a closed one is not deallocated mid-send.
	private var open: Set<ObjectIdentifier> = []

	/// - Parameters:
	///   - webRoot: `Lios/WebApp` in the app bundle (app/, sdk/, vendor/).
	///   - documents: the app's Documents folder (data/, distros/).
	init(webRoot: URL, documents: URL) {
		roots = [
			("app/", webRoot.appendingPathComponent("app", isDirectory: true)),
			("sdk/", webRoot.appendingPathComponent("sdk", isDirectory: true)),
			("vendor/", webRoot.appendingPathComponent("vendor", isDirectory: true)),
			("data/", documents.appendingPathComponent("disks", isDirectory: true)),
			("distros/", documents.appendingPathComponent("distros", isDirectory: true)),
		]
	}

	/// The page's URL once the listener is up.
	var indexURL: URL {
		var c = URLComponents()
		c.scheme = "http"
		c.host = "127.0.0.1"
		c.port = Int(port)
		c.path = "/s/\(token)/app/index.html"
		return c.url!
	}

	private(set) var port: UInt16 = 0

	func start() async throws -> UInt16 {
		let params = NWParameters.tcp
		params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
		params.allowLocalEndpointReuse = true
		let listener = try NWListener(using: params)
		self.listener = listener
		let once = Once()
		return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<UInt16, Error>) in
			listener.newConnectionHandler = { [weak self] conn in
				self?.accept(conn)
			}
			listener.stateUpdateHandler = { [weak self] state in
				switch state {
				case .ready:
					let p = listener.port?.rawValue ?? 0
					self?.port = p
					if once.claim() { cont.resume(returning: p) }
				case .failed(let error):
					if once.claim() { cont.resume(throwing: error) }
				case .cancelled:
					if once.claim() { cont.resume(throwing: URLError(.cancelled)) }
				default:
					break
				}
			}
			listener.start(queue: queue)
		}
	}

	func stop() {
		listener?.cancel()
		listener = nil
	}

	// MARK: - One connection

	private func accept(_ conn: NWConnection) {
		open.insert(ObjectIdentifier(conn))
		conn.start(queue: queue)
		receive(conn, buffered: Data())
	}

	private func receive(_ conn: NWConnection, buffered: Data) {
		conn.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
			guard let self else { return }
			var head = buffered
			if let data, !data.isEmpty { head.append(data) }
			if let end = head.range(of: Data("\r\n\r\n".utf8)) {
				let text = String(decoding: head[..<end.lowerBound], as: UTF8.self)
				self.respond(text, on: conn)
				return
			}
			if isComplete || error != nil || head.count > 64 * 1024 {
				self.finish(conn)
				return
			}
			self.receive(conn, buffered: head)
		}
	}

	private func finish(_ conn: NWConnection) {
		open.remove(ObjectIdentifier(conn))
		conn.cancel()
	}

	private func respond(_ request: String, on conn: NWConnection) {
		var lines = request.components(separatedBy: "\r\n")
		guard !lines.isEmpty else { return finish(conn) }
		let parts = lines.removeFirst().split(separator: " ")
		guard parts.count >= 2 else { return finish(conn) }
		let method = String(parts[0])
		var headers: [String: String] = [:]
		for line in lines {
			guard let colon = line.firstIndex(of: ":") else { continue }
			let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
			headers[name] = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
		}

		guard method == "GET" || method == "HEAD" else {
			return send(conn, status: "405 Method Not Allowed", type: "text/plain", body: Data("only GET and HEAD\n".utf8))
		}

		var path = String(parts[1])
		if let q = path.firstIndex(of: "?") { path = String(path[..<q]) }
		let prefix = "/s/\(token)/"
		guard path.hasPrefix(prefix) else {
			return send(conn, status: "404 Not Found", type: "text/plain", body: Data("not here\n".utf8))
		}
		path = String(path.dropFirst(prefix.count))

		guard let file = resolve(path) else {
			return send(conn, status: "404 Not Found", type: "text/plain", body: Data("not found\n".utf8))
		}
		guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else {
			return send(conn, status: "403 Forbidden", type: "text/plain", body: Data("unreadable\n".utf8))
		}

		let type = mimeType(for: file.pathExtension)
		if let range = headers["range"], let (from, to) = parseRange(range, count: data.count) {
			let entity = data.subdata(in: from..<to)
			let extra = ["Accept-Ranges": "bytes", "Content-Range": "bytes \(from)-\(to - 1)/\(data.count)"]
			return send(conn, status: "206 Partial Content", type: type, body: method == "HEAD" ? Data() : entity, extra: extra, length: entity.count)
		}
		send(conn, status: "200 OK", type: type, body: method == "HEAD" ? Data() : data, extra: ["Accept-Ranges": "bytes"], length: data.count)
	}

	/// `bytes=a-b`, `bytes=a-`, `bytes=-n` over `count` bytes.
	private func parseRange(_ header: String, count: Int) -> (Int, Int)? {
		guard header.hasPrefix("bytes="), count > 0 else { return nil }
		let spec = header.dropFirst("bytes=".count)
		guard !spec.contains(",") else { return nil }
		let bounds = spec.split(separator: "-", omittingEmptySubsequences: false)
		guard bounds.count == 2 else { return nil }
		if bounds[0].isEmpty {
			guard let want = Int(bounds[1]), want > 0 else { return nil }
			let from = max(0, count - want)
			return (from, count)
		}
		guard let from = Int(bounds[0]), from >= 0, from < count else { return nil }
		let to = bounds[1].isEmpty ? count : min(count, (Int(bounds[1]) ?? (count - 1)) + 1)
		guard to > from else { return nil }
		return (from, to)
	}

	/// A path under its root, or nil (missing, a directory, or escaping the root).
	private func resolve(_ path: String) -> URL? {
		var decoded = path.removingPercentEncoding ?? path
		while decoded.hasPrefix("/") { decoded.removeFirst() }
		guard !decoded.split(separator: "/").contains(".."), !decoded.isEmpty else { return nil }
		guard let root = roots.filter({ decoded.hasPrefix($0.prefix) }).max(by: { $0.prefix.count < $1.prefix.count }) else {
			return nil
		}
		let file = root.dir.appendingPathComponent(String(decoded.dropFirst(root.prefix.count)), isDirectory: false)
		guard file.standardizedFileURL.path.hasPrefix(root.dir.standardizedFileURL.path) else { return nil }
		return file
	}

	private func send(_ conn: NWConnection, status: String, type: String, body: Data, extra: [String: String] = [:], length: Int? = nil) {
		var head = "HTTP/1.1 \(status)\r\n"
		head += "Content-Type: \(type)\r\n"
		head += "Content-Length: \(length ?? body.count)\r\n"
		head += "Cache-Control: no-store\r\n"
		head += "Connection: close\r\n"
		for (name, value) in extra { head += "\(name): \(value)\r\n" }
		head += "\r\n"
		var out = Data(head.utf8)
		out.append(body)
		conn.send(content: out, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
			self?.finish(conn)
		})
	}

	private func mimeType(for ext: String) -> String {
		switch ext.lowercased() {
		case "html", "htm": return "text/html; charset=utf-8"
		case "js", "mjs": return "text/javascript; charset=utf-8"
		case "css": return "text/css; charset=utf-8"
		case "json": return "application/json"
		case "wasm": return "application/wasm"
		case "svg": return "image/svg+xml"
		case "png": return "image/png"
		case "map": return "application/json"
		case "erofs", "img": return "application/octet-stream"
		default: return "application/octet-stream"
		}
	}
}

/// A continuation that is resumed exactly once from a callback that may fire
/// more than once (a listener's state updates).
final class Once {
	private let lock = NSLock()
	private var done = false
	func claim() -> Bool {
		lock.lock()
		defer { lock.unlock() }
		if done { return false }
		done = true
		return true
	}
}
