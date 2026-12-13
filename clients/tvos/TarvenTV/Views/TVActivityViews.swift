import Charts
import SwiftUI

extension Color {
  /// A color from 0xRRGGBB, for Wrapped's fixed palette.
  init(wrappedHex hex: UInt32) {
    self.init(
      red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
      blue: Double(hex & 0xFF) / 255)
  }
}

/// What this profile watched, grouped by day, newest first (copied from the iPhone app). Press
/// and hold a title to remove it.
struct TVWatchHistoryView: View {
  @EnvironmentObject private var model: TVAppModel
  @State private var items: [TVWatchHistoryItem] = []
  @State private var total = 0
  @State private var loading = true
  @State private var loadingMore = false
  @State private var error: String?
  @State private var confirmClear = false
  @State private var openingDetail: TVHistoryDetailTarget?
  @State private var openingItemID: UUID?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 34) {
        HStack {
          Text("Watch history").font(TVType.pageTitle).foregroundStyle(.tarvenText)
          Spacer()
          if !items.isEmpty {
            Button("Clear history", role: .destructive) { confirmClear = true }
              .buttonStyle(TVButtonStyle(kind: .destructive))
              .focusEffectDisabled()
              .accessibilityIdentifier("history-clear")
          }
        }
        if loading && items.isEmpty {
          ProgressView().frame(maxWidth: .infinity).padding(.top, 120)
        } else if let error, items.isEmpty {
          VStack(spacing: 20) {
            TVErrorText(message: error)
            Button("Try again") { Task { await load() } }
              .buttonStyle(TVButtonStyle(kind: .primary))
              .focusEffectDisabled()
          }
          .frame(maxWidth: .infinity).padding(.top, 80)
        } else if items.isEmpty {
          Text("Titles you watch on any device appear here.")
            .font(TVType.body).foregroundStyle(.tarvenTextMuted)
            .frame(maxWidth: .infinity).padding(.top, 120)
            // Something on the page must hold the focus; otherwise it falls to the tab bar and
            // Menu leaves the app instead of going back to the profile page.
            .focusable()
        }
        ForEach(TVWatchTime.days(items), id: \.title) { day in
          VStack(alignment: .leading, spacing: 16) {
            Text(day.title).font(TVType.section).foregroundStyle(.tarvenTextMuted)
            ForEach(day.items) { item in
              Button {
                Task { await open(item) }
              } label: {
                TVHistoryRow(item: item)
              }
              .buttonStyle(TVButtonStyle(kind: .row))
              .focusEffectDisabled()
              .disabled(openingItemID != nil)
              .contextMenu {
                Button("Remove from history", role: .destructive) { Task { await remove(item) } }
              }
              .onAppear { if item.id == items.last?.id { Task { await loadMore() } } }
              .accessibilityHint("Opens details. Press and hold to remove it from the history.")
            }
          }
        }
        if loadingMore { ProgressView().frame(maxWidth: .infinity) }
        // A failed next page or removal stays visible below the rows it could not change.
        if let error, !items.isEmpty {
          VStack(spacing: 20) {
            TVErrorText(message: error)
            Button("Try again") {
              Task { if items.count < total { await loadMore() } else { await load() } }
            }
            .buttonStyle(TVButtonStyle(kind: .primary))
            .focusEffectDisabled()
          }
          .frame(maxWidth: .infinity)
        }
      }
      .padding(.horizontal, TVDesign.pagePadding).padding(.vertical, 40)
    }
    .background(TVDesign.canvas.ignoresSafeArea())
    .confirmationDialog(
      "Clear the whole watch history of this profile?", isPresented: $confirmClear,
      titleVisibility: .visible
    ) {
      Button("Clear history", role: .destructive) { Task { await clear() } }
    } message: {
      Text("Progress and watched marks stay as they are.")
    }
    .navigationDestination(item: $openingDetail) { target in
      TVDetailView(
        id: target.id, initial: target.initial, selectedEpisodeID: target.selectedEpisodeID)
    }
    .task { await load() }
  }

  private func open(_ item: TVWatchHistoryItem) async {
    guard openingItemID == nil, let client = model.client else { return }
    openingItemID = item.id
    defer { openingItemID = nil }
    do {
      let plan = try await client.playbackPlan(mediaID: item.mediaId)
      if let target = plan.target {
        let detailID = plan.seriesId ?? target.detailID
        openingDetail = TVHistoryDetailTarget(
          id: detailID, initial: target,
          selectedEpisodeID: item.kind == "episode" ? item.mediaId : nil)
        error = nil
        return
      }
      if item.kind != "episode" {
        let detail = try await client.detail(id: item.mediaId)
        openingDetail = TVHistoryDetailTarget(
          id: detail.item.id, initial: detail.item, selectedEpisodeID: nil)
        error = nil
      }
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func load() async {
    guard let client = model.client else { return }
    loading = true
    defer { loading = false }
    do {
      let page = try await client.history(offset: 0)
      items = page.items
      total = page.total
      error = nil
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func loadMore() async {
    guard !loadingMore, items.count < total, let client = model.client else { return }
    loadingMore = true
    defer { loadingMore = false }
    do {
      let page = try await client.history(offset: items.count)
      let known = Set(items.map(\.id))
      items += page.items.filter { !known.contains($0.id) }
      total = page.total
      error = nil
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func remove(_ item: TVWatchHistoryItem) async {
    guard let client = model.client else { return }
    do {
      try await client.deleteHistoryItem(id: item.id)
      items.removeAll { $0.id == item.id }
      total = max(0, total - 1)
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func clear() async {
    guard let client = model.client else { return }
    do {
      try await client.clearHistory()
      items = []
      total = 0
    } catch {
      self.error = error.localizedDescription
    }
  }
}

private struct TVHistoryDetailTarget: Hashable {
  let id: UUID
  let initial: TVCatalogItem
  let selectedEpisodeID: UUID?

  static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.id == rhs.id && lhs.selectedEpisodeID == rhs.selectedEpisodeID
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(id)
    hasher.combine(selectedEpisodeID)
  }
}

private struct TVHistoryRow: View {
  let item: TVWatchHistoryItem

  var body: some View {
    HStack(spacing: 24) {
      TVArtworkView(
        artwork: item.poster, width: 320, symbol: item.kind == "episode" ? "tv" : "film"
      )
      .frame(width: 80, height: 120)
      .clipShape(RoundedRectangle(cornerRadius: TVCorners.artwork, style: .continuous))
      VStack(alignment: .leading, spacing: 6) {
        Text(item.title).font(TVType.bodyEmphasis).foregroundStyle(.tarvenText).lineLimit(1)
        if let eyebrow = item.eyebrow, !eyebrow.isEmpty {
          Text(eyebrow).font(TVType.caption).foregroundStyle(.tarvenTextMuted).lineLimit(1)
        }
        HStack(spacing: 16) {
          if item.isCompleted {
            Label("Finished", tarvenIcon: "checkmark.circle.fill")
          } else {
            TVProgressBar(fraction: item.fraction).frame(width: 90)
          }
          Text(TVWatchTime.text(seconds: Int(item.secondsWatched)))
          if let date = item.watchedDate {
            Text(date.formatted(date: .omitted, time: .shortened))
          }
        }
        .font(TVType.caption).foregroundStyle(.tarvenTextMuted)
      }
      Spacer()
    }
    // Inside the row's rounded shape, so the poster never reaches past its corners.
    .padding(14)
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}

struct TVWrappedLaunch: Identifiable, Equatable {
  let year: Int
  var month: Int? = nil
  var id: String { "\(year)-\(month ?? 0)" }
}

/// Watch time, streaks, the last weeks as a chart, favorite titles and genres, a year in review
/// and Wrapped, for this profile (copied from the iPhone app).
struct TVStatisticsView: View {
  @EnvironmentObject private var model: TVAppModel
  @State private var stats: TVUserStatistics?
  @State private var review: TVYearInReview?
  /// The year `review` and `reviewError` belong to, so another year's numbers never show.
  @State private var reviewYear: Int?
  @State private var reviewError: String?
  @State private var year = Calendar.current.component(.year, from: Date())
  @State private var wrappedYear: TVWrappedLaunch?
  @State private var archiveYear: Int?
  @State private var error: String?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 40) {
        Text("Statistics").font(TVType.pageTitle).foregroundStyle(.tarvenText)
        if let stats {
          let showMonthlyBanner =
            model.capabilities?.supportsMonthlyWrapped == true
            && TVWrapped.readyMonthAvailable(availableMonths: stats.monthsAvailable)
          let monthlyYears =
            model.capabilities?.supportsMonthlyWrapped == true
            ? TVWrapped.wrappedYears(
              activityYears: stats.yearsAvailable ?? [], availableMonths: stats.monthsAvailable)
            : []
          let hasInteractiveControls =
            showMonthlyBanner || !monthlyYears.isEmpty || !(stats.yearsAvailable ?? []).isEmpty
          HStack(spacing: 24) {
            tile("Total", TVWatchTime.text(hours: stats.totalHoursWatched), symbol: "clock")
            tile(
              "Last 7 days", TVWatchTime.text(hours: stats.hoursPast7Days ?? 0), symbol: "calendar")
            tile("Current streak", days(stats.currentStreakDays ?? 0), symbol: "flame.fill")
            tile(
              "Finished", "\(Int((stats.completionRate ?? 0).rounded()))%",
              symbol: "checkmark.circle")
          }
          // When there are no Wrapped or Year buttons, keep focus inside the page so Menu returns
          // to Profile instead of leaving the app.
          .focusable(!hasInteractiveControls)
          if showMonthlyBanner { monthlyWrapped }
          if !monthlyYears.isEmpty {
            monthlyArchive(stats.yearsAvailable ?? [], availableMonths: stats.monthsAvailable)
          }
          weeks(stats.hoursByWeek ?? [])
          HStack(alignment: .top, spacing: 40) {
            ranking("Top titles", stats.topTitles ?? [])
            ranking("Top genres", stats.topGenres ?? [])
          }
          yearInReview(stats.yearsAvailable ?? [])
        } else if let error {
          VStack(spacing: 20) {
            TVErrorText(message: error)
            Button("Try again") { Task { await load() } }
              .buttonStyle(TVButtonStyle(kind: .primary))
              .focusEffectDisabled()
          }
          .frame(maxWidth: .infinity).padding(.top, 80)
        } else {
          ProgressView().frame(maxWidth: .infinity).padding(.top, 120)
        }
      }
      .padding(.horizontal, TVDesign.pagePadding).padding(.vertical, 40)
    }
    .background(TVDesign.canvas.ignoresSafeArea())
    .task { await load() }
    .task(id: year) { await loadReview() }
    .fullScreenCover(item: $wrappedYear) { launch in
      TVWrappedView(launch: launch).environmentObject(model)
    }
  }

  private func tile(_ title: String, _ value: String, symbol: String) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Label(title, tarvenIcon: symbol)
        .font(TVType.caption)
        .foregroundStyle(.tarvenTextMuted)
      Text(value)
        .font(TVType.section.monospacedDigit())
        .foregroundStyle(.tarvenText)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(26)
    .background(
      .tarvenField, in: RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous)
    )
    .overlay {
      RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous)
        .strokeBorder(.tarvenLine, lineWidth: 1)
    }
    .accessibilityElement(children: .combine)
  }

  /// Every month's Wrapped, not only the newest: a year to choose and its ready months.
  private func monthlyArchive(_ activityYears: [Int], availableMonths: [String]? = nil) -> some View
  {
    let years = TVWrapped.wrappedYears(
      activityYears: activityYears, availableMonths: availableMonths)
    let shown = archiveYear.flatMap { years.contains($0) ? $0 : nil } ?? years.first ?? 0
    return VStack(alignment: .leading, spacing: 18) {
      Text("Monthly Wrapped").font(TVType.section).foregroundStyle(.tarvenText)
      if years.count > 1 {
        HStack(spacing: 16) {
          ForEach(years, id: \.self) { candidate in
            Button(String(candidate)) { archiveYear = candidate }
              .buttonStyle(TVButtonStyle(kind: candidate == shown ? .primary : .action))
              .focusEffectDisabled()
              .accessibilityAddTraits(candidate == shown ? .isSelected : [])
          }
        }
        .focusSection()
      }
      ScrollView(.horizontal) {
        HStack(spacing: 22) {
          ForEach(
            TVWrapped.readyMonths(year: shown, availableMonths: availableMonths).reversed(),
            id: \.self
          ) { month in
            Button {
              wrappedYear = TVWrappedLaunch(year: shown, month: month)
            } label: {
              VStack(alignment: .leading, spacing: 6) {
                Text(String(TVWrapped.monthName(month).prefix(3)))
                  .font(TVType.section)
                  .foregroundStyle(.tarvenAccentText)
                Text("\(TVWrapped.monthName(month)) \(String(shown))")
                  .font(TVType.caption)
                  .foregroundStyle(.tarvenText)
              }
              .frame(width: 220, alignment: .leading)
              .padding(22)
              .background(
                .tarvenField,
                in: RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous)
              )
              .overlay {
                RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous)
                  .strokeBorder(.tarvenLine, lineWidth: 1)
              }
            }
            .buttonStyle(TVCardButtonStyle(cornerRadius: TVCorners.panel))
            .focusEffectDisabled()
            .accessibilityLabel("Play \(TVWrapped.monthName(month)) \(String(shown)) Wrapped")
          }
        }
        .padding(.vertical, 24)
      }
      .scrollClipDisabled()
      .focusSection()
    }
  }

  private var monthlyWrapped: some View {
    let ready = TVWrapped.readyMonth()
    return Button {
      wrappedYear = TVWrappedLaunch(year: ready.year, month: ready.month)
    } label: {
      HStack(spacing: 24) {
        Text(String(ready.name.prefix(3)))
          .font(TVType.section)
          .foregroundStyle(.tarvenAccentText)
        VStack(alignment: .leading, spacing: 4) {
          Text("Your \(ready.name) Wrapped is here")
            .font(TVType.bodyEmphasis)
            .foregroundStyle(.tarvenText)
          Text("Last month in slides. It's worse than you think.")
            .font(TVType.caption)
            .foregroundStyle(.tarvenTextMuted)
        }
        Spacer()
        TarvenIcon("play.fill", size: 24).foregroundStyle(.tarvenAccentText)
      }
      .padding(24)
      .background(
        .tarvenField, in: RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous)
      )
      .overlay {
        RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous)
          .strokeBorder(.tarvenLine, lineWidth: 1)
      }
    }
    .buttonStyle(TVCardButtonStyle(cornerRadius: TVCorners.panel, liftScale: 1.03))
    .focusEffectDisabled()
    .accessibilityIdentifier("monthly-wrapped")
  }

  @ViewBuilder
  private func weeks(_ periods: [TVPeriodHours]) -> some View {
    let points = periods.suffix(12).compactMap { period in
      TVWatchTime.weekStart(period.period).map { (week: $0, hours: period.hours) }
    }
    if !points.isEmpty {
      let maxHours = points.map(\.hours).max() ?? 0
      let axisValues = TVWatchTime.chartYAxisValues(maxHours: maxHours)
      let upperBound = max(axisValues.last ?? 0, maxHours, 1.0 / 60.0)
      VStack(alignment: .leading, spacing: 16) {
        Text("Last weeks").font(TVType.section).foregroundStyle(.tarvenText)
        Chart(points, id: \.week) { point in
          BarMark(
            x: .value("Week", point.week, unit: .weekOfYear),
            y: .value("Hours", point.hours)
          )
          .foregroundStyle(.tarvenAccent)
          .cornerRadius(4)
        }
        .chartYScale(domain: 0...upperBound)
        .chartYAxis {
          AxisMarks(values: axisValues) { value in
            AxisGridLine().foregroundStyle(.tarvenLine)
            AxisValueLabel {
              if let hours = value.as(Double.self) {
                Text(TVWatchTime.text(hours: hours))
                  .font(TVType.caption)
                  .foregroundStyle(.tarvenTextMuted)
              }
            }
          }
        }
        .chartXAxis {
          AxisMarks(values: .stride(by: .weekOfYear, count: 2)) {
            AxisValueLabel(format: .dateTime.day().month(.abbreviated))
              .font(TVType.caption)
              .foregroundStyle(.tarvenTextMuted)
          }
        }
        .frame(height: 260)
        .accessibilityLabel("Watch time in the last weeks")
      }
    }
  }

  @ViewBuilder
  private func ranking(_ title: String, _ entries: [TVNamedCount]) -> some View {
    if !entries.isEmpty {
      VStack(alignment: .leading, spacing: 14) {
        Text(title).font(TVType.section).foregroundStyle(.tarvenText)
        VStack(spacing: 0) {
          ForEach(Array(entries.prefix(5).enumerated()), id: \.offset) { index, entry in
            HStack(spacing: 18) {
              Text("\(index + 1)").font(TVType.bodyEmphasis.monospacedDigit())
                .foregroundStyle(.tarvenTextMuted).frame(width: 34)
              Text(entry.name).font(TVType.body).foregroundStyle(.tarvenText).lineLimit(1)
              Spacer(minLength: 12)
              Text(
                entry.hours.map { TVWatchTime.text(hours: $0) }
                  ?? (entry.count == 1 ? "1 time" : "\(entry.count) times")
              )
              .font(TVType.caption.monospacedDigit()).foregroundStyle(.tarvenTextMuted)
            }
            .padding(.horizontal, 22).frame(minHeight: 66)
            if index < min(entries.count, 5) - 1 {
              Rectangle().fill(.tarvenLine).frame(height: 1).padding(.horizontal, 22)
            }
          }
        }
        .background(
          .tarvenField, in: RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous)
        )
        .overlay {
          RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous)
            .strokeBorder(.tarvenLine, lineWidth: 1)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  @ViewBuilder
  private func yearInReview(_ years: [Int]) -> some View {
    if !years.isEmpty {
      VStack(alignment: .leading, spacing: 18) {
        Text("Year in review").font(TVType.section).foregroundStyle(.tarvenText)
        HStack(spacing: 16) {
          ForEach(years.sorted(by: >), id: \.self) { candidate in
            Button(String(candidate)) { year = candidate }
              .buttonStyle(TVButtonStyle(kind: candidate == year ? .primary : .action))
              .focusEffectDisabled()
              .accessibilityAddTraits(candidate == year ? .isSelected : [])
          }
        }
        .focusSection()
        if model.capabilities?.supportsWrapped == true {
          Button {
            wrappedYear = TVWrappedLaunch(year: year)
          } label: {
            HStack(spacing: 24) {
              Text(String(year)).font(TVType.section.monospacedDigit())
                .foregroundStyle(.tarvenAccentText)
              VStack(alignment: .leading, spacing: 4) {
                Text("Play your \(String(year)) Wrapped")
                  .font(TVType.bodyEmphasis)
                  .foregroundStyle(.tarvenText)
                Text("Your year in slides, with commentary nobody asked for.")
                  .font(TVType.caption)
                  .foregroundStyle(.tarvenTextMuted)
              }
              Spacer()
              TarvenIcon("play.fill", size: 24).foregroundStyle(.tarvenAccentText)
            }
            .padding(24)
            .background(
              .tarvenField,
              in: RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous)
            )
            .overlay {
              RoundedRectangle(cornerRadius: TVCorners.panel, style: .continuous)
                .strokeBorder(.tarvenLine, lineWidth: 1)
            }
          }
          .buttonStyle(TVCardButtonStyle(cornerRadius: TVCorners.panel, liftScale: 1.03))
          .focusEffectDisabled()
          .accessibilityIdentifier("statistics-wrapped")
        }
        if let reviewError, reviewYear == year {
          TVErrorText(message: reviewError)
        } else if let review, reviewYear == year {
          HStack(spacing: 24) {
            tile(
              "Watch time", TVWatchTime.text(hours: review.totalHoursWatched ?? 0), symbol: "clock")
            tile("Titles", "\(review.titlesWatched ?? 0)", symbol: "film.stack")
            tile("Movies", "\(review.moviesWatched ?? 0)", symbol: "film")
            tile("Episodes", "\(review.episodesWatched ?? 0)", symbol: "tv")
          }
          if let top = review.topTitle {
            Label("Most watched: \(top)", tarvenIcon: "star").font(TVType.caption)
              .foregroundStyle(.tarvenTextMuted)
          }
        }
      }
      .onAppear { if !years.contains(year), let latest = years.max() { year = latest } }
    }
  }

  private func days(_ count: Int) -> String { count == 1 ? "1 day" : "\(count) days" }

  private func load() async {
    guard let client = model.client else { return }
    do {
      stats = try await client.statistics()
      error = nil
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func loadReview() async {
    guard let client = model.client else { return }
    let requested = year
    do {
      let value = try await client.yearInReview(year: requested)
      guard !Task.isCancelled, requested == year else { return }
      review = value
      reviewError = nil
    } catch {
      guard !Task.isCancelled, requested == year else { return }
      review = nil
      reviewError = error.localizedDescription
    }
    reviewYear = requested
  }
}

/// Wrapped on the Apple TV: the year (or a month) as full-screen slides. Each slide runs for six
/// seconds; right moves on, left goes back, Play/Pause holds, Back leaves. With Reduce Motion the
/// slides wait for the remote and numbers do not count up.
struct TVWrappedView: View {
  @EnvironmentObject private var model: TVAppModel
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let launch: TVWrappedLaunch
  @State private var wrapped: TVYearWrapped?
  @State private var error: String?
  @State private var index = 0
  @State private var progress: Double = 0
  @State private var held = false
  @State private var shownNumber: String?
  @FocusState private var focused: Bool

  var body: some View {
    let slide = wrapped?.slides.indices.contains(index) == true ? wrapped?.slides[index] : nil
    let accent = TVWrapped.accent(slide?.accent ?? "night")
    ZStack {
      Color(wrappedHex: accent.field).ignoresSafeArea()
      if let slide {
        content(slide, accent: accent)
        bars(count: wrapped?.slides.count ?? 0, accent: accent)
      } else if let error {
        VStack(spacing: 24) {
          Text("Wrapped didn't load.").font(TVType.pageTitle)
          Text(error).font(TVType.body).multilineTextAlignment(.center)
          Button("Close") { dismiss() }
            .buttonStyle(TVButtonStyle())
            .focusEffectDisabled()
        }
      } else {
        ProgressView().tint(.white)
      }
    }
    .foregroundStyle(Color(wrappedHex: accent.ink))
    .focusable()
    .focused($focused)
    .focusEffectDisabled()
    .onAppear { focused = true }
    .onMoveCommand { direction in
      switch direction {
      case .left: go(forward: false)
      case .right: go(forward: true)
      default: break
      }
    }
    .onTapGesture { go(forward: true) }
    .onPlayPauseCommand { held.toggle() }
    .onExitCommand { dismiss() }
    .animation(reduceMotion ? nil : TVMotion.page, value: index)
    .task { await load() }
    .task(id: "\(index)-\(held)-\(wrapped != nil)") { await run() }
    .accessibilityElement(children: .contain)
    .accessibilityHint("Swipe right for the next slide, left for the previous one.")
  }

  private func content(_ slide: TVWrappedSlide, accent: TVWrapped.Accent) -> some View {
    HStack(alignment: .center, spacing: 70) {
      VStack(alignment: .leading, spacing: 22) {
        Text(slide.eyebrow).font(TVType.bodyEmphasis)
        Text(slide.headline).font(TVType.size(72, emphasized: true)).lineLimit(3)
          .minimumScaleFactor(0.6)
        if let number = slide.bigNumber {
          VStack(alignment: .leading, spacing: 0) {
            Text(shownNumber ?? number)
              .font(TVType.size(220, emphasized: true).monospacedDigit())
              .minimumScaleFactor(0.4).lineLimit(1)
            if let unit = slide.unit { Text(unit).font(TVType.size(48, emphasized: true)) }
          }
          .accessibilityElement(children: .ignore)
          .accessibilityLabel([number, slide.unit].compactMap { $0 }.joined(separator: " "))
        }
        if let detail = slide.detail { Text(detail).font(TVType.body) }
        if let facts = slide.facts {
          Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 10) {
            ForEach(facts, id: \.label) { fact in
              GridRow {
                Text(fact.label).font(TVType.body)
                Text(fact.value).font(TVType.bodyEmphasis)
              }
            }
          }
        }
        Text(slide.quip)
          .font(TVType.bodyEmphasis)
          .foregroundStyle(Color(wrappedHex: accent.field))
          .padding(.horizontal, 24).padding(.vertical, 14)
          .background(
            Color(wrappedHex: accent.sticker),
            in: RoundedRectangle(cornerRadius: TVCorners.control, style: .continuous)
          )
          .rotationEffect(.degrees(-2.5))
          .padding(.top, 10)
      }
      .frame(maxWidth: 1000, alignment: .leading)
      if slide.kind == "summary", let posters = slide.posters, !posters.isEmpty {
        LazyVGrid(
          columns: [GridItem(.fixed(200), spacing: 16), GridItem(.fixed(200), spacing: 16)],
          spacing: 16
        ) {
          ForEach(Array(posters.prefix(4).enumerated()), id: \.offset) { _, poster in
            TVArtworkView(artwork: poster, width: 320)
              .frame(width: 200, height: 300)
              .clipShape(RoundedRectangle(cornerRadius: TVCorners.artwork, style: .continuous))
          }
        }
      } else if let poster = slide.poster {
        TVArtworkView(artwork: poster, width: 640)
          .frame(width: 340, height: 510)
          .clipShape(RoundedRectangle(cornerRadius: TVCorners.artwork, style: .continuous))
          .rotationEffect(.degrees(-3))
      }
    }
    .padding(.horizontal, 120)
    .id(index)
    .transition(.opacity)
  }

  private func bars(count: Int, accent: TVWrapped.Accent) -> some View {
    VStack {
      HStack(spacing: 8) {
        ForEach(0..<count, id: \.self) { at in
          GeometryReader { geometry in
            Capsule().fill(Color(wrappedHex: accent.ink).opacity(0.28))
              .overlay(alignment: .leading) {
                Capsule().fill(Color(wrappedHex: accent.ink))
                  .frame(width: geometry.size.width * (at < index ? 1 : at == index ? progress : 0))
              }
          }
          .frame(height: 5)
        }
      }
      .padding(.horizontal, 120).padding(.top, 50)
      .accessibilityHidden(true)
      Spacer()
      if held {
        Label("Paused — Play/Pause continues", tarvenIcon: "pause.fill")
          .font(TVType.captionEmphasis).padding(.bottom, 50)
      }
    }
  }

  private func go(forward: Bool) {
    guard let count = wrapped?.slides.count else { return }
    guard let next = TVWrapped.step(from: index, count: count, forward: forward) else {
      return dismiss()
    }
    progress = 0
    index = next
  }

  /// Counts the number up, then runs the bar; Play/Pause stops it where it is.
  private func run() async {
    guard let slides = wrapped?.slides, slides.indices.contains(index) else { return }
    let slide = slides[index]
    if progress == 0, !reduceMotion, let target = TVWrapped.countTarget(slide.bigNumber), target > 1
    {
      let start = Date()
      while !Task.isCancelled {
        let fraction = Date().timeIntervalSince(start) / 1.1
        shownNumber = String(TVWrapped.countValue(target, fraction: fraction))
        if fraction >= 1 { break }
        try? await Task.sleep(for: .milliseconds(30))
      }
    }
    shownNumber = nil
    guard !reduceMotion, !held else { return }
    while !Task.isCancelled && progress < 1 {
      try? await Task.sleep(for: .milliseconds(50))
      if Task.isCancelled { return }
      progress = min(1, progress + 0.05 / TVWrapped.slideSeconds)
    }
    if !Task.isCancelled { go(forward: true) }
  }

  private func load() async {
    guard wrapped == nil, let client = model.client else { return }
    do {
      wrapped = try await client.wrapped(year: launch.year, month: launch.month)
    } catch {
      self.error = error.localizedDescription
    }
  }
}
