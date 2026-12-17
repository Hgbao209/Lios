// SPDX-License-Identifier: MIT
// Lios: settings. Everything here changes what the next boot loads, so the
// screen only marks the runtime stale; Done reloads the page once.

import UIKit

final class SettingsViewController: UITableViewController {
	private let settings: SettingsStore
	/// Called when something changed that needs a fresh boot.
	var onApply: (() -> Void)?
	/// Called when theme changes (applies live without rebooting).
	var onThemeChanged: (() -> Void)?
	var onKeepAliveChanged: (() -> Void)?

	private var changed = false
	private var downloading: String?
	private var downloadProgress: Double = 0
	private var lastError: String?

	init(settings: SettingsStore) {
		self.settings = settings
		super.init(style: .insetGrouped)
		title = L10n.tr("Cài đặt", "Settings")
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
	private var availableDownloads: [String] {
		["alpine", "debian"].filter { !distros.contains("\($0).erofs") }
	}

	private var currentThemeLabel: String {
		SettingsStore.themeChoices.first(where: { $0.id == settings.theme })?.name ?? "Default Dark"
	}

	// MARK: - Sections

	private enum Section: Int, CaseIterable {
		case general, runtime, cpus, swap, distros, disk, about
	}

	override func numberOfSections(in _: UITableView) -> Int { Section.allCases.count }

	override func tableView(_: UITableView, titleForHeaderInSection section: Int) -> String? {
		switch Section(rawValue: section) {
		case .general: return L10n.tr("Chung", "General")
		case .runtime: return L10n.tr("Nhân (Kernel)", "Kernel")
		case .cpus: return "CPUs"
		case .swap: return "Swap"
		case .distros: return L10n.tr("Hệ điều hành (Distro)", "Distro image")
		case .disk: return L10n.tr("Ổ đĩa dữ liệu", "Data disk")
		case .about: return L10n.tr("Thông tin", "About")
		case .none: return nil
		}
	}

	override func tableView(_: UITableView, numberOfRowsInSection section: Int) -> Int {
		switch Section(rawValue: section) {
		case .general: return 3
		case .runtime: return 1
		case .cpus: return SettingsStore.cpuChoices.count
		case .swap: return 3
		case .distros: return 1 + distros.count + availableDownloads.count
		case .disk: return 2
		case .about: return 3
		case .none: return 0
		}
	}

	override func tableView(_: UITableView, titleForFooterInSection section: Int) -> String? {
		switch Section(rawValue: section) {
		case .general:
			return L10n.tr("Thay đổi ngôn ngữ và giao diện terminal (áp dụng ngay không cần khởi động lại).", "Change display language and terminal theme (applied live without reboot).")
		case .runtime:
			return L10n.tr("Bộ nhớ được cấp cho máy ảo khi khởi động. iOS sẽ tắt tiến trình web nếu thiếu RAM — hãy giảm mức này nếu app tự khởi động lại.", "Memory is reserved for the guest at boot. iOS kills the app's web process when it runs out — lower this if it restarts.")
		case .cpus:
			return L10n.tr("Số CPU SMP cho máy ảo. Cần nhân SMP và trang cross-origin isolated; nếu không sẽ chạy với 1 CPU.", "SMP CPUs for the guest. Needs the SMP kernel and a cross-origin isolated page; otherwise it boots on 1.")
		case .swap:
			return L10n.tr("zram = đĩa RAM nén; zswap = bộ nhớ đệm nén trên ổ đĩa dữ liệu (cần có ổ đĩa dữ liệu).", "zram = compressed RAM disk; zswap = compressed cache on the data disk. zswap needs a data disk.")
		case .distros:
			if let downloading {
				return L10n.tr("Đang tải \(downloading).erofs — \(Int(downloadProgress * 100))%", "Downloading \(downloading).erofs — \(Int(downloadProgress * 100))%")
			}
			if let lastError { return lastError }
			return L10n.tr("Ảnh rootfs được tải từ bản phát hành unkernel và gắn chỉ đọc; base shell vẫn chạy không cần distro. Vuốt trái trên distro đã tải để xoá.", "Images are fetched from the unkernel release and booted read-only; the base shell works without one. Swipe left on an installed distro to delete it.")
		case .disk:
			return L10n.tr("Ảnh ext4 dạng sparse lưu trong thư mục Documents. Tăng dung lượng tối đa sẽ mở rộng file ở lần khởi động tiếp theo; đặt lại sẽ xoá toàn bộ dữ liệu.", "Sparse ext4 image in Documents. Increasing max storage expands the image on next boot; resetting erases everything the guest wrote.")
		case .about:
			return "LiOS \(AppInfo.version) — unkernel \(AppInfo.sdkVersion), MIT."
		case .none:
			return nil
		}
	}

	override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
		cell.textLabel?.font = UIFont.preferredFont(forTextStyle: .body)

		switch (Section(rawValue: indexPath.section), indexPath.row) {
		case (.general, 0):
			cell.imageView?.image = UIImage(systemName: "globe")
			cell.textLabel?.text = L10n.tr("Ngôn ngữ", "Language")
			cell.detailTextLabel?.text = L10n.currentLanguageLabel
			cell.accessoryType = .disclosureIndicator

		case (.general, 2):
			cell.imageView?.image = UIImage(systemName: "bolt.shield")
			cell.textLabel?.text = L10n.tr("Chạy nền (Keep Alive)", "Keep Alive")
			switch settings.keepAliveMode {
			case "audio": cell.detailTextLabel?.text = L10n.tr("Âm thanh im lặng", "Silent Audio")
			case "location": cell.detailTextLabel?.text = L10n.tr("Vị trí (GPS)", "Location")
			default: cell.detailTextLabel?.text = L10n.tr("Tắt", "Off")
			}
			cell.accessoryType = .disclosureIndicator

		case (.general, 1):
			cell.imageView?.image = UIImage(systemName: "paintpalette")
			cell.textLabel?.text = L10n.tr("Giao diện (Theme)", "Theme")
			cell.detailTextLabel?.text = currentThemeLabel
			cell.accessoryType = .disclosureIndicator

		case (.runtime, 0):
			cell.imageView?.image = UIImage(systemName: "memorychip")
			cell.textLabel?.text = L10n.tr("Bộ nhớ RAM", "Memory")
			cell.detailTextLabel?.text = "\(settings.memoryMiB) MiB"
			cell.accessoryType = .disclosureIndicator

		case (.cpus, let row):
			let v = SettingsStore.cpuChoices[row]
			cell.imageView?.image = UIImage(systemName: "cpu")
			cell.textLabel?.text = "\(v) CPU\(v == 1 ? "" : "s")"
			cell.accessoryType = settings.cpus == v ? .checkmark : .none

		case (.swap, 0):
			cell.imageView?.image = UIImage(systemName: "nosign")
			cell.textLabel?.text = L10n.tr("Không dùng", "None")
			cell.accessoryType = settings.swap == "none" ? .checkmark : .none
		case (.swap, 1):
			cell.imageView?.image = UIImage(systemName: "arrow.triangle.2.circlepath")
			cell.textLabel?.text = "zram"
			cell.accessoryType = settings.swap == "zram" ? .checkmark : .none
		case (.swap, 2):
			cell.imageView?.image = UIImage(systemName: "internaldrive")
			cell.textLabel?.text = "zswap"
			cell.accessoryType = settings.swap == "zswap" ? .checkmark : .none

		case (.distros, 0):
			cell.imageView?.image = UIImage(systemName: "terminal")
			cell.textLabel?.text = DistroSVGs.displayName(for: nil)
			cell.accessoryType = settings.distro == nil ? .checkmark : .none

		case (.distros, let row) where row <= distros.count:
			let name = distros[row - 1]
			cell.imageView?.image = UIImage(systemName: "shippingbox")
			cell.textLabel?.text = DistroSVGs.displayName(for: name)
			cell.accessoryType = settings.distro == "/distros/\(name)" ? .checkmark : .none

		case (.distros, let row):
			let dlIndex = row - 1 - distros.count
			let name = availableDownloads[dlIndex]
			cell.imageView?.image = UIImage(systemName: "arrow.down.circle")
			if downloading == name {
				cell.textLabel?.text = L10n.tr("Đang tải \(DistroSVGs.displayName(for: name)) \(Int(downloadProgress * 100))%", "Downloading \(DistroSVGs.displayName(for: name)) \(Int(downloadProgress * 100))%")
				cell.textLabel?.textColor = .secondaryLabel
			} else {
				cell.textLabel?.text = L10n.tr("Tải \(DistroSVGs.displayName(for: name))", "Download \(DistroSVGs.displayName(for: name))")
				cell.textLabel?.textColor = tableView.tintColor
			}

		case (.disk, 0):
			cell.imageView?.image = UIImage(systemName: "externaldrive")
			cell.textLabel?.text = L10n.tr("Dung lượng tối đa", "Max storage")
			cell.detailTextLabel?.text = "\(settings.diskMaxGiB) GB"
			cell.accessoryType = .disclosureIndicator

		case (.disk, 1):
			cell.imageView?.image = UIImage(systemName: "trash")
			cell.imageView?.tintColor = .systemRed
			cell.textLabel?.text = L10n.tr("Đặt lại ổ đĩa dữ liệu", "Reset data disk")
			cell.textLabel?.textColor = .systemRed

		case (.about, 0):
			cell.imageView?.image = UIImage(systemName: "info.circle")
			cell.textLabel?.text = L10n.tr("Nhân", "Kernel")
			cell.detailTextLabel?.text = AppInfo.sdkVersion

		case (.about, 1):
			cell.imageView?.image = UIImage(systemName: "bolt.horizontal.circle")
			cell.textLabel?.text = L10n.tr("Môi trường chạy", "Runtime")
			cell.detailTextLabel?.text = "WKWebView, JSPI"

		case (.about, 2):
			cell.imageView?.image = UIImage(systemName: "link")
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
		case (.general, 0):
			chooseLanguage()

		case (.general, 1):
			chooseTheme()

		case (.general, 2):
			chooseKeepAlive()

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

		case (.distros, let row):
			let dlIndex = row - 1 - distros.count
			if availableDownloads.indices.contains(dlIndex) {
				download(availableDownloads[dlIndex])
			}

		case (.disk, 0):
			chooseDiskMax()

		case (.disk, 1):
			resetDisk()

		case (.about, 2):
			if let url = URL(string: "https://github.com/pithings/unkernel") {
				UIApplication.shared.open(url)
			}

		default:
			break
		}
	}

