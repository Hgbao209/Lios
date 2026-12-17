// SPDX-License-Identifier: MIT
import UIKit
import WebKit

final class PortsViewController: UITableViewController {
	private let forwarder: PortForwarder
	private weak var webView: WKWebView?
	private var listeningPorts: [UInt16] = []
	private var isScanning = false

	init(forwarder: PortForwarder, webView: WKWebView?) {
		self.forwarder = forwarder
		self.webView = webView
		super.init(style: .insetGrouped)
		title = L10n.tr("Chuyển tiếp cổng", "Port Forwarding")
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

	override func viewDidLoad() {
		super.viewDidLoad()
		navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(addPortTapped))
		navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(done))
		refreshControl = UIRefreshControl()
		refreshControl?.addTarget(self, action: #selector(scanPorts), for: .valueChanged)
		scanPorts()
	}

	@objc private func done() {
		dismiss(animated: true)
	}

	@objc private func scanPorts() {
		guard let webView else {
			refreshControl?.endRefreshing()
			return
		}
		isScanning = true
		webView.callAsyncJavaScript(
			"return window.__lios && window.__lios.listeningPorts ? await window.__lios.listeningPorts() : [];",
			arguments: [:],
			in: nil,
			in: .page
		) { [weak self] result in
			DispatchQueue.main.async {
				guard let self else { return }
				self.isScanning = false
				self.refreshControl?.endRefreshing()
				if case .success(let val) = result, let nums = val as? [NSNumber] {
					self.listeningPorts = nums.compactMap { UInt16(exactly: $0.intValue) }.sorted()
				}
				self.tableView.reloadData()
			}
		}
	}

	private enum Section: Int, CaseIterable {
		case network, active, detected
	}

	private var lanIP: String { PortForwarder.lanIPAddress() ?? "127.0.0.1" }
	private var activePorts: [UInt16] { forwarder.activePorts() }
	private var unforwardedListening: [UInt16] {
		let active = Set(activePorts)
		return listeningPorts.filter { !active.contains($0) }
	}

	override func numberOfSections(in _: UITableView) -> Int { Section.allCases.count }

	override func tableView(_: UITableView, titleForHeaderInSection section: Int) -> String? {
		switch Section(rawValue: section) {
		case .network: return L10n.tr("Địa chỉ truy cập", "Access Addresses")
		case .active: return L10n.tr("Đang chuyển tiếp", "Active Forwards")
		case .detected: return L10n.tr("Đang lắng nghe trong Linux", "Listening in Linux")
		case .none: return nil
		}
	}

	override func tableView(_: UITableView, titleForFooterInSection section: Int) -> String? {
		switch Section(rawValue: section) {
		case .network:
			return L10n.tr("Dùng 127.0.0.1 trên Safari iPhone, hoặc IP LAN từ máy khác cùng Wi-Fi.", "Use 127.0.0.1 in iPhone Safari, or the LAN IP from another device on the same Wi-Fi.")
		case .detected:
			return L10n.tr("Kéo xuống để quét lại các cổng TCP đang mở trong Linux.", "Pull down to rescan open TCP ports inside Linux.")
		default:
			return nil
		}
	}

	override func tableView(_: UITableView, numberOfRowsInSection section: Int) -> Int {
		switch Section(rawValue: section) {
		case .network: return 2
		case .active: return max(1, activePorts.count)
		case .detected: return max(1, unforwardedListening.count)
		case .none: return 0
		}
	}

