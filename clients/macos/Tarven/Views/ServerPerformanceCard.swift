import SwiftUI

/// Settings › Server › Performance: what the server measured about itself. Response times per
/// endpoint and slow database queries of the last days, so "is it faster?" has an answer.
struct ServerPerformanceCard: View {
  @EnvironmentObject private var model: AppModel
  let client: APIClient
  @State private var performance: ServerPerformanceResponse?
  @State private var state = ServerPerformanceLoadState.loading
  @State private var message: String?
  @State private var resetting = false

  var body: some View {
    // The section is always there: while loading, when the server is too old for it and when
    // loading failed, it says so instead of leaving the page empty (owner, 30.11.2026).
    TarvenSettingsSection(
      "Performance", symbol: "speedometer",
      description: performance.map {
        "How long the server takes to answer, measured by the server since \(ServerDateText.display($0.since)). Streams and waiting requests are left out."
      } ?? "How long the server takes to answer and which database queries were slow."
    ) {
      Group {
        if let performance {
          measured(performance)
        } else {
          switch state {
          case .loading:
            HStack(spacing: 8) {
              TarvenDelayedProgress(controlSize: .small)
              Text("Loading measurements…").foregroundStyle(.tarvenTextMuted)
            }
          case .unavailable:
            Text(
              "This server doesn't measure its performance yet. Update the server to see it here."
            )
            .foregroundStyle(.tarvenTextMuted)
          case .failed(let text):
            ErrorBanner(message: text, retry: { Task { await load() } }, inline: true)
          case .loaded:
            EmptyView()
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .task(id: model.administrationGeneration) { await load() }
  }

  @ViewBuilder private func measured(_ performance: ServerPerformanceResponse) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 24) {
        metric("Requests", performance.requests.formatted())
        metric(
          "95 % Answered within", ServerPerformanceText.duration(performance.p95Milliseconds))
        metric("Slow queries", "\(performance.slowQueries.filter { !$0.warmUp }.count)")
        Spacer()
        Button("Reset measurements") { Task { await reset() } }
          .disabled(resetting || model.profile?.user?.role != .owner)
      }
      if performance.endpoints.isEmpty {
        Text("Nothing measured yet.").font(.tarven(.caption)).foregroundStyle(.tarvenTextMuted)
      } else {
        Text("Slowest endpoints").font(.tarven(.caption, emphasized: true)).foregroundStyle(
          .tarvenTextMuted)
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
          GridRow {
            Text("Endpoint")
            Text("Requests").gridColumnAlignment(.trailing)
            Text("Median").gridColumnAlignment(.trailing)
            Text("95 %").gridColumnAlignment(.trailing)
            Text("Slowest").gridColumnAlignment(.trailing)
            Text("Queries").gridColumnAlignment(.trailing)
          }
          .font(.tarven(.caption2)).foregroundStyle(.tarvenTextMuted)
          ForEach(performance.endpoints.prefix(10)) { endpoint in
            GridRow {
              Text("\(endpoint.method) \(ServerPerformanceText.route(endpoint.route))")
                .lineLimit(1).truncationMode(.middle)
                .help(endpoint.method + " " + endpoint.route)
              Text(endpoint.count.formatted())
              Text(ServerPerformanceText.duration(endpoint.medianMilliseconds))
              Text(ServerPerformanceText.duration(endpoint.p95Milliseconds))
                .foregroundStyle(
                  endpoint.p95Milliseconds >= Double(performance.slowRequestMilliseconds)
                    ? .orange : .primary)
              Text(ServerPerformanceText.duration(endpoint.maxMilliseconds))
              Text(String(format: "%.1f", endpoint.queriesPerRequest))
            }
            .font(.tarven(.caption).monospacedDigit())
          }
        }
      }
      if !performance.slowQueries.isEmpty {
        Divider()
        Text(
          "Slow Database Queries (\(performance.slowQueries.count), over \(performance.slowQueryMilliseconds) ms)"
        )
        .font(.tarven(.caption, emphasized: true))
        .foregroundStyle(.tarvenTextMuted)
        VStack(alignment: .leading, spacing: 8) {
          // Two slow runs of one statement in the same instant share an id, so the
          // place in the list is the identity.
          ForEach(Array(performance.slowQueries.prefix(10).enumerated()), id: \.offset) {
            _, query in
            VStack(alignment: .leading, spacing: 2) {
              HStack {
                Text(
                  "\(ServerPerformanceText.duration(query.milliseconds)), \(query.kind)"
                )
                .font(.tarven(.caption, emphasized: true))
                if query.warmUp {
                  Text("while starting").font(.tarven(.caption2)).foregroundStyle(.tarvenTextMuted)
                }
                Spacer()
                Text(ServerDateText.display(query.at)).font(.tarven(.caption2))
                  .foregroundStyle(.tarvenTextMuted)
              }
              if let endpoint = query.endpoint {
                Text(endpoint).font(.tarven(.caption2)).foregroundStyle(.tarvenTextMuted)
              }
              Text(query.statement).font(TarvenType.mono).textSelection(.enabled)
                .lineLimit(4)
            }
          }
          if performance.slowQueries.count > 10 {
            Text("Showing the 10 most recent of \(performance.slowQueries.count) slow queries.")
              .font(.tarven(.caption2))
              .foregroundStyle(.tarvenTextMuted)
          }
        }
      }
      if let message { ErrorBanner(message: message, inline: true) }
    }
  }

  private func metric(_ title: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(value).font(.tarven(.callout, emphasized: true)).monospacedDigit()
      Text(title).font(.tarven(.caption2)).foregroundStyle(.tarvenTextMuted)
    }
  }

  private func load() async {
    // A load that was cut off without the page going away (for example by a newer settings
    // load) tries once more instead of leaving the section empty.
    for attempt in 0..<2 {
      let scope = ServerAdministrationScope(
        model: model, generation: model.administrationGeneration)
      do {
        performance = try await model.currentAdministration {
          try await scope.request { try await client.serverPerformance() }
        }
        state = .loaded
        message = nil
        return
      } catch let failure as APIClientError where failure.httpStatus == 404 {
        performance = nil
        state = .unavailable
        return
      } catch {
        if Task.isCancelled { return }
        let shown = ServerPerformanceLoadState.failure(
          for: error, message: scope.message(for: error), attempt: attempt)
        if let shown {
          if performance == nil {
            state = shown
          } else if case .failed(let text) = shown {
            message = text
          }
          return
        }
      }
    }
  }

  private func reset() async {
    resetting = true
    defer { resetting = false }
    let scope = ServerAdministrationScope(model: model, generation: model.administrationGeneration)
    do {
      try await model.currentAdministration {
        try await scope.request { try await client.resetServerPerformance() }
      }
      await load()
    } catch {
      message = scope.message(for: error)
    }
  }
}

/// What the Performance section shows before measurements are there.
enum ServerPerformanceLoadState: Equatable {
  case loading, loaded, unavailable
  case failed(String)

  /// nil: try once more. A cut-off load (no message) is retried once; after that it says so.
  static func failure(for error: Error, message: String?, attempt: Int) -> Self? {
    if let message { return .failed(message) }
    return attempt == 0 ? nil : .failed("The measurements couldn't be loaded.")
  }
}
