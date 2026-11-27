import SwiftUI
import JellyCore
import Accessibility

struct NoticeBanner: View {
    let center: NoticeCenter
    var body: some View {
        if let notice = center.notice {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "exclamationmark.circle").foregroundStyle(Theme.gold).accessibilityHidden(true)
                Text(L10n.key(notice.message)).foregroundStyle(Theme.text).font(.callout).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if notice.canRetry {
                    Button(L10n.text("Retry")) { Task { await center.retry() } }
                        .jellySecondaryButton()
                        .accessibilityIdentifier("notice.retry")
                }
                Button { center.dismiss() } label: { Image(systemName: "xmark").frame(minWidth: 44, minHeight: 44) }
                    .jellySecondaryButton()
                    .accessibilityLabel(L10n.text("Dismiss message")).accessibilityIdentifier("notice.dismiss")
            }.padding(.horizontal, 16).padding(.vertical, 8).background(Theme.ink3)
                .accessibilityElement(children: .contain).accessibilityIdentifier("notice.banner")
                .task(id: notice.message) { AccessibilityNotification.Announcement(L10n.key(notice.message)).post() }
                .ephyrioTheme()
        }
    }
}

private struct ServiceNotices: ViewModifier {
    let environment: AppEnvironment
    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .top, spacing: 0) { NoticeBanner(center: environment.notices) }
            .onChange(of: environment.player.failureRevision) { _, _ in
                if environment.auth.session != nil, let error = environment.player.lastFailure {
                    environment.notices.report(error, id: "player")
                }
            }
            #if os(iOS)
            .onChange(of: environment.downloads.issue) { _, issue in
                if let issue { environment.notices.show(id: "download-storage", message: issue) }
            }
            #endif
            .onChange(of: environment.network.isConnected) { _, connected in
                guard environment.auth.session != nil else { return }
                if connected {
                    if environment.notices.notice?.id == "offline" { environment.notices.dismiss() }
                } else {
                    #if os(iOS)
                    environment.notices.show(id: "offline", message: L10n.text("You're offline. Your downloaded music is available in Downloads and CarPlay Home."))
                    #else
                    environment.notices.show(id: "offline", message: L10n.text("You're offline. Showing saved library information."))
                    #endif
                }
            }
    }
}
extension View {
    func serviceNotices(_ environment: AppEnvironment) -> some View { modifier(ServiceNotices(environment: environment)) }
}
