import SwiftUI
import JellyCore

/// P1.1 placeholder screen shared by iOS, tvOS and macOS.
struct HelloView: View {
    var body: some View {
        VStack(spacing: 12) {
            Text("Hello, JellyBeat")
                .font(.largeTitle.bold())
            Text("JellyCore \(JellyCoreInfo.version)")
                .foregroundStyle(.secondary)
        }
        .padding()
    }
}

#Preview {
    HelloView()
}
