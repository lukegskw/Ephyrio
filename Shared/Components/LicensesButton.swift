import SwiftUI

struct LicensesButton: View {
    @State private var isPresented = false
    var body: some View {
        Button(L10n.text("Licenses")) { isPresented = true }
            .accessibilityIdentifier("licenses.open")
            .sheet(isPresented: $isPresented) {
                VStack(spacing: 16) {
                    Text(L10n.text("Third-party software")).font(.title2.bold())
                    ScrollView {
                        Text(Self.notices).font(.footnote)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            #if os(tvOS)
                            .focusable()
                            #else
                            .textSelection(.enabled)
                            #endif
                    }
                    Button(L10n.text("Done")) { isPresented = false }
                        .jellyProminentButton()
                }
                .padding(32)
                #if os(macOS)
                .frame(width: 640, height: 600)
                #endif
                .ephyrioTheme()
                #if os(tvOS)
                .onExitCommand { isPresented = false }
                #endif
            }
    }
    private static let notices: String = {
        guard let url = Bundle.main.url(forResource: "ThirdPartyNotices", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return text
    }()
}
