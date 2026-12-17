// SPDX-License-Identifier: MIT
import UIKit
import WebKit


private extension UIViewController {
	func makeLanguageMenuButton(onChanged: @escaping () -> Void) -> UIBarButtonItem {
		let actions = [
			("vi", "Tiếng Việt"),
			("en", "English"),
		].map { code, title in
			UIAction(title: title, state: L10n.language == code ? .on : .off) { _ in
				L10n.language = code
				onChanged()
			}
		}
		let menu = UIMenu(title: L10n.tr("Ngôn ngữ", "Language"), children: actions)
		return UIBarButtonItem(image: UIImage(systemName: "globe"), menu: menu)
	}
}

// MARK: - Screen 1: Welcome

final class OnboardingViewController: UIViewController {
	private let settings: SettingsStore
	var onFinish: (() -> Void)?

	init(settings: SettingsStore) {
		self.settings = settings
		super.init(nibName: nil, bundle: nil)
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError() }

	override func viewDidLoad() {
		super.viewDidLoad()
		view.backgroundColor = .systemBackground
		navigationItem.largeTitleDisplayMode = .never
		buildUI()
	}

	private func buildUI() {
		view.subviews.forEach { $0.removeFromSuperview() }
		navigationItem.rightBarButtonItem = makeLanguageMenuButton { [weak self] in self?.buildUI() }

		let scroll = UIScrollView()
		scroll.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(scroll)

		let content = UIStackView()
		content.axis = .vertical
		content.spacing = 20
		content.translatesAutoresizingMaskIntoConstraints = false
		scroll.addSubview(content)

		let iconWrap = UIView()
		iconWrap.translatesAutoresizingMaskIntoConstraints = false
		iconWrap.backgroundColor = .clear
		iconWrap.layer.cornerRadius = 20
		iconWrap.layer.cornerCurve = .continuous
		iconWrap.clipsToBounds = true
		NSLayoutConstraint.activate([
			iconWrap.widthAnchor.constraint(equalToConstant: 84),
			iconWrap.heightAnchor.constraint(equalToConstant: 84),
		])

		let appIcon = UIImage(named: "AppIcon60x60")
			?? UIImage(named: "AppIcon")
			?? Bundle.main.url(forResource: "AppIcon60x60@3x", withExtension: "png").flatMap { UIImage(contentsOfFile: $0.path) }
		if let appIcon {
			let iconView = UIImageView(image: appIcon)
			iconView.translatesAutoresizingMaskIntoConstraints = false
			iconView.contentMode = .scaleAspectFill
			iconWrap.addSubview(iconView)
			NSLayoutConstraint.activate([
				iconView.topAnchor.constraint(equalTo: iconWrap.topAnchor),
				iconView.bottomAnchor.constraint(equalTo: iconWrap.bottomAnchor),
				iconView.leadingAnchor.constraint(equalTo: iconWrap.leadingAnchor),
				iconView.trailingAnchor.constraint(equalTo: iconWrap.trailingAnchor),
			])
		} else {
			iconWrap.backgroundColor = UIColor.tintColor.withAlphaComponent(0.14)
			let iconView = UIImageView(image: UIImage(systemName: "terminal.fill"))
			iconView.translatesAutoresizingMaskIntoConstraints = false
			iconView.tintColor = .tintColor
			iconView.contentMode = .scaleAspectFit
			iconWrap.addSubview(iconView)
			NSLayoutConstraint.activate([
				iconView.centerXAnchor.constraint(equalTo: iconWrap.centerXAnchor),
				iconView.centerYAnchor.constraint(equalTo: iconWrap.centerYAnchor),
				iconView.widthAnchor.constraint(equalToConstant: 40),
				iconView.heightAnchor.constraint(equalToConstant: 40),
			])
		}

		let heroRow = UIStackView(arrangedSubviews: [iconWrap, UIView()])
		heroRow.axis = .horizontal

		let titleLabel = UILabel()
		titleLabel.text = L10n.tr("Chào mừng đến với LiOS", "Welcome to LiOS")
		titleLabel.font = .systemFont(ofSize: 30, weight: .bold)
		titleLabel.numberOfLines = 0

		let subtitleLabel = UILabel()
		subtitleLabel.text = L10n.tr(
			"Môi trường Linux thực thụ chạy trực tiếp trên iPhone thông qua nhân unkernel (WebAssembly + JSPI) kết hợp giao diện terminal và hệ thống native.",
			"A real Linux environment running directly on iPhone powered by unkernel (WebAssembly + JSPI) with a native terminal and system bridge."
		)
		subtitleLabel.font = .systemFont(ofSize: 16, weight: .regular)
		subtitleLabel.textColor = .secondaryLabel
		subtitleLabel.numberOfLines = 0

		content.addArrangedSubview(heroRow)
		content.addArrangedSubview(titleLabel)
		content.addArrangedSubview(subtitleLabel)
		content.addArrangedSubview(makeFeatureCard(
			symbol: "cpu",
			title: L10n.tr("Nhân Linux + MMU thật", "Real Linux Kernel + MMU"),
			detail: L10n.tr(
				"Chạy binary aarch64 nguyên bản (Alpine, Debian) trên WebKit JSPI.",
				"Run native aarch64 binaries (Alpine, Debian) on WebKit JSPI."
			)
		))
		content.addArrangedSubview(makeFeatureCard(
			symbol: "internaldrive",
			title: L10n.tr("Ổ đĩa & Mạng Native", "Native Disk & Networking"),
			detail: L10n.tr(
				"Dữ liệu lưu dạng sparse file trong sandbox, kết nối TCP/UDP/DNS qua Network.framework.",
				"Persistent sparse disk stored in the app sandbox with TCP/UDP/DNS over Network.framework."
			)
		))
		content.addArrangedSubview(makeFeatureCard(
			symbol: "menubar.dock.rectangle",
			title: L10n.tr("Terminal tối ưu cho iOS", "iOS-Optimized Terminal"),
			detail: L10n.tr(
				"Hỗ trợ phím esc, tab, ctrl-c, mũi tên, phóng to/thu nhỏ và sao chép/dán nhanh.",
				"Includes esc, tab, ctrl-c, arrow keys, pinch-to-zoom, and quick copy/paste."
			)
		))

		var nextCfg = UIButton.Configuration.filled()
		nextCfg.title = L10n.tr("Tiếp theo", "Continue")
		nextCfg.cornerStyle = .capsule
		nextCfg.buttonSize = .large
		let nextButton = UIButton(configuration: nextCfg)
		nextButton.translatesAutoresizingMaskIntoConstraints = false
		nextButton.addTarget(self, action: #selector(nextTapped), for: .touchUpInside)
		view.addSubview(nextButton)

		let safe = view.safeAreaLayoutGuide
		NSLayoutConstraint.activate([
			scroll.topAnchor.constraint(equalTo: safe.topAnchor),
			scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			scroll.bottomAnchor.constraint(equalTo: nextButton.topAnchor, constant: -16),

			content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 24),
			content.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 20),
			content.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -20),
			content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -20),
			content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -40),

			nextButton.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 20),
			nextButton.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -20),
			nextButton.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -16),
		])
	}

	private func makeFeatureCard(symbol: String, title: String, detail: String) -> UIView {
		let card = UIView()
		card.backgroundColor = .secondarySystemBackground
		card.layer.cornerRadius = 16
		card.layer.cornerCurve = .continuous

		let img = UIImageView(image: UIImage(systemName: symbol))
		img.tintColor = .tintColor
		img.contentMode = .scaleAspectFit
		img.translatesAutoresizingMaskIntoConstraints = false
		img.widthAnchor.constraint(equalToConstant: 26).isActive = true
		img.heightAnchor.constraint(equalToConstant: 26).isActive = true

		let t = UILabel()
		t.text = title
		t.font = .systemFont(ofSize: 16, weight: .semibold)
		t.numberOfLines = 0

		let d = UILabel()
		d.text = detail
		d.font = .systemFont(ofSize: 14, weight: .regular)
		d.textColor = .secondaryLabel
		d.numberOfLines = 0

		let textStack = UIStackView(arrangedSubviews: [t, d])
		textStack.axis = .vertical
		textStack.spacing = 4

		let row = UIStackView(arrangedSubviews: [img, textStack])
		row.axis = .horizontal
		row.alignment = .top
		row.spacing = 14
		row.translatesAutoresizingMaskIntoConstraints = false
		card.addSubview(row)

		NSLayoutConstraint.activate([
			row.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
			row.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14),
			row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
			row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
		])
		return card
	}

	@objc private func nextTapped() {
		let vc = OnboardingSupportViewController(settings: settings)
		vc.onFinish = onFinish
		navigationController?.pushViewController(vc, animated: true)
	}
}

