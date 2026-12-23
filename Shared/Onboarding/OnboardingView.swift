import SwiftUI
import JellyCore
#if os(iOS)
import UIKit
#endif

#if os(tvOS)
private let logoSize: CGFloat = 160
#else
private let contentWidth: CGFloat = 480
private let logoSize: CGFloat = 96
#endif

struct OnboardingView: View {
    @State private var model: OnboardingModel
    private let auth: AuthService

    init(auth: AuthService,
         addressStore: ServerAddressStore = UserDefaultsServerAddressStore(),
         discovery: ServerDiscovery = ServerDiscovery(),
         activateOnSignIn: Bool = true,
         onAuthenticated: (@MainActor (UserSession) -> Void)? = nil) {
        self.auth = auth
        _model = State(initialValue: OnboardingModel(auth: auth, addressStore: addressStore,
                                                     discovery: discovery,
                                                     activateOnSignIn: activateOnSignIn,
                                                     onAuthenticated: onAuthenticated))
    }

    var body: some View {
        ZStack {
            Theme.ink.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 28) {
                    header
                    AppLanguagePicker()
                    HStack(spacing: 24) { SupportButton(); PrivacyPolicyButton() }
                        .font(.footnote)
                        .jellySecondaryButton()
                    if auth.sessionExpired {
                        Text(L10n.text("Your sign-in expired. Please sign in again."))
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(Theme.gold)
                            .multilineTextAlignment(.center)
                            .accessibilityIdentifier("onboarding.sessionExpired")
                    }
                    if model.server == nil {
                        ServerStep(model: model)
                    } else {
                        LoginStep(model: model)
                    }
                    if let error = model.error {
                        Text(L10n.onboardingError(error))
                            .font(.callout)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .accessibilityLabel(L10n.text("Error: \(L10n.onboardingError(error))"))
                    }
                }
                #if os(tvOS)
                .padding(.horizontal, 70)
                .padding(.vertical, 32)
                #else
                .padding()
                .frame(maxWidth: contentWidth)
                #endif
                .frame(maxWidth: .infinity)
            }
        }
        .animation(.default, value: model.server?.url)
    }

    private var header: some View {
        VStack(spacing: 12) {
            Image("LogoMark")
                .resizable()
                .scaledToFit()
                .frame(width: logoSize, height: logoSize)
                .clipShape(RoundedRectangle(cornerRadius: logoSize * 0.22, style: .continuous))
                .accessibilityHidden(true)
            Text("Ephyrio").font(.largeTitle.bold())
        }
        .padding(.top, 24)
    }
}

// MARK: - Step 1: server

private struct ServerStep: View {
    @Bindable var model: OnboardingModel

    private var canContinue: Bool {
        !model.serverAddress.trimmingCharacters(in: .whitespaces).isEmpty && !model.isBusy
    }

    var body: some View {
        VStack(spacing: 16) {
            Text(L10n.text("Connect to your Jellyfin server")).font(.title3.bold())
            #if os(tvOS)
            TVInputField(
                placeholder: L10n.text("jellyfin.example.com or 192.168.1.10:8096"),
                text: $model.serverAddress,
                keyboardType: .URL,
                returnKeyType: .go,
                accessibilityIdentifier: "onboarding.serverField",
                onSubmit: { Task { await model.connect() } }
            )
            #else
            TextField(L10n.text("Server address"), text: $model.serverAddress,
                      prompt: Text(L10n.text("jellyfin.example.com or 192.168.1.10:8096")))
                #if os(iOS)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .textFieldStyle(.roundedBorder)
                #endif
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit { Task { await model.connect() } }
                .accessibilityIdentifier("onboarding.serverField")
            #endif
            Text(L10n.text("Both http:// and https:// addresses work."))
                .font(.footnote)
                .foregroundStyle(Theme.muted)
            Button {
                Task { await model.connect() }
            } label: {
                Group {
                    if model.isBusy { ProgressView() } else { Text(L10n.text("Continue")) }
                }
                .frame(maxWidth: .infinity)
            }
            .jellyProminentButton()
            .disabled(!canContinue)
            .accessibilityIdentifier("onboarding.continue")
        }
    }
}

// MARK: - Step 2: login

private struct LoginStep: View {
    @Bindable var model: OnboardingModel

    private enum Mode { case password, quickConnect }
    @State private var mode: Mode

    init(model: OnboardingModel) {
        self.model = model
        #if os(tvOS)
        // Typing a password with the Siri Remote is painful: Quick Connect comes first when the server offers it.
        _mode = State(initialValue: model.quickConnectAvailable ? .quickConnect : .password)
        #else
        _mode = State(initialValue: .password)
        #endif
    }

    var body: some View {
        VStack(spacing: 20) {
            serverSummary
            switch mode {
            case .password: PasswordForm(model: model)
            case .quickConnect: QuickConnectPanel(model: model)
            }
            if model.quickConnectAvailable {
                Button(mode == .password ? L10n.text("Use Quick Connect") : L10n.text("Use username and password instead")) {
                    model.cancelQuickConnect()
                    mode = mode == .password ? .quickConnect : .password
                }
                .jellySecondaryButton()
                .accessibilityIdentifier("onboarding.toggleMode")
            }
        }
    }

