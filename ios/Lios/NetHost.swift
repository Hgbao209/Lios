// SPDX-License-Identifier: MIT
// Lios: the guest's network, on Network.framework.
//
// The SDK's NetBackend talks to this: the guest's TCP becomes an NWConnection
// to a real host, UDP a connected NWConnection over .udp, and names are
// resolved with getaddrinfo on the device. That is the point of a native app
// here: a page has to tunnel its sockets through a Wisp proxy, an app can just
// open them.
//
// Known differences from a socket (documented in ios/README.md):
//   * end() closes the connection; Network.framework has no half-close, so a
//     server that answers only after reading EOF never answers.
//   * pause() is not honoured: data keeps arriving and the page buffers it.
//   * there is no ICMP, so a closed UDP port is not reported as ECONNREFUSED.

import Foundation
import Network

final class NetHost {
	/// JSON for the page's `window.__nkRecv`; called on the network queue.
	var emit: (([String: Any]) -> Void)?

	private let queue = DispatchQueue(label: "lios.net")
	private var conns: [Int: NWConnection] = [:]
	private var udps: [Int: NWConnection] = [:]

	private static let tcpParameters: NWParameters = {
		let tcp = NWProtocolTCP.Options()
		tcp.noDelay = true
		tcp.connectionTimeout = 20
		return NWParameters(tls: nil, tcp: tcp)
	}()

	// MARK: - TCP

