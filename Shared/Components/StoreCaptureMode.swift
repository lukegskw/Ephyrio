#if DEBUG
import Foundation

/// Opt-in local/silent captures of real views; never an App Review login or a Release demo mode.
enum StoreCaptureMode {
    static var isActive: Bool { ProcessInfo.processInfo.arguments.contains("--store-capture") }
    static var scene: String {
        let args = ProcessInfo.processInfo.arguments
        guard isActive, let index = args.firstIndex(of: "--store-scene"), args.indices.contains(index + 1) else { return "home" }
        return args[index + 1]
    }
    static func artwork(_ itemID: String) -> Data? {
        guard isActive else { return nil }
        let aliases = ["nova": "glass-tides", "parallels": "ember-hours", "mira": "fieldnotes", "okaro": "static-bloom"]
        let name = (aliases[itemID] ?? itemID) + ".png"
        let roots = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
            + [Bundle.main.resourceURL].compactMap { $0 }
        return roots.lazy.compactMap { try? Data(contentsOf: $0.appendingPathComponent("StoreCovers").appendingPathComponent(name)) }.first
    }
    static func audio(_ trackID: String) -> URL? {
        guard isActive, ["low-tide", "glass-tides", "harbor"].contains(trackID),
              let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let path = root.appendingPathComponent("StoreAudio").appendingPathComponent(trackID + (trackID == "low-tide" ? ".flac" : ".m4a"))
        return FileManager.default.fileExists(atPath: path.path) ? path : nil
    }
}
#endif