	// MARK: - Actions

	private func chooseLanguage() {
		let sheet = UIAlertController(
			title: L10n.tr("Ngôn ngữ", "Language"),
			message: nil,
			preferredStyle: .actionSheet
		)
		let choices: [(String, String)] = [
			("vi", "Tiếng Việt"),
			("en", "English"),
		]
		for (code, label) in choices {
			sheet.addAction(UIAlertAction(title: label, style: .default) { [weak self] _ in
				guard let self else { return }
				L10n.language = code
				self.title = L10n.tr("Cài đặt", "Settings")
				self.tableView.reloadData()
			})
		}
		sheet.addAction(UIAlertAction(title: L10n.tr("Huỷ", "Cancel"), style: .cancel))
		sheet.popoverPresentationController?.sourceView = tableView
		sheet.popoverPresentationController?.sourceRect = tableView.bounds
		present(sheet, animated: true)
	}

	
	private func chooseKeepAlive() {
		let sheet = UIAlertController(
			title: L10n.tr("Giữ chạy nền (Keep Alive)", "Background Keep Alive"),
			message: L10n.tr("Giữ nhân Linux không bị iOS tạm dừng khi thu nhỏ hoặc khoá màn hình.", "Prevents iOS from suspending Linux when minimized or locked."),
			preferredStyle: .actionSheet
		)
		let choices: [(String, String)] = [
			("audio", L10n.tr("Âm thanh im lặng (Khuyên dùng)", "Silent Audio (Recommended)")),
			("location", L10n.tr("Vị trí nền (Location Always)", "Background Location")),
			("off", L10n.tr("Tắt", "Off")),
		]
		for (mode, label) in choices {
			sheet.addAction(UIAlertAction(title: label, style: .default) { [weak self] _ in
				guard let self else { return }
				self.settings.keepAliveMode = mode
				self.tableView.reloadData()
				self.onKeepAliveChanged?()
			})
		}
		sheet.addAction(UIAlertAction(title: L10n.tr("Huỷ", "Cancel"), style: .cancel))
		sheet.popoverPresentationController?.sourceView = tableView
		sheet.popoverPresentationController?.sourceRect = tableView.bounds
		present(sheet, animated: true)
	}