// MARK: - Screen 2: Device & iOS Support Check

final class OnboardingSupportViewController: UIViewController {
	private let settings: SettingsStore
	var onFinish: (() -> Void)?

	private let badgeLabel = UILabel()
	private let statusTitleLabel = UILabel()
	private let statusDetailLabel = UILabel()
	private let statusCard = UIView()
	private var probeWebView: WKWebView?

	init(settings: SettingsStore) {
		self.settings = settings
		super.init(nibName: nil, bundle: nil)
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError() }

	override func viewDidLoad() {
		super.viewDidLoad()
		view.backgroundColor = .systemBackground
		buildUI()
	}

	private func buildUI() {
		view.subviews.forEach { $0.removeFromSuperview() }
		title = L10n.tr("Kiểm tra thiết bị", "Device Check")
		navigationItem.rightBarButtonItem = makeLanguageMenuButton { [weak self] in self?.buildUI() }

		let stack = UIStackView()
		stack.axis = .vertical
		stack.spacing = 18
		stack.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(stack)

		let header = UILabel()
		header.text = L10n.tr("Phiên bản iOS & JSPI", "iOS Version & JSPI")
		header.font = .systemFont(ofSize: 28, weight: .bold)
		header.numberOfLines = 0

		let desc = UILabel()
		desc.text = L10n.tr(
			"unkernel yêu cầu WebKit hỗ trợ WebAssembly JSPI (WebAssembly.Suspending) để chạy nhân Linux.",
			"unkernel requires WebKit with WebAssembly JSPI (WebAssembly.Suspending) support to run the Linux kernel."
		)
		desc.font = .systemFont(ofSize: 15)
		desc.textColor = .secondaryLabel
		desc.numberOfLines = 0

		let osVer = UIDevice.current.systemVersion
		let deviceModel = UIDevice.current.model
		let infoCard = makeInfoCard(device: deviceModel, iosVersion: osVer)

		statusCard.backgroundColor = .secondarySystemBackground
		statusCard.layer.cornerRadius = 16
		statusCard.layer.cornerCurve = .continuous
		badgeLabel.font = .systemFont(ofSize: 13, weight: .bold)
		statusTitleLabel.font = .systemFont(ofSize: 18, weight: .semibold)
		statusTitleLabel.numberOfLines = 0
		statusDetailLabel.font = .systemFont(ofSize: 14)
		statusDetailLabel.textColor = .secondaryLabel
		statusDetailLabel.numberOfLines = 0

		let sStack = UIStackView(arrangedSubviews: [badgeLabel, statusTitleLabel, statusDetailLabel])
		sStack.axis = .vertical
		sStack.spacing = 8
		sStack.translatesAutoresizingMaskIntoConstraints = false
		statusCard.addSubview(sStack)
		NSLayoutConstraint.activate([
			sStack.topAnchor.constraint(equalTo: statusCard.topAnchor, constant: 16),
			sStack.bottomAnchor.constraint(equalTo: statusCard.bottomAnchor, constant: -16),
			sStack.leadingAnchor.constraint(equalTo: statusCard.leadingAnchor, constant: 16),
			sStack.trailingAnchor.constraint(equalTo: statusCard.trailingAnchor, constant: -16),
		])

		stack.addArrangedSubview(header)
		stack.addArrangedSubview(desc)
		stack.addArrangedSubview(infoCard)
		stack.addArrangedSubview(statusCard)

		var nextCfg = UIButton.Configuration.filled()
		nextCfg.title = L10n.tr("Tiếp theo", "Continue")
		nextCfg.cornerStyle = .capsule
		nextCfg.buttonSize = .large
		let nextButton = UIButton(configuration: nextCfg)
		nextButton.translatesAutoresizingMaskIntoConstraints = false
		nextButton.addTarget(self, action: #selector(nextTapped), for: .touchUpInside)
		view.addSubview(nextButton)

		let safe = view.safeAreaLayoutGuide
		NSLayoutConstraint.activate([
			stack.topAnchor.constraint(equalTo: safe.topAnchor, constant: 24),
			stack.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 20),
			stack.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -20),

			nextButton.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 20),
			nextButton.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -20),
			nextButton.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -16),
		])

		applyInitialCompatibility()
		probeWebKitJSPI()
	}

	private func makeInfoCard(device: String, iosVersion: String) -> UIView {
		let card = UIView()
		card.backgroundColor = .secondarySystemBackground
		card.layer.cornerRadius = 16
		card.layer.cornerCurve = .continuous

		let l1 = UILabel()
		l1.text = L10n.tr("Thiết bị: \(device)", "Device: \(device)")
		l1.font = .systemFont(ofSize: 15, weight: .medium)

		let l2 = UILabel()
		l2.text = L10n.tr("Phiên bản hiện tại: iOS \(iosVersion)", "Current version: iOS \(iosVersion)")
		l2.font = .monospacedDigitSystemFont(ofSize: 16, weight: .semibold)

		let v = UIStackView(arrangedSubviews: [l1, l2])
		v.axis = .vertical
		v.spacing = 6
		v.translatesAutoresizingMaskIntoConstraints = false
		card.addSubview(v)
		NSLayoutConstraint.activate([
			v.topAnchor.constraint(equalTo: card.topAnchor, constant: 16),
			v.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16),
			v.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
			v.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
		])
		return card
	}

	private func applyInitialCompatibility() {
		badgeLabel.text = L10n.tr("ĐANG KIỂM TRA WEBKIT...", "CHECKING WEBKIT...")
		badgeLabel.textColor = .secondaryLabel
		statusTitleLabel.text = L10n.tr("Đang kiểm tra WebAssembly JSPI", "Checking WebAssembly JSPI")
		statusDetailLabel.text = L10n.tr("Vui lòng chờ trong giây lát.", "Please wait a moment.")
	}

	private func probeWebKitJSPI() {
		let wv = WKWebView(frame: .zero)
		self.probeWebView = wv
		wv.evaluateJavaScript("typeof WebAssembly === 'object' && typeof WebAssembly.Suspending === 'function'") { [weak self] result, _ in
			guard let self else { return }
			let hasJSPI = (result as? Bool) == true
			let ver = ProcessInfo.processInfo.operatingSystemVersion
			self.probeWebView = nil

			if hasJSPI {
				self.badgeLabel.text = L10n.tr("ĐƯỢC HỖ TRỢ ĐẦY ĐỦ", "FULLY SUPPORTED")
				self.badgeLabel.textColor = .systemGreen
				self.statusTitleLabel.text = L10n.tr("Thiết bị tương thích với LiOS & unkernel", "Compatible with LiOS & unkernel")
				self.statusDetailLabel.text = L10n.tr(
					"WebKit trên iOS \(UIDevice.current.systemVersion) đã hỗ trợ WebAssembly.Suspending (JSPI). Bạn có thể boot đầy đủ Alpine, Debian và base shell.",
					"WebKit on iOS \(UIDevice.current.systemVersion) supports WebAssembly.Suspending (JSPI). You can boot Alpine, Debian, and the base shell."
				)
			} else if ver.majorVersion >= 26 {
				self.badgeLabel.text = L10n.tr("HỖ TRỢ HẠN CHẾ", "LIMITED SUPPORT")
				self.badgeLabel.textColor = .systemOrange
				self.statusTitleLabel.text = L10n.tr("Chưa phát hiện JSPI trên WebKit hiện tại", "JSPI not detected in current WebKit")
				self.statusDetailLabel.text = L10n.tr(
					"iOS \(UIDevice.current.systemVersion) chưa bật WebAssembly.Suspending. Bạn vẫn có thể tiếp tục cài đặt, nhưng kernel có thể báo thiếu JSPI khi khởi động.",
					"iOS \(UIDevice.current.systemVersion) does not have WebAssembly.Suspending enabled. You can still continue, though the kernel may report missing JSPI on boot."
				)
			} else {
				self.badgeLabel.text = L10n.tr("KHÔNG HỖ TRỢ", "UNSUPPORTED")
				self.badgeLabel.textColor = .systemRed
				self.statusTitleLabel.text = L10n.tr("Phiên bản iOS quá cũ cho unkernel", "iOS version too old for unkernel")
				self.statusDetailLabel.text = L10n.tr(
					"Thiết bị đang chạy iOS \(UIDevice.current.systemVersion) không có WebAssembly JSPI (cần iOS 26.4+ / iOS 27).",
					"This device is running iOS \(UIDevice.current.systemVersion) without WebAssembly JSPI (requires iOS 26.4+ / iOS 27)."
				)
			}
		}
	}

	@objc private func nextTapped() {
		let vc = OnboardingUserSetupViewController(settings: settings)
		vc.onFinish = onFinish
		navigationController?.pushViewController(vc, animated: true)
	}
}

