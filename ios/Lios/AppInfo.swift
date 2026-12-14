// SPDX-License-Identifier: MIT
// Lios: the two facts the app knows about the kernel it ships, and the one
// network request the shell makes for itself (a distro image).

import Foundation

enum AppInfo {
	/// The unkernel release this app bundles. ios/scripts/fetch-sdk.mjs pins the
	/// same version; bump both together (ios/README.md).
	static let sdkVersion = "0.3.0-261211-8c60aa6"

	static let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0"

	static var releaseBase: URL {
		URL(string: "https://github.com/pithings/unkernel/releases/download/v\(sdkVersion)")!
	}
}

enum DistroDownloader {
	enum Failure: LocalizedError {
		case http(Int)
		case shortWrite

		var errorDescription: String? {
			switch self {
			case .http(let code): return "the server answered HTTP \(code)"
			case .shortWrite: return "the image was not written completely"
			}
		}
	}

	/// Download `<name>.erofs` from the pinned release into `dir`, streaming to
	/// disk so a 78 MB image does not sit in memory.
	static func download(_ name: String, into dir: URL, progress: @escaping (Double) -> Void) async throws {
		let url = AppInfo.releaseBase.appendingPathComponent("\(name).erofs")
		try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
		let (bytes, response) = try await URLSession.shared.bytes(from: url)
		if let http = response as? HTTPURLResponse, http.statusCode != 200 {
			throw Failure.http(http.statusCode)
		}
		let total = response.expectedContentLength
		let partial = dir.appendingPathComponent("\(name).erofs.partial")
		let final = dir.appendingPathComponent("\(name).erofs")
		FileManager.default.createFile(atPath: partial.path, contents: nil)
		let handle = try FileHandle(forWritingTo: partial)
		defer { try? handle.close() }

		var written: Int64 = 0
		var buffer = Data()
		buffer.reserveCapacity(1 << 20)
		for try await byte in bytes {
			buffer.append(byte)
			if buffer.count >= 1 << 20 {
				try handle.write(contentsOf: buffer)
				written += Int64(buffer.count)
				buffer.removeAll(keepingCapacity: true)
				if total > 0 { progress(min(1, Double(written) / Double(total))) }
			}
		}
		if !buffer.isEmpty {
			try handle.write(contentsOf: buffer)
			written += Int64(buffer.count)
		}
		try handle.close()
		if total > 0, written != total { throw Failure.shortWrite }
		if FileManager.default.fileExists(atPath: final.path) {
			try FileManager.default.removeItem(at: final)
		}
		try FileManager.default.moveItem(at: partial, to: final)
		var u = final
		var v = URLResourceValues()
		v.isExcludedFromBackup = true
		try? u.setResourceValues(v)
		progress(1)
	}
}
