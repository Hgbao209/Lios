// SPDX-License-Identifier: MIT
// Lios: the native half of the page's bridge.
//
// The page posts `{t, id, ...}` through `window.webkit.messageHandlers.nk`;
// this answers with `window.__nkRecv({id, ...})`. Requests are answered off
// the main thread (disk I/O) and replies are always delivered on it, because
// that is where WebKit runs JavaScript.
//
// Everything the page needs from the device lives behind this: the network
// (NetHost), the data disk (DiskHost), and the settings. Nothing else of the
// SDK's browser platform changes — its wasm and its JS run unmodified.

import Foundation
import WebKit

/// Keeps WKUserContentController from retaining the real handler.
final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
	weak var delegate: WKScriptMessageHandler?
	init(_ delegate: WKScriptMessageHandler) { self.delegate = delegate }
	func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
		delegate?.userContentController(userContentController, didReceive: message)
	}
}

final class Bridge: NSObject, WKScriptMessageHandler {
	weak var webView: WKWebView?
	let settings: SettingsStore
	let disk: DiskHost
	var snapshotURL: URL { settings.documents.appendingPathComponent("snapshot.bin") }
	let net = NetHost()
	/// Boot progress, errors and exits, for the shell's status line.
	var onEvent: ((String, [String: Any]) -> Void)?

	private let io = DispatchQueue(label: "lios.disk-io", qos: .userInitiated)

	init(settings: SettingsStore) {
		self.settings = settings
		disk = DiskHost(documents: settings.documents)
		super.init()
		net.emit = { [weak self] message in self?.post(message) }
	}

	/// Send a datagram-shaped message to the page. Safe from any queue.
	func post(_ message: [String: Any]) {
		guard JSONSerialization.isValidJSONObject(message),
			let data = try? JSONSerialization.data(withJSONObject: message),
			let json = String(data: data, encoding: .utf8)
		else {
			NSLog("lios: unencodable message %@", String(describing: message))
			return
		}
		DispatchQueue.main.async { [weak self] in
			self?.webView?.evaluateJavaScript("window.__nkRecv && window.__nkRecv(\(json))") { _, error in
				if let error { NSLog("lios: page rejected a message: %@", error.localizedDescription) }
			}
		}
	}

	private func reply(_ id: Any?, _ fields: [String: Any] = [:]) {
		var message = fields
		if let id { message["id"] = id }
		post(message)
	}

	private func fail(_ id: Any?, _ error: Error, code: String = "EIO") {
		reply(id, ["error": error.localizedDescription, "code": code])
	}

	// MARK: - Requests

