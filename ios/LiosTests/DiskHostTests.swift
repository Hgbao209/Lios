// SPDX-License-Identifier: MIT
// The data disk is a file the guest's ext4 writes 4 KiB blocks to. These tests
// cover the path the SDK's BlockDevice takes: a template with holes, reads and
// writes at offsets, flush, close.

import XCTest

@testable import Lios

final class DiskHostTests: XCTestCase {
	private var documents: URL!
	private var host: DiskHost!

	override func setUp() async throws {
		documents = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("lios-disk-\(UUID().uuidString)")
		try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
		host = DiskHost(documents: documents)
	}

	override func tearDown() async throws {
		try? FileManager.default.removeItem(at: documents)
	}

	func testCreatesFromATemplateWithHolesAndRoundTripsBlocks() throws {
		XCTAssertEqual(host.size(of: "data.img"), 0)

		let block: [(offset: Int64, data: Data)] = [
			(offset: 0, data: Data(repeating: 0xAA, count: 4096)),
			(offset: 8192, data: Data(repeating: 0xBB, count: 128)),
		]
		try host.create(name: "data.img", size: 1 << 20, blocks: block)
		XCTAssertEqual(host.size(of: "data.img"), 1 << 20)

		let handle = try host.open(name: "data.img")
		defer { host.close(id: handle) }

		XCTAssertEqual(try host.read(id: handle, offset: 0, length: 4), Data(repeating: 0xAA, count: 4))
		// A hole reads back as zeros, not as the previous block.
		XCTAssertEqual(try host.read(id: handle, offset: 4096, length: 4096), Data(repeating: 0, count: 4096))
		let tail = try host.read(id: handle, offset: 8192, length: 256)
		XCTAssertEqual(Array(tail.prefix(128)), Array(repeating: UInt8(0xBB), count: 128))
		XCTAssertEqual(Array(tail.suffix(128)), Array(repeating: UInt8(0), count: 128))

		try host.write(id: handle, offset: 4096, data: Data(repeating: 0xCC, count: 4096))
		try host.flush(id: handle)
		XCTAssertEqual(try host.read(id: handle, offset: 4096, length: 4096), Data(repeating: 0xCC, count: 4096))

		// The file, not a copy in memory, is what the next boot sees.
		let reopened = try host.open(name: "data.img")
		XCTAssertEqual(try host.read(id: reopened, offset: 4096, length: 1), Data([0xCC]))
		host.close(id: reopened)
	}

	func testRefusesBadNamesAndClampedRequests() throws {
		XCTAssertThrowsError(try host.open(name: "../escape.img"))
		XCTAssertThrowsError(try host.open(name: "sub/dir.img"))

		try host.create(name: "small.img", size: 4096, blocks: [])
		let handle = try host.open(name: "small.img")
		defer { host.close(id: handle) }
		XCTAssertThrowsError(try host.read(id: handle, offset: 0, length: 0))
		XCTAssertThrowsError(try host.read(id: handle, offset: 4096, length: 4096), "a read past the end is a short read")
		XCTAssertThrowsError(try host.write(id: handle, offset: 0, data: Data(count: 32 << 20)))
	}
}
