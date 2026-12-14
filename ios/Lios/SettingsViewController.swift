// SPDX-License-Identifier: MIT
// Lios: settings. Everything here changes what the next boot loads, so the
// screen only marks the runtime stale; Done reloads the page once.

import UIKit

final class SettingsViewController: UITableViewController {
	private let settings: SettingsStore
	/// Called when something changed that needs a fresh boot.
	var onApply: (() -> Void)?

	private var changed = false
	private var downloading: String?
	private var downloadProgress: Double = 0
	private var lastError: String?

	init(settings: SettingsStore) {
		self.settings = settings
		super.init(style: .insetGrouped)
		title = "Settings"
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

	override func viewDidLoad() {
		super.viewDidLoad()
		navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(done))
	}

	@objc private func done() {
		let apply = changed
		dismiss(animated: true) { [onApply] in if apply { onApply?() } }
	}

	private func markChanged() {
		changed = true
	}

	private var distros: [String] { settings.installedDistros() }

	// MARK: - Sections

	private enum Section: Int, CaseIterable {
		case runtime, cpus, swap, distros, disk, snapshot, about
	}

	override func numberOfSections(in _: UITableView) -> Int { Section.allCases.count }

	override func tableView(_: UITableView, titleForHeaderInSection section: Int) -> String? {
		switch Section(rawValue: section) {
		case .runtime: return "Kernel"
		case .cpus: return "CPUs"
		case .swap: return "Swap"
		case .distros: return "Distro image"
		case .disk: return "Data disk"
		case .snapshot: return "Snapshot"
		case .about: return "About"
		case .none: return nil
		}
	}

	override func tableView(_: UITableView, numberOfRowsInSection section: Int) -> Int {
		switch Section(rawValue: section) {
		case .runtime: return 1 + 2 // memory, JIT, network
		case .cpus: return SettingsStore.cpuChoices.count
		case .swap: return 1 + 2 // none, zram, zswap
		case .distros: return distros.count + 3 // + none, alpine, debian
		case .disk: return 1
		case .snapshot: return 2
		case .about: return 3
		case .none: return 0
		}
	}

	override func tableView(_: UITableView, titleForFooterInSection section: Int) -> String? {
		switch Section(rawValue: section) {
		case .runtime:
			return "Memory is reserved for the guest at boot. iOS kills the app's web process when it runs out — lower this if it restarts."
		case .cpus:
			return "SMP CPUs for the guest. Needs the SMP kernel and a cross-origin isolated page; otherwise it boots on 1."
		case .swap:
			return "zram = compressed RAM disk; zswap = compressed cache on the data disk. zswap needs a data disk."
		case .distros:
			if let downloading {
				return "Downloading \(downloading).erofs — \(Int(downloadProgress * 100))%"
			}
			if let lastError { return lastError }
			return "Images are fetched from the unkernel release and booted read-only; the base shell works without one."
		case .disk:
			return "The guest's ext4 image, in this app's Documents folder. Resetting it erases everything the guest wrote."
		case .snapshot:
			return "Save the running machine to disk and resume it on next launch. Deletes on reset."
		case .about:
			return "Lios \(AppInfo.version) — unkernel \(AppInfo.sdkVersion), MIT."
		case .none:
			return nil
		}
	}

	override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
		cell.textLabel?.font = UIFont.preferredFont(forTextStyle: .body)

