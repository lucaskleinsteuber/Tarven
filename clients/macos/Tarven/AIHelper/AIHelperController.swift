import Foundation
import IOKit.ps

/// The server's AI helper connection; tests use a fake.
protocol AIHelperTransport: Sendable {
  func heartbeat(_ beat: AIHelperHeartbeat) async throws -> AIHelperStatus
  func poll(waitSeconds: Int) async throws -> AIHelperWork?
  func audio(workId: UUID) async throws -> Data
  func submit(workId: UUID, result: AIHelperResult) async throws
}

/// The work comes over this Mac's own signed-in connection, so this Mac opens no port.
struct ServerAIHelperTransport: AIHelperTransport {
  let client: APIClient

  func heartbeat(_ beat: AIHelperHeartbeat) async throws -> AIHelperStatus {
    try await client.aiHelperHeartbeat(beat)
  }

  func poll(waitSeconds: Int) async throws -> AIHelperWork? {
    try await client.aiHelperPoll(waitSeconds: waitSeconds)
  }

  func audio(workId: UUID) async throws -> Data { try await client.aiHelperAudio(workId: workId) }

  func submit(workId: UUID, result: AIHelperResult) async throws {
    try await client.aiHelperSubmit(workId: workId, result: result)
  }
}

/// Whether this Mac runs on its battery now, and whether it has one at all.
struct PowerSourceState: Equatable, Sendable {
  var hasBattery: Bool
  var onBattery: Bool

  /// Read from what macOS already keeps; nothing is registered, so no callback can arrive.
  static func current() -> PowerSourceState {
    guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else {
      return PowerSourceState(hasBattery: false, onBattery: false)
    }
    let providing = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
    let sources = (IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]) ?? []
    let hasBattery = sources.contains { source in
      guard
        let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue()
          as? [String: Any]
      else { return false }
      return description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
    }
    return PowerSourceState(hasBattery: hasBattery, onBattery: providing == kIOPSBatteryPowerValue)
  }
}

/// This Mac doing the server's speech recognition and translation ("ai-helper-v1") while the
/// owner turned it on and Tarven is open: it tells the server what it has every half minute,
/// fetches work with a long poll, runs the bundled llama.cpp or whisper.cpp and sends the answer.
/// Text and sound stay in memory and are never written to disk.
@MainActor
final class AIHelperController: ObservableObject {
  enum Activity: Equatable {
    case off
    case starting
    case waiting
    case translating
    case listening
    /// Another computer was chosen in Settings › AI Subtitles › Where AI Runs.
    case notChosen
    /// The server does its AI subtitles itself.
    case notWanted
    /// Wanted, but this Mac has no model for it yet.
    case needsModels
    case paused(String)
    case notAllowed(String)
    case failed(String)

    var text: String {
      switch self {
      case .off: "Off"
      case .starting: "Connecting to the server…"
      case .waiting: "Waiting for work"
      case .translating: "Translating…"
      case .listening: "Listening…"
      case .notChosen: "Not chosen: the server uses another computer."
      case .notWanted:
        "Not needed now: the server does AI subtitles itself. The owner can change this in Settings › AI Subtitles › Where AI Runs."
      case .needsModels: "Download a model below so this Mac can take the work."
      case .paused(let reason): reason
      case .notAllowed(let message): message
      case .failed(let message): message
      }
    }

    var isProblem: Bool {
      switch self {
      case .notAllowed, .failed: true
      default: false
      }
    }
  }

  /// What decides whether this Mac takes work now.
  struct Conditions: Equatable, Sendable {
    var power: PowerSourceState
    var onlyWhilePluggedIn: Bool
    var playing: Bool
    /// "Only Between": the hours this Mac takes work, from and to (24 h), or nil for any time.
    var hours: HelperHours? = nil
    /// The hour of the day now, on this Mac's clock.
    var hourNow: Int = Calendar.current.component(.hour, from: Date())
    var lowPowerMode: Bool = false
    var thermalState: ProcessInfo.ThermalState = .nominal
  }

