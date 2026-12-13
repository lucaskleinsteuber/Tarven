import Charts
import SwiftUI

/// What this profile watched, grouped by day, newest first. Swipe to remove one entry.
struct IOSWatchHistoryView: View {
  var showNavigationTitle = true
  @EnvironmentObject private var model: IOSAppModel
  @State private var items: [IOSWatchHistoryItem] = []
  @State private var total = 0
  @State private var loading = true
  @State private var loadingMore = false
  @State private var error: String?
  @State private var errorOnNextPage = false
  @State private var confirmClear = false
  @State private var requestID = UUID()
  @State private var openedDetail: IOSHistoryDetailDestination?
  @State private var openingItemID: UUID?

  var body: some View {
    List {
      ForEach(IOSWatchTime.days(items), id: \.title) { day in
        Section(day.title) {
          ForEach(day.items) { item in
            Button {
              Task { await open(item) }
            } label: {
              HStack(spacing: 10) {
                IOSHistoryRow(item: item)
                Spacer(minLength: 8)
                if openingItemID == item.id {
                  ProgressView().controlSize(.small)
                } else {
                  TarvenIcon("chevron.right", size: 14)
                    .foregroundStyle(.tarvenTextMuted)
                    .accessibilityHidden(true)
                }
              }
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(openingItemID != nil)
            .accessibilityIdentifier("history-row-\(item.id)")
            .onAppear { if item.id == items.last?.id { Task { await loadMore() } } }
            .swipeActions {
              Button("Remove", systemImage: "trash", role: .destructive) {
                Task { await remove(item) }
              }
            }
          }
        }
      }
      if loadingMore {
        ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
      }
      if let error, !items.isEmpty {
        Section {
          IOSErrorText(message: error)
          Button("Try again") {
            Task { if errorOnNextPage { await loadMore() } else { await load() } }
          }
          .disabled(loading || loadingMore)
        }
      }
    }
    .scrollContentBackground(.hidden)
    .background(IOSDesign.canvas.ignoresSafeArea())
    .overlay {
      if loading && items.isEmpty {
        ProgressView()
      } else if let error, items.isEmpty {
        ContentUnavailableView {
          Label("History unavailable", systemImage: "exclamationmark.triangle")
        } description: {
          Text(error)
        } actions: {
          Button("Try again") { Task { await load() } }
        }
      } else if items.isEmpty {
        ContentUnavailableView(
          "No history yet", systemImage: "clock",
          description: Text("Titles you watch on any device appear here."))
      }
    }
    .navigationTitle(showNavigationTitle ? "Watch history" : "Activity")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      if !items.isEmpty {
        Button("Clear", role: .destructive) { confirmClear = true }
          .accessibilityIdentifier("history-clear")
      }
    }
    .confirmationDialog(
      "Clear the whole watch history of this profile?", isPresented: $confirmClear,
      titleVisibility: .visible
    ) {
      Button("Clear history", role: .destructive) { Task { await clear() } }
    } message: {
      Text("Progress and watched marks stay as they are.")
    }
    .refreshable { await load() }
    .task { await load() }
    .navigationDestination(item: $openedDetail) { destination in
      IOSDetailView(
        id: destination.detailID, initial: destination.initial,
        selectedEpisodeID: destination.selectedEpisodeID)
    }
  }

  private func open(_ item: IOSWatchHistoryItem) async {
    guard openingItemID == nil, let client = model.client else { return }
    let sessionID = model.session?.sessionId
    openingItemID = item.id
    defer { if openingItemID == item.id { openingItemID = nil } }
    do {
      let plan = try await client.playbackPlan(mediaID: item.mediaId)
      guard !Task.isCancelled, model.session?.sessionId == sessionID else { return }
      guard let destination = IOSHistoryNavigation.destination(from: plan) else {
        error = "This title is no longer in the library."
        errorOnNextPage = false
        return
      }
      error = nil
      openedDetail = destination
    } catch {
      guard !Task.isCancelled, model.session?.sessionId == sessionID else { return }
      self.error = error.localizedDescription
      errorOnNextPage = false
      model.handleSessionFailure(error)
    }
  }

