// SPDX-License-Identifier: MIT
// Lios: what the shell remembers between launches.
//
// The page reads all of it once, at boot (`{t: "settings"}`): the kernel's
// memory budget, whether to JIT, whether the guest gets the network, and which
// distro image to boot. Changing any of them reloads the page, because the
// kernel cannot change its memory or its devices afterwards.

import Foundation

final class SettingsStore {
	enum Key {
		static let memoryMiB = "memoryMiB"
		static let onboardingDone = "onboardingDone"
		static let accountUser = "accountUser"
		static let accountPass = "accountPass"
		static let jit = "jit"
		static let network = "network"
		static let distro = "distro"
		static let cpus = "cpus"
		static let swap = "swap"
		static let swapMiB = "swapMiB"
		static let fontSize = "fontSize"
		static let diskMaxGiB = "diskMaxGiB"
		static let theme = "theme"
		static let customBg = "customBg"
		static let customFg = "customFg"
		static let customCursor = "customCursor"
		static let keepAliveMode = "keepAliveMode"
	}

	/// The kernel defaults to 512 MiB; iOS apps get less before a jetsam kill,
	/// so the app offers a smaller default and lets a device with roomy RAM
	/// raise it.
	static let memoryChoices = [256, 384, 512, 768, 1024, 1536, 2048]
	static let defaultMemoryMiB = 512
	static let cpuChoices = [1, 2, 4]
	static let defaultCpus = 1
	static let diskGiBChoices = [1, 2, 4, 8, 16]
	static let defaultDiskMaxGiB = 2
	static let defaultFontSize = 14

	static let themeChoices: [(id: String, name: String)] = [
		("default", "Default Dark"),
		("tokyo-night", "Tokyo Night"),
		("dracula", "Dracula"),
		("nord", "Nord"),
		("solarized-dark", "Solarized Dark"),
		("monokai", "Monokai"),
		("light", "Light"),
		("custom", "Custom (Hex)"),
	]

	let documents: URL
	private let defaults = UserDefaults.standard

	init(documents: URL) {
		self.documents = documents
		try? FileManager.default.createDirectory(at: disksURL, withIntermediateDirectories: true)
		try? FileManager.default.createDirectory(at: distrosURL, withIntermediateDirectories: true)
		for url in [disksURL, distrosURL] {
			var u = url
			var v = URLResourceValues()
			v.isExcludedFromBackup = true
			try? u.setResourceValues(v)
		}
	}

	var disksURL: URL { documents.appendingPathComponent("disks", isDirectory: true) }
	var distrosURL: URL { documents.appendingPathComponent("distros", isDirectory: true) }
	var dataDiskURL: URL { disksURL.appendingPathComponent("data.img") }

	var memoryMiB: Int {
		get {
			let value = defaults.integer(forKey: Key.memoryMiB)
			return value == 0 ? Self.defaultMemoryMiB : value
		}
		set { defaults.set(newValue, forKey: Key.memoryMiB) }
	}

	/// Wasm JIT. Off is slower but is the fallback when JIT entitlements are
	/// unavailable; the SDK also falls back on its own.
	var jit: Bool {
		get { defaults.object(forKey: Key.jit) as? Bool ?? true }
		set { defaults.set(newValue, forKey: Key.jit) }
	}

	/// Whether the guest's TCP and UDP may reach the network at all.
	var network: Bool {
		get { defaults.object(forKey: Key.network) as? Bool ?? true }
		set { defaults.set(newValue, forKey: Key.network) }
	}

	/// The distro image to boot, as the URL path the asset server serves
	/// ("/distros/alpine.erofs"), or nil for the base shell alone.
	var distro: String? {
		get {
			guard let name = defaults.string(forKey: Key.distro) else { return nil }
			let file = distrosURL.appendingPathComponent(name)
			guard FileManager.default.fileExists(atPath: file.path) else { return nil }
			return "/distros/\(name)"
		}
		set { defaults.set(newValue, forKey: Key.distro) }
	}

