import Darwin
import Foundation

/// Translates with a system and a user message; this Mac uses llama.cpp, tests a fake.
protocol AIChatEngine: Sendable {
  func chat(modelPath: URL, system: String, user: String) async throws -> String
  /// Frees the model's memory now.
  func stop() async
}

/// Hears the words in 16 kHz mono 16-bit PCM; this Mac uses whisper.cpp, tests a fake.
protocol AISpeechEngine: Sendable {
  func recognize(modelPath: URL, pcm: Data, language: String) async throws -> [AIHelperWord]
}

enum AIEngineError: LocalizedError, Equatable {
  case missingProgram(String)
  case startFailed(String)
  case failed(String)

  var errorDescription: String? {
    switch self {
    case .missingProgram(let name): "\(name) isn't part of this build of Tarven."
    case .startFailed(let message), .failed(let message): message
    }
  }
}

/// The programs Tarven ships inside the app beside its server, the same builds the server uses.
enum AIHelperTools {
  static var llamaServer: URL? { tool("llama/llama-server") }
  static var whisperCLI: URL? { tool("whisper/whisper-cli") }
  static var available: Bool { llamaServer != nil && whisperCLI != nil }

  private static func tool(_ path: String) -> URL? {
    guard
      let url = Bundle.main.resourceURL?.appendingPathComponent("Server/\(path)"),
      FileManager.default.isExecutableFile(atPath: url.path)
    else { return nil }
    return url
  }

  /// "metal" on Apple Silicon, where the models run on the graphics chip; else "cpu".
  static var acceleration: String {
    #if arch(arm64)
      "metal"
    #else
      "cpu"
    #endif
  }

  static var threads: Int {
    threads(
      cores: ProcessInfo.processInfo.activeProcessorCount,
      maximum: UserDefaults.standard.integer(forKey: AIHelperController.maximumCoresKey))
  }

  /// One core less than this Mac has, at most 8, and never more than the owner allowed.
  static func threads(cores: Int, maximum: Int) -> Int {
    let automatic = min(max(cores - 1, 1), 8)
    return maximum > 0 ? min(automatic, maximum) : automatic
  }

  /// The arguments the server gives llama.cpp's server (LlamaServerHost.Arguments).
  static func llamaArguments(modelPath: String, port: Int, threads: Int, graphicsChip: Bool)
    -> [String]
  {
    [
      "-m", modelPath, "--host", "127.0.0.1", "--port", String(port), "-c", "8192", "-np", "1",
      "-t", String(threads), "--no-webui", "-ngl", graphicsChip ? "99" : "0",
    ]
  }

  /// The arguments the server gives whisper-cli (WhisperRecognizer.Arguments): WAV on standard
  /// input, one word per line with its own times, no translation.
  static func whisperArguments(modelPath: String, language: String, threads: Int) -> [String] {
    [
      "-m", modelPath, "-f", "-", "-l", language, "-t", String(threads), "-ml", "1", "-sow", "-np",
    ]
  }

  /// A started tool: no shell, a cleared environment, background priority.
  static func configure(_ process: Process, program: URL, arguments: [String], directory: URL?) {
    process.executableURL = program
    process.arguments = arguments
    process.environment = ["PATH": "/usr/bin:/bin"]
    if let directory { process.currentDirectoryURL = directory }
    process.qualityOfService = .background
  }

  static func lowerPriority(_ process: Process) {
    _ = setpriority(PRIO_PROCESS, id_t(process.processIdentifier), 15)
  }

  /// A free port on 127.0.0.1 for llama.cpp's server.
  static func freePort() throws -> Int {
    let socket = Darwin.socket(AF_INET, SOCK_STREAM, 0)
    guard socket >= 0 else { throw AIEngineError.startFailed("No free port for llama.cpp.") }
    defer { close(socket) }
    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    address.sin_port = 0
    let bound = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        bind(socket, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    guard bound == 0 else { throw AIEngineError.startFailed("No free port for llama.cpp.") }
    var length = socklen_t(MemoryLayout<sockaddr_in>.size)
    let named = withUnsafeMutablePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(socket, $0, &length) }
    }
    guard named == 0 else { throw AIEngineError.startFailed("No free port for llama.cpp.") }
    return Int(UInt16(bigEndian: address.sin_port))
  }
}