	private func chooseTheme() {
		let sheet = UIAlertController(
			title: L10n.tr("Giao diện Terminal", "Terminal Theme"),
			message: nil,
			preferredStyle: .actionSheet
		)
		for choice in SettingsStore.themeChoices {
			sheet.addAction(UIAlertAction(title: choice.name, style: .default) { [weak self] _ in
				guard let self else { return }
				if choice.id == "custom" {
					self.editCustomTheme()
				} else {
					self.settings.theme = choice.id
					self.tableView.reloadData()
					self.onThemeChanged?()
				}
			})
		}
		sheet.addAction(UIAlertAction(title: L10n.tr("Huỷ", "Cancel"), style: .cancel))
		sheet.popoverPresentationController?.sourceView = tableView
		sheet.popoverPresentationController?.sourceRect = tableView.bounds
		present(sheet, animated: true)
	}

	private func editCustomTheme() {
		let alert = UIAlertController(
			title: L10n.tr("Tuỳ chỉnh màu (Hex)", "Custom Theme (Hex)"),
			message: L10n.tr("Nhập mã màu #RRGGBB cho nền, chữ và con trỏ.", "Enter #RRGGBB hex colors for background, foreground, and cursor."),
			preferredStyle: .alert
		)
		alert.addTextField { tf in
			tf.placeholder = "Background (#1e1e1e)"
			tf.text = self.settings.customBg
			tf.autocapitalizationType = .none
		}
		alert.addTextField { tf in
			tf.placeholder = "Foreground (#d4d4d4)"
			tf.text = self.settings.customFg
			tf.autocapitalizationType = .none
		}
		alert.addTextField { tf in
			tf.placeholder = "Cursor (#aeafad)"
			tf.text = self.settings.customCursor
			tf.autocapitalizationType = .none
		}
		alert.addAction(UIAlertAction(title: L10n.tr("Huỷ", "Cancel"), style: .cancel))
		alert.addAction(UIAlertAction(title: L10n.tr("Áp dụng", "Apply"), style: .default) { [weak self, weak alert] _ in
			guard let self, let fields = alert?.textFields, fields.count == 3 else { return }
			let norm = { (raw: String?, fallback: String) -> String in
				let s = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
				if s.isEmpty { return fallback }
				return s.hasPrefix("#") ? s : "#\(s)"
			}
			self.settings.theme = "custom"
			self.settings.customBg = norm(fields[0].text, "#1e1e1e")
			self.settings.customFg = norm(fields[1].text, "#d4d4d4")
			self.settings.customCursor = norm(fields[2].text, "#aeafad")
			self.tableView.reloadData()
			self.onThemeChanged?()
		})
		present(alert, animated: true)
	}

