// SPDX-License-Identifier: MIT
import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
	func application(_: UIApplication, didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
		true
	}

	func application(_: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options _: UIScene.ConnectionOptions) -> UISceneConfiguration {
		let configuration = UISceneConfiguration(name: "Default", sessionRole: connectingSceneSession.role)
		configuration.delegateClass = SceneDelegate.self
		return configuration
	}
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
	var window: UIWindow?

	func scene(_ scene: UIScene, willConnectTo _: UISceneSession, options _: UIScene.ConnectionOptions) {
		guard let windowScene = scene as? UIWindowScene else { return }
		let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
		let settings = SettingsStore(documents: documents)
		let root: UIViewController
		if settings.onboardingDone {
			root = UINavigationController(rootViewController: RuntimeViewController(settings: settings))
		} else {
			let onb = OnboardingViewController(settings: settings)
			let nav = UINavigationController(rootViewController: onb)
			onb.onFinish = { [weak nav] in
				let rt = RuntimeViewController(settings: settings)
				nav?.setViewControllers([rt], animated: true)
			}
			root = nav
		}
		let window = UIWindow(windowScene: windowScene)
		window.rootViewController = root
		window.makeKeyAndVisible()
		self.window = window
	}
}
