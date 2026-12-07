import CryptoKit
import Foundation

/// Why a downloaded model was refused.
enum AIHelperModelError: LocalizedError, Equatable {
  case wrongSize(expected: Int64, actual: Int64)
  case wrongChecksum
  case unreadable
  case invalidModelName
  case notEnoughSpace

  var errorDescription: String? {
    switch self {
    case .wrongSize:
      "The download wasn't complete, so it was deleted. Try again."
    case .wrongChecksum:
      "The downloaded file isn't the published model, so it was deleted. Try again."
    case .unreadable:
      "The downloaded model couldn't be read."
    case .invalidModelName:
      "The model name isn't valid."
    case .notEnoughSpace:
      "There isn’t enough free space on this Mac for this model."
    }
  }
}

/// A model file is used only when it is exactly the published one: its size and SHA-256 match.
enum AIHelperModelVerifier {
  /// Reads the file in pieces (models are gigabytes), never all at once.
  static func verify(file: URL, bytes: Int64, sha256: String) throws {
    let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
    guard let size = (attributes?[.size] as? NSNumber)?.int64Value else {
      throw AIHelperModelError.unreadable
    }
    guard size == bytes else { throw AIHelperModelError.wrongSize(expected: bytes, actual: size) }
    guard let handle = try? FileHandle(forReadingFrom: file) else {
      throw AIHelperModelError.unreadable
    }
    defer { try? handle.close() }
    var hash = SHA256()
    while true {
      try Task.checkCancellation()
      let piece: Data?
      do { piece = try handle.read(upToCount: 4 * 1024 * 1024) } catch {
        throw AIHelperModelError.unreadable
      }
      guard let piece, !piece.isEmpty else { break }
      hash.update(data: piece)
    }
    try Task.checkCancellation()
    let hex = hash.finalize().map { String(format: "%02x", $0) }.joined()
    guard hex.caseInsensitiveCompare(sha256) == .orderedSame else {
      throw AIHelperModelError.wrongChecksum
    }
  }
}

/// Reports a model download's progress and end from URLSession's delegate queue. It keeps only
/// Sendable closures and a lock; the closures hop to MainActor themselves
/// (docs/develop/SYSTEM_CALLBACKS.md).
final class AIHelperDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
  private let lock = NSLock()
  private let progress: @Sendable (Int64, Int64) -> Void
  /// Moves the finished file out of URLSession's temporary place before the callback returns.
  private let keep: @Sendable (URL) throws -> URL
  private var continuation: CheckedContinuation<URL, Error>?
  private var finished = false
  private var kept: Result<URL, Error>?

  init(
    progress: @escaping @Sendable (Int64, Int64) -> Void,
    keep: @escaping @Sendable (URL) throws -> URL
  ) {
    self.progress = progress
    self.keep = keep
  }

  /// The kept file once the download ended, or its error.
  func wait() async throws -> URL {
    try await withCheckedThrowingContinuation { continuation in
      lock.lock()
      if let kept {
        lock.unlock()
        continuation.resume(with: kept)
        return
      }
      self.continuation = continuation
      lock.unlock()
    }
  }

  private func finish(_ result: Result<URL, Error>) {
    lock.lock()
    guard !finished else {
      lock.unlock()
      return
    }
    finished = true
    let waiting = continuation
    continuation = nil
    if waiting == nil { kept = result }
    lock.unlock()
    waiting?.resume(with: result)
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest,
    completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    // Refuse redirects that downgrade a pinned-hash HTTPS model download to plain HTTP.
    completionHandler(request.url?.scheme?.lowercased() == "https" ? request : nil)
  }

  func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
  ) {
    progress(totalBytesWritten, totalBytesExpectedToWrite)
  }

  func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask,
    didFinishDownloadingTo location: URL
  ) {
    if let response = downloadTask.response as? HTTPURLResponse,
      !(200..<300).contains(response.statusCode)
    {
      finish(
        .failure(
          APIClientError.httpFailure(
            status: response.statusCode, retryAfter: nil, code: nil,
            message: "The model's download page answered \(response.statusCode).")))
      return
    }
    do { finish(.success(try keep(location))) } catch { finish(.failure(error)) }
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?
  ) {
    if let error { finish(.failure(error)) }
  }
}

/// The AI models on this Mac: downloaded once from the server's catalog (the same pinned files
/// the server would use) into this app's own data folder, verified by size and SHA-256, with
/// their size shown, and removable at any time. Nothing else is written there.
@MainActor
final class AIHelperModelStore: ObservableObject {
  /// Files on this Mac by name ("ggml-small.bin", "qwen3.5-4b.gguf") and size.
  @Published private(set) var files: [String: Int64] = [:]
  /// Downloads running: model id → share done (0…1).
  @Published private(set) var downloads: [String: Double] = [:]
  @Published private(set) var problems: [String: String] = [:]

  let root: URL
  var onFilesChanged: (@MainActor () -> Void)?
  private var tasks: [String: Task<Void, Never>] = [:]

  init(root: URL? = nil) {
    self.root =
      root
      ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Tarven AI Models", isDirectory: true)
    reload()
  }