	private func chooseMemory() {
		let sheet = UIAlertController(
			title: L10n.tr("Bộ nhớ RAM", "Memory"),
			message: L10n.tr("Dung lượng cấp cho máy ảo khi khởi động.", "Reserved for the guest at boot."),
			preferredStyle: .actionSheet
		)
		for value in SettingsStore.memoryChoices {
			sheet.addAction(UIAlertAction(title: "\(value) MiB", style: .default) { [weak self] _ in
				guard let self else { return }
				self.settings.memoryMiB = value
				self.markChanged()
				self.tableView.reloadData()
			})
		}
		sheet.addAction(UIAlertAction(title: L10n.tr("Huỷ", "Cancel"), style: .cancel))
		sheet.popoverPresentationController?.sourceView = tableView
		sheet.popoverPresentationController?.sourceRect = tableView.bounds
		present(sheet, animated: true)
	}

	private func chooseDiskMax() {
		let sheet = UIAlertController(
			title: L10n.tr("Dung lượng tối đa", "Max storage"),
			message: L10n.tr("Kích thước tối đa cho ảnh ổ đĩa dữ liệu (sparse).", "Maximum size for the sparse data disk image."),
			preferredStyle: .actionSheet
		)
		for value in SettingsStore.diskGiBChoices {
			sheet.addAction(UIAlertAction(title: "\(value) GB", style: .default) { [weak self] _ in
				guard let self else { return }
				self.settings.diskMaxGiB = value
				self.markChanged()
				self.tableView.reloadData()
			})
		}
		sheet.addAction(UIAlertAction(title: L10n.tr("Huỷ", "Cancel"), style: .cancel))
		sheet.popoverPresentationController?.sourceView = tableView
		sheet.popoverPresentationController?.sourceRect = tableView.bounds
		present(sheet, animated: true)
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


	// MARK: - Swipe to delete installed distro

	override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
		guard Section(rawValue: indexPath.section) == .distros,
		      indexPath.row >= 1,
		      indexPath.row <= distros.count else { return nil }
		let name = distros[indexPath.row - 1]
		let deleteAction = UIContextualAction(style: .destructive, title: L10n.tr("Xoá", "Delete")) { [weak self] _, _, done in
			self?.confirmDeleteDistro(name)
			done(true)
		}
		return UISwipeActionsConfiguration(actions: [deleteAction])
	}