		switch (Section(rawValue: indexPath.section), indexPath.row) {
		case (.runtime, 0):
			cell.textLabel?.text = "Memory"
			cell.detailTextLabel?.text = "\(settings.memoryMiB) MiB"
			cell.accessoryType = .disclosureIndicator

		case (.runtime, 1):
			let toggle = UISwitch()
			toggle.isOn = settings.jit
			toggle.addTarget(self, action: #selector(jitChanged(_:)), for: .valueChanged)
			cell.textLabel?.text = "JIT"
			cell.accessoryView = toggle

		case (.runtime, 2):
			let toggle = UISwitch()
			toggle.isOn = settings.network
			toggle.addTarget(self, action: #selector(networkChanged(_:)), for: .valueChanged)
			cell.textLabel?.text = "Network"
			cell.accessoryView = toggle

		case (.cpus, let row):
			let v = SettingsStore.cpuChoices[row]
			cell.textLabel?.text = "\(v) CPU\(v == 1 ? "" : "s")"
			cell.accessoryType = settings.cpus == v ? .checkmark : .none

		case (.swap, 0):
			cell.textLabel?.text = "None"
			cell.accessoryType = settings.swap == "none" ? .checkmark : .none
		case (.swap, 1):
			cell.textLabel?.text = "zram"
			cell.accessoryType = settings.swap == "zram" ? .checkmark : .none
		case (.swap, 2):
			cell.textLabel?.text = "zswap"
			cell.accessoryType = settings.swap == "zswap" ? .checkmark : .none

		case (.distros, 0):
			cell.textLabel?.text = "Base shell only"
			cell.accessoryType = settings.distro == nil ? .checkmark : .none

		case (.distros, let row) where row <= distros.count:
			let name = distros[row - 1]
			cell.textLabel?.text = name
			cell.accessoryType = settings.distro == "/distros/\(name)" ? .checkmark : .none

		case (.distros, _):
			let name = indexPath.row - 1 - distros.count == 0 ? "alpine" : "debian"
			cell.textLabel?.text = "Download \(name)"
			cell.textLabel?.textColor = tableView.tintColor
			if downloading == name {
				cell.textLabel?.text = "Downloading \(name) \(Int(downloadProgress * 100))%"
				cell.textLabel?.textColor = .secondaryLabel
			}

		case (.disk, _):
			cell.textLabel?.text = "Reset data disk"
			cell.textLabel?.textColor = .systemRed

		case (.snapshot, 0):
			cell.textLabel?.text = "Save snapshot now"
			cell.textLabel?.textColor = tableView.tintColor
		case (.snapshot, 1):
			cell.textLabel?.text = "Delete snapshot"
			cell.textLabel?.textColor = .systemRed

		case (.about, 0):
			cell.textLabel?.text = "Kernel"
			cell.detailTextLabel?.text = AppInfo.sdkVersion

		case (.about, 1):
			cell.textLabel?.text = "Runtime"
			cell.detailTextLabel?.text = "WKWebView, JSPI"

		case (.about, 2):
			cell.textLabel?.text = "unkernel on GitHub"
			cell.textLabel?.textColor = tableView.tintColor

		default:
			break
		}
		return cell
	}

	override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		tableView.deselectRow(at: indexPath, animated: true)
		switch (Section(rawValue: indexPath.section), indexPath.row) {
		case (.runtime, 0):
			chooseMemory()

		case (.cpus, let row):
			settings.cpus = SettingsStore.cpuChoices[row]
			markChanged()
			tableView.reloadData()

		case (.swap, 0):
			settings.swap = "none"
			markChanged()
			tableView.reloadData()
		case (.swap, 1):
			settings.swap = "zram"
			markChanged()
			tableView.reloadData()
		case (.swap, 2):
			settings.swap = "zswap"
			markChanged()
			tableView.reloadData()

		case (.distros, 0):
			settings.distro = nil
			markChanged()
			tableView.reloadData()

		case (.distros, let row) where row <= distros.count:
			settings.distro = distros[row - 1]
			markChanged()
			tableView.reloadData()

		case (.distros, _):
			let name = indexPath.row - 1 - distros.count == 0 ? "alpine" : "debian"
			download(name)

		case (.disk, _):
			resetDisk()

		case (.snapshot, 0):
			saveSnapshot()
		case (.snapshot, 1):
			deleteSnapshot()

		case (.about, 2):
			if let url = URL(string: "https://github.com/pithings/unkernel") {
				UIApplication.shared.open(url)
			}

		default:
			break
		}
	}

	// MARK: - Actions

	private func chooseMemory() {
		let sheet = UIAlertController(title: "Memory", message: "Reserved for the guest at boot.", preferredStyle: .actionSheet)
		for value in SettingsStore.memoryChoices {
			sheet.addAction(UIAlertAction(title: "\(value) MiB", style: .default) { [weak self] _ in
				guard let self else { return }
				self.settings.memoryMiB = value
				self.markChanged()
				self.tableView.reloadData()
			})
		}
		sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
		sheet.popoverPresentationController?.sourceView = tableView
		sheet.popoverPresentationController?.sourceRect = tableView.bounds
		present(sheet, animated: true)
	}

	@objc private func jitChanged(_ toggle: UISwitch) {
		settings.jit = toggle.isOn
		markChanged()
	}

	@objc private func networkChanged(_ toggle: UISwitch) {
		settings.network = toggle.isOn
		markChanged()
	}

	private func download(_ name: String) {
		guard downloading == nil else { return }
		downloading = name
		downloadProgress = 0
		lastError = nil
		tableView.reloadData()
		Task { @MainActor in
			do {
				try await DistroDownloader.download(name, into: settings.distrosURL) { fraction in
					Task { @MainActor in
						self.downloadProgress = fraction
						self.tableView.reloadData()
					}
				}
				settings.distro = "\(name).erofs"
				markChanged()
			} catch {
				lastError = "\(name): \(error.localizedDescription)"
			}
			downloading = nil
			tableView.reloadData()
		}
	}

	private func saveSnapshot() {
		// The snapshot is taken by the running web view, not from here. Tell the
		// runtime to snapshot via the app event channel is not wired; instead
		// the user triggers it from the terminal with `window.__lios.snapshot()`.
		let alert = UIAlertController(title: "Snapshot", message: "Run window.__lios.snapshot() in the terminal to save the machine. Delete removes any saved snapshot.", preferredStyle: .alert)
		alert.addAction(UIAlertAction(title: "OK", style: .default))
		present(alert, animated: true)
	}

	private func deleteSnapshot() {
		let url = settings.documents.appendingPathComponent("snapshot.bin")
		try? FileManager.default.removeItem(at: url)
		tableView.reloadData()
	}

	private func resetDisk() {
		let alert = UIAlertController(
			title: "Reset the data disk?",
			message: "Everything the guest wrote to / is deleted. The next boot copies the template again.",
			preferredStyle: .alert
		)
		alert.addAction(UIAlertAction(title: "Reset", style: .destructive) { [weak self] _ in
			guard let self else { return }
			do {
				try self.settings.resetDataDisk()
				self.markChanged()
				self.tableView.reloadData()
			} catch {
				self.lastError = error.localizedDescription
				self.tableView.reloadData()
			}
		})
		alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
		present(alert, animated: true)
	}
}
