// SPDX-License-Identifier: MIT
// Lios: the two facts the app knows about the kernel it ships, and the one
// network request the shell makes for itself (a distro image).

import Foundation
import UIKit
import WebKit

enum AppInfo {
	/// The unkernel release this app bundles. ios/scripts/fetch-sdk.mjs pins the
	/// same version; bump both together (ios/README.md).
	static let sdkVersion = "0.3.0-261211-8c60aa6"

	static let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0"

	static var releaseBase: URL {
		URL(string: "https://github.com/pithings/unkernel/releases/download/v\(sdkVersion)")!
	}

	static var deviceIdentifier: String {
		var sys = utsname()
		uname(&sys)
		return withUnsafePointer(to: &sys.machine) {
			$0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
		}
	}

	static var chipName: String {
		let m = deviceIdentifier
		if m.hasPrefix("iPhone18,1") || m.hasPrefix("iPhone18,2") { return "Apple A19 Pro" }
		if m.hasPrefix("iPhone18,") { return "Apple A19" }
		if m.hasPrefix("iPhone17,1") || m.hasPrefix("iPhone17,2") { return "Apple A18 Pro" }
		if m.hasPrefix("iPhone17,") { return "Apple A18" }
		if m.hasPrefix("iPhone16,") { return "Apple A17 Pro" }
		if m.hasPrefix("iPhone15,2") || m.hasPrefix("iPhone15,3") { return "Apple A16 Bionic" }
		if m.hasPrefix("iPhone15,") || m.hasPrefix("iPhone14,") { return "Apple A15 Bionic" }
		if m.hasPrefix("iPhone13,") { return "Apple A14 Bionic" }
		if m.hasPrefix("iPhone12,") { return "Apple A13 Bionic" }
		if m.hasPrefix("iPhone11,") { return "Apple A12 Bionic" }
		if m.hasPrefix("iPad16,") { return "Apple M4" }
		if m.hasPrefix("iPad14,3") || m.hasPrefix("iPad14,4") || m.hasPrefix("iPad14,5") || m.hasPrefix("iPad14,6") || m.hasPrefix("iPad14,10") || m.hasPrefix("iPad14,11") {
			return "Apple M2"
		}
		if m.hasPrefix("iPad13,4") || m.hasPrefix("iPad13,5") || m.hasPrefix("iPad13,6") || m.hasPrefix("iPad13,7") || m.hasPrefix("iPad13,8") || m.hasPrefix("iPad13,9") || m.hasPrefix("iPad13,10") || m.hasPrefix("iPad13,11") {
			return "Apple M1"
		}
		return "Apple Silicon (\(m))"
	}
}

