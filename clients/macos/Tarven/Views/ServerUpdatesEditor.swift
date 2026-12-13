import SwiftUI

/// The installed and the newest version of a Linux server installed from the package, with one
/// click to look for or install an update. The server's own root-run updater does the work.
struct ServerUpdatesEditor: View {
  @EnvironmentObject private var model: AppModel
  let client: APIClient
  @State private var status: ServerUpdateStatus?
  @State private var loaded = false
  @State private var working = false
  @State private var confirmingInstall = false
  @State private var message: String?
  /// A check or an installation this Mac started, followed until it has an answer.
  @State private var operation: ServerUpdateOperation?
  /// The answer, which stays until the next check or installation.
  @State private var result: ServerUpdateResult?

  var body: some View {
    Group {
      if let status, status.available {
        TarvenSettingsSection(
          "Server updates",
          symbol: "arrow.down.circle",
          description:
            "Tarven Server looks for a new version once a day and when you open this page. Installing waits for you."
        ) {
          VStack(alignment: .leading, spacing: 12) {
            LabeledContent("Installed", value: status.installed)
            if let newest = status.newest, status.updateAvailable {
              LabeledContent("Available", value: newest)
            }
            if operation != nil || busy(status) {
              let reconnecting = operation?.reconnecting ?? false
              let text =
                operation?.progressText(status: status, reconnecting: reconnecting)
                ?? status.phaseText(reconnecting: reconnecting)
              VStack(alignment: .leading, spacing: 6) {
                if let fraction = status.progressFraction(reconnecting: reconnecting) {
                  ProgressView(value: fraction, total: 1.0)
                    .progressViewStyle(.linear)
                } else {
                  ProgressView()
                    .progressViewStyle(.linear)
                }
                HStack(spacing: 8) {
                  Text(text)
                    .font(.tarven(.callout))
                    .foregroundStyle(.tarvenTextMuted)
                  Spacer(minLength: 8)
                  if let percent = status.displayPercent(reconnecting: reconnecting) {
                    Text("\(percent)%")
                      .font(.tarven(.callout).monospacedDigit())
                      .foregroundStyle(.tarvenTextMuted)
                      .accessibilityIdentifier("server-update-percent")
                  }
                }
              }
              .frame(maxWidth: 520, alignment: .leading)
              .accessibilityIdentifier("server-update-progress")
            } else if let result, !result.contradicts(status) {
              Label(result.text, systemImage: result.symbol)
                .foregroundStyle(result.tone.style)
                .fontWeight(result.tone == .quiet ? .regular : .semibold)
                .accessibilityIdentifier("server-update-result")
            } else if status.updateAvailable, status.state == "idle" {
              // A new version is the one thing on this page that asks for something: in the
              // accent color, never the green of "all is well".
              Label(summary(status), systemImage: symbol(status))
                .foregroundStyle(.tint)
                .fontWeight(.medium)
                .accessibilityIdentifier("server-update-state")
            } else {
              Label(summary(status), systemImage: symbol(status))
                .foregroundStyle(status.state == "failed" ? .orange : .secondary)
                .accessibilityIdentifier("server-update-state")
            }
            if operation == nil, status.state == "failed", let failure = status.message {
              Text(failure).font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted).textSelection(
                .enabled)
            }
            HStack {
              Button("Check now") { start(.check) }
                .disabled(operation != nil || busy(status) || working)
                .accessibilityIdentifier("server-update-check")
              if status.updateAvailable {
                Button("Install update…") { confirmingInstall = true }
                  .buttonStyle(TarvenPrimaryActionButtonStyle())
                  .disabled(operation != nil || busy(status) || working)
                  .accessibilityIdentifier("server-update-install")
              }
            }
            if let message { ErrorBanner(message: message, inline: true) }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("server-updates")
        .confirmationDialog(
          "Install Tarven Server \(status.newest ?? "")?",
          isPresented: $confirmingInstall, titleVisibility: .visible
        ) {
          Button("Install update") { start(.install) }
          Button("Cancel", role: .cancel) {}
        } message: {
          Text(
            "The server stops for about a minute while it updates; playback pauses meanwhile. Accounts, library and settings stay."
          )
        }
      } else {
        TarvenSettingsSection("Server updates", symbol: "arrow.down.circle") {
          if let message {
            ErrorBanner(
              message: message, retry: { Task { await load() } }, retryDisabled: working,
              inline: true)
          } else {
            Text(
              status == nil && !loaded
                ? "Checking server update support…"
                : "This server is updated outside this page. A server hosted by this Mac is updated with the Mac app."
            )
            .foregroundStyle(.tarvenTextMuted)
          }
        }
      }
    }
    .task(id: model.administrationGeneration) {
      // A check or an installation that is running keeps its own reading below.
      guard operation == nil else { return }
      await load()
      // The server's daily look often misses its time while the computer sleeps, so an answer
      // older than an hour is asked for again when the page opens.
      if let status, ServerUpdateOperation.wantsFreshCheck(status) { start(.check) }
    }
    .task(id: operation?.id) { await follow() }
    // While an installation is followed here, the Dock icon shows its percent too.
    .onChange(of: dockProgress, initial: true) { _, reading in
      if let reading {
        TarvenDockProgress.show(reading.fraction, for: .serverUpdate)
      } else {
        TarvenDockProgress.clear(.serverUpdate)
      }
    }
    .onDisappear { TarvenDockProgress.clear(.serverUpdate) }
    .task(id: operation == nil && busy(status)) {
      // A check or installation the server is running is picked up without a click.
      guard operation == nil, busy(status) else { return }
      while !Task.isCancelled, operation == nil, busy(status) {
        do { try await Task.sleep(for: .milliseconds(1500)) } catch { return }
        await load(quietly: true)
      }
    }
  }

  /// What the Dock shows: an installation this page follows, until it is done, failed or left.
  private var dockProgress: ServerUpdateDockReading? {
    ServerUpdateDockReading(
      status: status, followingInstall: operation?.kind == .install,
      followingSomething: operation != nil, reconnecting: operation?.reconnecting ?? false)
  }

  private func busy(_ status: ServerUpdateStatus?) -> Bool {
    status?.state == "checking" || status?.state == "installing"
  }

  private func summary(_ status: ServerUpdateStatus) -> String {
    switch status.state {
    case "checking": return "Looking for a new version…"
    case "installing":
      return "Installing \(status.newest ?? "the update")… Tarven reconnects by itself."
    case "failed": return "The last update did not work."
    default:
      if status.updateAvailable { return "A new version is ready to install." }
      guard let checked = status.checkedDate else { return "Not checked yet." }
      return "Up to date, checked \(checked.formatted(.relative(presentation: .named)))"
    }
  }

  private func symbol(_ status: ServerUpdateStatus) -> String {
    switch status.state {
    case "failed": "exclamationmark.triangle"
    case "checking", "installing": "arrow.triangle.2.circlepath"
    default: status.updateAvailable ? "arrow.down.circle.fill" : "checkmark.circle"
    }
  }

  private func load(quietly: Bool = false) async {
    defer { loaded = true }
    let scope = ServerAdministrationScope(model: model, generation: model.administrationGeneration)
    do {
      status = try await model.currentAdministration {
        try await scope.request { try await client.serverUpdates() }
      }
      message = nil
    } catch let failure as APIClientError where failure.httpStatus == 404 {
      // Servers before 1.8.7 cannot update from the app.
      status = nil
    } catch {
      if !quietly { message = scope.message(for: error) }
    }
  }

  /// Asks the server to check or install, then follows it until there is an answer.
  private func start(_ kind: ServerUpdateOperation.Kind) {
    guard operation == nil, !working, let current = status else { return }
    let scope = ServerAdministrationScope(model: model, generation: model.administrationGeneration)
    working = true
    message = nil
    result = nil
    Task {
      defer { working = false }
      do {
        let answer = try await model.currentAdministration {
          try await scope.request {
            kind == .install
              ? try await client.installServerUpdate() : try await client.checkServerUpdates()
          }
        }
        status = answer
        operation = ServerUpdateOperation(kind: kind, before: current)
      } catch {
        message = scope.message(for: error)
      }
    }
  }

  /// Reads the status every few seconds until the check or installation has an answer. An
  /// installation restarts the server, so a server out of reach for a while is expected then.
  private func follow() async {
    guard let running = operation else { return }
    var current = running
    while !Task.isCancelled {
      do { try await Task.sleep(for: .milliseconds(1500)) } catch { return }
      guard operation?.id == running.id else { return }
      do {
        let read = try await client.serverUpdates()
        status = read
        current.reconnecting = false
        if let answer = current.outcome(of: read) {
          result = answer
          operation = nil
          return
        }
      } catch {
        // Only an installation restarts the server; a check simply asks again.
        current.reconnecting = current.kind == .install
        // After the restart, management may need unlocking again; the server's public
        // information still tells which version now runs.
        if current.kind == .install, let info = try? await client.serverInfo(),
          let answer = current.outcome(serverVersion: info.version)
        {
          result = answer
          operation = nil
          await load(quietly: true)
          return
        }
        if current.timedOut {
          result =
            current.kind == .install
            ? .notFinished : .unanswered
          operation = nil
          return
        }
      }
      operation = current
    }
  }
}

/// The Dock bar for a server installation: its fraction, or nil while the server reports none.
struct ServerUpdateDockReading: Equatable {
  let fraction: Double?