	override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
		let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
		switch Section(rawValue: indexPath.section) {
		case .network:
			if indexPath.row == 0 {
				cell.imageView?.image = UIImage(systemName: "wifi")
				cell.textLabel?.text = "LAN IP"
				cell.detailTextLabel?.text = PortForwarder.lanIPAddress() ?? L10n.tr("Không có Wi-Fi", "No Wi-Fi")
			} else {
				cell.imageView?.image = UIImage(systemName: "safari")
				cell.textLabel?.text = "Localhost"
				cell.detailTextLabel?.text = "127.0.0.1"
			}
			cell.selectionStyle = .none

		case .active:
			let ports = activePorts
			if ports.isEmpty {
				cell.textLabel?.text = L10n.tr("Chưa có cổng nào được chuyển tiếp", "No active forwarded ports")
				cell.textLabel?.textColor = .secondaryLabel
				cell.selectionStyle = .none
			} else {
				let port = ports[indexPath.row]
				cell.imageView?.image = UIImage(systemName: "antenna.radiowaves.left.and.right")
				cell.imageView?.tintColor = .systemGreen
				cell.textLabel?.text = ":\(port)"
				cell.detailTextLabel?.text = "http://\(lanIP):\(port)"
				cell.accessoryType = .disclosureIndicator
			}

		case .detected:
			let detected = unforwardedListening
			if detected.isEmpty {
				cell.textLabel?.text = isScanning
					? L10n.tr("Đang quét...", "Scanning...")
					: L10n.tr("Không phát hiện cổng mới", "No unforwarded listening ports")
				cell.textLabel?.textColor = .secondaryLabel
				cell.selectionStyle = .none
			} else {
				let port = detected[indexPath.row]
				cell.imageView?.image = UIImage(systemName: "plus.circle")
				cell.textLabel?.text = ":\(port)"
				cell.detailTextLabel?.text = L10n.tr("Chạm để mở chuyển tiếp", "Tap to forward")
			}

		case .none:
			break
		}
		return cell
	}

	override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
		tableView.deselectRow(at: indexPath, animated: true)
		switch Section(rawValue: indexPath.section) {
		case .active:
			let ports = activePorts
			guard ports.indices.contains(indexPath.row) else { return }
			showActions(for: ports[indexPath.row])

		case .detected:
			let detected = unforwardedListening
			guard detected.indices.contains(indexPath.row) else { return }
			startForwarding(port: detected[indexPath.row])

		default:
			break
		}
	}

	private func startForwarding(port: UInt16) {
		do {
			try forwarder.start(port: port)
			tableView.reloadData()
		} catch {
			let alert = UIAlertController(
				title: L10n.tr("Không mở được cổng \(port)", "Could not forward port \(port)"),
				message: error.localizedDescription,
				preferredStyle: .alert
			)
			alert.addAction(UIAlertAction(title: "OK", style: .default))
			present(alert, animated: true)
		}
	}

	private func showActions(for port: UInt16) {
		let localURL = "http://127.0.0.1:\(port)"
		let lanURL = "http://\(lanIP):\(port)"
		let sheet = UIAlertController(title: ":\(port)", message: lanURL, preferredStyle: .actionSheet)
		sheet.addAction(UIAlertAction(title: L10n.tr("Mở trong Safari", "Open in Safari"), style: .default) { _ in
			if let url = URL(string: localURL) {
				UIApplication.shared.open(url)
			}
		})
		sheet.addAction(UIAlertAction(title: L10n.tr("Sao chép link LAN", "Copy LAN URL"), style: .default) { _ in
			UIPasteboard.general.string = lanURL
		})
		sheet.addAction(UIAlertAction(title: L10n.tr("Sao chép link Localhost", "Copy Localhost URL"), style: .default) { _ in
			UIPasteboard.general.string = localURL
		})
		sheet.addAction(UIAlertAction(title: L10n.tr("Dừng chuyển tiếp", "Stop Forwarding"), style: .destructive) { [weak self] _ in
			self?.forwarder.stop(port: port, suppress: true)
			self?.tableView.reloadData()
		})
		sheet.addAction(UIAlertAction(title: L10n.tr("Huỷ", "Cancel"), style: .cancel))
		sheet.popoverPresentationController?.sourceView = tableView
		sheet.popoverPresentationController?.sourceRect = tableView.bounds
		present(sheet, animated: true)
	}

	@objc private func addPortTapped() {
		let alert = UIAlertController(
			title: L10n.tr("Chuyển tiếp cổng", "Forward Port"),
			message: L10n.tr("Nhập số cổng TCP đang chạy trong Linux (ví dụ: 3000, 8080).", "Enter the TCP port running inside Linux (e.g. 3000, 8080)."),
			preferredStyle: .alert
		)
		alert.addTextField { tf in
			tf.placeholder = "8080"
			tf.keyboardType = .numberPad
		}
		alert.addAction(UIAlertAction(title: L10n.tr("Huỷ", "Cancel"), style: .cancel))
		alert.addAction(UIAlertAction(title: L10n.tr("Mở cổng", "Forward"), style: .default) { [weak self, weak alert] _ in
			guard let text = alert?.textFields?.first?.text,
				  let raw = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)),
				  let port = UInt16(exactly: raw), port > 0
			else { return }
			self?.startForwarding(port: port)
		})
		present(alert, animated: true)
	}
}
