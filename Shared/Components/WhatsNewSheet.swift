import SwiftUI
import JellyCore

struct WhatsNewFeature: Identifiable {
    let id: String
    let symbol: String
    let titleKey: String
    let detailKey: String
}

enum WhatsNewRelease {
    static let version = "1.0.4"

    static var features: [WhatsNewFeature] {
        #if os(iOS)
        [
            WhatsNewFeature(
                id: "playlists",
                symbol: "music.note.list",
                titleKey: "Full playlist editing",
                detailKey: "Reorder tracks, remove songs, rename and delete playlists directly in sync with Jellyfin."
            ),
            WhatsNewFeature(
                id: "downloads",
                symbol: "arrow.down.circle.fill",
                titleKey: "Smarter offline downloads",
                detailKey: "Choose download transcoding quality, save entire artists and track offline status at a glance."
            ),
            WhatsNewFeature(
                id: "audio",
                symbol: "speaker.wave.2.fill",
                titleKey: "ReplayGain & Sleep Timer",
                detailKey: "Normalize loudness across tracks or albums and pause playback automatically with a Sleep Timer."
            ),
            WhatsNewFeature(
                id: "widgets",
                symbol: "square.grid.2x2.fill",
                titleKey: "Widgets & Shortcuts",
                detailKey: "Control Now Playing from Home Screen widgets and automate Ephyrio with Apple Shortcuts."
            ),
            WhatsNewFeature(
                id: "remote",
                symbol: "hifispeaker.2.fill",
                titleKey: "Remote playback handoff",
                detailKey: "Transfer your queue and control playback on Apple TV and Mac from the Devices sheet."
            ),
            WhatsNewFeature(
                id: "accounts",
                symbol: "person.2.fill",
                titleKey: "Multiple accounts & library filter",
                detailKey: "Switch between Jellyfin accounts and filter Home, Library and Search to one music library."
            )
        ]
        #elseif os(macOS)
        [
            WhatsNewFeature(
                id: "downloads",
                symbol: "arrow.down.circle.fill",
                titleKey: "Native offline downloads",
                detailKey: "Download songs, albums, artists and playlists with selectable transcoding quality and offline badges."
            ),
            WhatsNewFeature(
                id: "playlists",
                symbol: "music.note.list",
                titleKey: "Full playlist editing",
                detailKey: "Drag to reorder tracks, remove songs, rename and delete playlists directly in sync with Jellyfin."
            ),
            WhatsNewFeature(
                id: "audio",
                symbol: "speaker.wave.2.fill",
                titleKey: "ReplayGain & Sleep Timer",
                detailKey: "Normalize loudness across tracks or albums and set a Sleep Timer right from the player."
            ),
            WhatsNewFeature(
                id: "remote",
                symbol: "hifispeaker.2.fill",
                titleKey: "Jellyfin remote receiver",
                detailKey: "Receive playback and queue handoff from Ephyrio on iPhone or any Jellyfin remote."
            ),
            WhatsNewFeature(
                id: "accounts",
                symbol: "person.2.fill",
                titleKey: "Multiple accounts & library filter",
                detailKey: "Switch between Jellyfin accounts and focus your workspace on a single music library."
            )
        ]
        #elseif os(tvOS)
        [
            WhatsNewFeature(
                id: "ambient",
                symbol: "sparkles.tv",
                titleKey: "Living Room Ambient mode",
                detailKey: "Full-screen artwork backdrops matched to album colors with synced lyrics on the big screen."
            ),
            WhatsNewFeature(
                id: "remote",
                symbol: "hifispeaker.2.fill",
                titleKey: "Remote playback handoff",
                detailKey: "Start listening on iPhone and transfer your queue directly to Apple TV."
            ),
            WhatsNewFeature(
                id: "audio",
                symbol: "speaker.wave.2.fill",
                titleKey: "ReplayGain & Sleep Timer",
                detailKey: "Normalize loudness across your library and set a Sleep Timer from Now Playing."
            ),
            WhatsNewFeature(
                id: "accounts",
                symbol: "person.2.fill",
                titleKey: "Multiple accounts & library filter",
                detailKey: "Switch Jellyfin accounts and filter browsing to a specific music library."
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