  func reload() {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
    var found: [String: Int64] = [:]
    for name in names where Self.isModelFile(name) {
      let path = root.appendingPathComponent(name).path
      if let size = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? NSNumber {
        found[name] = size.int64Value
      }
    }
    if files != found {
      files = found
      onFilesChanged?()
    }
  }

  nonisolated static func isModelFile(_ name: String) -> Bool {
    guard !name.contains("/"), !name.contains("\\"), !name.contains("..") else { return false }
    if name.hasPrefix("ggml-"), name.hasSuffix(".bin") {
      return AIHelperModel.isSafeName(String(name.dropFirst(5).dropLast(4)))
    }
    if name.hasSuffix(".gguf") {
      return AIHelperModel.isSafeName(String(name.dropLast(5)))
    }
    return false
  }

  /// The names the server knows them by, for the heartbeat.
  func names(_ kind: AIHelperModel.Kind) -> [String] {
    files.keys.compactMap { file -> String? in
      switch kind {
      case .speech:
        guard file.hasPrefix("ggml-"), file.hasSuffix(".bin") else { return nil }
        return String(file.dropFirst(5).dropLast(4))
      case .translation:
        guard file.hasSuffix(".gguf") else { return nil }
        return String(file.dropLast(5))
      }
    }.sorted()
  }

  func isInstalled(_ model: AIHelperModel) -> Bool {
    model.hasSafeName && files[model.fileName] == model.bytes
  }

  func path(of model: AIHelperModel) -> URL { root.appendingPathComponent(model.fileName) }

  var totalBytes: Int64 { files.values.reduce(0, +) }

  /// The model used for a kind of work: the last one of the catalog's order this Mac has (the
  /// catalog lists them from smallest to best), or any it has before the catalog is known.
  func best(_ kind: AIHelperModel.Kind, catalog: [AIHelperModel]) -> URL? {
    let names = Set(names(kind))
    if let model = catalog.filter({ $0.kind == kind && $0.hasSafeName && names.contains($0.name) })
      .last
    {
      return path(of: model)
    }
    guard let name = names.sorted().last, AIHelperModel.isSafeName(name) else { return nil }
    return root.appendingPathComponent(kind == .speech ? "ggml-\(name).bin" : "\(name).gguf")
  }

  func download(_ model: AIHelperModel) {
    guard tasks[model.id] == nil, model.source.scheme?.lowercased() == "https" else { return }
    guard model.hasSafeName else {
      problems[model.id] = AIHelperModelError.invalidModelName.localizedDescription
      return
    }
    problems[model.id] = nil
    downloads[model.id] = 0
    let id = model.id
    tasks[id] = Task { [weak self] in
      guard let self else { return }
      do {
        try await self.fetch(model)
        self.problems[id] = nil
      } catch is CancellationError {
      } catch let urlError as URLError where urlError.code == .cancelled {
      } catch {
        self.problems[id] = error.localizedDescription
      }
      self.downloads[id] = nil
      self.tasks[id] = nil
      self.reload()
    }
  }

  func cancelDownload(_ model: AIHelperModel) {
    tasks[model.id]?.cancel()
  }

  func remove(_ model: AIHelperModel) {
    guard model.hasSafeName else { return }
    cancelDownload(model)
    try? FileManager.default.removeItem(at: path(of: model))
    problems[model.id] = nil
    reload()
  }

  private func fetch(_ model: AIHelperModel) async throws {
    guard model.hasSafeName else { throw AIHelperModelError.invalidModelName }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let available =
      (try? root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        .volumeAvailableCapacityForImportantUsage) ?? Int64.max
    guard model.bytes <= 0 || model.bytes + 1_000_000_000 < available else {
      throw AIHelperModelError.notEnoughSpace
    }
    let partial = root.appendingPathComponent(".\(model.fileName).download")
    try? FileManager.default.removeItem(at: partial)
    let id = model.id
    let delegate = AIHelperDownloadDelegate(
      progress: { [weak self] received, total in
        let share = total > 0 ? Double(received) / Double(total) : 0
        Task { @MainActor in
          guard let self, self.downloads[id] != nil else { return }
          self.downloads[id] = min(max(share, 0), 1)
        }
      },
      keep: { location in
        try? FileManager.default.removeItem(at: partial)
        try FileManager.default.moveItem(at: location, to: partial)
        return partial
      })
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 60
    configuration.timeoutIntervalForResource = 6 * 60 * 60
    let session = URLSession(
      configuration: configuration, delegate: delegate, delegateQueue: nil)
    defer { session.finishTasksAndInvalidate() }
    let task = session.downloadTask(with: model.source)
    let file: URL
    do {
      file = try await withTaskCancellationHandler {
        task.resume()
        return try await delegate.wait()
      } onCancel: {
        task.cancel()
      }
    } catch {
      try? FileManager.default.removeItem(at: partial)
      throw error
    }
    let (bytes, sha256) = (model.bytes, model.sha256)
    do {
      try await Task.detached(priority: .utility) {
        try AIHelperModelVerifier.verify(file: file, bytes: bytes, sha256: sha256)
      }.value
      try Task.checkCancellation()
    } catch {
      try? FileManager.default.removeItem(at: file)
      throw error
    }
    let target = path(of: model)
    try? FileManager.default.removeItem(at: target)
    try FileManager.default.moveItem(at: file, to: target)
  }
}
