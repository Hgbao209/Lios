// SPDX-License-Identifier: MIT
// Lios: the native half of the page's bridge.
//
// The page posts `{t, id, ...}` through `window.webkit.messageHandlers.nk`;
// this answers with `window.__nkRecv({id, ...})`. Requests are answered off
// the main thread (disk I/O) and replies are always delivered on it, because
// that is where WebKit runs JavaScript.
//
// Everything the page needs from the device lives behind this: the network
// (NetHost), the data disk (DiskHost), shared host filesystem (HostFs),
// port forwarding (PortForwarder), and the settings. Nothing else of the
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
	let hostFs: HostFs
	var snapshotURL: URL { settings.documents.appendingPathComponent("snapshot.bin") }
	let net = NetHost()
	let forwarder = PortForwarder()
	/// Boot progress, errors and exits, for the shell's status line.
	var onEvent: ((String, [String: Any]) -> Void)?

	private let io = DispatchQueue(label: "lios.disk-io", qos: .userInitiated)

	init(settings: SettingsStore) {
		self.settings = settings
		disk = DiskHost(documents: settings.documents)
		hostFs = HostFs(documents: settings.documents)
		super.init()
		net.emit = { [weak self] message in self?.post(message) }
		forwarder.emit = { [weak self] message in self?.post(message) }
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
		if let e = error as? HostFs.ErrnoError {
			reply(id, ["error": e.message, "code": e.code])
		} else {
			reply(id, ["error": error.localizedDescription, "code": code])
		}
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
				"accountUser": settings.accountUser ?? NSNull(),
				"accountPass": settings.accountPass ?? NSNull(),
				"fontSize": settings.fontSize,
				"theme": settings.theme,
				"customBg": settings.customBg,
				"customFg": settings.customFg,
				"customCursor": settings.customCursor,
				"chipName": AppInfo.chipName,
				"diskMaxBytes": Int64(settings.diskMaxGiB) * 1024 * 1024 * 1024,
				"hasSnapshot": FileManager.default.fileExists(atPath: snapshotURL.path),
			])

		case "font.save":
			if let size = (body["size"] as? NSNumber)?.intValue {
				settings.fontSize = size
			}
			if id != nil { reply(id, ["ok": true]) }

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

		case "fwd.data":
			guard let connId = body["connId"] as? Int, let data = Self.bytes(body["b"]) else { return }
			forwarder.send(connId: connId, data: data)

		case "fwd.close":
			guard let connId = body["connId"] as? Int else { return }
			forwarder.closeFromGuest(connId: connId)

		case "fwd.sync":
			let raw = body["ports"] as? [Int] ?? []
			let ports = raw.compactMap { UInt16(exactly: $0) }.filter { $0 > 0 }
			forwarder.syncListening(ports: ports)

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

		case "disk.resize":
			let name = body["name"] as? String ?? ""
			let size = Self.int64(body["size"])
			io.async { [self] in
				do {
					let finalSize = try disk.resize(name: name, size: size)
					reply(id, ["size": finalSize])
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

		// MARK: - HostFs (/mnt/ios)

		case "fs.getattr":
			let path = body["path"] as? String ?? "/"
			io.async { [self] in
				do { reply(id, ["attr": try hostFs.getattr(path: path)]) }
				catch { fail(id, error) }
			}

		case "fs.readdir":
			let path = body["path"] as? String ?? "/"
			io.async { [self] in
				do { reply(id, ["entries": try hostFs.readdir(path: path)]) }
				catch { fail(id, error) }
			}

		case "fs.open":
			let path = body["path"] as? String ?? "/"
			let read = body["read"] as? Bool ?? true
			let write = body["write"] as? Bool ?? false
			let truncate = body["truncate"] as? Bool ?? false
			let append = body["append"] as? Bool ?? false
			io.async { [self] in
				do { reply(id, ["handle": try hostFs.open(path: path, read: read, write: write, truncate: truncate, append: append)]) }
				catch { fail(id, error) }
			}

		case "fs.create":
			let path = body["path"] as? String ?? "/"
			let mode = body["mode"] as? Int ?? 0o644
			io.async { [self] in
				do { reply(id, ["handle": try hostFs.create(path: path, mode: mode)]) }
				catch { fail(id, error) }
			}

		case "fs.read":
			guard let handle = body["handle"] as? Int else { return fail(id, CocoaError(.fileReadNoSuchFile), code: "EBADF") }
			let offset = Self.int64(body["off"])
			let length = body["len"] as? Int ?? 0
			io.async { [self] in
				do {
					let data = try hostFs.read(handle: handle, offset: offset, length: length)
					reply(id, ["b": data.base64EncodedString()])
				} catch { fail(id, error) }
			}

		case "fs.write":
			guard let handle = body["handle"] as? Int, let data = Self.bytes(body["b"]) else {
				return fail(id, CocoaError(.fileWriteUnknown), code: "EBADF")
			}
			let offset = Self.int64(body["off"])
			io.async { [self] in
				do {
					let n = try hostFs.write(handle: handle, offset: offset, data: data)
					reply(id, ["written": n])
				} catch { fail(id, error) }
			}

		case "fs.fileGetattr":
			guard let handle = body["handle"] as? Int else { return fail(id, CocoaError(.fileReadNoSuchFile), code: "EBADF") }
			io.async { [self] in
				do { reply(id, ["attr": try hostFs.fileGetattr(handle: handle)]) }
				catch { fail(id, error) }
			}

		case "fs.fileSetattr":
			guard let handle = body["handle"] as? Int else { return fail(id, CocoaError(.fileWriteUnknown), code: "EBADF") }
			let size: Int64? = body["size"] != nil && !(body["size"] is NSNull) ? Self.int64(body["size"]) : nil
			let mode = body["mode"] as? Int
			io.async { [self] in
				do {
					try hostFs.fileSetattr(handle: handle, size: size, mode: mode)
					reply(id, [:])
				} catch { fail(id, error) }
			}

		case "fs.fsync":
			guard let handle = body["handle"] as? Int else { return fail(id, CocoaError(.fileWriteUnknown), code: "EBADF") }
			io.async { [self] in
				do {
					try hostFs.fsync(handle: handle)
					reply(id, [:])
				} catch { fail(id, error) }
			}

		case "fs.close":
			guard let handle = body["handle"] as? Int else { return }
			io.async { [self] in
				hostFs.close(handle: handle)
				if id != nil { reply(id, [:]) }
			}

		case "fs.mkdir":
			let path = body["path"] as? String ?? "/"
			let mode = body["mode"] as? Int ?? 0o755
			io.async { [self] in
				do {
					try hostFs.mkdir(path: path, mode: mode)
					reply(id, [:])
				} catch { fail(id, error) }
			}

		case "fs.symlink":
			let path = body["path"] as? String ?? "/"
			let target = body["target"] as? String ?? ""
			io.async { [self] in
				do {
					try hostFs.symlink(path: path, target: target)
					reply(id, [:])
				} catch { fail(id, error) }
			}

		case "fs.readlink":
			let path = body["path"] as? String ?? "/"
			io.async { [self] in
				do { reply(id, ["target": try hostFs.readlink(path: path)]) }
				catch { fail(id, error) }
			}

		case "fs.remove":
			let path = body["path"] as? String ?? "/"
			let dir = body["dir"] as? Bool ?? false
			io.async { [self] in
				do {
					try hostFs.remove(path: path, dir: dir)
					reply(id, [:])
				} catch { fail(id, error) }
			}

		case "fs.rename":
			let from = body["from"] as? String ?? "/"
			let to = body["to"] as? String ?? "/"
			io.async { [self] in
				do {
					try hostFs.rename(from: from, to: to)
					reply(id, [:])
				} catch { fail(id, error) }
			}

		case "fs.setattr":
			let path = body["path"] as? String ?? "/"
			let size: Int64? = body["size"] != nil && !(body["size"] is NSNull) ? Self.int64(body["size"]) : nil
			let mode = body["mode"] as? Int
			io.async { [self] in
				do {
					try hostFs.setattr(path: path, size: size, mode: mode)
					reply(id, [:])
				} catch { fail(id, error) }
			}

		case "fs.statfs":
			io.async { [self] in
				reply(id, ["stat": hostFs.statfs()])
			}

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
