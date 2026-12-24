import Foundation
import Testing
import JellyCore
@testable import Ephyrio

@MainActor @Suite struct LocalizationTests {
    @Test func matchesSystemLanguagesAndFallsBackWithoutPersistingASystemResolution() {
        #expect(AppLanguage.resolve(preferred: ["de-CH"]) == .german)
        #expect(AppLanguage.resolve(preferred: ["pt_PT"]) == .portugueseBrazil)
        #expect(AppLanguage.resolve(preferred: ["es-MX"]) == .spanish)
        #expect(AppLanguage.resolve(preferred: ["ja-JP", "fr-CA"]) == .french)
        #expect(AppLanguage.resolve(preferred: ["ja-JP"]) == .english)
        var system = ["de-DE"]
        let settings = AppLanguageSettings(defaults: nil, preferred: { system })
        #expect(settings.selection == .system)
        #expect(settings.resolvedLanguage == .german)
        system = ["it-IT"]; settings.refreshSystemLanguage()
        #expect(settings.resolvedLanguage == .italian)
        settings.selection = .french
        system = ["en-US"]; settings.refreshSystemLanguage()
        #expect(settings.resolvedLanguage == .french)
    }

    @Test func explicitChoicePersistsAndSystemRestoresThePreferredLanguage() throws {
        let suite = "com.gigliodev.ephyrio.tests.language.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = AppLanguageSettings(defaults: defaults, preferred: { ["es-ES"] })
        first.selection = .portugueseBrazil
        let restored = AppLanguageSettings(defaults: defaults, preferred: { ["es-ES"] })
        #expect(restored.resolvedLanguage == .portugueseBrazil)
        restored.selection = .system
        #expect(restored.resolvedLanguage == .spanish)
        #expect(AppLanguageSettings(defaults: defaults, preferred: { ["en"] }).selection == .system)
    }

    @Test(arguments: [AppLanguage.english, .portugueseBrazil, .spanish, .german, .french, .italian])
    func actualCompiledResourcesContainTranslationsAndPluralRules(_ language: AppLanguage) throws {
        #expect(Bundle.main.path(forResource: language.rawValue, ofType: "lproj") != nil)
        let index = try #require(AppLanguage.allCases.firstIndex(of: language)) - 1
        let settings = ["Settings", "Ajustes", "Ajustes", "Einstellungen", "Réglages", "Impostazioni"]
        let singular = ["1 song", "1 música", "1 canción", "1 Titel", "1 morceau", "1 brano"]
        let plural = ["2 songs", "2 músicas", "2 canciones", "2 Titel", "2 morceaux", "2 brani"]
        #expect(L10n.text("Settings", language: language) == settings[index])
        #expect(L10n.text("\(1) songs", language: language) == singular[index])
        #expect(L10n.text("\(2) songs", language: language) == plural[index])
        #expect(L10n.text("\(0) songs", language: language).contains("0"))
        #expect(L10n.text("Play \("Alice In Chains")", language: language).contains("Alice In Chains"))
        #expect(!L10n.key(OnboardingError.wrongCredentials.message, language: language).isEmpty)
        if language != .english {
            #expect(L10n.key(OnboardingError.wrongCredentials.message, language: language) != OnboardingError.wrongCredentials.message)
            #expect(L10n.key(UserFacingError.message(LibraryError.unauthorized), language: language) != UserFacingError.message(LibraryError.unauthorized))
        }
        let info = try #require(Bundle.main.path(forResource: language.rawValue, ofType: "lproj").flatMap(Bundle.init(path:)))
        #expect(info.localizedString(forKey: "NSLocalNetworkUsageDescription", value: nil, table: "InfoPlist").contains("Ephyrio"))
    }

    @Test(arguments: [AppLanguage.english, .portugueseBrazil, .spanish, .german, .french, .italian])
    func infoPlistStringsNeverOverrideBundleNameWithLiteralKey(_ language: AppLanguage) throws {
        let info = try #require(Bundle.main.path(forResource: language.rawValue, ofType: "lproj").flatMap(Bundle.init(path:)))
        let stringsURL = try #require(info.url(forResource: "InfoPlist", withExtension: "strings"))
        let data = try Data(contentsOf: stringsURL)
        let entries = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
        #expect(entries["CFBundleDisplayName"] != "CFBundleDisplayName")
        #expect(entries["CFBundleName"] != "CFBundleName")
        if let displayName = Bundle.main.localizedInfoDictionary?["CFBundleDisplayName"] {
            #expect(displayName as? String == "Ephyrio")
        }
    }

    @Test func supportUsesExactlyTheOwnerSelectedExternalChannel() {
        #expect(Support.url.absoluteString == "https://lukegskw.github.io/Ephyrio/support.html")
        #expect(Support.url.query == nil && Support.url.fragment == nil)
        #expect(PrivacyPolicy.url.absoluteString == "https://lukegskw.github.io/Ephyrio/privacy.html")
        #expect(PrivacyPolicy.url.query == nil && PrivacyPolicy.url.fragment == nil)
    }
}
