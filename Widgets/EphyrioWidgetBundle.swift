import SwiftUI
import WidgetKit

@main
struct EphyrioWidgetBundle: WidgetBundle {
    var body: some Widget {
        EphyrioNowPlayingWidget()
        EphyrioLiveActivity()
    }
}
