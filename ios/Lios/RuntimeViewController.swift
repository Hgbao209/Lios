// SPDX-License-Identifier: MIT
// Lios: the one screen. A WKWebView runs the runtime (the page in WebApp);
// everything around it — the shell, the keys, the settings — is UIKit. The
// web view is not the app's UI, it is the kernel's CPU and its devices.
//
// The page is served from the app's own AssetServer on loopback, so it has a
// normal http origin (secure context, streaming wasm compile, Range requests,
// relative SDK imports) without any network dependency.

import ObjectiveC
import UIKit
import WebKit

private enum InputAccessoryRemover {
	static func remove(from webView: WKWebView) {
		guard let target = webView.scrollView.subviews.first(where: {
			NSStringFromClass(type(of: $0)).hasPrefix("WKContent")
		}) else { return }

		let origClass: AnyClass = type(of: target)
		let origName = NSStringFromClass(origClass)
		let subName = origName + "_NoInputAccessory"
		if origName.hasSuffix("_NoInputAccessory") { return }

		let subClass: AnyClass
		if let existing = objc_lookUpClass(subName) {
			subClass = existing
		} else {
			guard let created = objc_allocateClassPair(origClass, subName, 0) else { return }
			let block: @convention(block) (AnyObject) -> AnyObject? = { _ in nil }
			let imp = imp_implementationWithBlock(block)
			let sel = #selector(getter: UIResponder.inputAccessoryView)
			if let method = class_getInstanceMethod(origClass, sel),
				let types = method_getTypeEncoding(method) {
				class_addMethod(created, sel, imp, types)
			} else {
				class_addMethod(created, sel, imp, "@@:")
			}
			objc_registerClassPair(created)
			subClass = created
		}
		object_setClass(target, subClass)
	}
}

final class RuntimeViewController: UIViewController {
	private let settings: SettingsStore
	private var server: AssetServer?
	private var bridge: Bridge?
	private let keepAlive = BackgroundKeepAlive()
	private var webView: WKWebView?

	private let status = UILabel()
	private let spinner = UIActivityIndicatorView(style: .medium)
	private let toolbarBackdrop = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
	private let toolbarContainer = UIView()
	private let keysPage = UIView()
	private let inputPage = UIView()
	private let inputTextField = UITextField()
	private var keysPageLeadingConstraint: NSLayoutConstraint?
	private var isInputPageVisible = false

