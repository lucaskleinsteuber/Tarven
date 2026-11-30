import CryptoKit
import Foundation
import Testing

@testable import Tarven

/// A synthetic server for the AI helper: no network, the work comes from the test.
private actor FakeHelperServer: AIHelperTransport {
  var status: AIHelperStatus
  var work: [AIHelperWork]
  var refusal: Error?
  let sound: Data
  private(set) var beats: [AIHelperHeartbeat] = []
  private(set) var polls = 0
  private(set) var results: [UUID: AIHelperResult] = [:]

  init(
    status: AIHelperStatus, work: [AIHelperWork] = [], sound: Data = Data(), refusal: Error? = nil
  ) {
    self.status = status
    self.work = work
    self.sound = sound
    self.refusal = refusal
  }

  func heartbeat(_ beat: AIHelperHeartbeat) async throws -> AIHelperStatus {
    beats.append(beat)
    if let refusal { throw refusal }
    return status
  }

  func poll(waitSeconds: Int) async throws -> AIHelperWork? {
    polls += 1
    return work.isEmpty ? nil : work.removeFirst()
  }

  func audio(workId: UUID) async throws -> Data { sound }

  func submit(workId: UUID, result: AIHelperResult) async throws { results[workId] = result }
}

private struct FakeChat: AIChatEngine {
  var answer: String? = "Hallo Welt"

  func chat(modelPath: URL, system: String, user: String) async throws -> String {
    guard let answer else { throw AIEngineError.failed("llama.cpp answered 500.") }
    return answer
  }

  func stop() async {}
}

private actor HeardSound {
  var bytes = 0
  var language = ""
  func note(_ bytes: Int, _ language: String) {
    self.bytes = bytes
    self.language = language
  }
}

private struct FakeSpeech: AISpeechEngine {
  let heard: HeardSound

  func recognize(modelPath: URL, pcm: Data, language: String) async throws -> [AIHelperWord] {
    await heard.note(pcm.count, language)
    return [AIHelperWord(text: "Hallo.", start: 0.5, end: 0.9)]
  }
}

private func catalogEntry(_ kind: AIHelperModel.Kind, _ name: String, bytes: Int64 = 4)
  -> AIHelperModel
{
  AIHelperModel(
    kind: kind, name: name, label: name, source: URL(string: "https://example.invalid/\(name)")!,
    bytes: bytes, sha256: String(repeating: "0", count: 64), description: "Synthetic")
}