// MARK: - Screen 3: Setup user & Distro

private final class DistroCardView: UIControl {
	private let titleLabel = UILabel()
	private let svgWebView = WKWebView(frame: .zero)

	var isPicked: Bool = false {
		didSet { updateAppearance() }
	}

	init(title: String, svg: String) {
		super.init(frame: .zero)
		layer.cornerRadius = 16
		layer.cornerCurve = .continuous
		layer.borderWidth = 2

		svgWebView.translatesAutoresizingMaskIntoConstraints = false
		svgWebView.isOpaque = false
		svgWebView.backgroundColor = .clear
		svgWebView.scrollView.backgroundColor = .clear
		svgWebView.scrollView.isScrollEnabled = false
		svgWebView.isUserInteractionEnabled = false

		let html = """
		<!doctype html><html><head><meta name='viewport' content='width=device-width,initial-scale=1'>
		<style>
		:root { color-scheme: light dark; color: #241F31; }
		@media (prefers-color-scheme: dark) { :root { color: #e5e5ea; } }
		html,body{margin:0;padding:0;background:transparent;width:100%;height:100%;display:flex;align-items:center;justify-content:center;overflow:hidden}
		svg{width:100%;height:100%;display:block}
		</style></head><body>\(svg)</body></html>
		"""
		svgWebView.loadHTMLString(html, baseURL: nil)

		titleLabel.text = title
		titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
		titleLabel.textAlignment = .center
		titleLabel.translatesAutoresizingMaskIntoConstraints = false

		let stack = UIStackView(arrangedSubviews: [svgWebView, titleLabel])
		stack.axis = .vertical
		stack.alignment = .center
		stack.spacing = 8
		stack.isUserInteractionEnabled = false
		stack.translatesAutoresizingMaskIntoConstraints = false
		addSubview(stack)

		NSLayoutConstraint.activate([
			svgWebView.widthAnchor.constraint(equalToConstant: 40),
			svgWebView.heightAnchor.constraint(equalToConstant: 40),
			stack.topAnchor.constraint(equalTo: topAnchor, constant: 12),
			stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
			stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
			stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
		])
		updateAppearance()
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError() }