    private var serverSummary: some View {
        let isSecure = model.server?.url.scheme == "https"
        return VStack(spacing: 6) {
            HStack {
                Image(systemName: isSecure ? "lock.fill" : "lock.open.fill")
                    .foregroundStyle(isSecure ? Theme.accent : Color.orange)
                    .accessibilityHidden(true)
                VStack(alignment: .leading) {
                    Text(model.server?.info.serverName ?? "").font(.headline)
                    Text("Jellyfin \(model.server?.info.version ?? "") · \(model.server?.url.host() ?? "")")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                }
                Spacer()
                Button(L10n.text("Change")) { model.changeServer() }
                    .jellySecondaryButton()
            }
            if !isSecure {
                Text(L10n.text("This connection is not encrypted (http). Your password and activity can be seen on the network."))
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
    }
}

private struct PasswordForm: View {
    @Bindable var model: OnboardingModel

    var body: some View {
        VStack(spacing: 14) {
            #if os(tvOS)
            TVInputField(
                placeholder: L10n.text("Username"),
                text: $model.username,
                textContentType: .username,
                returnKeyType: .next
            )
            TVInputField(
                placeholder: L10n.text("Password"),
                text: $model.password,
                isSecure: true,
                textContentType: .password,
                returnKeyType: .go,
                onSubmit: { Task { await model.signInWithPassword() } }
            )
            #else
            TextField(L10n.text("Username"), text: $model.username)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .textContentType(.username)
                .textFieldStyle(.roundedBorder)
                #endif
                .autocorrectionDisabled()
                .submitLabel(.next)
            SecureField(L10n.text("Password"), text: $model.password)
                #if os(iOS)
                .textContentType(.password)
                .textFieldStyle(.roundedBorder)
                #endif
                .submitLabel(.go)
                .onSubmit { Task { await model.signInWithPassword() } }
            #endif
            Button {
                Task { await model.signInWithPassword() }
            } label: {
                Group {
                    if model.isBusy { ProgressView() } else { Text(L10n.text("Sign in")) }
                }
                .frame(maxWidth: .infinity)
            }
            .jellyProminentButton()
            .disabled(model.isBusy)
        }
    }
}

private struct QuickConnectPanel: View {
    @Bindable var model: OnboardingModel

    var body: some View {
        VStack(spacing: 16) {
            switch model.quickConnect {
            case .idle:
                Button(L10n.text("Get a new code")) { model.startQuickConnect() }
                    .jellyProminentButton()
            case .starting:
                ProgressView(L10n.text("Requesting a code…"))
            case .waiting(let code):
                Text(L10n.text("Your code")).font(.footnote).foregroundStyle(Theme.muted)
                Text(Self.grouped(code))
                    .font(.system(size: 48, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.accent)
                    .accessibilityLabel(L10n.text("Quick Connect code: \(code.map(String.init).joined(separator: " "))"))
                Text(L10n.text("On a device where you're signed in to Jellyfin, open your user menu, choose Quick Connect and enter this code."))
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.muted)
                #if os(iOS)
                CopyCodeButton(code: code)
                    .id(code)   // a new code starts with a fresh "Copy" state
                #endif
                ProgressView(L10n.text("Waiting for approval…"))
                Button(L10n.text("Get a new code")) { model.startQuickConnect() }
                    .jellySecondaryButton()
                    .accessibilityIdentifier("onboarding.newCode")
            }
        }
        .task { if model.quickConnect == .idle { model.startQuickConnect() } }
        .onDisappear { model.cancelQuickConnect() }
    }

    /// "424242" → "424 242" for readability.
    private static func grouped(_ code: String) -> String {
        guard code.count == 6 else { return code }
        return code.prefix(3) + " " + code.suffix(3)
    }
}

#if os(iOS)
/// Copies the Quick Connect code so it can be pasted into Jellyfin on another app or, through Universal Clipboard, another device.
/// Not on tvOS: Apple TV has no pasteboard for apps.
private struct CopyCodeButton: View {
    let code: String
    @State private var copied = false

    var body: some View {
        Button {
            // The code is only valid for a few minutes, so let the clipboard entry expire with it.
            UIPasteboard.general.setItems(
                [["public.utf8-plain-text": code]],
                options: [.expirationDate: Date().addingTimeInterval(300)])
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(2))
                copied = false
            }
        } label: {
            Label(copied ? L10n.text("Copied") : L10n.text("Copy code"), systemImage: copied ? "checkmark" : "doc.on.doc")
        }
        .buttonStyle(.bordered)
        .sensoryFeedback(.success, trigger: copied) { _, new in new }
        .accessibilityHint(L10n.text("Copies the code to the clipboard"))
    }
}
#endif