  /// The hours this Mac takes work; a window past midnight (22 to 7) works too.
  struct HelperHours: Equatable, Sendable {
    var from: Int
    var to: Int

    func contains(_ hour: Int) -> Bool {
      from == to || (from < to ? (from..<to).contains(hour) : hour >= from || hour < to)
    }

    var text: String { String(format: "%02d:00–%02d:00", from, to) }

    /// The hours chosen in Settings, or nil when "Only Between Certain Hours" is off.
    static func chosen(_ defaults: UserDefaults = .standard) -> HelperHours? {
      guard defaults.bool(forKey: AIHelperController.onlyBetweenHoursKey) else { return nil }
      return HelperHours(
        from: defaults.object(forKey: AIHelperController.hoursFromKey) as? Int ?? 22,
        to: defaults.object(forKey: AIHelperController.hoursToKey) as? Int ?? 7)
    }
  }

  static let enabledKey = "TarvenAIHelper.enabled"
  static let onlyWhilePluggedInKey = "TarvenAIHelper.onlyWhilePluggedIn"
  nonisolated static let onlyBetweenHoursKey = "TarvenAIHelper.onlyBetweenHours"
  nonisolated static let hoursFromKey = "TarvenAIHelper.hoursFrom"
  nonisolated static let hoursToKey = "TarvenAIHelper.hoursTo"
  /// At most this many processor cores for the work; 0 lets Tarven choose.
  nonisolated static let maximumCoresKey = "TarvenAIHelper.maximumCores"
  static let heartbeatInterval: TimeInterval = 30
  static let pollSeconds = 25

  /// False while on battery with "Only While Plugged In", and while this Mac plays a title.
  static func accepting(_ conditions: Conditions) -> Bool {
    pauseReason(conditions) == nil
  }

  static func pauseReason(_ conditions: Conditions) -> String? {
    if conditions.playing { return "Paused while this Mac plays a title." }
    if conditions.onlyWhilePluggedIn && conditions.power.onBattery {
      return "Paused while this Mac runs on its battery."
    }
    if conditions.lowPowerMode {
      return "Paused while Low Power Mode is on."
    }
    if conditions.thermalState == .serious || conditions.thermalState == .critical {
      return "Paused while this Mac cools down."
    }
    if let hours = conditions.hours, !hours.contains(conditions.hourNow) {
      return "Waiting for the hours you chose (\(hours.text))."
    }
    return nil
  }

  @Published private(set) var activity: Activity = .off
  @Published private(set) var catalog: [AIHelperModel] = []
  @Published private(set) var wanted: [String] = []
  @Published private(set) var completed = 0
  let models: AIHelperModelStore

  private let chat: any AIChatEngine
  private let speech: any AISpeechEngine
  private let acceleration: String
  private let now: () -> Date
  private var lastBeat: Date?
  private var lastAccepting: Bool?
  private var chosen = false
  private var wakeSleep: CheckedContinuation<Void, Never>?
  private var activeWorkTask: Task<AIHelperResult, Error>?

  init(
    models: AIHelperModelStore? = nil, chat: any AIChatEngine = LlamaChatEngine(),
    speech: any AISpeechEngine = WhisperSpeechEngine(),
    acceleration: String = AIHelperTools.acceleration, now: @escaping () -> Date = Date.init
  ) {
    self.models = models ?? AIHelperModelStore()
    self.chat = chat
    self.speech = speech
    self.acceleration = acceleration
    self.now = now
    self.models.onFilesChanged = { [weak self] in
      self?.requestImmediateHeartbeat()
    }
  }

  /// Sends a fresh heartbeat right away (e.g. after downloading or removing a model).
  func requestImmediateHeartbeat() {
    lastBeat = nil
    let waiting = wakeSleep
    wakeSleep = nil
    waiting?.resume()
  }

  /// Stops active AI helper work and terminates any bundled `llama-server` process cleanly.
  func stopNow() async {
    activeWorkTask?.cancel()
    activeWorkTask = nil
    let waiting = wakeSleep
    wakeSleep = nil
    waiting?.resume()
    await chat.stop()
    activity = .off
  }

