import AppKit
import Foundation
import Observation

enum ApplicationLanguage: String, CaseIterable, Identifiable {
    case system
    case english = "en"
    case simplifiedChinese = "zh-Hans"
    case traditionalChinese = "zh-Hant"
    case japanese = "ja"
    case korean = "ko"
    case german = "de"
    case french = "fr"
    case spanish = "es"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return String(localized: "settings.language.system")
        case .english: return "English"
        case .simplifiedChinese: return "简体中文"
        case .traditionalChinese: return "繁體中文"
        case .japanese: return "日本語"
        case .korean: return "한국어"
        case .german: return "Deutsch"
        case .french: return "Français"
        case .spanish: return "Español"
        }
    }
}

@MainActor
@Observable
final class ApplicationLanguageController {
    private static let appleLanguagesKey = "AppleLanguages"
    private let defaults: UserDefaults
    let initialLanguage: ApplicationLanguage
    private(set) var selectedLanguage: ApplicationLanguage

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let language = defaults.stringArray(forKey: Self.appleLanguagesKey)?
            .first.flatMap(ApplicationLanguage.init(rawValue:)) ?? .system
        initialLanguage = language
        selectedLanguage = language
    }

    func selectLanguage(_ language: ApplicationLanguage) {
        if language == .system {
            defaults.removeObject(forKey: Self.appleLanguagesKey)
        } else {
            defaults.set([language.rawValue], forKey: Self.appleLanguagesKey)
        }
        selectedLanguage = language
    }

    func relaunchApplication() {
        let bundleURL = Bundle.main.bundleURL
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: bundleURL, configuration: configuration) { _, error in
            if let error {
                AppLogger.shared.warning("Failed to relaunch Sesame: \(error.localizedDescription)")
                return
            }
            Task { @MainActor in
                NSApplication.shared.terminate(nil)
            }
        }
    }
}
