#if TARVEN_TEST_EDITION
  import AppKit
  import Foundation

  /// Tarven Test only: lets scripts/test/benchmark-mac-startup.sh open a profile without anyone
  /// typing, so the time from launch to Home can be measured again and again against a test server.
  /// TARVEN_BENCH_PAIR_URL and TARVEN_BENCH_PAIR_CODE pair this app once; TARVEN_BENCH_PIN opens the
  /// first profile when the picker shows; TARVEN_BENCH_QUIT quits a few seconds after Home's picture.
  @MainActor
  enum StartupBenchmark {
    private static let environment = ProcessInfo.processInfo.environment

    static func pairIfRequested(store: any ServerProfileStore) async {
      guard let address = environment["TARVEN_BENCH_PAIR_URL"].flatMap(URL.init(string:)),
        let code = environment["TARVEN_BENCH_PAIR_CODE"], (try? store.load()) == nil
      else { return }
      do {
        let inspected = try await APIClient.inspect(baseURL: address)
        let paired = try await APIClient.pair(
          inspected: inspected, code: code, deviceName: "Tarven Test Benchmark")
        try store.save(paired)
      } catch {
        StartupTrace.mark("bench.pair.failed \(error.localizedDescription)")
      }
    }

    static func unlockIfRequested(_ model: AppModel) {
      guard let pin = environment["TARVEN_BENCH_PIN"],
        let first = model.watchingProfiles.first(where: { $0.role == .owner })
          ?? model.watchingProfiles.first
      else { return }
      Task { @MainActor in
        let opened = await model.selectWatchingProfile(first, pin: pin)
        StartupTrace.mark(
          "bench.unlock.\(opened) \(model.profileSelectionError ?? model.errorMessage ?? "")")
      }
    }

    /// Quits once Home has drawn its picture and the library has loaded.
    static func quitWhenDone(after seconds: Double = 2) {
      guard environment["TARVEN_BENCH_QUIT"] == "1" else { return }
      Task { @MainActor in
        try? await Task.sleep(for: .seconds(seconds))
        NSApp.terminate(nil)
      }
    }
  }
#endif
