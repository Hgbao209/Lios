// SPDX-License-Identifier: MIT
import Foundation
import Network

final class PortForwarder {
	var emit: (([String: Any]) -> Void)?

	private let queue = DispatchQueue(label: "lios.port-forwarder", qos: .userInitiated)
	private var listeners: [UInt16: NWListener] = [:]
	private var connections: [Int: (port: UInt16, conn: NWConnection)] = [:]
	private var nextConnId = 1
	private var suppressedPorts: Set<UInt16> = []
	private var lastSyncedPorts: Set<UInt16> = []
	private let lock = NSLock()


	func syncListening(ports: [UInt16]) {
		let current = Set(ports)
		lock.lock()
		let prev = lastSyncedPorts
		lastSyncedPorts = current
		let closed = prev.subtracting(current)
		for p in closed {
			suppressedPorts.remove(p)
		}
		let toStart = current.subtracting(prev).filter { !suppressedPorts.contains($0) && listeners[$0] == nil }
		lock.unlock()

		for p in closed {
			stop(port: p)
		}
		for p in toStart {
			try? start(port: p)
		}
	}

	func activePorts() -> [UInt16] {
		lock.lock()
		defer { lock.unlock() }
		return listeners.keys.sorted()
	}

	func start(port: UInt16) throws {
		lock.lock()
		suppressedPorts.remove(port)
		if listeners[port] != nil {
			lock.unlock()
			return
		}
		lock.unlock()

		guard let nwPort = NWEndpoint.Port(rawValue: port) else {
			throw NSError(domain: "PortForwarder", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid port \(port)"])
		}

		let params = NWParameters.tcp
		params.allowLocalEndpointReuse = true
		let listener = try NWListener(using: params, on: nwPort)

		listener.stateUpdateHandler = { [weak self] state in
			if case .failed(let err) = state {
				NSLog("lios: port forwarder %u failed: %@", port, err.localizedDescription)
				self?.stop(port: port)
			}
		}

		listener.newConnectionHandler = { [weak self] conn in
			self?.accept(conn, on: port)
		}

		lock.lock()
		listeners[port] = listener
		lock.unlock()

		listener.start(queue: queue)
	}

	func stop(port: UInt16, suppress: Bool = false) {
		lock.lock()
		if suppress { suppressedPorts.insert(port) }
		let listener = listeners.removeValue(forKey: port)
		let matchingIds = connections.filter { $0.value.port == port }.map(\.key)
		let matchingConns = matchingIds.compactMap { connections.removeValue(forKey: $0)?.conn }
		lock.unlock()

		listener?.cancel()
		for c in matchingConns {
			c.cancel()
		}
		for id in matchingIds {
			emit?(["t": "fwd.close", "connId": id])
		}
	}

	func stopAll() {
		lock.lock()
		let allListeners = Array(listeners.values)
		let allConns = Array(connections.values.map(\.conn))
		listeners.removeAll()
		connections.removeAll()
		suppressedPorts.removeAll()
		lastSyncedPorts.removeAll()
		lock.unlock()

		for l in allListeners { l.cancel() }
		for c in allConns { c.cancel() }
	}

	private func accept(_ conn: NWConnection, on port: UInt16) {
		lock.lock()
		let connId = nextConnId
		nextConnId += 1
		connections[connId] = (port, conn)
		lock.unlock()

		conn.stateUpdateHandler = { [weak self] state in
			switch state {
			case .ready:
				self?.emit?(["t": "fwd.open", "connId": connId, "port": Int(port)])
				self?.receiveLoop(connId: connId, conn: conn)
			case .failed, .cancelled:
				self?.closeFromHost(connId: connId)
			default:
				break
			}
		}
		conn.start(queue: queue)
	}

	private func receiveLoop(connId: Int, conn: NWConnection) {
		conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
			guard let self else { return }
			if let data, !data.isEmpty {
				self.emit?(["t": "fwd.data", "connId": connId, "b": data.base64EncodedString()])
			}
			if isComplete || error != nil {
				self.closeFromHost(connId: connId)
				return
			}
			self.receiveLoop(connId: connId, conn: conn)
		}
	}

	func send(connId: Int, data: Data) {
		lock.lock()
		let conn = connections[connId]?.conn
		lock.unlock()
		guard let conn else { return }
		conn.send(content: data, completion: .contentProcessed { _ in })
	}

	func closeFromGuest(connId: Int) {
		lock.lock()
		let entry = connections.removeValue(forKey: connId)
		lock.unlock()
		entry?.conn.cancel()
	}

	private func closeFromHost(connId: Int) {
		lock.lock()
		let entry = connections.removeValue(forKey: connId)
		lock.unlock()
		if entry != nil {
			entry?.conn.cancel()
			emit?(["t": "fwd.close", "connId": connId])
		}
	}

	static func lanIPAddress() -> String? {
		var ifaddr: UnsafeMutablePointer<ifaddrs>?
		guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
		defer { freeifaddrs(ifaddr) }

		var fallback: String?
		var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
		while let current = ptr {
			let flags = Int32(current.pointee.ifa_flags)
			let isUp = (flags & IFF_UP) != 0
			let isLoopback = (flags & IFF_LOOPBACK) != 0
			if isUp && !isLoopback, let addr = current.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
				var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
				if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0 {
					let ip = String(cString: hostname)
					let ifName = String(cString: current.pointee.ifa_name)
					if ifName == "en0" { return ip }
					if fallback == nil { fallback = ip }
				}
			}
			ptr = current.pointee.ifa_next
		}
		return fallback
	}
}