enum DistroSVGs {
	static let alpine = #"""
<svg xmlns="http://www.w3.org/2000/svg" fill="#0d597f" viewBox="0 4.28 63.99 55.43"><path d="M23.25 38.81v-6.745l-4.855 4.864q.712.5 1.48.906c.463.243.87.434 1.303.58s.782.24 1.13.304.66.093.95.096m24.822-.562q.067.055.142.1a3 3 0 0 0 .385.203 3 3 0 0 0 .637.194q.446.09.9.087c.3 0 .608-.03.955-.087a7 7 0 0 0 1.138-.301 10 10 0 0 0 1.32-.579q.78-.411 1.503-.918l-3.685-3.6-12.21-12.258-5.356 5.356-7.23-7.455L8.439 36.93a14 14 0 0 0 1.5.918c.47.246.91.434 1.317.58a7 7 0 0 0 1.135.301 5.5 5.5 0 0 0 .955.087 4.5 4.5 0 0 0 .9-.087 3.3 3.3 0 0 0 .637-.194 2.5 2.5 0 0 0 .385-.197l.145-.104 8.193-8.193 2.924-2.808 8.106 8.106 2.837 2.912a1 1 0 0 0 .145.101 2.5 2.5 0 0 0 .385.2q.31.128.637.194c.255.052.556.087.903.087.3 0 .608-.03.955-.087a7 7 0 0 0 1.138-.301 10 10 0 0 0 1.32-.579q.78-.411 1.503-.918l-6.508-6.37 1.2-1.2 5.63 5.63 3.283 3.254m-.07-33.96 15.998 27.714L48.003 59.71H15.996L-.002 31.997 15.996 4.283z"/><path d="m38.02 30.65-4.262-4.256.304-.304 4.3 4.244z"/></svg>
"""#

	static let debian = #"""
<svg xmlns="http://www.w3.org/2000/svg" xml:space="preserve" id="Layer_1" x="0" y="0" version="1.1" viewBox="50.32 0 411.28 512.1"><style>.st0{fill:#a80030}</style><path d="M296.2 270.5c-8.5.1 1.6 4.4 12.7 6.1 3.1-2.4 5.8-4.8 8.3-7.2-7 1.7-14 1.8-21 1.1m45.5-11.3c5.1-7 8.7-14.6 10-22.5-1.1 5.6-4.2 10.5-7.1 15.6-15.9 10-1.5-5.9 0-12-17 21.5-2.3 12.9-2.9 18.9m16.8-43.8c1-15.3-3-10.4-4.4-4.6 1.6.8 2.9 10.8 4.4 4.6M264 6.6c4.5.8 9.8 1.4 9 2.5 5-1.1 6.1-2.1-9-2.5m9 2.5-3.2.7 3-.3z" class="st0"/><path d="M414.2 221.2c.5 13.7-4 20.4-8.1 32.2l-7.3 3.7c-6 11.7.6 7.4-3.7 16.7-9.4 8.3-28.4 26.1-34.5 27.7-4.5-.1 3-5.3 4-7.3-12.5 8.6-10.1 12.9-29.2 18.2l-.6-1.2c-47.3 22.3-113-21.8-112.1-82-.5 3.8-1.4 2.9-2.5 4.4-2.4-31 14.3-62 42.5-74.7 27.6-13.7 60-8.1 79.8 10.4-10.9-14.2-32.5-29.3-58.1-27.9-25.1.4-48.6 16.3-56.4 33.7-12.9 8.1-14.4 31.2-20 35.4-7.5 55.4 14.2 79.4 50.9 107.5 5.8 3.9 1.6 4.5 2.4 7.5-12.2-5.7-23.4-14.3-32.6-24.9 4.9 7.1 10.1 14.1 16.9 19.5-11.5-3.9-26.9-27.9-31.4-28.9 19.8 35.5 80.5 62.3 112.3 49-14.7.5-33.4.3-49.9-5.8-6.9-3.6-16.4-11-14.7-12.3 43.3 16.2 88.1 12.3 125.6-17.8 9.5-7.4 20-20.1 23-20.2-4.5 6.8.8 3.3-2.7 9.3 9.5-15.3-4.1-6.2 9.8-26.5l5.2 7.1c-1.9-12.7 15.8-28.2 14-48.3 4.1-6.2 4.5 6.6.2 20.8 6-15.7 1.6-18.2 3.1-31.2 1.7 4.4 3.8 9 5 13.6-3.9-15.2 4-25.6 6-34.4-1.9-.9-6 6.7-7-11.2.1-7.8 2.2-4.1 3-6-1.5-.9-5.5-6.9-8-18.3 1.8-2.7 4.7 7 7.1 7.4-1.5-9.1-4.2-16.1-4.3-23-7-14.7-2.5 2-8.2-6.3-7.5-23.4 6.2-5.4 7.1-16 11.3 16.4 17.8 41.9 20.8 52.5-2.3-12.9-5.9-25.3-10.4-37.4 3.4 1.4-5.6-26.5 4.5-8-10.7-39.4-45.9-76.3-78.2-93.6 4 3.6 9 8.2 7.2 8.9-16.1-9.6-13.3-10.3-15.6-14.4-13.1-5.3-14 .4-22.6 0-24.7-13.5-29.4-12.1-52.2-20.3l1 4.8c-16.4-5.4-19.1 2.1-36.7 0-1.1-.8 5.7-3 11.2-3.8-15.8 2.1-15.1-3.1-30.6.6C243 7.7 247 6 251.1 3.7c-12.9.8-30.8 7.5-25.3 1.4-21 9.4-58.4 22.6-79.4 42.2l-.7-4.4c-9.6 11.5-41.9 34.4-44.5 49.4l-2.6.6c-5 8.5-8.2 18.1-12.2 26.8-6.5 11.1-9.6 4.3-8.7 6-12.9 26.1-19.2 48-24.8 66 3.9 5.9.1 35.4 1.6 59-6.5 116.6 81.9 229.9 178.4 256 14.1 5.1 35.2 4.9 53.1 5.4-21.1-6-23.8-3.2-44.4-10.4-14.8-7-18.1-15-28.6-24.1l4.2 7.4c-20.6-7.3-12-9-28.8-14.3l4.4-5.8c-6.7-.5-17.7-11.3-20.7-17.2l-7.3.3c-8.8-10.8-13.5-18.6-13.1-24.7l-2.4 4.2c-2.7-4.6-32.3-40.6-16.9-32.2-2.9-2.6-6.7-4.2-10.8-11.7l3.1-3.6c-7.4-9.5-13.6-21.7-13.1-25.8 3.9 5.3 6.7 6.3 9.4 7.2-18.7-46.4-19.7-2.6-33.9-47.2l3-.2c-2.3-3.5-3.7-7.2-5.5-10.9l1.3-13c-13.5-15.6-3.8-66.1-1.8-93.9 1.3-11.3 11.2-23.3 18.7-42.1l-4.6-.8c8.8-15.3 50-61.3 69.1-58.9 9.2-11.6-1.8 0-3.6-3 20.3-21 26.7-14.9 40.4-18.6 14.8-8.8-12.7 3.4-5.7-3.3 25.6-6.5 18.1-14.8 51.5-18.2 3.5 2-8.2 3.1-11.1 5.7 21.3-10.4 67.4-8 97.3 5.8 34.7 16.2 73.8 64.2 75.3 109.4l1.8.5c-.9 17.9 2.7 38.7-3.6 57.8z" class="st0"/><path d="m203.6 282.2-1.2 5.9c5.6 7.6 10 15.8 17.1 21.7-5.1-10-8.9-14.1-15.9-27.6m13.1-.6c-3-3.3-4.7-7.2-6.7-11.1 1.9 6.9 5.7 12.8 9.3 18.8zM450 230.9l-1.2 3.1c-2.3 16.2-7.2 32.3-14.8 47.2 8.3-15.7 13.7-32.9 16-50.3M265.7 2.5c5.7-2.1 14.1-1.2 20.2-2.5-7.9.7-15.8 1.1-23.6 2.1zM64.3 109.6c1.3 12.2-9.2 17 2.3 8.9 6.2-13.9-2.4-3.8-2.3-8.9m-13.6 56.7c2.7-8.2 3.1-13.1 4.2-17.8-7.4 9.4-3.4 11.4-4.2 17.8" class="st0"/></svg>
"""#

	static let base = #"""
<svg fill="currentColor" role="img" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg"><title>GNOME Terminal</title><path d="M1.846 0A1.841 1.841 0 000 1.846v18.463c0 1.022.823 1.845 1.846 1.845h20.308A1.841 1.841 0 0024 20.31V1.846A1.841 1.841 0 0022.154 0H1.846zm0 .924h20.308c.512 0 .922.41.922.922v18.463c0 .511-.41.921-.922.921H1.846a.919.919 0 01-.922-.921V1.846c0-.512.41-.922.922-.922zm0 .922v18.463h20.308V1.846H1.846zm1.845 2.14l3.235 1.758v.836L3.69 8.477V7.385l2.243-1.207v-.033L3.69 5.076v-1.09zM7.846 9.23h3.693v.924H7.846V9.23zM0 21.736v.418C0 23.177.823 24 1.846 24h20.308A1.841 1.841 0 0024 22.154v-.418a2.334 2.334 0 01-1.846.918H1.846A2.334 2.334 0 010 21.736Z"/></svg>
"""#

	static func svg(for name: String?) -> String {
		let lower = (name ?? "").lowercased()
		if lower.contains("alpine") { return alpine }
		if lower.contains("debian") { return debian }
		return base
	}

	static func displayName(for name: String?) -> String {
		guard let name, !name.isEmpty else {
			return L10n.tr("Chỉ Base shell", "Base shell only")
		}
		let clean = name.replacingOccurrences(of: ".erofs", with: "").lowercased()
		if clean == "alpine" { return "Alpine Linux" }
		if clean == "debian" { return "Debian" }
		return clean.capitalized
	}
}

final class DistroSVGView: UIView {
	private let webView = WKWebView(frame: .zero)

	init(svg: String) {
		super.init(frame: .zero)
		isUserInteractionEnabled = false
		webView.translatesAutoresizingMaskIntoConstraints = false
		webView.isOpaque = false
		webView.backgroundColor = .clear
		webView.scrollView.backgroundColor = .clear
		webView.scrollView.isScrollEnabled = false
		webView.isUserInteractionEnabled = false
		addSubview(webView)
		NSLayoutConstraint.activate([
			webView.topAnchor.constraint(equalTo: topAnchor),
			webView.bottomAnchor.constraint(equalTo: bottomAnchor),
			webView.leadingAnchor.constraint(equalTo: leadingAnchor),
			webView.trailingAnchor.constraint(equalTo: trailingAnchor),
		])
		let html = """
		<!doctype html><html><head><meta name='viewport' content='width=device-width,initial-scale=1'>
		<style>
		:root { color-scheme: light dark; color: #241F31; }
		@media (prefers-color-scheme: dark) { :root { color: #e5e5ea; } }
		html,body{margin:0;padding:0;background:transparent;width:100%;height:100%;display:flex;align-items:center;justify-content:center;overflow:hidden}
		svg{width:100%;height:100%;display:block}
		</style></head><body>\(svg)</body></html>
		"""
		webView.loadHTMLString(html, baseURL: nil)
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError() }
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
