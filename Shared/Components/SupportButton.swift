import SwiftUI
#if os(tvOS)
import CoreImage.CIFilterBuiltins
#endif

enum Support {
    static let url = URL(string: "https://lukegskw.github.io/vouchpass-frontend/support")!
}
enum PrivacyPolicy {
    static let url = URL(string: "https://lukegskw.github.io/vouchpass-frontend/privacy-ephyrio")!
}
enum AppStoreReview {
    static var writeReviewURL: URL {
        let id = (Bundle.main.object(forInfoDictionaryKey: "EphyrioAppStoreID") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = (id?.isEmpty == false ? id! : "6835109205")
        return URL(string: "https://apps.apple.com/app/id\(resolved)?action=write-review")!
    }
}

private enum PublicPage: CaseIterable, Hashable {
    case support, privacy, rateApp
    var url: URL {
        switch self {
        case .support: Support.url
        case .privacy: PrivacyPolicy.url
        case .rateApp: AppStoreReview.writeReviewURL
        }
    }
    var identifier: String {
        switch self {
        case .support: "support.open"
        case .privacy: "privacy.open"
        case .rateApp: "settings.rateApp"
        }
    }
    @MainActor var title: String {
        switch self {
        case .support: L10n.text("Support")
        case .privacy: L10n.text("Privacy Policy")
        case .rateApp: L10n.text("Rate on the App Store")
        }
    }
    @MainActor var scanTitle: String {
        switch self {
        case .support: L10n.text("Scan to open Support")
        case .privacy: L10n.text("Scan to open Privacy Policy")
        case .rateApp: L10n.text("Scan to rate Ephyrio")
        }
    }
}

/// External pages receive no diagnostics, attachments or user information from the app.
struct SupportButton: View {
    var body: some View { PublicPageButton(page: .support) }
}
struct PrivacyPolicyButton: View {
    var body: some View { PublicPageButton(page: .privacy) }
}
struct RateAppButton: View {
    var body: some View { PublicPageButton(page: .rateApp) }
}
private struct PublicPageButton: View {
    let page: PublicPage
    #if os(tvOS)
    @State private var isPresented = false
    #endif
    var body: some View {
        #if os(tvOS)
        Button(page.title) { isPresented = true }
            .accessibilityIdentifier(page.identifier)
            .sheet(isPresented: $isPresented) { TVPublicPageView(page: page) { isPresented = false } }
        #else
        Link(page.title, destination: page.url).accessibilityIdentifier(page.identifier)
        #endif
    }
}

#if os(tvOS)
private struct TVPublicPageView: View {
    let page: PublicPage
    let close: () -> Void
    private static let codes: [PublicPage: UIImage] = {
        let context = CIContext()
        var result: [PublicPage: UIImage] = [:]
        for page in PublicPage.allCases {
            let filter = CIFilter.qrCodeGenerator()
            filter.message = Data(page.url.absoluteString.utf8)
            filter.correctionLevel = "M"
            if let output = filter.outputImage, let image = context.createCGImage(output, from: output.extent) {
                result[page] = UIImage(cgImage: image)
            }
        }
        return result
    }()
    var body: some View {
        VStack(spacing: 28) {
            Text(page.scanTitle).font(.title)
            if let image = Self.codes[page] {
                Image(uiImage: image).interpolation(.none).resizable().scaledToFit()
                    .frame(width: 360, height: 360).padding(28).background(.white)
                    .accessibilityHidden(true)
            }
            Text(page.url.absoluteString).font(.body).multilineTextAlignment(.center)
            Button(L10n.text("Done"), action: close)
                .jellyProminentButton()
        }
        .padding(60).frame(maxWidth: .infinity, maxHeight: .infinity).ephyrioTheme()
        .onExitCommand(perform: close)
    }
}
#endif