// MARK: Translation with llama.cpp's server

/// The chat request the server sends llama.cpp (OpenAiCompatibleClient.ChatAsync), and the cleanup
/// of its answer.
enum AIChatProtocol {
  struct Message: Codable, Equatable, Sendable {
    let role: String
    let content: String
  }

  struct Request: Encodable, Sendable {
    let model: String
    let messages: [Message]
    let temperature: Double
    let stream: Bool
    let chatTemplateKwargs: [String: Bool]
    let think: Bool

    enum CodingKeys: String, CodingKey {
      case model, messages, temperature, stream, think
      case chatTemplateKwargs = "chat_template_kwargs"
    }
  }

  private struct Response: Decodable {
    struct Choice: Decodable { let message: Message? }
    let choices: [Choice]?
  }

  static func body(system: String, user: String) throws -> Data {
    // Qwen 3.5 thinks aloud unless told not to; llama.cpp passes this to the chat template.
    try JSONEncoder().encode(
      Request(
        model: "default",
        messages: [Message(role: "system", content: system), Message(role: "user", content: user)],
        temperature: 0.2, stream: false, chatTemplateKwargs: ["enable_thinking": false],
        think: false))
  }

  /// The answer's text without the model's thinking.
  static func answer(from data: Data) throws -> String {
    let response = try JSONDecoder().decode(Response.self, from: data)
    return withoutThinking(response.choices?.first?.message?.content ?? "")
  }

  static func withoutThinking(_ text: String) -> String {
    text.replacingOccurrences(of: "(?s)<think>.*?</think>", with: "", options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }
}

/// llama.cpp's server, shipped inside Tarven, started only while translation work comes: no
/// shell, background priority, on 127.0.0.1 and a free port only, with this Mac's downloaded
/// model. It stops after two minutes without work, which frees its memory. Text goes to it over
/// the loopback connection in memory and is never written anywhere.
actor LlamaChatEngine: AIChatEngine {
  static let idleLimit: Duration = .seconds(120)
  private static let startTimeout: TimeInterval = 180

  private var process: Process?
  private var port = 0
  private var model: URL?
  private var idleStop: Task<Void, Never>?
  private var useCount = 0
  private let session: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 600
    configuration.urlCache = nil
    configuration.httpCookieStorage = nil
    configuration.connectionProxyDictionary = [:]
    return URLSession(configuration: configuration)
  }()

  func chat(modelPath: URL, system: String, user: String) async throws -> String {
    idleStop?.cancel()
    useCount += 1
    defer {
      useCount -= 1
      if useCount == 0 { scheduleIdleStop() }
    }
    let port = try await ensureRunning(modelPath)
    guard let url = URL(string: "http://127.0.0.1:\(port)/v1/chat/completions") else {
      throw AIEngineError.failed("llama.cpp's address is invalid.")
    }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.timeoutInterval = 600
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try AIChatProtocol.body(system: system, user: user)
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
      let status = (response as? HTTPURLResponse)?.statusCode ?? 0
      throw AIEngineError.failed("llama.cpp answered \(status).")
    }
    do { return try AIChatProtocol.answer(from: data) } catch {
      throw AIEngineError.failed("llama.cpp's answer couldn't be read.")
    }
  }

  func stop() {
    idleStop?.cancel()
    idleStop = nil
    if let process, process.isRunning { process.terminate() }
    process = nil
    model = nil
  }

  private func scheduleIdleStop() {
    idleStop?.cancel()
    idleStop = Task { [weak self] in
      do { try await Task.sleep(for: Self.idleLimit) } catch { return }
      await self?.stopIfIdle()
    }
  }

  private func stopIfIdle() {
    guard useCount == 0 else { return }
    stop()
  }

  private func ensureRunning(_ modelPath: URL) async throws -> Int {
    if let process, process.isRunning, model == modelPath { return port }
    stop()
    guard let program = AIHelperTools.llamaServer else {
      throw AIEngineError.missingProgram("llama.cpp")
    }
    let port = try AIHelperTools.freePort()
    let child = Process()
    AIHelperTools.configure(
      child, program: program,
      arguments: AIHelperTools.llamaArguments(
        modelPath: modelPath.path, port: port, threads: AIHelperTools.threads,
        graphicsChip: AIHelperTools.acceleration == "metal"),
      directory: modelPath.deletingLastPathComponent())
    // Its log goes nowhere.
    child.standardInput = FileHandle.nullDevice
    child.standardOutput = FileHandle.nullDevice
    child.standardError = FileHandle.nullDevice
    do { try child.run() } catch {
      throw AIEngineError.startFailed("llama.cpp couldn't be started.")
    }
    AIHelperTools.lowerPriority(child)
    process = child
    model = modelPath
    self.port = port
    try await waitUntilReady(port: port)
    return port
  }

  private func waitUntilReady(port: Int) async throws {
    guard let health = URL(string: "http://127.0.0.1:\(port)/health") else { return }
    let deadline = Date().addingTimeInterval(Self.startTimeout)
    while Date() < deadline {
      try Task.checkCancellation()
      guard let process, process.isRunning else {
        stop()
        throw AIEngineError.startFailed(
          "llama.cpp stopped while loading the model. The model may not suit this version.")
      }
      var request = URLRequest(url: health)
      request.timeoutInterval = 5
      if let (_, response) = try? await session.data(for: request),
        (response as? HTTPURLResponse)?.statusCode == 200
      {
        return
      }
      try await Task.sleep(for: .milliseconds(500))
    }
    stop()
    throw AIEngineError.startFailed("llama.cpp took too long to load the model.")
  }
}

