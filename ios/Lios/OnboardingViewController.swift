// SPDX-License-Identifier: MIT
import UIKit

final class OnboardingViewController: UIViewController {
	private let settings: SettingsStore
	var onFinish: (() -> Void)?

	private let scroll = UIScrollView()
	private let stack = UIStackView()
	private let titleLabel = UILabel()
	private let bodyLabel = UILabel()
	private let supportLabel = UILabel()
	private let nextButton = UIButton(type: .system)
	private let distroButtons = UIStackView()
	private let usernameField = UITextField()
	private let passwordField = UITextField()
	private var selectedDistro: String?

	init(settings: SettingsStore) {
		self.settings = settings
		super.init(nibName: nil, bundle: nil)
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) { fatalError() }

	override func viewDidLoad() {
		super.viewDidLoad()
		view.backgroundColor = .systemBackground
		scroll.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(scroll)
		NSLayoutConstraint.activate([
			scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
			scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
			scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
			scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
		])
		stack.axis = .vertical
		stack.spacing = 16
		stack.translatesAutoresizingMaskIntoConstraints = false
		scroll.addSubview(stack)
		NSLayoutConstraint.activate([
			stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 24),
			stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 20),
			stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -20),
			stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
			stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -40),
		])

		titleLabel.text = "Lios"
		titleLabel.font = .systemFont(ofSize: 34, weight: .bold)
		bodyLabel.text = "Lios là app iOS native chạy kernel Linux (unkernel) trong WKWebView + JSPI. Mục đích: boot máy ảo Linux trong app, terminal, distro, disk, network. Hỗ trợ iOS 27.0 trở lên."
		bodyLabel.numberOfLines = 0
		supportLabel.text = "⚠️ Cần iOS 27.0+ để chạy đầy đủ (JSPI). Trên iOS 26 chỉ boot base shell, distro có thể fail."
		supportLabel.textColor = .systemRed
		supportLabel.numberOfLines = 0

		nextButton.setTitle("Tiếp theo", for: .normal)
		nextButton.addTarget(self, action: #selector(nextTapped), for: .touchUpInside)
		nextButton.isHidden = true

		distroButtons.axis = .vertical
		distroButtons.spacing = 8
		for name in ["alpine", "debian", "none (base shell)"] {
			let b = UIButton(type: .system)
			b.setTitle("Chọn: \(name)", for: .normal)
			b.addAction(UIAction { [weak self] _ in self?.selectDistro(name) }, for: .touchUpInside)
			distroButtons.addArrangedSubview(b)
		}

		usernameField.placeholder = "Tài khoản"
		usernameField.borderStyle = .roundedRect
		usernameField.autocapitalizationType = .none
		passwordField.placeholder = "Mật khẩu"
		passwordField.borderStyle = .roundedRect
		passwordField.isSecureTextEntry = true

		stack.addArrangedSubview(titleLabel)
		stack.addArrangedSubview(bodyLabel)
		stack.addArrangedSubview(supportLabel)
		stack.addArrangedSubview(UILabel())
		let dtitle = UILabel(); dtitle.text = "Chọn distro:"; dtitle.font = .boldSystemFont(ofSize: 17)
		stack.addArrangedSubview(dtitle)
		stack.addArrangedSubview(distroButtons)
		stack.addArrangedSubview(usernameField)
		stack.addArrangedSubview(passwordField)
		stack.addArrangedSubview(nextButton)
	}

	private func selectDistro(_ name: String) {
		selectedDistro = name
		nextButton.isHidden = false
	}

	@objc private func nextTapped() {
		let u = usernameField.text?.trimmingCharacters(in: .whitespaces) ?? ""
		let p = passwordField.text ?? ""
		guard !u.isEmpty, !p.isEmpty else {
			let a = UIAlertController(title: "Thiếu thông tin", message: "Nhập tài khoản và mật khẩu.", preferredStyle: .alert)
			a.addAction(UIAlertAction(title: "OK", style: .default))
			present(a, animated: true)
			return
		}
		settings.accountUser = u
		settings.accountPass = p
		if let d = selectedDistro, d != "none (base shell)" {
			settings.distro = "/distros/\(d).erofs"
		} else {
			settings.distro = nil
		}
		settings.onboardingDone = true
		onFinish?()
	}
}
