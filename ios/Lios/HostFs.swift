// SPDX-License-Identifier: MIT
import Foundation

final class HostFs {
	struct ErrnoError: LocalizedError {
		let code: String
		let message: String
		var errorDescription: String? { message }
	}

	let rootURL: URL
	private var openFiles: [Int: Int32] = [:]
	private var nextHandle = 1
	private let lock = NSLock()

	init(documents: URL) {
		self.rootURL = documents.appendingPathComponent("Shared", isDirectory: true)
		try? FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
	}

	private func resolve(_ guestPath: String) throws -> URL {
		let trimmed = guestPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
		if trimmed.isEmpty { return rootURL }
		let parts = trimmed.split(separator: "/").map(String.init)
		for part in parts {
			if part == "." || part == ".." || part.isEmpty {
				throw Self.errnoError(EINVAL)
			}
		}
		var u = rootURL
		for part in parts {
			u.appendPathComponent(part, isDirectory: false)
		}
		return u
	}

	private static func errnoName(_ err: Int32) -> String {
		switch err {
		case ENOENT: return "ENOENT"
		case EEXIST: return "EEXIST"
		case ENOTDIR: return "ENOTDIR"
		case EISDIR: return "EISDIR"
		case ENOTEMPTY: return "ENOTEMPTY"
		case EACCES: return "EACCES"
		case EPERM: return "EPERM"
		case EBADF: return "EBADF"
		case EINVAL: return "EINVAL"
		case ENOSPC: return "ENOSPC"
		default: return "EIO"
		}
	}

	private static func errnoError(_ err: Int32) -> ErrnoError {
		ErrnoError(code: errnoName(err), message: String(cString: strerror(err)))
	}

	private func attrDict(from st: stat) -> [String: Any] {
		let ftype: String
		switch st.st_mode & S_IFMT {
		case S_IFDIR: ftype = "dir"
		case S_IFLNK: ftype = "symlink"
		default: ftype = "file"
		}
		let atimeMs = Double(st.st_atimespec.tv_sec) * 1000.0 + Double(st.st_atimespec.tv_nsec) / 1_000_000.0
		let mtimeMs = Double(st.st_mtimespec.tv_sec) * 1000.0 + Double(st.st_mtimespec.tv_nsec) / 1_000_000.0
		let ctimeMs = Double(st.st_ctimespec.tv_sec) * 1000.0 + Double(st.st_ctimespec.tv_nsec) / 1_000_000.0
		let rawMode = Int(st.st_mode & 0o7777)
		let mode: Int = ftype == "dir" || ftype == "symlink" ? (rawMode | 0o777) : (rawMode | 0o666)
		return [
			"type": ftype,
			"mode": mode,
			"size": Int64(st.st_size),
			"uid": 0,
			"gid": 0,
			"nlink": Int(st.st_nlink),
			"atimeMs": atimeMs,
			"mtimeMs": mtimeMs,
			"ctimeMs": ctimeMs,
			"ino": Int64(st.st_ino),
			"dev": Int64(st.st_dev),
		]
	}

	func getattr(path: String) throws -> [String: Any] {
		let url = try resolve(path)
		var st = stat()
		guard lstat(url.path, &st) == 0 else { throw Self.errnoError(errno) }
		return attrDict(from: st)
	}