// MARK: Speech recognition with whisper.cpp

/// whisper.cpp's command-line program, shipped inside Tarven, run once per stretch of sound
/// exactly as the server runs it: no shell, background priority, the sound as WAV on its standard
/// input and the words on its standard output. Nothing is written to disk.
struct WhisperSpeechEngine: AISpeechEngine {
  func recognize(modelPath: URL, pcm: Data, language: String) async throws -> [AIHelperWord] {
    guard let program = AIHelperTools.whisperCLI else {
      throw AIEngineError.missingProgram("whisper.cpp")
    }
    let arguments = AIHelperTools.whisperArguments(
      modelPath: modelPath.path, language: language, threads: AIHelperTools.threads)
    let output = try await ToolRun.run(
      program: program, arguments: arguments, input: WhisperOutput.wav(pcm: pcm),
      directory: modelPath.deletingLastPathComponent())
    guard output.status == 0 else {
      throw AIEngineError.failed("The speech recognizer stopped with an error.")
    }
    return WhisperOutput.parse(String(decoding: output.standardOutput, as: UTF8.self))
  }
}

/// Runs one tool to its end with its input and output in memory; cancelling stops it.
enum ToolRun {
  struct Output: Sendable {
    let status: Int32
    let standardOutput: Data
  }

  /// Holds the running process for cancellation from another thread.
  private final class Running: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    func set(_ process: Process) -> Bool {
      lock.lock()
      defer { lock.unlock() }
      self.process = process
      return !cancelled
    }

    var isCancelled: Bool {
      lock.lock()
      defer { lock.unlock() }
      return cancelled
    }

    func cancel() {
      lock.lock()
      cancelled = true
      let process = self.process
      lock.unlock()
      if let process, process.isRunning { process.terminate() }
    }
  }

  static func run(program: URL, arguments: [String], input: Data, directory: URL?) async throws
    -> Output
  {
    let running = Running()
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation {
        (continuation: CheckedContinuation<Output, Error>) in
        DispatchQueue.global(qos: .utility).async {
          let process = Process()
          AIHelperTools.configure(
            process, program: program, arguments: arguments, directory: directory)
          let stdin = Pipe()
          let stdout = Pipe()
          let stderr = Pipe()
          process.standardInput = stdin
          process.standardOutput = stdout
          process.standardError = stderr
          guard running.set(process) else {
            continuation.resume(throwing: CancellationError())
            return
          }
          do { try process.run() } catch {
            continuation.resume(
              throwing: AIEngineError.startFailed("The speech recognizer couldn't be started."))
            return
          }
          if running.isCancelled {
            if process.isRunning { process.terminate() }
            process.waitUntilExit()
            continuation.resume(throwing: CancellationError())
            return
          }
          AIHelperTools.lowerPriority(process)
          let group = DispatchGroup()
          let collected = Collected()
          let writer = stdin.fileHandleForWriting
          let reader = stdout.fileHandleForReading
          let errors = stderr.fileHandleForReading
          // Prevent SIGPIPE from terminating Tarven if whisper-cli exits before reading all WAV bytes.
          _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
          group.enter()
          DispatchQueue.global(qos: .utility).async {
            // The program may end early; its exit status says why.
            try? writer.write(contentsOf: input)
            try? writer.close()
            group.leave()
          }
          group.enter()
          DispatchQueue.global(qos: .utility).async {
            collected.output = (try? reader.readToEnd()) ?? Data()
            group.leave()
          }
          group.enter()
          DispatchQueue.global(qos: .utility).async {
            _ = try? errors.readToEnd()
            group.leave()
          }
          process.waitUntilExit()
          group.wait()
          if running.isCancelled {
            continuation.resume(throwing: CancellationError())
          } else {
            continuation.resume(
              returning: Output(status: process.terminationStatus, standardOutput: collected.output)
            )
          }
        }
      }
    } onCancel: {
      running.cancel()
    }
  }

  private final class Collected: @unchecked Sendable {
    var output = Data()
  }
}

