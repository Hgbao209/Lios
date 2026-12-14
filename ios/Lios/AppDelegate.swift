// SPDX-License-Identifier: MIT
// Lios: no storyboard, no scene manifest in the plist — the app is one window
// with one screen, wired here.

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
		let shell = UINavigationController(rootViewController: RuntimeViewController(settings: settings))
		shell.navigationBar.prefersLargeTitles = false
		shell.isToolbarHidden = false

		let window = UIWindow(windowScene: windowScene)
		window.rootViewController = shell
		window.makeKeyAndVisible()
		self.window = window
	}
}