  /// Only an installation shows, one this Mac started or one the page picked up while it runs;
  /// a check, a finished or a failed update shows nothing.
  init?(
    status: ServerUpdateStatus?, followingInstall: Bool, followingSomething: Bool,
    reconnecting: Bool
  ) {
    guard let status else { return nil }
    let shows =
      followingInstall
      ? status.state != "failed" : !followingSomething && status.state == "installing"
    guard shows else { return nil }
    fraction = status.progressFraction(reconnecting: reconnecting)
  }
}

/// A check or an installation of a server update started from this Mac.
struct ServerUpdateOperation: Identifiable, Equatable {
  enum Kind: Equatable { case check, install }
  let id = UUID()
  let kind: Kind
  let installedBefore: String
  let checkedBefore: String?
  let startedAt: Date
  var reconnecting = false
  /// How long an answer may take: installing downloads and restarts the server.
  var limit: TimeInterval { kind == .install ? 600 : 120 }

  /// Whether the page should look again when it opens: the server is idle and its last answer
  /// is missing or older than an hour.
  static func wantsFreshCheck(_ status: ServerUpdateStatus, now: Date = Date()) -> Bool {
    guard status.available, status.state == "idle" else { return false }
    guard let checked = status.checkedDate else { return true }
    return now.timeIntervalSince(checked) > 3600
  }

