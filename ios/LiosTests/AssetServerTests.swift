// SPDX-License-Identifier: MIT
// The asset server is what makes the runtime page a normal web origin. These
// tests hold it to the four things WebKit depends on: the wasm MIME type,
// Range (the distro image is read lazily), the token in the path, and no
// escape from the roots.

import XCTest

@testable import Lios

final class AssetServerTests: XCTestCase {
	private var root: URL!
	private var documents: URL!

	override func setUp() async throws {
		let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("lios-tests-\(UUID().uuidString)")
		root = tmp.appendingPathComponent("WebApp")
		documents = tmp.appendingPathComponent("Documents")
		try FileManager.default.createDirectory(at: root.appendingPathComponent("app"), withIntermediateDirectories: true)
		try FileManager.default.createDirectory(at: root.appendingPathComponent("sdk"), withIntermediateDirectories: true)
		try Data("<html></html>".utf8).write(to: root.appendingPathComponent("app/index.html"))
		try Data((0 ... 255).map { UInt8($0) }).write(to: root.appendingPathComponent("sdk/blob.bin"))
	}

	override func tearDown() async throws {
		try? FileManager.default.removeItem(at: root.deletingLastPathComponent())
	}

	private func get(_ url: URL, headers: [String: String] = [:]) async throws -> (Int, Data, HTTPURLResponse) {
		var request = URLRequest(url: url)
		for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
		let (data, response) = try await URLSession.shared.data(for: request)
		let http = try XCTUnwrap(response as? HTTPURLResponse)
		return (http.statusCode, data, http)
	}

	func testServesThePageAndTheWasmType() async throws {
		let server = AssetServer(webRoot: root, documents: documents)
		let port = try await server.start()
		defer { server.stop() }
		let base = URL(string: "http://127.0.0.1:\(port)/s/\(server.token)")!

		let (status, body, response) = try await get(base.appendingPathComponent("app/index.html"))
		XCTAssertEqual(status, 200)
		XCTAssertEqual(String(decoding: body, as: UTF8.self), "<html></html>")
		XCTAssertEqual(response.value(forHTTPHeaderField: "Content-Type"), "text/html; charset=utf-8")

		let (blobStatus, _, blobResponse) = try await get(base.appendingPathComponent("sdk/blob.bin"))
		XCTAssertEqual(blobStatus, 200)
		XCTAssertEqual(blobResponse.value(forHTTPHeaderField: "Accept-Ranges"), "bytes")

		// A .wasm path must be application/wasm or instantiateStreaming refuses it.
		try Data([0x00, 0x61, 0x73, 0x6d]).write(to: root.appendingPathComponent("sdk/k.wasm"))
		let (_, _, wasm) = try await get(base.appendingPathComponent("sdk/k.wasm"))
		XCTAssertEqual(wasm.value(forHTTPHeaderField: "Content-Type"), "application/wasm")
	}

	func testRangesCoverTheImageFormatsTheSdkAsksFor() async throws {
		let server = AssetServer(webRoot: root, documents: documents)
		let port = try await server.start()
		defer { server.stop() }
		let url = URL(string: "http://127.0.0.1:\(port)/s/\(server.token)/sdk/blob.bin")!

		let (status, body, response) = try await get(url, headers: ["Range": "bytes=2-5"])
		XCTAssertEqual(status, 206)
		XCTAssertEqual(Array(body), [2, 3, 4, 5])
		XCTAssertEqual(response.value(forHTTPHeaderField: "Content-Range"), "bytes 2-5/256")

		let (openStatus, openBody, _) = try await get(url, headers: ["Range": "bytes=250-"])
		XCTAssertEqual(openStatus, 206)
		XCTAssertEqual(Array(openBody), Array(UInt8(250) ... 255))

		let (suffixStatus, suffixBody, _) = try await get(url, headers: ["Range": "bytes=-2"])
		XCTAssertEqual(suffixStatus, 206)
		XCTAssertEqual(Array(suffixBody), [254, 255])

		let (pastStatus, pastBody, _) = try await get(url, headers: ["Range": "bytes=1000-2000"])
		XCTAssertEqual(pastStatus, 200)
		XCTAssertEqual(pastBody.count, 256)
	}

	func testRefusesAnotherTokenAndTraversal() async throws {
		let server = AssetServer(webRoot: root, documents: documents)
		let port = try await server.start()
		defer { server.stop() }

		let (wrongToken, _, _) = try await get(URL(string: "http://127.0.0.1:\(port)/s/deadbeef/app/index.html")!)
		XCTAssertEqual(wrongToken, 404)

		let (traversal, _, _) = try await get(URL(string: "http://127.0.0.1:\(port)/s/\(server.token)/%2e%2e/Info.plist")!)
		XCTAssertEqual(traversal, 404)
	}
}
