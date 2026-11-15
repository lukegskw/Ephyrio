import Foundation
import Observation
import JellyCore

/// Device preference; independent of the Jellyfin account and the playback lifetime.
enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system, english = "en", portugueseBrazil = "pt-BR", spanish = "es"
    case german = "de", french = "fr", italian = "it"
    var id: String { rawValue }
    var nativeName: String {
        switch self {
        case .system: "System language"
        case .english: "English"
        case .portugueseBrazil: "Português (Brasil)"
        case .spanish: "Español"
        case .german: "Deutsch"
        case .french: "Français"
        case .italian: "Italiano"
        }
    }

    static func resolve(preferred: [String]) -> AppLanguage {
        for identifier in preferred {
            let base = identifier.replacingOccurrences(of: "_", with: "-").lowercased().split(separator: "-").first
            if let match = allCases.first(where: { $0 != .system && $0.rawValue.lowercased().split(separator: "-").first == base }) {
                return match
            }
        }
        return .english
    }
}

@MainActor @Observable
final class AppLanguageSettings {
    static let shared: AppLanguageSettings = {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "--app-language"), args.indices.contains(index + 1),
           let language = AppLanguage(rawValue: args[index + 1]) {
            return AppLanguageSettings(defaults: nil, initial: language)
        }
        if let index = args.firstIndex(of: "--language-test-suite"), args.indices.contains(index + 1) {
            return AppLanguageSettings(defaults: UserDefaults(suiteName: args[index + 1]), preferred: { ["en"] })
        }
        if args.contains(where: { $0.hasPrefix("--ui-testing") }) || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return AppLanguageSettings(defaults: nil, initial: .english)
        }
        #endif
        return AppLanguageSettings()
    }()
    static let preferenceKey = "ephyrio.language"
    var selection: AppLanguage {
        didSet { defaults?.set(selection.rawValue, forKey: Self.preferenceKey) }
    }
    private(set) var systemLanguage: AppLanguage
    private let defaults: UserDefaults?
    private let preferred: () -> [String]
    var resolvedLanguage: AppLanguage { selection == .system ? systemLanguage : selection }
    var locale: Locale { Locale(identifier: resolvedLanguage.rawValue) }

    init(defaults: UserDefaults? = .standard, initial: AppLanguage? = nil,
         preferred: @escaping () -> [String] = { Locale.preferredLanguages }) {
        self.defaults = defaults
        self.preferred = preferred
        selection = initial ?? defaults?.string(forKey: Self.preferenceKey).flatMap(AppLanguage.init(rawValue:)) ?? .system
        systemLanguage = AppLanguage.resolve(preferred: preferred())
    }
    func refreshSystemLanguage() { systemLanguage = AppLanguage.resolve(preferred: preferred()) }
}

/// Explicit bundles also localize native CarPlay/AppKit strings when an in-app override is selected.
@MainActor enum L10n {
    private static var bundles: [AppLanguage: Bundle] = [:]
    private static func bundle(for language: AppLanguage) -> Bundle {
        if let cached = bundles[language] { return cached }
        let bundle = Bundle.main.path(forResource: language.rawValue, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
        bundles[language] = bundle
        return bundle
    }
    static func text(_ value: String.LocalizationValue, language: AppLanguage? = nil) -> String {
        let resolved = language ?? AppLanguageSettings.shared.resolvedLanguage
        return String(localized: value, bundle: bundle(for: resolved), locale: Locale(identifier: resolved.rawValue))
    }
    /// Only for app-owned keys, such as a Core error message. Never pass server music metadata here.
    static func key(_ value: String, language: AppLanguage? = nil) -> String {
        let resolved = language ?? AppLanguageSettings.shared.resolvedLanguage
        return bundle(for: resolved).localizedString(forKey: value, value: value, table: "Localizable")
    }
    static func onboardingError(_ error: OnboardingError) -> String {
        if case .serverError(let status) = error { return text("The server answered with an error (\(status)).") }
        return key(error.message)
    }
}