	func connect(id: Int, host: String, port: UInt16) {
		guard let nwPort = NWEndpoint.Port(rawValue: port) else {
			emit?(["t": "net.close", "id": id, "code": "ECONNREFUSED", "error": "bad port \(port)"])
			return
		}
		let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: Self.tcpParameters)
		conns[id] = conn
		conn.stateUpdateHandler = { [weak self] state in
			guard let self else { return }
			switch state {
			case .ready:
				self.emit?(["t": "net.connect", "id": id])
				self.receive(id, conn)
			case .failed(let error):
				self.close(id, conn, error)
			case .waiting(let error) where Self.isRefused(error):
				// Network.framework waits and retries on a refused port instead
				// of failing it; a socket reports it at once.
				self.close(id, conn, error)
			case .cancelled:
				self.close(id, conn, nil)
			default:
				break
			}
		}
		conn.start(queue: queue)
	}

	private func receive(_ id: Int, _ conn: NWConnection) {
		conn.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
			guard let self else { return }
			if let data, !data.isEmpty {
				self.emit?(["t": "net.data", "id": id, "b": data.base64EncodedString()])
			}
			if let error {
				return self.close(id, conn, error)
			}
			if isComplete {
				self.emit?(["t": "net.end", "id": id])
				return self.close(id, conn, nil)
			}
			self.receive(id, conn)
		}
	}

	func write(id: Int, data: Data) {
		guard let conn = conns[id] else { return }
		conn.send(content: data, completion: .contentProcessed { [weak self] error in
			guard let self else { return }
			if let error { return self.close(id, conn, error) }
			self.emit?(["t": "net.drain", "id": id, "buffered": 0])
		})
	}

	/// The guest sent FIN. No half-close through Network.framework: close.
	func end(id: Int) {
		guard let conn = conns[id] else { return }
		conn.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
			self?.close(id, conn, nil)
		})
	}

	func destroy(id: Int) {
		guard let conn = conns[id] else { return }
		conns.removeValue(forKey: id)
		conn.forceCancel()
	}

	private func close(_ id: Int, _ conn: NWConnection, _ error: Error?) {
		guard conns.removeValue(forKey: id) != nil else { return }
		conn.cancel()
		var msg: [String: Any] = ["t": "net.close", "id": id]
		if let error {
			msg["error"] = error.localizedDescription
			msg["code"] = Self.isRefused(error) ? "ECONNREFUSED" : "ECONNRESET"
		}
		emit?(msg)
	}

	// MARK: - UDP

	func udpOpen(id: Int, host: String, port: UInt16) {
		guard let nwPort = NWEndpoint.Port(rawValue: port) else {
			emit?(["t": "udp.close", "id": id, "error": "bad port \(port)"])
			return
		}
		let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .udp)
		udps[id] = conn
		conn.stateUpdateHandler = { [weak self] state in
			guard let self else { return }
			switch state {
			case .ready:
				self.receiveDatagram(id, conn)
			case .failed(let error), .waiting(let error):
				self.closeUDP(id, conn, error)
			case .cancelled:
				self.closeUDP(id, conn, nil)
			default:
				break
			}
		}
		conn.start(queue: queue)
	}

	private func receiveDatagram(_ id: Int, _ conn: NWConnection) {
		conn.receiveMessage { [weak self] data, _, isComplete, error in
			guard let self else { return }
			if let data, !data.isEmpty {
				self.emit?(["t": "udp.message", "id": id, "b": data.base64EncodedString()])
			}
			if let error {
				return self.closeUDP(id, conn, error)
			}
			if isComplete { return self.closeUDP(id, conn, nil) }
			self.receiveDatagram(id, conn)
		}
	}

	func udpSend(id: Int, data: Data) {
		guard let conn = udps[id] else { return }
		conn.send(content: data, completion: .contentProcessed { [weak self] error in
			if let error { self?.closeUDP(id, conn, error) }
		})
	}

	func udpClose(id: Int) {
		guard let conn = udps[id] else { return }
		udps.removeValue(forKey: id)
		conn.cancel()
	}

	private func closeUDP(_ id: Int, _ conn: NWConnection, _ error: Error?) {
		guard udps.removeValue(forKey: id) != nil else { return }
		conn.cancel()
		var msg: [String: Any] = ["t": "udp.close", "id": id]
		if let error {
			msg["error"] = error.localizedDescription
			msg["code"] = "EHOSTUNREACH"
		}
		emit?(msg)
	}

	// MARK: - Names

	/// getaddrinfo on a utility queue: A records only, which is all the guest's
	/// stack carries (no IPv6).
	func lookup(id: Int, name: String) {
		DispatchQueue.global(qos: .utility).async { [weak self] in
			guard let self else { return }
			var hints = addrinfo()
			hints.ai_family = AF_INET
			hints.ai_socktype = SOCK_STREAM
			var res: UnsafeMutablePointer<addrinfo>?
			let rc = getaddrinfo(name, nil, &hints, &res)
			defer { if res != nil { freeaddrinfo(res) } }
			guard rc == 0, let first = res else {
				let why = String(cString: gai_strerror(rc))
				self.emit?(["t": "lookup", "id": id, "code": "ENOTFOUND", "error": why])
				return
			}
			var addresses: [String] = []
			var cursor: UnsafeMutablePointer<addrinfo>? = first
			while let info = cursor {
				if info.pointee.ai_family == AF_INET {
					var text = [CChar](repeating: 0, count: Int(NI_MAXHOST))
					if getnameinfo(info.pointee.ai_addr, info.pointee.ai_addrlen, &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0 {
						let address = String(cString: text)
						if !addresses.contains(address) { addresses.append(address) }
					}
				}
				cursor = info.pointee.ai_next
			}
			guard !addresses.isEmpty else {
				self.emit?(["t": "lookup", "id": id, "code": "ENOTFOUND", "error": "no IPv4 address for \(name)"])
				return
			}
			self.emit?(["t": "lookup", "id": id, "addrs": addresses])
		}
	}

	/// Network.framework surfaces a refused port as `.waiting(ECONNREFUSED)`
	/// rather than `.failed`; detect that so the guest sees a RST.
	private static func isRefused(_ error: Error) -> Bool {
		guard let nw = error as? NWError else { return false }
		if case .posix(let code) = nw { return code == .ECONNREFUSED }
		return false
	}

	func shutdown() {
		for (_, conn) in conns { conn.forceCancel() }
		for (_, conn) in udps { conn.cancel() }
		conns.removeAll()
		udps.removeAll()
	}
}
