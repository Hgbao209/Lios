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
	}

	/// The kernel defaults to 512 MiB; iOS apps get less before a jetsam kill,
	/// so the app offers a smaller default and lets a device with roomy RAM
	/// raise it.
	static let memoryChoices = [256, 384, 512, 768, 1024, 1536, 2048]
	static let defaultMemoryMiB = 512
	static let cpuChoices = [1, 2, 4]
	static let defaultCpus = 1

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

	/// "none" | "zram" | "zswap"
	var swap: String {
		get { defaults.string(forKey: Key.swap) ?? "none" }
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

	/// Remove the guest's data disk: the next boot copies the template again.
	func resetDataDisk() throws {
		let file = dataDiskURL
		if FileManager.default.fileExists(atPath: file.path) {
			try FileManager.default.removeItem(at: file)
		}
	}
}