@MainActor
struct AIHelperTests {
  private func modelFolder(_ files: [String]) throws -> URL {
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("TarvenAIHelperTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    for file in files { try Data("gguf".utf8).write(to: root.appendingPathComponent(file)) }
    return root
  }

  private let pluggedIn = AIHelperController.Conditions(
    power: PowerSourceState(hasBattery: true, onBattery: false), onlyWhilePluggedIn: true,
    playing: false)

  // MARK: Models

  @Test func aModelIsUsedOnlyWithItsExactSizeAndChecksum() throws {
    let root = try modelFolder([])
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("model.gguf")
    let content = Data("synthetic model bytes".utf8)
    try content.write(to: file)
    let hash = SHA256.hash(data: content).map { String(format: "%02x", $0) }.joined()
    try AIHelperModelVerifier.verify(file: file, bytes: Int64(content.count), sha256: hash)
    try AIHelperModelVerifier.verify(
      file: file, bytes: Int64(content.count), sha256: hash.uppercased())
    #expect(throws: AIHelperModelError.wrongSize(expected: 3, actual: Int64(content.count))) {
      try AIHelperModelVerifier.verify(file: file, bytes: 3, sha256: hash)
    }
    #expect(throws: AIHelperModelError.wrongChecksum) {
      try AIHelperModelVerifier.verify(
        file: file, bytes: Int64(content.count), sha256: String(repeating: "a", count: 64))
    }
    #expect(throws: AIHelperModelError.unreadable) {
      try AIHelperModelVerifier.verify(
        file: root.appendingPathComponent("missing.gguf"), bytes: 1, sha256: hash)
    }
  }

  @Test func theStoreNamesModelsLikeTheServerAndPicksTheBest() throws {
    let root = try modelFolder([
      "ggml-small.bin", "ggml-large-v3-turbo-q5_0.bin", "qwen3.5-2b.gguf",
      ".qwen3.5-4b.gguf.download", "notes.txt",
    ])
    defer { try? FileManager.default.removeItem(at: root) }
    let store = AIHelperModelStore(root: root)
    #expect(store.names(.speech) == ["large-v3-turbo-q5_0", "small"])
    #expect(store.names(.translation) == ["qwen3.5-2b"])
    let catalog = [
      catalogEntry(.speech, "small"), catalogEntry(.speech, "large-v3-turbo-q5_0"),
      catalogEntry(.translation, "qwen3.5-2b"), catalogEntry(.translation, "qwen3.5-4b"),
    ]
    #expect(
      store.best(.speech, catalog: catalog)?.lastPathComponent == "ggml-large-v3-turbo-q5_0.bin")
    #expect(store.best(.translation, catalog: catalog)?.lastPathComponent == "qwen3.5-2b.gguf")
    #expect(store.isInstalled(catalog[2]))
    #expect(!store.isInstalled(catalog[3]))
    store.remove(catalog[2])
    #expect(store.names(.translation).isEmpty)
    #expect(catalogEntry(.speech, "base").fileName == "ggml-base.bin")
    #expect(catalogEntry(.translation, "qwen3.5-4b").fileName == "qwen3.5-4b.gguf")
  }

  @Test func theDownloadCallbacksWorkFromURLSessionsBackgroundQueue() async throws {
    let root = try modelFolder([])
    defer { try? FileManager.default.removeItem(at: root) }
    let progress = ProgressBox()
    let target = root.appendingPathComponent(".kept.download")
    let delegate = AIHelperDownloadDelegate(
      progress: { received, total in progress.add(received, total) },
      keep: { location in
        try FileManager.default.moveItem(at: location, to: target)
        return target
      })
    let session = URLSession(configuration: .ephemeral)
    defer { session.invalidateAndCancel() }
    // Never resumed: nothing goes to the network.
    let task = session.downloadTask(with: URL(string: "https://example.invalid/model.gguf")!)
    let downloaded = root.appendingPathComponent("temporary")
    try Data("model".utf8).write(to: downloaded)
    await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
      DispatchQueue.global(qos: .utility).async {
        delegate.urlSession(
          session, downloadTask: task, didWriteData: 5, totalBytesWritten: 5,
          totalBytesExpectedToWrite: 10)
        delegate.urlSession(session, downloadTask: task, didFinishDownloadingTo: downloaded)
        delegate.urlSession(session, task: task, didCompleteWithError: nil)
        done.resume()
      }
    }
    #expect(try await delegate.wait() == target)
    #expect(progress.values == [5, 10])
    #expect(FileManager.default.fileExists(atPath: target.path))
  }

  // MARK: The work loop

  @Test func chatWorkIsTranslatedAndAnswered() async throws {
    let root = try modelFolder(["qwen3.5-2b.gguf"])
    defer { try? FileManager.default.removeItem(at: root) }
    let work = AIHelperWork(
      id: UUID(), kind: "chat", system: "Translate into German.", user: "1: Hello world",
      language: nil, samples: nil)
    let server = FakeHelperServer(
      status: AIHelperStatus(
        chosen: true, wanted: ["translation"], catalog: [catalogEntry(.translation, "qwen3.5-2b")]),
      work: [work])
    let helper = AIHelperController(
      models: AIHelperModelStore(root: root), chat: FakeChat(),
      speech: FakeSpeech(heard: HeardSound()), acceleration: "metal")
    _ = await helper.cycle(transport: server, conditions: pluggedIn)
    let beat = try #require(await server.beats.first)
    #expect(beat.accepting)
    #expect(beat.translationModels == ["qwen3.5-2b"])
    #expect(beat.acceleration == "metal")
    #expect(await server.results[work.id] == AIHelperResult(content: "Hallo Welt"))
    #expect(helper.completed == 1)
    #expect(helper.activity == .waiting)
  }

  @Test func speechWorkFetchesTheSoundAndAnswersWithTheWords() async throws {
    let root = try modelFolder(["ggml-small.bin"])
    defer { try? FileManager.default.removeItem(at: root) }
    let work = AIHelperWork(
      id: UUID(), kind: "speech", system: nil, user: nil, language: "de", samples: 1600)
    let server = FakeHelperServer(
      status: AIHelperStatus(chosen: true, wanted: ["speech"], catalog: []), work: [work],
      sound: Data(count: 3200))
    let heard = HeardSound()
    let helper = AIHelperController(
      models: AIHelperModelStore(root: root), chat: FakeChat(), speech: FakeSpeech(heard: heard))
    _ = await helper.cycle(transport: server, conditions: pluggedIn)
    #expect(
      await server.results[work.id]
        == AIHelperResult(words: [AIHelperWord(text: "Hallo.", start: 0.5, end: 0.9)]))
    #expect(await heard.bytes == 3200)
    #expect(await heard.language == "de")
  }

  @Test func aFailureIsAnsweredWithAShortReason() async throws {
    let root = try modelFolder(["qwen3.5-2b.gguf"])
    defer { try? FileManager.default.removeItem(at: root) }
    let chat = AIHelperWork(
      id: UUID(), kind: "chat", system: "s", user: "u", language: nil, samples: nil)
    let speech = AIHelperWork(
      id: UUID(), kind: "speech", system: nil, user: nil, language: "en", samples: 10)
    let server = FakeHelperServer(
      status: AIHelperStatus(chosen: true, wanted: ["translation", "speech"], catalog: []),
      work: [chat, speech])
    let helper = AIHelperController(
      models: AIHelperModelStore(root: root), chat: FakeChat(answer: nil),
      speech: FakeSpeech(heard: HeardSound()))
    _ = await helper.cycle(transport: server, conditions: pluggedIn)
    _ = await helper.cycle(transport: server, conditions: pluggedIn)
    #expect(await server.results[chat.id] == AIHelperResult(error: "llama.cpp answered 500."))
    // No speech model on this Mac: it says so instead of failing silently.
    #expect(
      await server.results[speech.id] == AIHelperResult(error: "This Mac has no speech model."))
  }

  @Test func onBatteryOrWhilePlayingThisMacTakesNoWork() async throws {
    let root = try modelFolder(["qwen3.5-2b.gguf"])
    defer { try? FileManager.default.removeItem(at: root) }
    let server = FakeHelperServer(
      status: AIHelperStatus(chosen: true, wanted: ["translation"], catalog: []),
      work: [
        AIHelperWork(id: UUID(), kind: "chat", system: "s", user: "u", language: nil, samples: nil)
      ])
    let helper = AIHelperController(
      models: AIHelperModelStore(root: root), chat: FakeChat(),
      speech: FakeSpeech(heard: HeardSound()))
    let onBattery = AIHelperController.Conditions(
      power: PowerSourceState(hasBattery: true, onBattery: true), onlyWhilePluggedIn: true,
      playing: false)
    _ = await helper.cycle(transport: server, conditions: onBattery)
    #expect(await server.beats.last?.accepting == false)
    #expect(await server.polls == 0)
    #expect(helper.activity == .paused("Paused while this Mac runs on its battery."))

    #expect(!AIHelperController.accepting(onBattery))
    var anyPower = onBattery
    anyPower.onlyWhilePluggedIn = false
    #expect(AIHelperController.accepting(anyPower))
    var playing = pluggedIn
    playing.playing = true
    #expect(!AIHelperController.accepting(playing))
    let desktop = AIHelperController.Conditions(
      power: PowerSourceState(hasBattery: false, onBattery: false), onlyWhilePluggedIn: true,
      playing: false)
    #expect(AIHelperController.accepting(desktop))
    // Only between 22:00 and 07:00: waits in the afternoon, works at night.
    var night = desktop
    night.hours = AIHelperController.HelperHours(from: 22, to: 7)
    night.hourNow = 15
    #expect(
      AIHelperController.pauseReason(night) == "Waiting for the hours you chose (22:00–07:00).")
    night.hourNow = 23
    #expect(AIHelperController.accepting(night))
    night.hourNow = 3
    #expect(AIHelperController.accepting(night))
    #expect(AIHelperTools.threads(cores: 10, maximum: 0) == 8)
    #expect(AIHelperTools.threads(cores: 10, maximum: 2) == 2)
    #expect(AIHelperTools.threads(cores: 2, maximum: 4) == 1)
  }

  @Test func notChosenNotWantedAndNotAllowedAreSaidPlainly() async throws {
    let root = try modelFolder(["qwen3.5-2b.gguf"])
    defer { try? FileManager.default.removeItem(at: root) }
    let store = AIHelperModelStore(root: root)
    let other = FakeHelperServer(
      status: AIHelperStatus(chosen: false, wanted: ["translation"], catalog: []))
    let helper = AIHelperController(
      models: store, chat: FakeChat(), speech: FakeSpeech(heard: HeardSound()))
    _ = await helper.cycle(transport: other, conditions: pluggedIn)
    #expect(helper.activity == .notChosen)
    #expect(await other.polls == 0)

    let itself = FakeHelperServer(status: AIHelperStatus(chosen: true, wanted: [], catalog: []))
    let second = AIHelperController(
      models: store, chat: FakeChat(), speech: FakeSpeech(heard: HeardSound()))
    _ = await second.cycle(transport: itself, conditions: pluggedIn)
    #expect(second.activity == .notWanted)

    let refused = FakeHelperServer(
      status: AIHelperStatus(chosen: false, wanted: [], catalog: []),
      refusal: APIClientError.httpFailure(
        status: 403, retryAfter: nil, code: "ai_helper_not_allowed",
        message: "Only a Mac or Linux PC the owner signed in can help with AI subtitles."))
    let third = AIHelperController(
      models: store, chat: FakeChat(), speech: FakeSpeech(heard: HeardSound()))
    let pause = await third.cycle(transport: refused, conditions: pluggedIn)
    #expect(
      third.activity
        == .notAllowed("Only a Mac or Linux PC the owner signed in can help with AI subtitles."))
    #expect(pause == .seconds(300))
  }

  // MARK: What goes to and comes from the engines

  @Test func theChatRequestMatchesTheServersAndThinkingIsRemoved() throws {
    let body = try AIChatProtocol.body(system: "Translate.", user: "Hello")
    let object = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    #expect((object["chat_template_kwargs"] as? [String: Bool])?["enable_thinking"] == false)
    #expect(object["stream"] as? Bool == false)
    #expect((object["messages"] as? [[String: String]])?.map { $0["role"] } == ["system", "user"])
    let answer = Data(
      #"{"choices":[{"message":{"role":"assistant","content":"<think>\nhmm\n</think>\n Hallo "}}]}"#
        .utf8)
    #expect(try AIChatProtocol.answer(from: answer) == "Hallo")
    let arguments = AIHelperTools.llamaArguments(
      modelPath: "/m.gguf", port: 50_000, threads: 4, graphicsChip: true)
    #expect(arguments.contains("--no-webui"))
    #expect(Array(arguments.suffix(2)) == ["-ngl", "99"])
    #expect(arguments[arguments.firstIndex(of: "--host")! + 1] == "127.0.0.1")
  }

  @Test func whisperGetsAWaveFileAndItsLinesBecomeWords() {
    let wav = WhisperOutput.wav(pcm: Data([1, 0, 2, 0]))
    #expect(wav.count == 48)
    #expect(String(decoding: wav.prefix(4), as: UTF8.self) == "RIFF")
    #expect(String(decoding: wav[8..<12], as: UTF8.self) == "WAVE")
    #expect(wav[40] == 4)
    let words = WhisperOutput.parse(
      """
      [00:00:01.230 --> 00:00:01.560]  Hello
      [00:00:01.560 --> 00:00:01.600] ,
      [00:00:02.000 --> 00:00:02,500]  world
      [00:00:03.000 --> 00:00:04.000]  [Music]
      [00:00:04.000 --> 00:00:05.000]  (applause)
      not a line
      """)
    #expect(
      words == [
        AIHelperWord(text: "Hello,", start: 1.23, end: 1.6),
        AIHelperWord(text: "world", start: 2.0, end: 2.5),
      ])
    #expect(
      AIHelperTools.whisperArguments(modelPath: "/w.bin", language: "de", threads: 3) == [
        "-m", "/w.bin", "-f", "-", "-l", "de", "-t", "3", "-ml", "1", "-sow", "-np",
      ])
  }

  @Test func helperAndHardwareSettingsDecodeFromTheServer() throws {
    let places = Data(
      """
      {"speechPlace":"helper","translationPlace":"server","helperDeviceId":null,
      "serverFallback":true,"helpers":[{"deviceId":"15500000-0000-0000-0000-000000000009",
      "name":"Studio Mac","platform":"macos","lastSeenAt":"2026-11-29T10:00:00Z","online":true,
      "speechModels":["large-v3-turbo-q5_0"],"translationModels":[],"acceleration":"metal"}]}
      """.utf8)
    let decoded = try JSONDecoder().decode(AIPlaceSettings.self, from: places)
    #expect(decoded.speechPlace == .helper)
    #expect(decoded.helperDeviceId == nil)
    #expect(
      decoded.helpers.first?.summary(labels: AIModelNames.labels)
        == "Online · Large Turbo · graphics chip")
    let update =
      try JSONSerialization.jsonObject(with: JSONEncoder().encode(decoded.update))
      as? [String: Any]
    #expect(update?["helperDeviceId"] is NSNull)

    let model = try JSONDecoder().decode(
      SpeechModelChoice.self,
      from: Data(
        #"{"name":"medium","label":"Medium","bytes":1,"description":"d","fit":"tooBig","estimate":"About an hour per episode"}"#
          .utf8))
    #expect(model.modelFit == .tooBig)
    #expect(
      model.fitSummary == "Needs more memory than this server has · About an hour per episode")
    let recommended = SpeechModelChoice(
      name: "small", label: "Small", bytes: 1, description: "d", fit: "recommended")
    #expect(SpeechModelChoice.recommended(in: [model, recommended])?.name == "small")
    #expect(recommended.fitSummary == "Recommended here")
  }
}

private final class ProgressBox: @unchecked Sendable {
  private let lock = NSLock()
  private var stored: [Int64] = []

  func add(_ received: Int64, _ total: Int64) {
    lock.lock()
    stored += [received, total]
    lock.unlock()
  }

  var values: [Int64] {
    lock.lock()
    defer { lock.unlock() }
    return stored
  }
}
