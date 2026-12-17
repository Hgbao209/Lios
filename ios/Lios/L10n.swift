// SPDX-License-Identifier: MIT
import Foundation

enum L10n {
	private static let key = "lios.language"

	/// "vi" | "en" (auto-detected from iOS on first launch)
	static var language: String {
		get {
			if let saved = UserDefaults.standard.string(forKey: key), saved == "vi" || saved == "en" {
				return saved
			}
			return Locale.preferredLanguages.first?.lowercased().hasPrefix("vi") == true ? "vi" : "en"
		}
		set {
			UserDefaults.standard.set(newValue, forKey: key)
		}
	}

	static var isVietnamese: Bool {
		language == "vi"
	}

	static var currentLanguageLabel: String {
		isVietnamese ? "Tiếng Việt" : "English"
	}

	static func tr(_ vi: String, _ en: String) -> String {
		isVietnamese ? vi : en
	}
}