/// whisper.cpp's input and output, as the server handles them (WhisperRecognizer.Wav and Parse).
enum WhisperOutput {
  /// 16-bit mono PCM at 16 kHz as a WAV file in memory, for the program's standard input.
  static func wav(pcm: Data, sampleRate: Int = 16_000) -> Data {
    let length = pcm.count - pcm.count % 2
    var data = Data(capacity: 44 + length)
    func text(_ value: String) { data.append(contentsOf: Array(value.utf8)) }
    func int32(_ value: Int) {
      withUnsafeBytes(of: UInt32(truncatingIfNeeded: value).littleEndian) {
        data.append(contentsOf: $0)
      }
    }
    func int16(_ value: Int) {
      withUnsafeBytes(of: UInt16(truncatingIfNeeded: value).littleEndian) {
        data.append(contentsOf: $0)
      }
    }
    text("RIFF")
    int32(36 + length)
    text("WAVE")
    text("fmt ")
    int32(16)
    int16(1)
    int16(1)
    int32(sampleRate)
    int32(sampleRate * 2)
    int16(2)
    int16(16)
    text("data")
    int32(length)
    data.append(pcm.prefix(length))
    return data
  }

  private static let line = try? NSRegularExpression(
    pattern: #"^\s*\[(\d+:\d+:\d+[.,]\d+)\s*-->\s*(\d+:\d+:\d+[.,]\d+)\]\s?(.*)$"#)

  /// Words from lines "[00:00:01.230 --> 00:00:01.560]  word". Lines without speech such as
  /// "[Music]" or "(applause)" are left out; punctuation on its own joins the word before it.
  static func parse(_ output: String) -> [AIHelperWord] {
    guard let line else { return [] }
    var words: [AIHelperWord] = []
    for raw in output.split(separator: "\n", omittingEmptySubsequences: false) {
      let value = String(raw).trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
      let range = NSRange(value.startIndex..., in: value)
      guard let match = line.firstMatch(in: value, range: range), match.numberOfRanges == 4,
        let startRange = Range(match.range(at: 1), in: value),
        let endRange = Range(match.range(at: 2), in: value),
        let textRange = Range(match.range(at: 3), in: value)
      else { continue }
      let text = value[textRange].trimmingCharacters(in: .whitespaces)
      if text.isEmpty || (text.hasPrefix("[") && text.hasSuffix("]"))
        || (text.hasPrefix("(") && text.hasSuffix(")"))
      {
        continue
      }
      guard let start = time(String(value[startRange])), let end = time(String(value[endRange]))
      else { continue }
      if let last = words.last, text.allSatisfy({ $0.isPunctuation }) {
        words[words.count - 1] = AIHelperWord(
          text: last.text + text, start: last.start, end: max(last.end, end))
        continue
      }
      words.append(AIHelperWord(text: text, start: start, end: max(start, end)))
    }
    return words
  }

  private static func time(_ text: String) -> Double? {
    let parts = text.split(separator: ":")
    guard parts.count == 3, let hours = Int(parts[0]), let minutes = Int(parts[1]),
      let seconds = Double(parts[2].replacingOccurrences(of: ",", with: "."))
    else { return nil }
    return Double(hours * 3600 + minutes * 60) + seconds
  }
}
