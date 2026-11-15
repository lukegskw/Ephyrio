import SwiftUI
#if os(tvOS)
import CoreImage.CIFilterBuiltins
#endif

enum Support {
    static let url = URL(string: "https://lukegskw.github.io/vouchpass-frontend/support")!
}

/// A single external channel. No diagnostics, attachments or user information are collected by the app.
struct SupportButton: View {
    #if os(tvOS)
    @State private var showsSupport = false
    #endif
    var body: some View {
        #if os(tvOS)
        Button(L10n.text("Support")) { showsSupport = true }
            .accessibilityIdentifier("support.open")
            .sheet(isPresented: $showsSupport) { TVSupportView { showsSupport = false } }
        #else
        Link(L10n.text("Support"), destination: Support.url)
            .accessibilityIdentifier("support.open")
        #endif
    }
}

#if os(tvOS)
private struct TVSupportView: View {
    let close: () -> Void
    private static let qr: UIImage? = {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(Support.url.absoluteString.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage,
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: image)
    }()
    var body: some View {
        VStack(spacing: 28) {
            Text(L10n.text("Scan to open Support")).font(.title)
            if let image = Self.qr {
                Image(uiImage: image).interpolation(.none).resizable().scaledToFit()
                    .frame(width: 360, height: 360).padding(28).background(.white)
                    .accessibilityHidden(true)
            }
            Text(Support.url.absoluteString).font(.body).multilineTextAlignment(.center)
            Button(L10n.text("Done"), action: close)
        }
        .padding(60).frame(maxWidth: .infinity, maxHeight: .infinity).ephyrioTheme()
    }
}
#endif
