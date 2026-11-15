import SwiftUI

struct AppLanguagePicker: View {
    var body: some View {
        @Bindable var settings = AppLanguageSettings.shared
        Picker(L10n.text("Language"), selection: $settings.selection) {
            ForEach(AppLanguage.allCases) { language in
                Text(language == .system ? L10n.text("System language") : language.nativeName)
                    .tag(language)
            }
        }
        #if !os(tvOS)
        .pickerStyle(.menu)
        #endif
        .accessibilityIdentifier("settings.language")
    }
}

private struct AppLocale: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    func body(content: Content) -> some View {
        content.environment(\.locale, AppLanguageSettings.shared.locale)
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { AppLanguageSettings.shared.refreshSystemLanguage() }
            }
    }
}
extension View {
    func appLocale() -> some View { modifier(AppLocale()) }
}
