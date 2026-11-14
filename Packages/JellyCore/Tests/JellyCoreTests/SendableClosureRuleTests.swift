import Foundation
import Testing

/// Guards a rule that cost a real crash (P2.5): a closure handed to an Apple API and formed inside `@MainActor` code
/// is bound to the main actor; if the system then calls it from a background queue the Swift 6 runtime kills the app
/// (`_dispatch_assert_queue_fail`). Closures given to these APIs must therefore be marked `@Sendable`.
///
/// Plain-text scan, not a compiler: it only knows the APIs listed here. Add an API to `watched` when you start using
/// another one that calls back on its own queue.
enum SendableClosureRule {
    static let watched = [
        "getAllTasks {",                 // URLSession task reconciliation
        ".addTarget {",                 // MPRemoteCommand handlers
        "addObserver(forName:",         // NotificationCenter blocks
        "addPeriodicTimeObserver(",     // AVPlayer clock
        "MPMediaItemArtwork(boundsSize", // artwork image requests, made from the lock screen's queue
        "pathUpdateHandler =",          // NWPathMonitor
        "listImageRowHandler =",        // CarPlay cover selections
        ".handler =",                   // CarPlay list item selections
        "CPNowPlayingImageButton(",     // CarPlay Now Playing buttons
        "CPBarButton(",                 // CarPlay navigation actions
        "requestSiriAuthorization {",   // Siri permission completion
        "CPAlertAction(",               // CarPlay alert actions
        "registerDataRepresentation(forTypeIdentifier:", // NSItemProvider drag exports
    ]
    /// KVO: `.observe(\.something) { ... }`
    static let kvoMarker = ".observe(\\."

    /// The snippets (a few words of context) where a watched call has no `@Sendable` close behind it.
    static func violations(in source: String) -> [String] {
        var found: [String] = []
        let markers = watched + [kvoMarker]
        for marker in markers {
            var searchStart = source.startIndex
            while let range = source.range(of: marker, range: searchStart..<source.endIndex) {
                let window = source[range.upperBound...].prefix(260)
                // The closure's opening brace comes soon after the call; `@Sendable` must precede its parameters.
                if !window.contains("@Sendable") {
                    let line = source[..<range.lowerBound].components(separatedBy: "\n").count
                    found.append("line \(line): \(marker)")
                }
                searchStart = range.upperBound
            }
        }
        return found
    }
}

@Suite struct SendableClosureRuleTests {
    @Test func theScannerFlagsAMissingSendable() {
        let bad = """
        let token = command.addTarget { [weak self] _ in .success }
        let art = MPMediaItemArtwork(boundsSize: size) { _ in image }
        player.observe(\\.currentItem) { _, _ in }
        row.listImageRowHandler = { _, _, completion in completion() }
        INPreferences.requestSiriAuthorization { status in }
        provider.registerDataRepresentation(forTypeIdentifier: type, visibility: .ownProcess) { completion in nil }
        """
        #expect(SendableClosureRule.violations(in: bad).count == 6)
    }

    @Test func theScannerAcceptsSendableClosures() {
        let good = """
        let token = command.addTarget { @Sendable [weak self] _ in .success }
        let art = MPMediaItemArtwork(boundsSize: size) { @Sendable _ in image }
        row.listImageRowHandler = { @Sendable _, _, completion in completion() }
        INPreferences.requestSiriAuthorization { @Sendable status in }
        provider.registerDataRepresentation(forTypeIdentifier: type, visibility: .ownProcess) { @Sendable completion in nil }
        player.observe(\\.currentItem) { @Sendable [weak self] _, _ in }
        center.addObserver(
            forName: name, object: nil, queue: .main
        ) { @Sendable [weak self] note in }
        """
        #expect(SendableClosureRule.violations(in: good).isEmpty)
    }

    @Test func everySystemFacingClosureInTheAppAndInJellyCoreIsSendable() throws {
        // …/Packages/JellyCore/Tests/JellyCoreTests/<this file> → project root is five levels up.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let folders = [root.appendingPathComponent("Packages/JellyCore/Sources"), root.appendingPathComponent("Shared"),
                       root.appendingPathComponent("iOS"), root.appendingPathComponent("tvOS"), root.appendingPathComponent("macOS")]
        guard folders.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) else { return }   // sources not reachable here

        var problems: [String] = []
        var scanned = 0
        for folder in folders {
            let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?
                .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
            for file in files {
                scanned += 1
                let source = try String(contentsOf: file, encoding: .utf8)
                problems += SendableClosureRule.violations(in: source).map { "\(file.lastPathComponent) \($0)" }
            }
        }
        #expect(scanned > 10, "the scan should have found the source files")
        #expect(problems.isEmpty, "closures for Apple callbacks must be @Sendable: \(problems)")
    }
}