  init(kind: Kind, before: ServerUpdateStatus, startedAt: Date = Date()) {
    self.kind = kind
    installedBefore = before.installed
    checkedBefore = before.checkedAt
    self.startedAt = startedAt
  }

  func timedOut(at now: Date) -> Bool { now.timeIntervalSince(startedAt) > limit }
  var timedOut: Bool { timedOut(at: Date()) }

  func progressText(status: ServerUpdateStatus, reconnecting: Bool) -> String {
    if reconnecting {
      return kind == .check ? "Checking GitHub for updates…" : "Waiting for server to restart…"
    }
    if status.phase != nil || status.state == "checking" || status.state == "installing" {
      return status.phaseText(reconnecting: false)
    }
    switch kind {
    case .check: return "Checking GitHub for updates…"
    case .install:
      if let newest = status.newest {
        return "Installing \(newest)… The server restarts by itself."
      }
      return "Preparing server update…"
    }
  }

  /// An installation that the public server information already shows as done.
  func outcome(serverVersion: String) -> ServerUpdateResult? {
    guard kind == .install else { return nil }
    let before = installedBefore.split(separator: " ").first.map(String.init) ?? installedBefore
    return serverVersion != before ? .installed(serverVersion) : nil
  }

  /// The answer once the server has one, or nil while it still works on it.
  func outcome(of status: ServerUpdateStatus, now: Date = Date()) -> ServerUpdateResult? {
    switch kind {
    case .install:
      // An earlier failure may still stand in the status file for a moment, as with a check.
      if status.state == "failed" {
        let fresh = status.checkedAt != checkedBefore || now.timeIntervalSince(startedAt) > 20
        return fresh ? .failed(status.message) : (timedOut(at: now) ? .notFinished : nil)
      }
      if status.installed != installedBefore { return .installed(status.installed) }
      if status.state == "idle", now.timeIntervalSince(startedAt) > 20 {
        return .notInstalled(status.installed)
      }
      return timedOut(at: now) ? .notFinished : nil
    case .check:
      // The server's root-run updater takes the request a moment after it is left; until it has
      // written its own answer, the status file still holds the previous check. Only a newer
      // answer counts, so an old "up to date" is never shown as this check's result.
      let fresh = status.checkedAt != checkedBefore || now.timeIntervalSince(startedAt) > 30
      if status.state == "failed" {
        return fresh ? .failed(status.message) : (timedOut(at: now) ? .unanswered : nil)
      }
      guard status.state == "idle", fresh else { return timedOut(at: now) ? .unanswered : nil }
      if let newest = status.newest, status.updateAvailable { return .available(newest) }
      return .upToDate(status.installed)
    }
  }
}

/// What a check or installation came to, shown until the next one.
enum ServerUpdateResult: Equatable {
  case installed(String)
  case notInstalled(String)
  case notFinished
  case available(String)
  case upToDate(String)
  case unanswered
  case failed(String?)