	var cpus: Int {
		get {
			let v = defaults.integer(forKey: Key.cpus)
			return v == 0 ? Self.defaultCpus : v
		}
		set { defaults.set(newValue, forKey: Key.cpus) }
	}

	/// "none" | "zram" | "zswap" — defaults to "zram".
	var swap: String {
		get { defaults.string(forKey: Key.swap) ?? "zram" }
		set { defaults.set(newValue, forKey: Key.swap) }
	}

	/// nil means "half of memory" for zram / "memory size" for zswap.
	var swapMiB: Int? {
		get {
			guard defaults.object(forKey: Key.swapMiB) != nil else { return nil }
			let v = defaults.integer(forKey: Key.swapMiB)
			return v == 0 ? nil : v
		}
		set {
			if let v = newValue { defaults.set(v, forKey: Key.swapMiB) }
			else { defaults.removeObject(forKey: Key.swapMiB) }
		}
	}

	var fontSize: Int {
		get {
			let v = defaults.integer(forKey: Key.fontSize)
			return (8...32).contains(v) ? v : Self.defaultFontSize
		}
		set {
			let clamped = max(8, min(32, newValue))
			defaults.set(clamped, forKey: Key.fontSize)
		}
	}

	var diskMaxGiB: Int {
		get {
			let v = defaults.integer(forKey: Key.diskMaxGiB)
			return v == 0 ? Self.defaultDiskMaxGiB : v
		}
		set { defaults.set(max(1, newValue), forKey: Key.diskMaxGiB) }
	}

	var theme: String {
		get { defaults.string(forKey: Key.theme) ?? "default" }
		set { defaults.set(newValue, forKey: Key.theme) }
	}

	var customBg: String {
		get { defaults.string(forKey: Key.customBg) ?? "#1e1e1e" }
		set { defaults.set(newValue, forKey: Key.customBg) }
	}

	var customFg: String {
		get { defaults.string(forKey: Key.customFg) ?? "#d4d4d4" }
		set { defaults.set(newValue, forKey: Key.customFg) }
	}

	var customCursor: String {
		get { defaults.string(forKey: Key.customCursor) ?? "#aeafad" }
		set { defaults.set(newValue, forKey: Key.customCursor) }
	}

	var keepAliveMode: String {
		get { defaults.string(forKey: Key.keepAliveMode) ?? "audio" }
		set { defaults.set(newValue, forKey: Key.keepAliveMode) }
	}

	var onboardingDone: Bool {
		get { defaults.bool(forKey: Key.onboardingDone) }
		set { defaults.set(newValue, forKey: Key.onboardingDone) }
	}
	var accountUser: String? {
		get { defaults.string(forKey: Key.accountUser) }
		set { if let v = newValue { defaults.set(v, forKey: Key.accountUser) } else { defaults.removeObject(forKey: Key.accountUser) } }
	}
	var accountPass: String? {
		get { defaults.string(forKey: Key.accountPass) }
		set { if let v = newValue { defaults.set(v, forKey: Key.accountPass) } else { defaults.removeObject(forKey: Key.accountPass) } }
	}

	func installedDistros() -> [String] {
		(try? FileManager.default.contentsOfDirectory(atPath: distrosURL.path))?.filter { $0.hasSuffix(".erofs") }.sorted() ?? []
	}

	func deleteDistro(_ name: String) {
		let file = distrosURL.appendingPathComponent(name)
		try? FileManager.default.removeItem(at: file)
		if defaults.string(forKey: Key.distro) == name {
			defaults.removeObject(forKey: Key.distro)
		}
	}

	/// Remove the guest's data disk: the next boot copies the template again.
	func resetDataDisk() throws {
		let file = dataDiskURL
		if FileManager.default.fileExists(atPath: file.path) {
			try FileManager.default.removeItem(at: file)
		}
	}
}