	init(settings: SettingsStore) {
		self.settings = settings
		super.init(nibName: nil, bundle: nil)
		title = "LiOS"
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

	// MARK: - Lifecycle

	override func viewDidLoad() {
		super.viewDidLoad()
		view.backgroundColor = themeBackgroundColor()
		navigationController?.setNavigationBarHidden(true, animated: false)
		navigationController?.isToolbarHidden = true
		buildToolbar()
		NotificationCenter.default.addObserver(self, selector: #selector(flushDisk), name: UIApplication.willResignActiveNotification, object: nil)
		NotificationCenter.default.addObserver(self, selector: #selector(handleDidEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
		NotificationCenter.default.addObserver(self, selector: #selector(handleWillEnterForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
		keepAlive.setMode(settings.keepAliveMode)
		NotificationCenter.default.addObserver(self, selector: #selector(flushDisk), name: UIApplication.willTerminateNotification, object: nil)
		Task { await start() }
	}

	override func viewDidDisappear(_ animated: Bool) {
		super.viewDidDisappear(animated)
		// A kernel keeps the CPU busy while the app is away; iOS would kill it.
		if isMovingFromParent { teardown() }
	}

	override func viewWillAppear(_ animated: Bool) {
		super.viewWillAppear(animated)
		navigationController?.setNavigationBarHidden(true, animated: false)
		navigationController?.isToolbarHidden = true
		UIApplication.shared.isIdleTimerDisabled = true
	}

	override func viewWillDisappear(_ animated: Bool) {
		super.viewWillDisappear(animated)
		UIApplication.shared.isIdleTimerDisabled = false
	}

	// MARK: - Start

	private func start() async {
		showStatus(L10n.tr("đang khởi động", "starting"))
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
		// view above the keyboard-following toolbar; index.html applies top/side safe-area padding.
		let webView = WKWebView(frame: .zero, configuration: configuration)
		webView.translatesAutoresizingMaskIntoConstraints = false
		webView.isOpaque = false
		webView.backgroundColor = .clear
		webView.scrollView.backgroundColor = .clear
		webView.scrollView.bounces = false
		webView.scrollView.contentInsetAdjustmentBehavior = .never
		webView.allowsBackForwardNavigationGestures = false
		webView.navigationDelegate = self
		webView.uiDelegate = self
		// Web Inspector over Safari: this is how the runtime is debugged on a device.
		webView.isInspectable = true
		InputAccessoryRemover.remove(from: webView)
		bridge.webView = webView
		view.insertSubview(webView, belowSubview: toolbarBackdrop)
		NSLayoutConstraint.activate([
			webView.topAnchor.constraint(equalTo: view.topAnchor),
			webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			webView.bottomAnchor.constraint(equalTo: toolbarContainer.topAnchor),
		])
		self.webView = webView

		view.addSubview(status)
		layoutOverlay()

		webView.load(URLRequest(url: server.indexURL))
	}

	@objc private func handleDidEnterBackground() {
		flushDisk()
		keepAlive.appDidEnterBackground()
	}

	@objc private func handleWillEnterForeground() {
		keepAlive.appWillEnterForeground()
	}

	@objc private func flushDisk() {
		bridge?.disk.flushAll()
		webView?.evaluateJavaScript("window.__lios && window.__lios.flush && window.__lios.flush()")
	}

	private func teardown() {
		bridge?.disk.flushAll()
		bridge?.forwarder.stopAll()
		keepAlive.stop()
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
		controller.onThemeChanged = { [weak self] in
			self?.applyThemeToWebView()
		}
		controller.onKeepAliveChanged = { [weak self] in
			guard let self else { return }
			self.keepAlive.setMode(self.settings.keepAliveMode)
		}
		let nav = UINavigationController(rootViewController: controller)
		nav.modalPresentationStyle = .formSheet
		present(nav, animated: true)
	}

	@objc private func openPorts() {
		guard let bridge else { return }
		let controller = PortsViewController(forwarder: bridge.forwarder, webView: webView)
		let nav = UINavigationController(rootViewController: controller)
		nav.modalPresentationStyle = .formSheet
		present(nav, animated: true)
	}

	@objc private func newTab() {
		webView?.evaluateJavaScript("window.__lios && window.__lios.newTab && window.__lios.newTab()")
	}

	private func applyThemeToWebView() {
		view.backgroundColor = themeBackgroundColor()
		let payload: [String: String] = [
			"theme": settings.theme,
			"bg": settings.customBg,
			"fg": settings.customFg,
			"cursor": settings.customCursor,
		]
		if let data = try? JSONSerialization.data(withJSONObject: payload),
		   let json = String(data: data, encoding: .utf8) {
			webView?.evaluateJavaScript("window.__lios && window.__lios.setTheme && window.__lios.setTheme(\(json))")
		}
	}

	private func themeBackgroundColor() -> UIColor {
		let hex: String
		switch settings.theme {
		case "tokyo-night": hex = "#1a1b26"
		case "dracula": hex = "#282a36"
		case "nord": hex = "#2e3440"
		case "solarized-dark": hex = "#002b36"
		case "monokai": hex = "#272822"
		case "light": hex = "#f8f9fa"
		case "custom": hex = settings.customBg
		default: hex = "#1e1e1e"
		}
		return Self.color(fromHex: hex) ?? UIColor(red: 0.118, green: 0.118, blue: 0.118, alpha: 1)
	}

	private static func color(fromHex hex: String) -> UIColor? {
		let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
		guard clean.count == 6, let rgb = UInt64(clean, radix: 16) else { return nil }
		return UIColor(
			red: CGFloat((rgb >> 16) & 0xff) / 255.0,
			green: CGFloat((rgb >> 8) & 0xff) / 255.0,
			blue: CGFloat(rgb & 0xff) / 255.0,
			alpha: 1.0
		)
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
				showStatus(L10n.tr("đang tải nhân \(done * 100 / total)%", "loading the kernel \(done * 100 / total)%"))
			}
		case "support":
			if data["ok"] as? Bool == false {
				let problems = (data["problems"] as? [String] ?? []).joined(separator: "; ")
				showFailure("This engine cannot run the kernel: \(problems)")
			}
		case "booted":
			showStatus(L10n.tr("đã boot, đang chờ console", "booted, waiting for the console"))
		case "ready":
			hideStatus()
		case "error", "failed":
			showFailure(data["error"] as? String ?? "the runtime failed")
		case "exit":
			hideStatus()
			let code = data["code"] as? Int ?? -1
			let alert = UIAlertController(title: L10n.tr("Nhân Linux đã dừng", "The kernel stopped"), message: "exit \(code) — \(data["kind"] as? String ?? "") \(data["reason"] as? String ?? "")", preferredStyle: .alert)
			alert.addAction(UIAlertAction(title: L10n.tr("Khởi động lại", "Restart"), style: .default) { [weak self] _ in self?.reload() })
			alert.addAction(UIAlertAction(title: L10n.tr("Ở lại", "Stay"), style: .cancel))
			present(alert, animated: true)
		default:
			break
		}
	}

	// MARK: - Keys & Floating Toolbar

	/// Keys the software keyboard cannot send, which a shell needs constantly.
	private static let keys = ["esc", "tab", "ctrl-c", "←", "↓", "↑", "→"]
	private static let sequences = ["\u{1b}", "\t", "\u{03}", "\u{1b}[D", "\u{1b}[B", "\u{1b}[A", "\u{1b}[C"]

	private func makePillButton(title: String? = nil, systemImage: String? = nil, target: Any?, action: Selector, tag: Int = 0) -> UIButton {
		var config = UIButton.Configuration.filled()
		config.baseBackgroundColor = UIColor(white: 1.0, alpha: 0.13)
		config.baseForegroundColor = .white
		config.cornerStyle = .medium
		config.contentInsets = NSDirectionalEdgeInsets(top: 5, leading: 10, bottom: 5, trailing: 10)
		if let title {
			var attrs = AttributeContainer()
			attrs.font = UIFont.monospacedSystemFont(ofSize: 13, weight: .medium)
			config.attributedTitle = AttributedString(title, attributes: attrs)
		}
		if let systemImage {
			config.image = UIImage(systemName: systemImage, withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .medium))
		}
		let button = UIButton(configuration: config)
		button.tag = tag
		button.addTarget(target, action: action, for: .touchUpInside)
		button.setContentHuggingPriority(.required, for: .horizontal)
		button.setContentCompressionResistancePriority(.required, for: .horizontal)
		return button
	}

	private func buildToolbar() {
		toolbarBackdrop.translatesAutoresizingMaskIntoConstraints = false
		toolbarContainer.translatesAutoresizingMaskIntoConstraints = false
		toolbarContainer.clipsToBounds = true
		view.addSubview(toolbarBackdrop)
		view.addSubview(toolbarContainer)

		keysPage.translatesAutoresizingMaskIntoConstraints = false
		inputPage.translatesAutoresizingMaskIntoConstraints = false
		toolbarContainer.addSubview(keysPage)
		toolbarContainer.addSubview(inputPage)

		// Page 1: Keys toolbar
		let scrollView = UIScrollView()
		scrollView.translatesAutoresizingMaskIntoConstraints = false
		scrollView.showsHorizontalScrollIndicator = false
		scrollView.alwaysBounceHorizontal = true
		keysPage.addSubview(scrollView)

		let stack = UIStackView()
		stack.translatesAutoresizingMaskIntoConstraints = false
		stack.axis = .horizontal
		stack.alignment = .center
		stack.spacing = 6
		scrollView.addSubview(stack)

		for (index, label) in Self.keys.enumerated() {
			stack.addArrangedSubview(makePillButton(title: label, target: self, action: #selector(sendKey(_:)), tag: index))
		}
		stack.addArrangedSubview(makePillButton(title: "Copy", target: self, action: #selector(copyText)))
		stack.addArrangedSubview(makePillButton(title: "Paste", target: self, action: #selector(pasteText)))
		stack.addArrangedSubview(makePillButton(systemImage: "plus.rectangle.on.rectangle", target: self, action: #selector(newTab)))
		stack.addArrangedSubview(makePillButton(systemImage: "network", target: self, action: #selector(openPorts)))
		stack.addArrangedSubview(makePillButton(title: "stop", target: self, action: #selector(stop)))
		stack.addArrangedSubview(makePillButton(systemImage: "arrow.clockwise", target: self, action: #selector(reload)))

		let settingsButton = makePillButton(systemImage: "gearshape", target: self, action: #selector(openSettings))
		settingsButton.translatesAutoresizingMaskIntoConstraints = false
		keysPage.addSubview(settingsButton)

		let dismissButton = makePillButton(systemImage: "keyboard.chevron.compact.down", target: self, action: #selector(dismissKeyboard))
		dismissButton.translatesAutoresizingMaskIntoConstraints = false
		keysPage.addSubview(dismissButton)

		// Page 2: Termux-style text input box + back arrow
		let backButton = makePillButton(systemImage: "arrow.left", target: self, action: #selector(showKeysPage))
		backButton.translatesAutoresizingMaskIntoConstraints = false
		inputPage.addSubview(backButton)

		inputTextField.translatesAutoresizingMaskIntoConstraints = false
		inputTextField.backgroundColor = UIColor(white: 1.0, alpha: 0.14)
		inputTextField.textColor = .white
		inputTextField.tintColor = .white
		inputTextField.font = UIFont.systemFont(ofSize: 14)
		inputTextField.layer.cornerRadius = 8
		inputTextField.layer.cornerCurve = .continuous
		inputTextField.autocapitalizationType = .none
		inputTextField.returnKeyType = .send
		inputTextField.delegate = self
		inputTextField.attributedPlaceholder = NSAttributedString(
			string: L10n.tr("Nhập văn bản / lệnh...", "Type text / command..."),
			attributes: [.foregroundColor: UIColor(white: 1.0, alpha: 0.45)]
		)
		let padLeft = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 32))
		inputTextField.leftView = padLeft
		inputTextField.leftViewMode = .always
		inputPage.addSubview(inputTextField)

		let sendTextButton = makePillButton(systemImage: "paperplane.fill", target: self, action: #selector(sendInputBoxText))
		sendTextButton.translatesAutoresizingMaskIntoConstraints = false
		inputPage.addSubview(sendTextButton)

		let separator = UIView()
		separator.translatesAutoresizingMaskIntoConstraints = false
		separator.backgroundColor = UIColor(white: 1.0, alpha: 0.14)
		toolbarContainer.addSubview(separator)

		let leadingConstraint = keysPage.leadingAnchor.constraint(equalTo: toolbarContainer.leadingAnchor)
		self.keysPageLeadingConstraint = leadingConstraint

		NSLayoutConstraint.activate([
			toolbarContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			toolbarContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			toolbarContainer.heightAnchor.constraint(equalToConstant: 44),
			toolbarContainer.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),

			toolbarBackdrop.topAnchor.constraint(equalTo: toolbarContainer.topAnchor),
			toolbarBackdrop.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			toolbarBackdrop.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			toolbarBackdrop.bottomAnchor.constraint(equalTo: view.bottomAnchor),

			separator.topAnchor.constraint(equalTo: toolbarContainer.topAnchor),
			separator.leadingAnchor.constraint(equalTo: toolbarContainer.leadingAnchor),
			separator.trailingAnchor.constraint(equalTo: toolbarContainer.trailingAnchor),
			separator.heightAnchor.constraint(equalToConstant: 1.0 / UIScreen.main.scale),

			leadingConstraint,
			keysPage.topAnchor.constraint(equalTo: toolbarContainer.topAnchor),
			keysPage.bottomAnchor.constraint(equalTo: toolbarContainer.bottomAnchor),
			keysPage.widthAnchor.constraint(equalTo: toolbarContainer.widthAnchor),

			inputPage.leadingAnchor.constraint(equalTo: keysPage.trailingAnchor),
			inputPage.topAnchor.constraint(equalTo: toolbarContainer.topAnchor),
			inputPage.bottomAnchor.constraint(equalTo: toolbarContainer.bottomAnchor),
			inputPage.widthAnchor.constraint(equalTo: toolbarContainer.widthAnchor),

			dismissButton.trailingAnchor.constraint(equalTo: keysPage.safeAreaLayoutGuide.trailingAnchor, constant: -8),
			dismissButton.centerYAnchor.constraint(equalTo: keysPage.centerYAnchor),

			settingsButton.trailingAnchor.constraint(equalTo: dismissButton.leadingAnchor, constant: -6),
			settingsButton.centerYAnchor.constraint(equalTo: keysPage.centerYAnchor),

			scrollView.topAnchor.constraint(equalTo: keysPage.topAnchor),
			scrollView.bottomAnchor.constraint(equalTo: keysPage.bottomAnchor),
			scrollView.leadingAnchor.constraint(equalTo: keysPage.safeAreaLayoutGuide.leadingAnchor),
			scrollView.trailingAnchor.constraint(equalTo: settingsButton.leadingAnchor, constant: -8),

			stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
			stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
			stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 8),
			stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -4),
			stack.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),

			backButton.leadingAnchor.constraint(equalTo: inputPage.safeAreaLayoutGuide.leadingAnchor, constant: 8),
			backButton.centerYAnchor.constraint(equalTo: inputPage.centerYAnchor),

			sendTextButton.trailingAnchor.constraint(equalTo: inputPage.safeAreaLayoutGuide.trailingAnchor, constant: -8),
			sendTextButton.centerYAnchor.constraint(equalTo: inputPage.centerYAnchor),

			inputTextField.leadingAnchor.constraint(equalTo: backButton.trailingAnchor, constant: 8),
			inputTextField.trailingAnchor.constraint(equalTo: sendTextButton.leadingAnchor, constant: -8),
			inputTextField.centerYAnchor.constraint(equalTo: inputPage.centerYAnchor),
			inputTextField.heightAnchor.constraint(equalToConstant: 32),
		])

		let edgePan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handleRightEdgePan(_:)))
		edgePan.edges = .right
		edgePan.delegate = self
		toolbarContainer.addGestureRecognizer(edgePan)

		let leftEdgePan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handleLeftEdgePan(_:)))
		leftEdgePan.edges = .left
		leftEdgePan.delegate = self
		toolbarContainer.addGestureRecognizer(leftEdgePan)

		let swipeRight = UISwipeGestureRecognizer(target: self, action: #selector(showKeysPage))
		swipeRight.direction = .right
		inputPage.addGestureRecognizer(swipeRight)
	}

	@objc private func handleRightEdgePan(_ gesture: UIScreenEdgePanGestureRecognizer) {
		guard gesture.state == .began, !isInputPageVisible else { return }
		showInputPage()
	}

	@objc private func handleLeftEdgePan(_ gesture: UIScreenEdgePanGestureRecognizer) {
		guard gesture.state == .began, !isInputPageVisible else { return }
		dismissKeyboard()
		webView?.evaluateJavaScript("window.__lios && window.__lios.openGui && window.__lios.openGui()")
	}

	private func showInputPage() {
		isInputPageVisible = true
		keysPageLeadingConstraint?.constant = -toolbarContainer.bounds.width
		UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut]) {
			self.toolbarContainer.layoutIfNeeded()
		} completion: { _ in
			self.inputTextField.becomeFirstResponder()
		}
	}

	@objc private func showKeysPage() {
		isInputPageVisible = false
		inputTextField.resignFirstResponder()
		keysPageLeadingConstraint?.constant = 0
		UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut]) {
			self.toolbarContainer.layoutIfNeeded()
		}
	}

	@objc private func sendInputBoxText() {
		let text = inputTextField.text ?? ""
		guard !text.isEmpty else { return }
		send(text, focusTerminal: false)
		inputTextField.text = ""
	}

	@objc private func sendKey(_ sender: UIButton) {
		guard Self.sequences.indices.contains(sender.tag) else { return }
		send(Self.sequences[sender.tag])
	}

	@objc private func copyText() {
		webView?.evaluateJavaScript("window.__lios && window.__lios.copySelection && window.__lios.copySelection()") { result, _ in
			if let text = result as? String, !text.isEmpty {
				UIPasteboard.general.string = text
			}
		}
	}

	@objc private func pasteText() {
		if let text = UIPasteboard.general.string, !text.isEmpty {
			send(text)
		}
	}

	@objc private func stop() {
		webView?.evaluateJavaScript("window.__lios && window.__lios.stop && window.__lios.stop()")
	}

	@objc private func dismissKeyboard() {
		view.endEditing(true)
		webView?.endEditing(true)
	}

	private func send(_ text: String, focusTerminal: Bool = true) {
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

// MARK: - UIGestureRecognizerDelegate & UITextFieldDelegate

extension RuntimeViewController: UIGestureRecognizerDelegate, UITextFieldDelegate {
	func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
		true
	}

	func textFieldShouldReturn(_ textField: UITextField) -> Bool {
		let text = textField.text ?? ""
		if !text.isEmpty {
			send(text + "\r", focusTerminal: false)
			textField.text = ""
		} else {
			send("\r", focusTerminal: false)
		}
		return false
	}
}

// MARK: - WKNavigationDelegate

extension RuntimeViewController: WKNavigationDelegate {
	func webView(_ webView: WKWebView, didFinish _: WKNavigation!) {
		InputAccessoryRemover.remove(from: webView)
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

// MARK: - WKUIDelegate

extension RuntimeViewController: WKUIDelegate {
	func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
		let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
		alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
		present(alert, animated: true)
	}

	func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
		let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
		alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(false) })
		alert.addAction(UIAlertAction(title: "OK", style: .destructive) { _ in completionHandler(true) })
		present(alert, animated: true)
	}

	func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
		let alert = UIAlertController(title: prompt, message: nil, preferredStyle: .alert)
		alert.addTextField { tf in
			tf.text = defaultText
			tf.autocapitalizationType = .none
			tf.autocorrectionType = .no
		}
		alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(nil) })
		alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(alert.textFields?.first?.text) })
		present(alert, animated: true)
	}
}