  private func load() async {
    guard let client = model.client else { return }
    let request = UUID()
    requestID = request
    let sessionID = model.session?.sessionId
    loading = true
    loadingMore = false
    errorOnNextPage = false
    defer { if requestID == request { loading = false } }
    do {
      let page = try await client.history(offset: 0)
      guard !Task.isCancelled, requestID == request, model.session?.sessionId == sessionID else {
        return
      }
      items = page.items
      total = page.total
      error = nil
    } catch {
      guard !Task.isCancelled, requestID == request, model.session?.sessionId == sessionID else {
        return
      }
      self.error = error.localizedDescription
      errorOnNextPage = false
    }
  }

  private func loadMore() async {
    guard !loading, !loadingMore, items.count < total, let client = model.client else { return }
    let request = requestID
    let sessionID = model.session?.sessionId
    loadingMore = true
    defer { if requestID == request { loadingMore = false } }
    do {
      let page = try await client.history(offset: items.count)
      guard !Task.isCancelled, requestID == request, model.session?.sessionId == sessionID else {
        return
      }
      let known = Set(items.map(\.id))
      items += page.items.filter { !known.contains($0.id) }
      total = page.total
      error = nil
    } catch {
      guard !Task.isCancelled, requestID == request, model.session?.sessionId == sessionID else {
        return
      }
      self.error = error.localizedDescription
      errorOnNextPage = true
    }
  }

  private func remove(_ item: IOSWatchHistoryItem) async {
    guard let client = model.client else { return }
    do {
      try await client.deleteHistoryItem(id: item.id)
      requestID = UUID()
      loading = false
      loadingMore = false
      items.removeAll { $0.id == item.id }
      total = max(0, total - 1)
      error = nil
    } catch {
      self.error = error.localizedDescription
      errorOnNextPage = false
    }
  }

  private func clear() async {
    guard let client = model.client else { return }
    do {
      try await client.clearHistory()
      requestID = UUID()
      loading = false
      loadingMore = false
      items = []
      total = 0
      error = nil
    } catch {
      self.error = error.localizedDescription
      errorOnNextPage = false
    }
  }
}

private struct IOSHistoryRow: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.tarvenCorners) private var corners
  let item: IOSWatchHistoryItem
  var body: some View {
    HStack(spacing: 12) {
      if !dynamicTypeSize.isAccessibilitySize {
        IOSArtworkView(
          artwork: item.poster, width: 320, symbol: item.kind == "episode" ? "tv" : "film"
        )
        .frame(width: 40, height: 60)
        .clipShape(RoundedRectangle(cornerRadius: corners.control, style: .continuous))
      }
      VStack(alignment: .leading, spacing: 4) {
        Text(item.title).font(IOSType.bodyEmphasis).foregroundStyle(.tarvenText)
          .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
        if let eyebrow = item.eyebrow, !eyebrow.isEmpty {
          Text(eyebrow).font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
        }
        if dynamicTypeSize.isAccessibilitySize {
          VStack(alignment: .leading, spacing: 2) {
            if item.isCompleted {
              HStack(spacing: 4) {
                TarvenIcon("checkmark.circle.fill", size: 14).foregroundStyle(.tarvenAccentText)
                Text("Finished")
              }
            } else {
              IOSProgressBar(fraction: item.fraction, onArtwork: false).frame(width: 80)
            }
            Text(
              [
                IOSWatchTime.text(seconds: Int(item.secondsWatched)),
                item.watchedDate?.formatted(date: .omitted, time: .shortened),
              ].compactMap { $0 }.joined(separator: ", ")
            )
          }
          .font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
        } else {
          HStack(spacing: 10) {
            if item.isCompleted {
              HStack(spacing: 4) {
                TarvenIcon("checkmark.circle.fill", size: 14).foregroundStyle(.tarvenAccentText)
                Text("Finished")
              }
            } else {
              IOSProgressBar(fraction: item.fraction, onArtwork: false).frame(width: 44)
            }
            Text(IOSWatchTime.text(seconds: Int(item.secondsWatched)))
            if let date = item.watchedDate {
              Text(date.formatted(date: .omitted, time: .shortened))
            }
          }
          .font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
        }
      }
    }
    .padding(.vertical, 2)
    .accessibilityElement(children: .combine)
  }
}

