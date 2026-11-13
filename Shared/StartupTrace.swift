#if DEBUG
import Foundation
import os

/// DEBUG only. Prints, and appends to `Caches/startup-trace.log` in the app's container, how many milliseconds after the
/// **process started** each step of the launch happened, and every animation frame that came more than 100 ms late.
///
/// It exists to find out what holds the launch animation back on the first launch after an installation (the owner saw
/// the launch picture frozen for about 14 seconds on a real iPhone): a large time at "App init" means the wait is before
/// any of our code runs (the system, dyld, a Debug build started from Xcode), a large gap after it means our own work on
/// the main thread. Run from Xcode and read the lines starting with `[startup]` in the console, or download the file
/// from Window > Devices and Simulators > the app > Download Container.
enum StartupTrace {
    private static let logger = Logger(subsystem: "com.gigliodev.jellybeat", category: "startup")
    private static let lock = NSLock()
    nonisolated(unsafe) private static var lastFrame: TimeInterval?
    nonisolated(unsafe) private static var rootBodySeen = false

    /// When the process started, from the kernel, in seconds since 1970; nil if it cannot be read.
    private static let processStart: TimeInterval? = {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0) == 0 else { return nil }
        let started = info.kp_proc.p_un.__p_starttime
        return TimeInterval(started.tv_sec) + TimeInterval(started.tv_usec) / 1_000_000
    }()

    static func log(_ event: String) {
        let since = processStart.map { Int((Date().timeIntervalSince1970 - $0) * 1000) } ?? -1
        let line = "[startup] \(since) ms since process start: \(event)"
        print(line)
        logger.notice("\(line, privacy: .public)")
        append(line + "\n")
    }

    /// The first evaluation of the root view only (it is evaluated again and again).
    static func rootBody() {
        // The flag is taken under the lock and `log` (which takes the lock itself) is called after it is released:
        // `NSLock` is not recursive, holding it across the call hung the app.
        lock.lock()
        let first = !rootBodySeen
        rootBodySeen = true
        lock.unlock()
        if first { log("RootView body (first time)") }
    }

    /// Call once per animation frame: reports only the frames that came late.
    static func frame() {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        let previous = lastFrame
        lastFrame = now
        lock.unlock()
        if let previous, now - previous > 0.1 { log("animation frame came \(Int((now - previous) * 1000)) ms late") }
    }

    private static func append(_ text: String) {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
        let url = caches.appendingPathComponent("startup-trace.log")
        lock.lock(); defer { lock.unlock() }
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile(); handle.write(Data(text.utf8)); try? handle.close()
        } else {
            try? text.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}
#endif
