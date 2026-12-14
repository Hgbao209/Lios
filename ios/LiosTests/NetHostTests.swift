// SPDX-License-Identifier: MIT
// The guest's network is the app's sockets. These tests talk to a real
// loopback listener through NetHost: the same path the guest's TCP takes.

import XCTest

@testable import Lios

final class NetHostTests: XCTestCase {
	func testResolvesLocalhost() async throws {
		let host = NetHost()
		let done = expectation(description: "lookup")
		var addresses: [String] = []
		host.emit = { message in
			guard message["t"] as? String == "lookup" else { return }
			addresses = message["addrs"] as? [String] ?? []
			done.fulfill()
		}
		host.lookup(id: 1, name: "localhost")
		await fulfillment(of: [done], timeout: 20)
		XCTAssertTrue(addresses.contains("127.0.0.1"), "got \(addresses)")
	}

	func testReportsAConnectionThatCannotBeMade() async throws {
		let host = NetHost()
		let closed = expectation(description: "closed")
		var error: String?
		host.emit = { message in
			guard message["t"] as? String == "net.close" else { return }
			error = message["error"] as? String
			closed.fulfill()
		}
		host.connect(id: 1, host: "127.0.0.1", port: 1)
		await fulfillment(of: [closed], timeout: 30)
		XCTAssertNotNil(error, "a refused connection must be reported, not left hanging")
	}

	func testSpeaksHttpToALoopbackServer() async throws {
		let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("lios-net-\(UUID().uuidString)")
		try FileManager.default.createDirectory(at: root.appendingPathComponent("app"), withIntermediateDirectories: true)
		try Data("hello".utf8).write(to: root.appendingPathComponent("app/index.html"))
		defer { try? FileManager.default.removeItem(at: root) }

		let server = AssetServer(webRoot: root, documents: root)
		let port = try await server.start()
		defer { server.stop() }

		let host = NetHost()
		let connected = expectation(description: "connected")
		let answered = expectation(description: "data")
		let closed = expectation(description: "closed")
		var collected = Data()
		let lock = NSLock()
		host.emit = { message in
			switch message["t"] as? String {
			case "net.connect":
				connected.fulfill()
			case "net.data":
				lock.lock()
				collected.append(Data(base64Encoded: message["b"] as? String ?? "") ?? Data())
				let complete = String(decoding: collected, as: UTF8.self).contains("hello")
				lock.unlock()
				if complete { answered.fulfill() }
			case "net.close":
				closed.fulfill()
			default:
				break
			}
		}

		host.connect(id: 1, host: "127.0.0.1", port: port)
		await fulfillment(of: [connected], timeout: 30)
		host.write(id: 1, data: Data("GET /s/\(server.token)/app/index.html HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n".utf8))
		await fulfillment(of: [answered, closed], timeout: 30)

		lock.lock()
		let response = String(decoding: collected, as: UTF8.self)
		lock.unlock()
		XCTAssertTrue(response.hasPrefix("HTTP/1.1 200"), String(response.prefix(80)))
		XCTAssertTrue(response.hasSuffix("hello"))
	}
}