	func readdir(path: String) throws -> [[String: Any]] {
		let url = try resolve(path)
		guard let dir = opendir(url.path) else { throw Self.errnoError(errno) }
		defer { closedir(dir) }
		var entries: [[String: Any]] = []
		while let ptr = Darwin.readdir(dir) {
			var raw = ptr.pointee
			let name = withUnsafePointer(to: &raw.d_name) {
				$0.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) { String(cString: $0) }
			}
			if name == "." || name == ".." { continue }
			var st = stat()
			let childPath = url.appendingPathComponent(name).path
			let ftype: String
			if lstat(childPath, &st) == 0 {
				switch st.st_mode & S_IFMT {
				case S_IFDIR: ftype = "dir"
				case S_IFLNK: ftype = "symlink"
				default: ftype = "file"
				}
				entries.append([
					"name": name,
					"type": ftype,
					"ino": Int64(st.st_ino),
					"dev": Int64(st.st_dev),
				])
			}
		}
		return entries
	}

	func open(path: String, read: Bool, write: Bool, truncate: Bool, append: Bool) throws -> Int {
		let url = try resolve(path)
		var flags: Int32 = 0
		if read && write { flags = O_RDWR }
		else if write { flags = O_WRONLY }
		else { flags = O_RDONLY }
		if truncate && write { flags |= O_TRUNC }
		if append { flags |= O_APPEND }
		let fd = Darwin.open(url.path, flags)
		guard fd >= 0 else { throw Self.errnoError(errno) }
		lock.lock()
		defer { lock.unlock() }
		let h = nextHandle
		nextHandle += 1
		openFiles[h] = fd
		return h
	}

	func create(path: String, mode: Int) throws -> Int {
		let url = try resolve(path)
		let fd = Darwin.open(url.path, O_RDWR | O_CREAT | O_EXCL, mode_t((mode & 0o777) | 0o600))
		guard fd >= 0 else { throw Self.errnoError(errno) }
		lock.lock()
		defer { lock.unlock() }
		let h = nextHandle
		nextHandle += 1
		openFiles[h] = fd
		return h
	}

	func read(handle: Int, offset: Int64, length: Int) throws -> Data {
		lock.lock()
		let fd = openFiles[handle]
		lock.unlock()
		guard let fd else { throw Self.errnoError(EBADF) }
		if length <= 0 { return Data() }
		var buf = Data(count: length)
		let n = buf.withUnsafeMutableBytes { raw -> Int in
			pread(fd, raw.baseAddress!, length, off_t(offset))
		}
		guard n >= 0 else { throw Self.errnoError(errno) }
		if n < length { buf.removeSubrange(n..<length) }
		return buf
	}

	func write(handle: Int, offset: Int64, data: Data) throws -> Int {
		lock.lock()
		let fd = openFiles[handle]
		lock.unlock()
		guard let fd else { throw Self.errnoError(EBADF) }
		if data.isEmpty { return 0 }
		let n = data.withUnsafeBytes { raw -> Int in
			pwrite(fd, raw.baseAddress!, data.count, off_t(offset))
		}
		guard n >= 0 else { throw Self.errnoError(errno) }
		return n
	}

	func fileGetattr(handle: Int) throws -> [String: Any] {
		lock.lock()
		let fd = openFiles[handle]
		lock.unlock()
		guard let fd else { throw Self.errnoError(EBADF) }
		var st = stat()
		guard fstat(fd, &st) == 0 else { throw Self.errnoError(errno) }
		return attrDict(from: st)
	}

	func fileSetattr(handle: Int, size: Int64?, mode: Int?) throws {
		lock.lock()
		let fd = openFiles[handle]
		lock.unlock()
		guard let fd else { throw Self.errnoError(EBADF) }
		if let size {
			guard ftruncate(fd, off_t(size)) == 0 else { throw Self.errnoError(errno) }
		}
		if let mode {
			guard fchmod(fd, mode_t(mode & 0o777)) == 0 else { throw Self.errnoError(errno) }
		}
	}

	func fsync(handle: Int) throws {
		lock.lock()
		let fd = openFiles[handle]
		lock.unlock()
		guard let fd else { throw Self.errnoError(EBADF) }
		guard Darwin.fsync(fd) == 0 else { throw Self.errnoError(errno) }
	}

	func close(handle: Int) {
		lock.lock()
		let fd = openFiles.removeValue(forKey: handle)
		lock.unlock()
		if let fd { Darwin.close(fd) }
	}

	func mkdir(path: String, mode: Int) throws {
		let url = try resolve(path)
		guard Darwin.mkdir(url.path, mode_t((mode & 0o777) | 0o700)) == 0 else { throw Self.errnoError(errno) }
	}

	func symlink(path: String, target: String) throws {
		let url = try resolve(path)
		guard Darwin.symlink(target, url.path) == 0 else { throw Self.errnoError(errno) }
	}

	func readlink(path: String) throws -> String {
		let url = try resolve(path)
		var buf = [CChar](repeating: 0, count: Int(PATH_MAX))
		let n = Darwin.readlink(url.path, &buf, buf.count - 1)
		guard n >= 0 else { throw Self.errnoError(errno) }
		buf[n] = 0
		return String(cString: buf)
	}

	func remove(path: String, dir: Bool) throws {
		let url = try resolve(path)
		let rc = dir ? Darwin.rmdir(url.path) : Darwin.unlink(url.path)
		guard rc == 0 else { throw Self.errnoError(errno) }
	}

	func rename(from: String, to: String) throws {
		let src = try resolve(from)
		let dst = try resolve(to)
		guard Darwin.rename(src.path, dst.path) == 0 else { throw Self.errnoError(errno) }
	}

	func setattr(path: String, size: Int64?, mode: Int?) throws {
		let url = try resolve(path)
		if let size {
			guard Darwin.truncate(url.path, off_t(size)) == 0 else { throw Self.errnoError(errno) }
		}
		if let mode {
			guard Darwin.chmod(url.path, mode_t(mode & 0o777)) == 0 else { throw Self.errnoError(errno) }
		}
	}

	func statfs() -> [String: Any] {
		if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: rootURL.path),
		   let total = (attrs[.systemSize] as? NSNumber)?.int64Value,
		   let free = (attrs[.systemFreeSize] as? NSNumber)?.int64Value {
			let bsize: Int64 = 4096
			return [
				"bsize": bsize,
				"blocks": total / bsize,
				"bfree": free / bsize,
				"bavail": free / bsize,
			]
		}
		return ["bsize": 4096, "blocks": 262144, "bfree": 131072, "bavail": 131072]
	}
}
