import SwiftUI

struct AppLanguagePicker: View {
    private var currentTitle: String {
        let selection = AppLanguageSettings.shared.selection
        return selection == .system ? L10n.text("System language") : selection.nativeName
    }

    var body: some View {
        #if os(tvOS)
        TVLanguagePicker()
        #elseif os(iOS)
        @Bindable var settings = AppLanguageSettings.shared
        HStack(spacing: 12) {
            Text(L10n.text("Language"))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
            Spacer(minLength: 8)
            Menu {
                Picker(L10n.text("Language"), selection: $settings.selection) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language == .system ? L10n.text("System language") : language.nativeName)
                            .tag(language)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(currentTitle)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                }
                .foregroundStyle(Theme.accent)
            }
            .layoutPriority(1)
            .accessibilityLabel("\(L10n.text("Language")), \(currentTitle)")
            .accessibilityIdentifier("settings.language")
        }
        #else
        @Bindable var settings = AppLanguageSettings.shared
        Picker(L10n.text("Language"), selection: $settings.selection) {
            ForEach(AppLanguage.allCases) { language in
                Text(language == .system ? L10n.text("System language") : language.nativeName)
                    .tag(language)
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("settings.language")
        #endif
    }
}

#if os(tvOS)
private struct TVLanguagePicker: View {
    @State private var isPresented = false

    private var currentTitle: String {
        let selection = AppLanguageSettings.shared.selection
        return selection == .system ? L10n.text("System language") : selection.nativeName
    }

    var body: some View {
        Button {
            isPresented = true
        } label: {
            HStack(spacing: 16) {
                Text(L10n.text("Language"))
                Spacer(minLength: 16)
                Text(currentTitle).opacity(0.85)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).opacity(0.7)
            }
        }
        .jellyRowButton()
        .accessibilityIdentifier("settings.language")
        .sheet(isPresented: $isPresented) {
            TVLanguageSheet { isPresented = false }
        }
    }
}

private struct TVLanguageSheet: View {
    let close: () -> Void

    var body: some View {
        @Bindable var settings = AppLanguageSettings.shared
        VStack(spacing: 28) {
            Text(L10n.text("Language")).font(.title2.bold())
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(AppLanguage.allCases) { language in
                        let selected = settings.selection == language
                        Button {
                            settings.selection = language
                            close()
                        } label: {
                            HStack {
                                Text(language == .system ? L10n.text("System language") : language.nativeName)
                                Spacer()
                                if selected {
                                    Image(systemName: "checkmark").fontWeight(.bold)
                                }
                            }
                        }
                        .jellyRowButton(isActive: selected)
                        .accessibilityIdentifier("settings.language.\(language.rawValue)")
                    }
                }
                .padding(.horizontal, 70)
                .padding(.vertical, 16)
            }
            Button(L10n.text("Done"), action: close)
                .jellySecondaryButton()
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ephyrioTheme()
        .onExitCommand(perform: close)
    }
}
#endif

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
