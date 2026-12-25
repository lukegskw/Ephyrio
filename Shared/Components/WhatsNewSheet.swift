import SwiftUI
import JellyCore

struct WhatsNewFeature: Identifiable {
    let id: String
    let symbol: String
    let titleKey: String
    let detailKey: String
}

enum WhatsNewRelease {
    static let version = "1.0.5"

    static var features: [WhatsNewFeature] {
        #if os(iOS) || os(macOS) || os(tvOS)
        [
            WhatsNewFeature(
                id: "stream-quality",
                symbol: "waveform",
                titleKey: "Live stream quality badge",
                detailKey: "See whether each song is playing lossless Direct Play, transcoded with bitrate, or offline right in the player."
            ),
            WhatsNewFeature(
                id: "equalizer",
                symbol: "slider.vertical.3",
                titleKey: "10-band equalizer",
                detailKey: "Fine-tune sound in real time with 10 frequency bands, preamp control and curated audio presets."
            ),
            WhatsNewFeature(
                id: "crossfade",
                symbol: "waveform.path.ecg",
                titleKey: "Crossfade",
                detailKey: "Smoothly blend the end of one track into the start of the next with configurable overlap."
            ),
            WhatsNewFeature(
                id: "startup-reliability",
                symbol: "bolt.fill",
                titleKey: "Faster, more reliable playback",
                detailKey: "Dramatically faster stream startup on remote Jellyfin servers and cleaner recovery from playback errors."
            )
        ]
        #else
        []
        #endif
    }
}

struct WhatsNewSheet: View {
    let version: String
    let features: [WhatsNewFeature]
    let onDismiss: () -> Void

    var body: some View {
        VStack(spacing: headerSpacing) {
            VStack(spacing: 8) {
                Text(L10n.text("What's New"))
                    .font(.largeTitle.bold())
                    .foregroundStyle(Theme.text)
                Text(L10n.text("Version \(version)"))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.accent)
            }
            .multilineTextAlignment(.center)
            .padding(.top, topPadding)

            ScrollView {
                VStack(alignment: .leading, spacing: rowSpacing) {
                    ForEach(features) { feature in
                        HStack(alignment: .top, spacing: 16) {
                            Image(systemName: feature.symbol)
                                .font(iconFont)
                                .foregroundStyle(Theme.accent)
                                .frame(width: iconSize, height: iconSize)
                                .background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .accessibilityHidden(true)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(L10n.key(feature.titleKey))
                                    .font(titleFont)
                                    .foregroundStyle(Theme.text)
                                Text(L10n.key(feature.detailKey))
                                    .font(detailFont)
                                    .foregroundStyle(Theme.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        #if os(tvOS)
                        .focusable()
                        #endif
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, 8)
            }

            Button(action: onDismiss) {
                Text(L10n.text("Continue"))
                    .frame(maxWidth: buttonMaxWidth)
            }
            .jellyProminentButton()
            .accessibilityIdentifier("whatsNew.continue")
            .padding(.horizontal, horizontalPadding)
            .padding(.bottom, bottomPadding)
        }
        #if os(macOS)
        .frame(width: 520, height: 580)
        #endif
        .background(Theme.ink.ignoresSafeArea())
        .ephyrioTheme()
        #if os(tvOS)
        .onExitCommand(perform: onDismiss)
        #endif
    }

    private var headerSpacing: CGFloat {
        #if os(tvOS)
        28
        #else
        20
        #endif
    }

    private var rowSpacing: CGFloat {
        #if os(tvOS)
        24
        #else
        18
        #endif
    }

    private var topPadding: CGFloat {
        #if os(tvOS)
        48
        #else
        28
        #endif
    }

    private var bottomPadding: CGFloat {
        #if os(tvOS)
        48
        #else
        24
        #endif
    }

    private var horizontalPadding: CGFloat {
        #if os(tvOS)
        80
        #else
        24
        #endif
    }

    private var iconSize: CGFloat {
        #if os(tvOS)
        56
        #else
        42
        #endif
    }

    private var iconFont: Font {
        #if os(tvOS)
        .title3.weight(.semibold)
        #else
        .headline
        #endif
    }

    private var titleFont: Font {
        #if os(tvOS)
        .headline
        #else
        .subheadline.weight(.semibold)
        #endif
    }

    private var detailFont: Font {
        #if os(tvOS)
        .callout
        #else
        .footnote
        #endif
    }

    private var buttonMaxWidth: CGFloat? {
        #if os(iOS)
        .infinity
        #else
        nil
        #endif
    }
}

struct WhatsNewButton: View {
    @State private var isPresented = false

    var body: some View {
        Button(L10n.text("What's New")) {
            isPresented = true
        }
        .accessibilityIdentifier("whatsNew.open")
        .sheet(isPresented: $isPresented) {
            WhatsNewSheet(
                version: WhatsNewRelease.version,
                features: WhatsNewRelease.features
            ) {
                isPresented = false
            }
        }
    }
}

extension View {
    func whatsNewPrompt(isSignedIn: Bool) -> some View {
        modifier(WhatsNewPromptModifier(isSignedIn: isSignedIn))
    }
}

private struct WhatsNewPromptModifier: ViewModifier {
    let isSignedIn: Bool

    @Environment(\.scenePhase) private var scenePhase
    @State private var policy = WhatsNewPolicy()
    @State private var isPresented = false
    @State private var pendingTask: Task<Void, Never>?

    private static var isAutomatedRun: Bool {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return true
        }
        return ProcessInfo.processInfo.arguments.contains { arg in
            arg.hasPrefix("--ui-testing") || arg == "--store-capture"
        }
    }

    private static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    func body(content: Content) -> some View {
        content
            .onAppear { scheduleIfEligible() }
            .onChange(of: isSignedIn) { _, _ in scheduleIfEligible() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    scheduleIfEligible()
                } else {
                    pendingTask?.cancel()
                    pendingTask = nil
                }
            }
            .onDisappear {
                pendingTask?.cancel()
                pendingTask = nil
            }
            .sheet(isPresented: $isPresented, onDismiss: markSeen) {
                WhatsNewSheet(
                    version: WhatsNewRelease.version,
                    features: WhatsNewRelease.features
                ) {
                    markSeen()
                    isPresented = false
                }
            }
    }

    private func scheduleIfEligible() {
        guard !Self.isAutomatedRun,
              isSignedIn,
              scenePhase == .active,
              !isPresented,
              pendingTask == nil,
              !WhatsNewRelease.features.isEmpty,
              policy.shouldPresent(currentVersion: Self.currentVersion, releaseVersion: WhatsNewRelease.version)
        else { return }

        pendingTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(800))
            defer { pendingTask = nil }
            guard !Task.isCancelled,
                  isSignedIn,
                  scenePhase == .active,
                  policy.shouldPresent(currentVersion: Self.currentVersion, releaseVersion: WhatsNewRelease.version)
            else { return }
            isPresented = true
        }
    }

    private func markSeen() {
        policy.markSeen(version: WhatsNewRelease.version)
    }
}
