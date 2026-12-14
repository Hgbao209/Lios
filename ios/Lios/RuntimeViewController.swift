// SPDX-License-Identifier: MIT
// Lios: the one screen. A WKWebView runs the runtime (the page in WebApp);
// everything around it — the shell, the keys, the settings — is UIKit. The
// web view is not the app's UI, it is the kernel's CPU and its devices.
//
// The page is served from the app's own AssetServer on loopback, so it has a
// normal http origin (secure context, streaming wasm compile, Range requests,
// relative SDK imports) without any network dependency.

import UIKit
import WebKit

final class RuntimeViewController: UIViewController {
	private let settings: SettingsStore
	private var server: AssetServer?
	private var bridge: Bridge?
	private var webView: WKWebView?

	private let status = UILabel()
	private let spinner = UIActivityIndicatorView(style: .medium)

	init(settings: SettingsStore) {
		self.settings = settings
		super.init(nibName: nil, bundle: nil)
		title = "Lios"
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

	// MARK: - Lifecycle

	override func viewDidLoad() {
		super.viewDidLoad()
		view.backgroundColor = UIColor(red: 0.118, green: 0.118, blue: 0.118, alpha: 1)
		navigationItem.rightBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "gearshape"), style: .plain, target: self, action: #selector(openSettings))
		navigationItem.leftBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "arrow.clockwise"), style: .plain, target: self, action: #selector(reload))
		buildToolbar()
		Task { await start() }
	}

	override func viewDidDisappear(_ animated: Bool) {
		super.viewDidDisappear(animated)
		// A kernel keeps the CPU busy while the app is away; iOS would kill it.
		if isMovingFromParent { teardown() }
	}

	override func viewWillAppear(_ animated: Bool) {
		super.viewWillAppear(animated)
		UIApplication.shared.isIdleTimerDisabled = true
	}

	override func viewWillDisappear(_ animated: Bool) {
		super.viewWillDisappear(animated)
		UIApplication.shared.isIdleTimerDisabled = false
	}

	// MARK: - Start

	private func start() async {
		showStatus("starting")
		guard let webRoot = Bundle.main.resourceURL?.appendingPathComponent("WebApp", isDirectory: true),
			FileManager.default.fileExists(atPath: webRoot.appendingPathComponent("app/index.html").path)
		else {
			return showFailure("WebApp is missing from the app bundle. Build it with `node ios/scripts/build-web.mjs`.")
		}

		let server = AssetServer(webRoot: webRoot, documents: settings.documents)
		do {
			_ = try await server.start()
		} catch {
			return showFailure("Could not start the asset server: \(error.localizedDescription)")
		}
		self.server = server

		let bridge = Bridge(settings: settings)
		bridge.onEvent = { [weak self] name, data in
			DispatchQueue.main.async { self?.handle(event: name, data: data) }
		}
		self.bridge = bridge

		let configuration = WKWebViewConfiguration()
		configuration.userContentController.add(WeakScriptMessageHandler(bridge), name: "nk")
		configuration.websiteDataStore = .default()
		configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
		configuration.suppressesIncrementalRendering = false
		configuration.allowsInlineMediaPlayback = true

		// Edge-to-edge: the terminal IS the background, so it fills the whole
		// view; the HTML (index.html) applies env(safe-area-inset-*) padding.
		let webView = WKWebView(frame: .zero, configuration: configuration)
		webView.translatesAutoresizingMaskIntoConstraints = false
		webView.isOpaque = false
		webView.backgroundColor = .clear
		webView.scrollView.backgroundColor = .clear
		webView.scrollView.bounces = false
		webView.scrollView.contentInsetAdjustmentBehavior = .never
		webView.allowsBackForwardNavigationGestures = false
		webView.navigationDelegate = self
		// Web Inspector over Safari: this is how the runtime is debugged on a device.
		webView.isInspectable = true
		bridge.webView = webView
		view.addSubview(webView)
		NSLayoutConstraint.activate([
			webView.topAnchor.constraint(equalTo: view.topAnchor),
			webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
		])
		self.webView = webView

		view.addSubview(status)
		layoutOverlay()

		webView.load(URLRequest(url: server.indexURL))
	}

	private func teardown() {
		webView?.stopLoading()
		webView?.evaluateJavaScript("window.__lios && window.__lios.stop && window.__lios.stop()")
		webView?.configuration.userContentController.removeScriptMessageHandler(forName: "nk")
		webView?.removeFromSuperview()
		webView = nil
		bridge?.net.shutdown()
		bridge = nil
		server?.stop()
		server = nil
	}

	@objc private func reload() {
		teardown()
		Task { await start() }
	}

	@objc private func openSettings() {
		let controller = SettingsViewController(settings: settings)
		controller.onApply = { [weak self] in
			guard let self else { return }
			self.dismiss(animated: true) { self.reload() }
		}
		let nav = UINavigationController(rootViewController: controller)
		nav.modalPresentationStyle = .formSheet
		present(nav, animated: true)
	}

	// MARK: - Overlay

	private func layoutOverlay() {
		status.translatesAutoresizingMaskIntoConstraints = false
		spinner.translatesAutoresizingMaskIntoConstraints = false
		for overlay in [spinner, status] where overlay.superview == nil {
			view.addSubview(overlay)
		}
		spinner.color = .lightGray
		NSLayoutConstraint.activate([
			status.centerXAnchor.constraint(equalTo: view.centerXAnchor),
			status.centerYAnchor.constraint(equalTo: view.centerYAnchor),
			spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
			spinner.bottomAnchor.constraint(equalTo: status.topAnchor, constant: -12),
		])
	}

	private func showStatus(_ text: String) {
		status.font = UIFont.monospacedSystemFont(ofSize: 13, weight: .regular)
		status.textColor = .lightGray
		status.numberOfLines = 0
		status.textAlignment = .center
		status.text = text
		status.isHidden = false
		spinner.startAnimating()
	}

	private func hideStatus() {
		status.isHidden = true
		spinner.stopAnimating()
	}

	private func showFailure(_ text: String) {
		hideStatus()
		status.isHidden = false
		status.font = UIFont.monospacedSystemFont(ofSize: 13, weight: .regular)
		status.textColor = .systemRed
		status.text = text
		status.numberOfLines = 0
	}

	private func handle(event name: String, data: [String: Any]) {
		switch name {
		case "progress":
			if let stage = data["stage"] as? String { showStatus(stage) }
			else if let done = data["loaded"] as? Int, let total = data["total"] as? Int, total > 0 {
				showStatus("loading the kernel \(done * 100 / total)%")
			}
		case "support":
			if data["ok"] as? Bool == false {
				let problems = (data["problems"] as? [String] ?? []).joined(separator: "; ")
				showFailure("This engine cannot run the kernel: \(problems)")
			}
		case "booted":
			showStatus("booted, waiting for the console")
		case "ready":
			hideStatus()
		case "error", "failed":
			showFailure(data["error"] as? String ?? "the runtime failed")
		case "exit":
			hideStatus()
			let code = data["code"] as? Int ?? -1
			let alert = UIAlertController(title: "The kernel stopped", message: "exit \(code) — \(data["kind"] as? String ?? "") \(data["reason"] as? String ?? "")", preferredStyle: .alert)
			alert.addAction(UIAlertAction(title: "Restart", style: .default) { [weak self] _ in self?.reload() })
			alert.addAction(UIAlertAction(title: "Stay", style: .cancel))
			present(alert, animated: true)
		default:
			break
		}
	}

	// MARK: - Keys

	/// Keys the software keyboard cannot send, which a shell needs constantly.
	private static let keys = ["esc", "tab", "ctrl-c", "up", "down"]
	private static let sequences = ["\u{1b}", "\t", "\u{03}", "\u{1b}[A", "\u{1b}[B"]

	private func buildToolbar() {
		var items: [UIBarButtonItem] = [UIBarButtonItem(systemItem: .flexibleSpace)]
		for (index, label) in Self.keys.enumerated() {
			let item = UIBarButtonItem(title: label, style: .plain, target: self, action: #selector(sendKey(_:)))
			item.tag = index
			items.append(item)
			items.append(UIBarButtonItem(systemItem: .flexibleSpace))
		}
		items.append(UIBarButtonItem(title: "stop", style: .plain, target: self, action: #selector(stop)))
		toolbarItems = items
		navigationController?.isToolbarHidden = false
	}

	@objc private func sendKey(_ sender: UIBarButtonItem) {
		guard Self.sequences.indices.contains(sender.tag) else { return }
		send(Self.sequences[sender.tag])
	}

	@objc private func stop() {
		webView?.evaluateJavaScript("window.__lios && window.__lios.stop && window.__lios.stop()")
	}

	private func send(_ text: String) {
		let escaped = text.unicodeScalars.map { scalar -> String in
			switch scalar {
			case "\\": return "\\\\"
			case "\"": return "\\\""
			case "\n": return "\\n"
			case "\r": return "\\r"
			case "\t": return "\\t"
			default:
				if scalar.value < 0x20 { return String(format: "\\u%04x", scalar.value) }
				return String(scalar)
			}
		}.joined()
		webView?.evaluateJavaScript("window.__lios && window.__lios.send && window.__lios.send(\"\(escaped)\")")
	}
}

// MARK: - WKNavigationDelegate

extension RuntimeViewController: WKNavigationDelegate {
	func webView(_: WKWebView, didFinish _: WKNavigation!) {
		// The page reports its own state; it boots itself.
	}

	func webView(_: WKWebView, didFail _: WKNavigation!, withError error: Error) {
		showFailure("The runtime page did not load: \(error.localizedDescription)")
	}

	func webView(_: WKWebView, didFailProvisionalNavigation _: WKNavigation!, withError error: Error) {
		showFailure("The runtime page did not load: \(error.localizedDescription)")
	}

	func webViewWebContentProcessDidTerminate(_: WKWebView) {
		// WebKit killed the page (memory): the kernel is gone with it.
		showFailure("WebKit stopped the runtime (out of memory). Lower the memory limit in Settings, then Reload.")
	}
}
