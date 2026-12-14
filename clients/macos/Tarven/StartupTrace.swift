import Darwin
import Foundation

/// Times from the process start to the moments that matter when Tarven opens: the profile picker,
/// the PIN accepted, Home's data and the first pictures. Off unless the app is started with
/// TARVEN_STARTUP_TRACE=1; it then writes one line per first occurrence to standard error, which
/// scripts/test/benchmark-mac-startup.sh collects ("measure instead of guess").
enum StartupTrace {
  nonisolated static let enabled =
    ProcessInfo.processInfo.environment["TARVEN_STARTUP_TRACE"] == "1"

  private nonisolated static let lock = NSLock()
  nonisolated(unsafe) private static var seen: Set<String> = []
  nonisolated(unsafe) private static var origin: Date?

  /// Records `name` once, as milliseconds since the process started.
  nonisolated static func mark(_ name: String) {
    guard enabled else { return }
    let now = Date()
    let line: String? = lock.withLock {
      guard seen.insert(name).inserted else { return nil }
      if origin == nil { origin = processStart() ?? now }
      let elapsed = now.timeIntervalSince(origin ?? now) * 1000
      return String(format: "TARVEN_STARTUP %8.1f %@\n", elapsed, name)
    }
    if let line { FileHandle.standardError.write(Data(line.utf8)) }
  }

  private nonisolated static func processStart() -> Date? {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
    guard sysctl(&name, 4, &info, &size, nil, 0) == 0 else { return nil }
    let start = info.kp_proc.p_un.__p_starttime
    return Date(
      timeIntervalSince1970: TimeInterval(start.tv_sec) + TimeInterval(start.tv_usec) / 1_000_000)
  }
}