  var text: String {
    switch self {
    case .installed(let version): "Done. Tarven Server \(version) is installed and running."
    case .notInstalled(let version):
      "The update was not installed. Tarven Server stays on \(version)."
    case .notFinished: "The update did not finish in ten minutes. Check the server, then try again."
    case .available(let version): "Tarven Server \(version) is ready to install."
    case .upToDate(let version): "No new version found. Tarven Server \(version) is up to date."
    case .unanswered: "The server did not answer the check. Try again later."
    case .failed(let reason):
      reason ?? "The update did not work. Tarven Server keeps its previous version."
    }
  }

  var symbol: String {
    switch self {
    case .installed: "checkmark.circle.fill"
    case .upToDate: "checkmark.circle"
    case .available: "arrow.down.circle.fill"
    default: "exclamationmark.triangle.fill"
    }
  }

  enum Tone {
    /// Nothing to do: the plain text color, so it is never mistaken for news.
    case quiet
    /// A new version waits for the owner.
    case news
    /// An installation that finished.
    case done
    case problem

    var style: AnyShapeStyle {
      switch self {
      case .quiet: AnyShapeStyle(.secondary)
      case .news: AnyShapeStyle(.tint)
      case .done: AnyShapeStyle(.green)
      case .problem: AnyShapeStyle(.orange)
      }
    }
  }

  var tone: Tone {
    switch self {
    case .upToDate: .quiet
    case .available: .news
    case .installed: .done
    default: .problem
    }
  }

  var isProblem: Bool { tone == .problem }

  /// An answer the server's status has moved past since, such as "up to date" while a newer
  /// version is known now; the status then speaks instead.
  func contradicts(_ status: ServerUpdateStatus) -> Bool {
    switch self {
    case .upToDate: status.updateAvailable
    case .available: !status.updateAvailable
    default: false
    }
  }
}