	override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
		super.traitCollectionDidChange(previousTraitCollection)
		updateAppearance()
	}

	private func updateAppearance() {
		if isPicked {
			backgroundColor = UIColor.tintColor.withAlphaComponent(0.14)
			layer.borderColor = UIColor.tintColor.cgColor
			titleLabel.textColor = .tintColor
		} else {
			backgroundColor = .secondarySystemBackground
			layer.borderColor = UIColor.separator.withAlphaComponent(0.25).cgColor
			titleLabel.textColor = .label
		}
	}
}

final class OnboardingUserSetupViewController: UIViewController {
	private let settings: SettingsStore
	var onFinish: (() -> Void)?

	private let scroll = UIScrollView()
	private var distroCards: [DistroCardView] = []
	private var selectedDistroIndex = 0
	private let usernameField = UITextField()
	private let passwordField = UITextField()
	private let eyeButton = UIButton(type: .system)
	private let progressView = UIProgressView(progressViewStyle: .default)
	private let progressLabel = UILabel()
	private let finishButton = UIButton(type: .system)
	private var isDownloading = false

	init(settings: SettingsStore) {
		self.settings = settings
		super.init(nibName: nil, bundle: nil)
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError() }

	override func viewDidLoad() {
		super.viewDidLoad()
		view.backgroundColor = .systemBackground
		NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillChange(_:)), name: UIResponder.keyboardWillShowNotification, object: nil)
		NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillChange(_:)), name: UIResponder.keyboardWillHideNotification, object: nil)
		buildUI()
	}

	private func buildUI() {
		let savedUser = usernameField.text
		let savedPass = passwordField.text
		view.subviews.forEach { $0.removeFromSuperview() }
		scroll.subviews.forEach { $0.removeFromSuperview() }
		usernameField.text = savedUser
		passwordField.text = savedPass
		title = L10n.tr("Thiết lập người dùng", "User Setup")
		navigationItem.rightBarButtonItem = makeLanguageMenuButton { [weak self] in self?.buildUI() }

		scroll.translatesAutoresizingMaskIntoConstraints = false
		scroll.keyboardDismissMode = .onDrag
		view.addSubview(scroll)

		let tap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
		tap.cancelsTouchesInView = false
		view.addGestureRecognizer(tap)

		let stack = UIStackView()
		stack.axis = .vertical
		stack.spacing = 18
		stack.translatesAutoresizingMaskIntoConstraints = false
		scroll.addSubview(stack)

		let header = UILabel()
		header.text = L10n.tr("Tài khoản & Distro", "Account & Distro")
		header.font = .systemFont(ofSize: 28, weight: .bold)

		let distroLabel = UILabel()
		distroLabel.text = L10n.tr("Hệ điều hành khách (Distro)", "Guest OS (Distro)")
		distroLabel.font = .systemFont(ofSize: 15, weight: .semibold)

		let alpineCard = DistroCardView(title: "Alpine", svg: DistroSVGs.alpine)
		let debianCard = DistroCardView(title: "Debian", svg: DistroSVGs.debian)
		let baseCard = DistroCardView(title: L10n.tr("Base shell", "Base"), svg: DistroSVGs.base)
		distroCards = [alpineCard, debianCard, baseCard]
		for (idx, card) in distroCards.enumerated() {
			card.tag = idx
			card.isPicked = (idx == selectedDistroIndex)
			card.addTarget(self, action: #selector(distroTapped(_:)), for: .touchUpInside)
		}
		let distroRow = UIStackView(arrangedSubviews: distroCards)
		distroRow.axis = .horizontal
		distroRow.distribution = .fillEqually
		distroRow.spacing = 10

		let userLabel = UILabel()
		userLabel.text = L10n.tr("Thông tin đăng nhập", "Login Credentials")
		userLabel.font = .systemFont(ofSize: 15, weight: .semibold)

		let accessory = UIToolbar()
		accessory.sizeToFit()
		accessory.items = [
			UIBarButtonItem(systemItem: .flexibleSpace),
			UIBarButtonItem(title: L10n.tr("Xong", "Done"), style: .done, target: self, action: #selector(dismissKeyboard)),
		]

		styleInputField(
			usernameField,
			symbol: "person.fill",
			placeholder: L10n.tr("Tài khoản (vd: user)", "Username (e.g. user)")
		)
		usernameField.autocapitalizationType = .none
		usernameField.autocorrectionType = .no
		usernameField.returnKeyType = .next
		usernameField.delegate = self
		usernameField.inputAccessoryView = accessory

		styleInputField(
			passwordField,
			symbol: "lock.fill",
			placeholder: L10n.tr("Mật khẩu", "Password")
		)
		passwordField.isSecureTextEntry = true
		passwordField.returnKeyType = .done
		passwordField.delegate = self
		passwordField.inputAccessoryView = accessory

		var eyeCfg = UIButton.Configuration.plain()
		eyeCfg.image = UIImage(systemName: "eye")
		eyeCfg.baseForegroundColor = .secondaryLabel
		eyeCfg.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 12)
		eyeButton.configuration = eyeCfg
		eyeButton.frame = CGRect(x: 0, y: 0, width: 42, height: 48)
		eyeButton.addTarget(self, action: #selector(togglePasswordVisibility), for: .touchUpInside)
		passwordField.rightView = eyeButton
		passwordField.rightViewMode = .always

		var finishCfg = UIButton.Configuration.filled()
		finishCfg.title = L10n.tr("Hoàn tất", "Finish")
		finishCfg.cornerStyle = .capsule
		finishCfg.buttonSize = .large
		finishButton.configuration = finishCfg
		finishButton.addTarget(self, action: #selector(finishTapped), for: .touchUpInside)

		stack.addArrangedSubview(header)
		stack.addArrangedSubview(distroLabel)
		stack.addArrangedSubview(distroRow)
		stack.addArrangedSubview(userLabel)
		progressView.isHidden = true
		progressLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
		progressLabel.textColor = .secondaryLabel
		progressLabel.textAlignment = .center
		progressLabel.numberOfLines = 0
		progressLabel.isHidden = true

		stack.addArrangedSubview(usernameField)
		stack.addArrangedSubview(passwordField)
		stack.addArrangedSubview(progressView)
		stack.addArrangedSubview(progressLabel)
		stack.addArrangedSubview(finishButton)

		let safe = view.safeAreaLayoutGuide
		NSLayoutConstraint.activate([
			scroll.topAnchor.constraint(equalTo: safe.topAnchor),
			scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			scroll.bottomAnchor.constraint(equalTo: safe.bottomAnchor),

			stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 24),
			stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 20),
			stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -20),
			stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
			stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -40),
		])

	}

	private func styleInputField(_ field: UITextField, symbol: String, placeholder: String) {
		field.borderStyle = .none
		field.backgroundColor = .secondarySystemBackground
		field.font = .systemFont(ofSize: 16)
		field.layer.cornerRadius = 14
		field.layer.cornerCurve = .continuous
		field.layer.borderWidth = 1.2
		field.layer.borderColor = UIColor.separator.withAlphaComponent(0.35).cgColor
		field.attributedPlaceholder = NSAttributedString(
			string: placeholder,
			attributes: [.foregroundColor: UIColor.secondaryLabel]
		)
		field.heightAnchor.constraint(equalToConstant: 50).isActive = true

		let iconWrap = UIView(frame: CGRect(x: 0, y: 0, width: 42, height: 50))
		let icon = UIImageView(image: UIImage(systemName: symbol))
		icon.tintColor = .secondaryLabel
		icon.contentMode = .scaleAspectFit
		icon.frame = CGRect(x: 14, y: 15, width: 18, height: 20)
		iconWrap.addSubview(icon)
		field.leftView = iconWrap
		field.leftViewMode = .always
	}

	@objc private func distroTapped(_ sender: DistroCardView) {
		guard !isDownloading else { return }
		selectedDistroIndex = sender.tag
		for (idx, card) in distroCards.enumerated() {
			card.isPicked = (idx == selectedDistroIndex)
		}
	}

	@objc private func togglePasswordVisibility() {
		passwordField.isSecureTextEntry.toggle()
		let iconName = passwordField.isSecureTextEntry ? "eye" : "eye.slash"
		var cfg = eyeButton.configuration
		cfg?.image = UIImage(systemName: iconName)
		eyeButton.configuration = cfg
	}

	@objc private func dismissKeyboard() {
		view.endEditing(true)
	}

	@objc private func keyboardWillChange(_ note: Notification) {
		guard let userInfo = note.userInfo,
			  let frame = userInfo[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
		let isHiding = (note.name == UIResponder.keyboardWillHideNotification)
		let bottom = isHiding ? 0 : max(0, frame.height - view.safeAreaInsets.bottom + 12)
		scroll.contentInset.bottom = bottom
		scroll.verticalScrollIndicatorInsets.bottom = bottom
	}

	@objc private func finishTapped() {
		guard !isDownloading else { return }
		dismissKeyboard()
		let u = usernameField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
		let p = passwordField.text ?? ""
		guard !u.isEmpty, !p.isEmpty else {
			let a = UIAlertController(
				title: L10n.tr("Thiếu thông tin", "Missing Information"),
				message: L10n.tr("Nhập tài khoản và mật khẩu.", "Please enter both username and password."),
				preferredStyle: .alert
			)
			a.addAction(UIAlertAction(title: "OK", style: .default))
			present(a, animated: true)
			return
		}
		let validUser = u.range(of: "^[a-z_][a-z0-9_-]*$", options: .regularExpression) != nil
		guard validUser else {
			let a = UIAlertController(
				title: L10n.tr("Tên user không hợp lệ", "Invalid Username"),
				message: L10n.tr(
					"Chỉ dùng chữ thường, số, _ hoặc - và bắt đầu bằng chữ thường.",
					"Use lowercase letters, digits, _ or -, starting with a lowercase letter."
				),
				preferredStyle: .alert
			)
			a.addAction(UIAlertAction(title: "OK", style: .default))
			present(a, animated: true)
			return
		}

		let distroName: String?
		switch selectedDistroIndex {
		case 0: distroName = "alpine"
		case 1: distroName = "debian"
		default: distroName = nil
		}

		let msg: String
		if let d = distroName {
			let exists = FileManager.default.fileExists(atPath: settings.distrosURL.appendingPathComponent("\(d).erofs").path)
			msg = exists
				? L10n.tr(
					"Dùng \(d).erofs đã có và thiết lập đăng nhập tự động bằng user '\(u)'?",
					"Use existing \(d).erofs and auto-login as '\(u)'?"
				)
				: L10n.tr(
					"Tải xuống rootfs \(d).erofs về máy và thiết lập đăng nhập tự động bằng user '\(u)'?",
					"Download \(d).erofs rootfs and auto-login as '\(u)'?"
				)
		} else {
			msg = L10n.tr(
				"Tiếp tục với Base shell (không tải distro)?",
				"Continue with Base shell (no distro download)?"
			)
		}

		let confirm = UIAlertController(
			title: L10n.tr("Xác nhận thiết lập", "Confirm Setup"),
			message: msg,
			preferredStyle: .alert
		)
		confirm.addAction(UIAlertAction(title: L10n.tr("Không", "Cancel"), style: .cancel))
		confirm.addAction(UIAlertAction(title: L10n.tr("Có", "Confirm"), style: .default) { [weak self] _ in
			self?.performSetup(distroName: distroName, user: u, pass: p)
		})
		present(confirm, animated: true)
	}

	private func performSetup(distroName: String?, user: String, pass: String) {
		guard let d = distroName else {
			settings.accountUser = user
			settings.accountPass = pass
			settings.distro = nil
			settings.onboardingDone = true
			onFinish?()
			return
		}

		let targetFile = settings.distrosURL.appendingPathComponent("\(d).erofs")
		if FileManager.default.fileExists(atPath: targetFile.path) {
			settings.accountUser = user
			settings.accountPass = pass
			settings.distro = "\(d).erofs"
			settings.onboardingDone = true
			onFinish?()
			return
		}

		isDownloading = true
		finishButton.isEnabled = false
		distroCards.forEach { $0.isEnabled = false }
		progressView.isHidden = false
		progressView.progress = 0
		progressLabel.isHidden = false
		progressLabel.text = L10n.tr("Đang tải \(d).erofs... 0%", "Downloading \(d).erofs... 0%")

		Task { @MainActor in
			do {
				try await DistroDownloader.download(d, into: settings.distrosURL) { fraction in
					Task { @MainActor in
						self.progressView.progress = Float(fraction)
						self.progressLabel.text = L10n.tr(
							"Đang tải \(d).erofs... \(Int(fraction * 100))%",
							"Downloading \(d).erofs... \(Int(fraction * 100))%"
						)
					}
				}
				self.settings.accountUser = user
				self.settings.accountPass = pass
				self.settings.distro = "\(d).erofs"
				self.settings.onboardingDone = true
				self.onFinish?()
			} catch {
				self.isDownloading = false
				self.finishButton.isEnabled = true
				self.distroCards.forEach { $0.isEnabled = true }
				self.progressView.isHidden = true
				self.progressLabel.isHidden = true
				let errAlert = UIAlertController(
					title: L10n.tr("Tải thất bại", "Download Failed"),
					message: error.localizedDescription,
					preferredStyle: .alert
				)
				errAlert.addAction(UIAlertAction(title: "OK", style: .default))
				self.present(errAlert, animated: true)
			}
		}
	}
}

extension OnboardingUserSetupViewController: UITextFieldDelegate {
	func textFieldDidBeginEditing(_ textField: UITextField) {
		textField.layer.borderColor = view.tintColor.cgColor
		textField.layer.borderWidth = 1.8
	}

	func textFieldDidEndEditing(_ textField: UITextField) {
		textField.layer.borderColor = UIColor.separator.withAlphaComponent(0.35).cgColor
		textField.layer.borderWidth = 1.2
	}

	func textFieldShouldReturn(_ textField: UITextField) -> Bool {
		if textField === usernameField {
			passwordField.becomeFirstResponder()
		} else {
			textField.resignFirstResponder()
		}
		return true
	}
}