/// Watch time, streaks, the last weeks as a chart, favorite titles and genres and a year in
/// review, for this profile.
struct IOSStatisticsView: View {
  var showNavigationTitle = true
  @EnvironmentObject private var model: IOSAppModel
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.tarvenCorners) private var corners
  @Environment(\.tarvenAppearance) private var appearance
  @ScaledMetric(relativeTo: .title) private var wrappedYearSize: CGFloat = 28
  @State private var stats: IOSUserStatistics?
  @State private var review: IOSYearInReview?
  @State private var year = Calendar.current.component(.year, from: Date())
  @State private var wrappedYear: IOSWrappedLaunch?
  @State private var error: String?
  @State private var reviewError: String?

  private var margin: CGFloat { IOSDesign.margin(for: sizeClass) }
  private var tileColumns: [GridItem] {
    dynamicTypeSize.isAccessibilitySize
      ? [GridItem(.flexible(), spacing: 12)]
      : [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
  }

  var body: some View {
    ScrollView {
      if let stats {
        VStack(alignment: .leading, spacing: 28) {
          if let error {
            IOSErrorText(message: error).padding(.horizontal, margin)
          }
          LazyVGrid(columns: tileColumns, spacing: 12) {
            tile("Total", IOSWatchTime.text(hours: stats.totalHoursWatched), symbol: "clock")
            tile(
              "Last 7 days", IOSWatchTime.text(hours: stats.hoursPast7Days ?? 0),
              symbol: "calendar")
            tile(
              "Current streak", days(stats.currentStreakDays ?? 0), symbol: "flame")
            tile(
              "Finished", "\(Int(((stats.completionRate ?? 0)).rounded()))%",
              symbol: "checkmark.circle")
          }
          .padding(.horizontal, margin)
          if model.supportsMonthlyWrapped {
            if IOSWrapped.readyMonthAvailable(availableMonths: stats.monthsAvailable) {
              IOSMonthlyWrappedButton { wrappedYear = $0 }.padding(.horizontal, margin)
            }
            if !IOSWrapped.wrappedYears(
              activityYears: stats.yearsAvailable ?? [], availableMonths: stats.monthsAvailable
            ).isEmpty {
              IOSMonthlyWrappedArchive(
                activityYears: stats.yearsAvailable ?? [], availableMonths: stats.monthsAvailable
              ) { wrappedYear = $0 }
            }
          }
          weeks(stats.hoursByWeek ?? [])
          ranking("Top titles", stats.topTitles ?? [])
          ranking("Top genres", stats.topGenres ?? [])
          yearInReview(stats.yearsAvailable ?? [])
        }
        .frame(maxWidth: IOSLayoutMetrics.readableContentMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
      } else if let error {
        ContentUnavailableView {
          Label("Statistics unavailable", systemImage: "exclamationmark.triangle")
        } description: {
          Text(error)
        } actions: {
          Button("Try again") { Task { await load() } }
        }
        .padding(.top, 80)
      } else {
        ProgressView().frame(maxWidth: .infinity).padding(.top, 120)
      }
    }
    .background(IOSDesign.canvas.ignoresSafeArea())
    .navigationTitle(showNavigationTitle ? "Statistics" : "Activity")
    .navigationBarTitleDisplayMode(.inline)
    .refreshable { await load() }
    .task { await load() }
    .task(id: year) { await loadReview() }
    .fullScreenCover(item: $wrappedYear) { launch in
      IOSWrappedView(launch: launch).environmentObject(model)
    }
  }

  private func tile(_ title: String, _ value: String, symbol: String) -> some View {
    let shape = RoundedRectangle(cornerRadius: corners.panel, style: .continuous)
    return VStack(alignment: .leading, spacing: 6) {
      Label(title, tarvenIcon: symbol).font(IOSType.captionEmphasis)
        .foregroundStyle(.tarvenTextMuted)
      Text(value).font(IOSType.section).foregroundStyle(.tarvenText)
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
        .minimumScaleFactor(0.75)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(14)
    .background(.tarvenField, in: shape)
    .overlay { shape.strokeBorder(.tarvenLine, lineWidth: 1) }
    .accessibilityElement(children: .combine)
  }

  static func chartWeeks(now: Date = Date(), calendar: Calendar = .current) -> ClosedRange<Date> {
    let end = calendar.date(byAdding: .day, value: 7, to: calendar.startOfDay(for: now)) ?? now
    let start = calendar.date(byAdding: .weekOfYear, value: -12, to: end) ?? now
    return start...end
  }

  @ViewBuilder
  private func weeks(_ periods: [IOSPeriodHours]) -> some View {
    let domain = Self.chartWeeks()
    let points = periods.suffix(12).compactMap { period -> (week: Date, hours: Double)? in
      guard let week = IOSWatchTime.weekStart(period.period), domain.contains(week) else {
        return nil
      }
      return (week: week, hours: period.hours)
    }
    if !points.isEmpty {
      let yTicks = IOSWatchTime.chartYAxisValues(maxHours: points.map(\.hours).max() ?? 0)
      VStack(alignment: .leading, spacing: 10) {
        IOSSectionHeader(title: "Past 12 weeks")
        Chart(points, id: \.week) { point in
          BarMark(
            x: .value("Week", point.week, unit: .weekOfYear),
            y: .value("Hours", point.hours)
          )
          .foregroundStyle(appearance.accent.color)
          .cornerRadius(min(corners.control, 4))
        }
        .chartYScale(domain: 0...(yTicks.last ?? (1.0 / 60.0)))
        .chartYAxis {
          AxisMarks(values: yTicks) { value in
            AxisGridLine().foregroundStyle(IOSDynamicColor.color(.line))
            AxisValueLabel {
              if let hours = value.as(Double.self) {
                Text(IOSWatchTime.text(hours: hours))
                  .font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
              }
            }
          }
        }
        .chartXAxis {
          AxisMarks(values: .stride(by: .weekOfYear, count: 3)) {
            AxisValueLabel(
              format: .dateTime.day().month(.abbreviated), collisionResolution: .greedy)
          }
        }
        // Always the last twelve weeks, also when only a few of them had watching.
        .chartXScale(domain: domain, range: .plotDimension(padding: 8))
        .chartPlotStyle { plotArea in plotArea.clipped() }
        .frame(height: dynamicTypeSize.isAccessibilitySize ? 220 : 170)
        .padding(.horizontal, margin)
        .accessibilityLabel("Watch time in the past 12 weeks")
      }
    }
  }

  @ViewBuilder
  private func ranking(_ title: String, _ entries: [IOSNamedCount]) -> some View {
    if !entries.isEmpty {
      let shape = RoundedRectangle(cornerRadius: corners.panel, style: .continuous)
      VStack(alignment: .leading, spacing: 10) {
        IOSSectionHeader(title: title)
        VStack(spacing: 0) {
          ForEach(Array(entries.prefix(5).enumerated()), id: \.offset) { index, entry in
            let metric =
              entry.hours.map { IOSWatchTime.text(hours: $0) }
              ?? (entry.count == 1 ? "1 time" : "\(entry.count) times")
            Group {
              if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                  Text("\(index + 1). \(entry.name)").font(IOSType.bodyEmphasis)
                    .foregroundStyle(.tarvenText)
                  Text(metric).font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 10)
              } else {
                HStack(spacing: 12) {
                  Text("\(index + 1)").font(IOSType.captionEmphasis).monospacedDigit()
                    .foregroundStyle(.tarvenTextMuted).frame(minWidth: 18)
                  Text(entry.name).font(IOSType.body).foregroundStyle(.tarvenText).lineLimit(2)
                  Spacer(minLength: 8)
                  Text(metric).font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
                }
                .padding(.vertical, 10)
              }
            }
            .padding(.horizontal, 14).frame(minHeight: 44)
            .accessibilityElement(children: .combine)
            if index < min(entries.count, 5) - 1 {
              Rectangle().fill(.tarvenLine).frame(height: 1)
                .padding(.leading, dynamicTypeSize.isAccessibilitySize ? 14 : 44)
            }
          }
        }
        .background(.tarvenField, in: shape)
        .overlay { shape.strokeBorder(.tarvenLine, lineWidth: 1) }
        .padding(.horizontal, margin)
      }
    }
  }

  @ViewBuilder
  private func yearInReview(_ years: [Int]) -> some View {
    if !years.isEmpty {
      let bannerShape = RoundedRectangle(cornerRadius: corners.panel, style: .continuous)
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Text("Year in review").font(IOSType.section).foregroundStyle(.tarvenText)
            .accessibilityAddTraits(.isHeader)
          Spacer()
          Picker("Year", selection: $year) {
            ForEach(years.sorted(by: >), id: \.self) { Text(String($0)).tag($0) }
          }
        }
        .padding(.horizontal, margin)
        if model.supportsWrapped {
          Button {
            wrappedYear = IOSWrappedLaunch(year: year)
          } label: {
            let layout =
              dynamicTypeSize.isAccessibilitySize
              ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
              : AnyLayout(HStackLayout(spacing: 14))
            layout {
              Text(String(year))
                .font(IOSType.size(min(wrappedYearSize, 40), relativeTo: .title, emphasized: true))
                .monospacedDigit()
                .foregroundStyle(.tarvenAccentText)
                .accessibilityHidden(true)
              VStack(alignment: .leading, spacing: 2) {
                Text("Play your \(String(year)) Wrapped").font(IOSType.bodyEmphasis)
                  .foregroundStyle(.tarvenText)
                Text("Your year in slides, with commentary nobody asked for.")
                  .font(IOSType.caption).foregroundStyle(.tarvenTextMuted)
              }
              if !dynamicTypeSize.isAccessibilitySize { Spacer() }
              TarvenIcon("play.fill", size: 18).foregroundStyle(.tarvenAccentText)
                .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(.tarvenField, in: bannerShape)
            .overlay { bannerShape.strokeBorder(.tarvenLine, lineWidth: 1) }
          }
          .buttonStyle(IOSContentButtonStyle())
          .padding(.horizontal, margin)
          .accessibilityIdentifier("statistics-wrapped")
        }
        if let review {
          LazyVGrid(columns: tileColumns, spacing: 12) {
            tile(
              "Watch time", IOSWatchTime.text(hours: review.totalHoursWatched ?? 0),
              symbol: "clock")
            tile("Titles", "\(review.titlesWatched ?? 0)", symbol: "film.stack")
            tile("Movies", "\(review.moviesWatched ?? 0)", symbol: "film")
            tile("Episodes", "\(review.episodesWatched ?? 0)", symbol: "tv")
          }
          .padding(.horizontal, margin)
          if let top = review.topTitle {
            Label("Most watched: \(top)", tarvenIcon: "star").font(IOSType.caption)
              .foregroundStyle(.tarvenTextMuted).padding(.horizontal, margin)
          }
        }
        if let reviewError {
          VStack(alignment: .leading, spacing: 12) {
            IOSErrorText(message: reviewError)
            Button("Try again") { Task { await loadReview() } }.buttonStyle(IOSButtonStyle())
          }.padding(.horizontal, margin)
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
    let requestedYear = year
    let sessionID = model.session?.sessionId
    review = nil
    reviewError = nil
    do {
      let loaded = try await client.yearInReview(year: requestedYear)
      guard !Task.isCancelled, year == requestedYear, model.session?.sessionId == sessionID else {
        return
      }
      review = loaded
    } catch {
      guard !Task.isCancelled, year == requestedYear, model.session?.sessionId == sessionID else {
        return
      }
      reviewError = error.localizedDescription
    }
  }
}

/// Sets, changes or turns off this profile's PIN.
struct IOSProfilePINView: View {
  var showNavigationTitle = true
  @EnvironmentObject private var model: IOSAppModel
  @Environment(\.dismiss) private var dismiss
  @State private var hasPIN: Bool?
  @State private var current = ""
  @State private var new = ""
  @State private var confirm = ""
  @State private var working = false
  @State private var message: String?
  @State private var failed = false
  @FocusState private var pinFocused: Bool

  private var mayTurnOff: Bool { model.session?.user.role == "user" }
  private var canSave: Bool {
    IOSProfilePIN.isValid(new) && new == confirm && (hasPIN != true || !current.isEmpty)
      && !working
  }

  var body: some View {
    form
      .scrollDismissesKeyboard(.interactively)
      .iosNumberPadDone { pinFocused = false }
      .scrollContentBackground(.hidden)
      .background(IOSDesign.canvas.ignoresSafeArea())
      .navigationTitle(showNavigationTitle ? "Profile PIN" : "Profile")
      .navigationBarTitleDisplayMode(.inline)
      .overlay { if hasPIN == nil { ProgressView() } }
      .onChange(of: new) { _, value in new = Self.digits(value) }
      .onChange(of: confirm) { _, value in confirm = Self.digits(value) }
      .onChange(of: current) { _, value in current = Self.digits(value) }
      .task { await load() }
  }

  private static func digits(_ value: String) -> String {
    String(value.filter { $0.isASCII && $0.isNumber }.prefix(8))
  }

  private var form: some View {
    Form {
      if hasPIN == true {
        Section("Current PIN") {
          SecureField("Current PIN", text: $current).keyboardType(.numberPad)
            .focused($pinFocused)
            .accessibilityIdentifier("pin-current")
        }
      }
      Section {
        SecureField("New PIN", text: $new).keyboardType(.numberPad)
          .focused($pinFocused)
          .accessibilityIdentifier("pin-new")
        SecureField("Confirm new PIN", text: $confirm).keyboardType(.numberPad)
          .focused($pinFocused)
          .accessibilityIdentifier("pin-confirm")
      } header: {
        Text(hasPIN == true ? "New PIN" : "PIN")
      } footer: {
        if let message {
          Text(message).foregroundStyle(
            failed ? AnyShapeStyle(.tarvenWarningText) : AnyShapeStyle(.tarvenTextMuted))
        } else if !confirm.isEmpty, new != confirm {
          Text("The PINs do not match.").foregroundStyle(.tarvenWarningText)
        } else {
          Text("Four to eight digits. The PIN is asked for when this profile is chosen.")
        }
      }
      Section {
        Button(hasPIN == true ? "Change PIN" : "Set PIN") {
          pinFocused = false
          Task { await save() }
        }
        .disabled(!canSave).accessibilityIdentifier("pin-save")
        if hasPIN == true, mayTurnOff {
          Button("Turn off PIN", role: .destructive) {
            pinFocused = false
            Task { await turnOff() }
          }
          .disabled(current.isEmpty || working)
        }
      }
    }
  }

  private func load() async {
    guard let client = model.client, let id = model.session?.user.id else { return }
    let profiles = try? await client.profiles()
    hasPIN = profiles?.profiles.first { $0.id == id }?.pinProtectionEnabled ?? true
  }

  private func save() async {
    guard let client = model.client else { return }
    working = true
    defer { working = false }
    do {
      try await client.changeProfilePIN(current: hasPIN == true ? current : nil, new: new)
      dismiss()
    } catch {
      failed = true
      message = error.localizedDescription
    }
  }

  private func turnOff() async {
    guard let client = model.client else { return }
    working = true
    defer { working = false }
    do {
      try await client.removeProfilePIN(current: current)
      dismiss()
    } catch {
      failed = true
      message = error.localizedDescription
    }
  }
}

/// Opens Wrapped for a year, or with `month` for one month.
struct IOSWrappedLaunch: Identifiable, Equatable {
  let year: Int
  var month: Int? = nil
  var id: String { "\(year)-\(month ?? 0)" }
}

/// "Your October Wrapped is here": the newest ready month, in Statistics and, in its first week,
/// on Home.
struct IOSMonthlyWrappedButton: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.tarvenCorners) private var corners
  @ScaledMetric(relativeTo: .title2) private var monthCodeSize: CGFloat = 24
  let open: (IOSWrappedLaunch) -> Void

  var body: some View {
    let ready = IOSWrapped.readyMonth()
    let shape = RoundedRectangle(cornerRadius: corners.panel, style: .continuous)
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
      : AnyLayout(HStackLayout(spacing: 14))
    Button {
      open(IOSWrappedLaunch(year: ready.year, month: ready.month))
    } label: {
      layout {
        Text(String(ready.name.prefix(3)))
          .font(IOSType.size(min(monthCodeSize, 36), relativeTo: .title2, emphasized: true))
          .foregroundStyle(.tarvenAccentText)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text("Your \(ready.name) Wrapped is here").font(IOSType.bodyEmphasis)
            .foregroundStyle(.tarvenText)
          Text("Last month in slides. It's worse than you think.").font(IOSType.caption)
            .foregroundStyle(.tarvenTextMuted)
        }
        if !dynamicTypeSize.isAccessibilitySize { Spacer() }
        TarvenIcon("play.fill", size: 18).foregroundStyle(.tarvenAccentText)
          .accessibilityHidden(true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(14)
      .background(.tarvenField, in: shape)
      .overlay { shape.strokeBorder(.tarvenLine, lineWidth: 1) }
      .contentShape(shape)
    }
    .buttonStyle(IOSContentButtonStyle())
    .accessibilityIdentifier("monthly-wrapped")
  }
}

/// Every month's Wrapped, not only the newest: a year to choose and its ready months to play.
struct IOSMonthlyWrappedArchive: View {
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.tarvenCorners) private var corners
  @ScaledMetric(relativeTo: .title3) private var monthCodeSize: CGFloat = 22
  let activityYears: [Int]
  var availableMonths: [String]? = nil
  let open: (IOSWrappedLaunch) -> Void
  @State private var year: Int?

  var body: some View {
    let years = IOSWrapped.wrappedYears(
      activityYears: activityYears, availableMonths: availableMonths)
    let shown = year.flatMap { years.contains($0) ? $0 : nil } ?? years.first ?? 0
    let months = IOSWrapped.readyMonths(year: shown, availableMonths: availableMonths).reversed()
    let margin = IOSDesign.margin(for: sizeClass)
    let cardShape = RoundedRectangle(cornerRadius: corners.panel, style: .continuous)
    if !years.isEmpty && !months.isEmpty {
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Text("Monthly Wrapped").font(IOSType.section).foregroundStyle(.tarvenText)
            .accessibilityAddTraits(.isHeader)
          Spacer()
          if years.count > 1 {
            Picker("Year", selection: Binding(get: { shown }, set: { year = $0 })) {
              ForEach(years, id: \.self) { Text(String($0)).tag($0) }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("wrapped-archive-year")
          }
        }
        .padding(.horizontal, margin)
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 10) {
            ForEach(Array(months), id: \.self) { month in
              Button {
                open(IOSWrappedLaunch(year: shown, month: month))
              } label: {
                VStack(alignment: .leading, spacing: 2) {
                  Text(String(IOSWrapped.monthName(month).prefix(3)))
                    .font(
                      IOSType.size(min(monthCodeSize, 32), relativeTo: .title3, emphasized: true)
                    )
                    .foregroundStyle(.tarvenAccentText)
                  Text(IOSWrapped.monthName(month)).font(IOSType.captionEmphasis)
                    .foregroundStyle(.tarvenText)
                }
                .frame(minWidth: 96, alignment: .leading)
                .padding(12)
                .background(.tarvenField, in: cardShape)
                .overlay { cardShape.strokeBorder(.tarvenLine, lineWidth: 1) }
                .contentShape(cardShape)
              }
              .buttonStyle(IOSContentButtonStyle())
              .accessibilityLabel("Play \(IOSWrapped.monthName(month)) \(String(shown)) Wrapped")
            }
          }
          .padding(.horizontal, margin)
        }
      }
      .accessibilityIdentifier("monthly-wrapped-archive")
    }
  }
}