	func userContentController(_: WKUserContentController, didReceive message: WKScriptMessage) {
		guard message.name == "nk",
			let body = message.body as? [String: Any],
			let kind = body["t"] as? String
		else { return }
		let id = body["id"]

		switch kind {
		case "settings":
			reply(id, [
				"memMiB": settings.memoryMiB,
				"jit": settings.jit,
				"net": settings.network,
				"distro": settings.distro ?? NSNull(),
				"cpus": settings.cpus,
				"swap": settings.swap,
				"swapMiB": settings.swapMiB ?? NSNull(),
				"hasSnapshot": FileManager.default.fileExists(atPath: snapshotURL.path),
			])

		case "log":
			NSLog("lios: %@", body["msg"] as? String ?? "")

		case "app.event":
			let name = body["name"] as? String ?? ""
			let data = body["data"] as? [String: Any] ?? [:]
			onEvent?(name, data)

		case "lookup":
			guard let id, let name = body["name"] as? String else { return }
			net.lookup(id: id as! Int, name: name)

		case "net.connect":
			guard let id, let host = body["host"] as? String, let port = UInt16(exactly: body["port"] as? Int ?? -1) else {
				return fail(id, URLError(.badURL))
			}
			net.connect(id: id as! Int, host: host, port: port)

		case "net.write":
			guard let id, let data = Self.bytes(body["b"]) else { return }
			net.write(id: id as! Int, data: data)

		case "net.end":
			guard let id else { return }
			net.end(id: id as! Int)

		case "net.destroy":
			guard let id else { return }
			net.destroy(id: id as! Int)

		case "net.shutdown":
			net.shutdown()

		case "udp.open":
			guard let id, let host = body["host"] as? String, let port = UInt16(exactly: body["port"] as? Int ?? -1) else {
				return fail(id, URLError(.badURL))
			}
			net.udpOpen(id: id as! Int, host: host, port: port)

		case "udp.send":
			guard let id, let data = Self.bytes(body["b"]) else { return }
			net.udpSend(id: id as! Int, data: data)

		case "udp.close":
			guard let id else { return }
			net.udpClose(id: id as! Int)

		case "disk.stat":
			guard let name = body["name"] as? String else { return fail(id, CocoaError(.fileNoSuchFile)) }
			reply(id, ["size": disk.size(of: name)])

		case "disk.create":
			let name = body["name"] as? String ?? ""
			let size = Self.int64(body["size"])
			let blocks: [(offset: Int64, data: Data)] = (body["blocks"] as? [[String: Any]] ?? []).compactMap { entry in
				guard let data = Self.bytes(entry["b"]) else { return nil }
				return (Self.int64(entry["off"]), data)
			}
			io.async { [self] in
				do {
					try disk.create(name: name, size: size, blocks: blocks)
					reply(id, ["size": size])
				} catch { fail(id, error) }
			}

		case "disk.open":
			let name = body["name"] as? String ?? ""
			io.async { [self] in
				do { reply(id, ["handle": try disk.open(name: name)]) } catch { fail(id, error) }
			}

		case "disk.read":
			guard let handle = body["handle"] as? Int else { return fail(id, CocoaError(.fileReadNoSuchFile)) }
			let offset = Self.int64(body["off"])
			let length = body["len"] as? Int ?? 0
			io.async { [self] in
				do {
					let data = try disk.read(id: handle, offset: offset, length: length)
					reply(id, ["b": data.base64EncodedString()])
				} catch { fail(id, error) }
			}

		case "disk.write":
			guard let handle = body["handle"] as? Int, let data = Self.bytes(body["b"]) else {
				return fail(id, CocoaError(.fileWriteUnknown))
			}
			let offset = Self.int64(body["off"])
			io.async { [self] in
				do {
					try disk.write(id: handle, offset: offset, data: data)
					reply(id, [:])
				} catch { fail(id, error) }
			}

		case "disk.flush":
			guard let handle = body["handle"] as? Int else { return fail(id, CocoaError(.fileWriteUnknown)) }
			io.async { [self] in
				do {
					try disk.flush(id: handle)
					reply(id, [:])
				} catch { fail(id, error) }
			}

		case "disk.close":
			guard let handle = body["handle"] as? Int else { return }
			io.async { [self] in disk.close(id: handle) }

		case "snapshot.save":
			guard let b = body["b"] as? String, let data = Self.bytes(b) else { return fail(id, CocoaError(.fileWriteUnknown)) }
			io.async { [self] in
				do {
					try data.write(to: self.snapshotURL, options: .atomic)
					reply(id, ["ok": true])
				} catch { fail(id, error) }
			}

		case "snapshot.load":
			io.async { [self] in
				guard let data = try? Data(contentsOf: self.snapshotURL, options: .mappedIfSafe) else {
					return reply(id, ["b": NSNull()])
				}
				reply(id, ["b": data.base64EncodedString()])
			}

		case "snapshot.delete":
			io.async { [self] in
				try? FileManager.default.removeItem(at: self.snapshotURL)
				reply(id, ["ok": true])
			}

		default:
			NSLog("lios: unknown request %@", kind)
			fail(id, CocoaError(.featureUnsupported), code: "ENOSYS")
		}
	}

	/// JSON numbers cross as NSNumber: Int, Int64 and Double all have to land.
	private static func int64(_ value: Any?) -> Int64 {
		if let n = value as? Int64 { return n }
		if let n = value as? Int { return Int64(n) }
		if let n = value as? Double { return Int64(n) }
		return 0
	}

	private static func bytes(_ value: Any?) -> Data? {
		guard let text = value as? String else { return nil }
		return Data(base64Encoded: text)
	}
}