	private func confirmDeleteDistro(_ name: String) {
		let display = DistroSVGs.displayName(for: name)
		let alert = UIAlertController(
			title: L10n.tr("Xoá \(display)?", "Delete \(display)?"),
			message: L10n.tr("File \(name) sẽ bị xoá khỏi máy. Bạn có thể tải lại bất kỳ lúc nào.", "\(name) will be removed from this device. You can download it again anytime."),
			preferredStyle: .alert
		)
		alert.addAction(UIAlertAction(title: L10n.tr("Huỷ", "Cancel"), style: .cancel))
		alert.addAction(UIAlertAction(title: L10n.tr("Xoá", "Delete"), style: .destructive) { [weak self] _ in
			guard let self else { return }
			let wasSelected = self.settings.distro == "/distros/\(name)"
			self.settings.deleteDistro(name)
			if wasSelected { self.markChanged() }
			self.tableView.reloadSections(IndexSet(integer: Section.distros.rawValue), with: .automatic)
		})
		present(alert, animated: true)
	}

	private func resetDisk() {
		let alert = UIAlertController(
			title: L10n.tr("Đặt lại ổ đĩa dữ liệu?", "Reset the data disk?"),
			message: L10n.tr("Mọi dữ liệu đã ghi trong Linux sẽ bị xoá. Lần khởi động sau sẽ tạo lại từ bản mẫu.", "Everything the guest wrote to / is deleted. The next boot copies the template again."),
			preferredStyle: .alert
		)
		alert.addAction(UIAlertAction(title: L10n.tr("Đặt lại", "Reset"), style: .destructive) { [weak self] _ in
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
		alert.addAction(UIAlertAction(title: L10n.tr("Huỷ", "Cancel"), style: .cancel))
		present(alert, animated: true)
	}
}
