// SPDX-License-Identifier: MIT
// Lios: the guest's data disk, a sparse file in the app's container.
//
// The kernel's kwblk driver asks the SDK's BlockDevice for 4 KiB blocks; the
// SDK's FileDisk does the same on Node with pread/pwrite. This is that, on the
// device, in the sandbox: the file survives reinstalls of the runtime (the
// guest's / persists), and iOS keeps it backed up with the rest of Documents.
// Nothing here is reachable from another app.

import Foundation

final class DiskHost {
	struct Failure: LocalizedError {
		let call: String
		let code: Int32
		var errorDescription: String? {
			"\(call): \(String(cString: strerror(code)))"
		}
	}

	private let dir: URL
	private var files: [Int: Int32] = [:]
	private var next: Int32 = 1
	private let lock = NSLock()

	/// The kernel's block size; every offset a BlockDevice sees is a multiple.
	private static let blockSize = 4096
	/// A request larger than this is a bug in the caller; refuse instead of allocating.
	private static let maxRequest = 16 * 1024 * 1024

	init(documents: URL) {
		dir = documents.appendingPathComponent("disks", isDirectory: true)
		try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
	}

	private func path(_ name: String) throws -> URL {
		guard !name.isEmpty, !name.contains("/"), name != ".", name != ".." else {
			throw Failure(call: "name", code: EINVAL)
		}
		return dir.appendingPathComponent(name, isDirectory: false)
	}

	/// Bytes on disk, or 0 when there is no such file yet.
	func size(of name: String) -> Int64 {
		guard let file = try? path(name), let attributes = try? FileManager.default.attributesOfItem(atPath: file.path) else {
			return 0
		}
		return (attributes[.size] as? NSNumber)?.int64Value ?? 0
	}

	/// Create (or replace) a disk from the template's non-zero blocks.
	func create(name: String, size: Int64, blocks: [(offset: Int64, data: Data)]) throws {
		let file = try path(name)
		let fd = Darwin.open(file.path, O_RDWR | O_CREAT | O_TRUNC, 0o644)
		guard fd >= 0 else { throw Failure(call: "open", code: errno) }
		defer { Darwin.close(fd) }
		guard ftruncate(fd, off_t(size)) == 0 else { throw Failure(call: "ftruncate", code: errno) }
		for block in blocks {
			guard block.offset >= 0, block.offset + Int64(block.data.count) <= size else {
				throw Failure(call: "template block", code: EINVAL)
			}
			try block.data.withUnsafeBytes { raw in
				var written = 0
				while written < raw.count {
					let n = pwrite(fd, raw.baseAddress!.advanced(by: written), raw.count - written, off_t(block.offset) + off_t(written))
					guard n > 0 else { throw Failure(call: "pwrite", code: errno) }
					written += n
				}
			}
		}
		guard fsync(fd) == 0 else { throw Failure(call: "fsync", code: errno) }
	}

	/// Expand a sparse disk image up to `size` bytes (never shrinks).
	func resize(name: String, size newSize: Int64) throws -> Int64 {
		let current = size(of: name)
		guard newSize > current else { return current }
		let file = try path(name)
		let fd = Darwin.open(file.path, O_RDWR)
		guard fd >= 0 else { throw Failure(call: "open", code: errno) }
		defer { Darwin.close(fd) }
		guard ftruncate(fd, off_t(newSize)) == 0 else { throw Failure(call: "ftruncate", code: errno) }
		guard fsync(fd) == 0 else { throw Failure(call: "fsync", code: errno) }
		return newSize
	}

	func open(name: String) throws -> Int {
		let file = try path(name)
		let fd = Darwin.open(file.path, O_RDWR)
		guard fd >= 0 else { throw Failure(call: "open", code: errno) }
		lock.lock()
		defer { lock.unlock() }
		let id = Int(next)
		next += 1
		files[id] = fd
		return id
	}

	func read(id: Int, offset: Int64, length: Int) throws -> Data {
		guard let fd = lookup(id) else { throw Failure(call: "read", code: EBADF) }
		guard length > 0, length <= Self.maxRequest else { throw Failure(call: "read", code: EINVAL) }
		var data = Data(count: length)
		let got: Int = try data.withUnsafeMutableBytes { raw in
			var read = 0
			while read < length {
				let n = pread(fd, raw.baseAddress!.advanced(by: read), length - read, off_t(offset) + off_t(read))
				if n < 0 {
					if errno == EINTR { continue }
					throw Failure(call: "pread", code: errno)
				}
				if n == 0 { break }
				read += n
			}
			return read
		}
		if got != length { throw Failure(call: "pread", code: EIO) }
		return data
	}

	func write(id: Int, offset: Int64, data: Data) throws {
		guard let fd = lookup(id) else { throw Failure(call: "write", code: EBADF) }
		guard data.count <= Self.maxRequest else { throw Failure(call: "write", code: EINVAL) }
		try data.withUnsafeBytes { raw in
			var written = 0
			while written < raw.count {
				let n = pwrite(fd, raw.baseAddress!.advanced(by: written), raw.count - written, off_t(offset) + off_t(written))
				if n < 0 {
					if errno == EINTR { continue }
					throw Failure(call: "pwrite", code: errno)
				}
				written += n
			}
		}
	}

	func flush(id: Int) throws {
		guard let fd = lookup(id) else { throw Failure(call: "flush", code: EBADF) }
		guard fsync(fd) == 0 else { throw Failure(call: "fsync", code: errno) }
	}

	func close(id: Int) {
		lock.lock()
		let fd = files.removeValue(forKey: id)
		lock.unlock()
		if let fd { Darwin.close(fd) }
	}

	func flushAll() {
		lock.lock()
		let all = Array(files.values)
		lock.unlock()
		for fd in all { _ = Darwin.fsync(fd) }
	}

	func closeAll() {
		lock.lock()
		let all = files.values
		files.removeAll()
		lock.unlock()
		for fd in all {
			_ = Darwin.fsync(fd)
			Darwin.close(fd)
		}
	}

	private func lookup(_ id: Int) -> Int32? {
		lock.lock()
		defer { lock.unlock() }
		return files[id]
	}
}