  /// Works until cancelled: when the toggle goes off, the server changes or Tarven quits.
  func run(
    transport: any AIHelperTransport, conditions: @escaping @MainActor () -> Conditions
  ) async {
    lastBeat = nil
    lastAccepting = nil
    activity = .starting
    defer {
      activeWorkTask?.cancel()
      activeWorkTask = nil
      let waiting = wakeSleep
      wakeSleep = nil
      waiting?.resume()
      activity = .off
      let chat = self.chat
      Task { await chat.stop() }
    }
    while !Task.isCancelled {
      let pause = await cycle(
        transport: transport, conditions: conditions(), liveConditions: conditions)
      guard pause > .zero, !Task.isCancelled else { continue }
      await interruptibleSleep(pause)
    }
  }

  private func interruptibleSleep(_ duration: Duration) async {
    let sleeper = Task {
      try? await Task.sleep(for: duration)
      await MainActor.run {
        let waiting = self.wakeSleep
        self.wakeSleep = nil
        waiting?.resume()
      }
    }
    await withTaskCancellationHandler {
      await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
        if Task.isCancelled {
          continuation.resume()
          return
        }
        self.wakeSleep = continuation
      }
    } onCancel: {
      sleeper.cancel()
      Task { @MainActor [weak self] in
        let waiting = self?.wakeSleep
        self?.wakeSleep = nil
        waiting?.resume()
      }
    }
    sleeper.cancel()
  }

  /// One round: a heartbeat when one is due, then one poll and its work. Returns how long to
  /// wait before the next round.
  func cycle(
    transport: any AIHelperTransport, conditions: Conditions,
    liveConditions: (@MainActor () -> Conditions)? = nil
  ) async -> Duration {
    let accepting = Self.accepting(conditions)
    let beatDue = lastBeat.map { now().timeIntervalSince($0) >= Self.heartbeatInterval } ?? true
    let due = beatDue || lastAccepting != accepting
    if due {
      do {
        let status = try await transport.heartbeat(beat(accepting: accepting))
        guard !Task.isCancelled else { return .zero }
        lastBeat = now()
        lastAccepting = accepting
        catalog = status.catalog
        wanted = status.wanted
        chosen = status.chosen
      } catch is CancellationError {
        return .zero
      } catch let failure as APIClientError where failure.httpStatus == 403 {
        lastBeat = nil
        activity = .notAllowed(
          failure.problemMessage
            ?? "Only a Mac the server's owner connected can help with AI subtitles.")
        return .seconds(300)
      } catch {
        lastBeat = nil
        activity = .failed("The server can't be reached: \(error.localizedDescription)")
        return .seconds(30)
      }
    }
    if let reason = Self.pauseReason(conditions) {
      await chat.stop()
      activity = .paused(reason)
      return .seconds(10)
    }
    if wanted.isEmpty {
      activity = .notWanted
      return .seconds(Self.heartbeatInterval)
    }
    if !hasModels {
      activity = .needsModels
      return .seconds(10)
    }
    if !chosen {
      activity = .notChosen
      return .seconds(Self.heartbeatInterval)
    }
    if !activity.isWorking { activity = .waiting }
    let work: AIHelperWork?
    do {
      work = try await transport.poll(waitSeconds: Self.pollSeconds)
    } catch is CancellationError {
      return .zero
    } catch {
      activity = .failed("The server can't be reached: \(error.localizedDescription)")
      lastBeat = nil
      return .seconds(10)
    }
    guard let work, !Task.isCancelled else {
      activity = .waiting
      return .zero
    }
    await handle(work, transport: transport, liveConditions: liveConditions)
    if case .paused = activity { return .seconds(5) }
    activity = .waiting
    return .zero
  }

  private var hasModels: Bool {
    wanted.contains { kind in
      !models.names(kind == "speech" ? .speech : .translation).isEmpty
    }
  }

  private func beat(accepting: Bool) -> AIHelperHeartbeat {
    AIHelperHeartbeat(
      speechModels: models.names(.speech), translationModels: models.names(.translation),
      accepting: accepting, acceleration: acceleration)
  }

  /// Does one piece of work and answers it; a failure is answered with a short reason. While it
  /// works, heartbeats keep going so the server doesn't give the work to another computer, and
  /// playback / battery / thermal changes pause work immediately.
  func handle(
    _ work: AIHelperWork, transport: any AIHelperTransport,
    liveConditions: (@MainActor () -> Conditions)? = nil
  ) async {
    let beat = beat(accepting: true)
    let keepAlive = Task {
      while !Task.isCancelled {
        do { try await Task.sleep(for: .seconds(Self.heartbeatInterval)) } catch { return }
        _ = try? await transport.heartbeat(beat)
      }
    }
    let workTask = Task<AIHelperResult, Error> {
      try await self.answer(work, transport: transport)
    }
    activeWorkTask = workTask
    var pausedReason: String?
    let conditionWatcher: Task<Void, Never>? = liveConditions.map { check in
      Task { [weak self] in
        while !Task.isCancelled {
          do { try await Task.sleep(for: .seconds(2)) } catch { return }
          guard let self else { return }
          if let reason = Self.pauseReason(check()) {
            pausedReason = reason
            workTask.cancel()
            await self.chat.stop()
            return
          }
        }
      }
    }
    defer {
      keepAlive.cancel()
      conditionWatcher?.cancel()
      activeWorkTask = nil
    }
    let result: AIHelperResult
    do {
      result = try await workTask.value
    } catch is CancellationError {
      if let pausedReason {
        activity = .paused(pausedReason)
        lastBeat = nil
      }
      return
    } catch {
      if let pausedReason {
        activity = .paused(pausedReason)
        lastBeat = nil
        return
      }
      result = AIHelperResult(error: Self.shortReason(error))
    }
    try? await transport.submit(workId: work.id, result: result)
    completed += 1
    lastBeat = now()
  }

  private func answer(_ work: AIHelperWork, transport: any AIHelperTransport) async throws
    -> AIHelperResult
  {
    switch work.kind {
    case "chat":
      guard let system = work.system, let user = work.user else {
        return AIHelperResult(error: "The work had no text.")
      }
      guard let model = models.best(.translation, catalog: catalog) else {
        return AIHelperResult(error: "This Mac has no translation model.")
      }
      activity = .translating
      return AIHelperResult(
        content: try await chat.chat(modelPath: model, system: system, user: user))
    case "speech":
      guard let model = models.best(.speech, catalog: catalog) else {
        return AIHelperResult(error: "This Mac has no speech model.")
      }
      activity = .listening
      // The sound exists only in memory, here and in whisper.cpp's input.
      let pcm = try await transport.audio(workId: work.id)
      let language = work.language.flatMap { $0.isEmpty ? nil : $0 } ?? "auto"
      return AIHelperResult(
        words: try await speech.recognize(modelPath: model, pcm: pcm, language: language))
    default:
      return AIHelperResult(error: "This version of Tarven can't do this kind of work.")
    }
  }

  /// One short line for the server's job list.
  static func shortReason(_ error: Error) -> String {
    let text = error.localizedDescription.split(separator: "\n").first.map(String.init) ?? ""
    let line = text.isEmpty ? "The work failed on this Mac." : text
    return line.count > 160 ? String(line.prefix(160)) : line
  }
}

extension AIHelperController.Activity {
  fileprivate var isWorking: Bool { self == .translating || self == .listening }
}

extension AIHelperModel {
  /// The models suggested on this Mac: the best ones on Apple Silicon, smaller on Intel.
  static func suggestedNames(acceleration: String) -> Set<String> {
    acceleration == "metal"
      ? ["qwen3.5-4b", "large-v3-turbo-q5_0"] : ["qwen3.5-2b", "large-v3-turbo-q5_0"]
  }
}
