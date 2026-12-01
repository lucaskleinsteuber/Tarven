import Foundation
import Testing

@testable import Tarven

/// Following a server update started on this Mac, with invented statuses; no server is updated.
@Suite("Server update follow-up")
struct ServerUpdateFollowTests {
  static func status(
    installed: String, newest: String? = nil, available: Bool = false, state: String = "idle",
    checkedAt: String? = nil, message: String? = nil, progressPercent: Int? = nil,
    phase: String? = nil
  ) -> ServerUpdateStatus {
    ServerUpdateStatus(
      available: true, installed: installed, newest: newest, updateAvailable: available,
      state: state, checkedAt: checkedAt, message: message, progressPercent: progressPercent,
      phase: phase)
  }

  @Test func anInstallationEndsOnceTheNewVersionRuns() {
    let start = Date(timeIntervalSince1970: 1000)
    let before = Self.status(installed: "2.11.0 (160)", newest: "2.12.0 (161)", available: true)
    let install = ServerUpdateOperation(kind: .install, before: before, startedAt: start)
    let busy = Self.status(
      installed: "2.11.0 (160)", newest: "2.12.0 (161)", available: true, state: "installing")
    #expect(install.outcome(of: busy, now: start.addingTimeInterval(30)) == nil)
    let done = Self.status(installed: "2.12.0 (161)", newest: "2.12.0 (161)")
    #expect(
      install.outcome(of: done, now: start.addingTimeInterval(80)) == .installed("2.12.0 (161)"))
    #expect(install.outcome(serverVersion: "2.12.0") == .installed("2.12.0"))
    #expect(install.outcome(serverVersion: "2.11.0") == nil)
    let failed = Self.status(installed: "2.11.0 (160)", state: "failed", message: "No signature.")
    #expect(
      install.outcome(of: failed, now: start.addingTimeInterval(40)) == .failed("No signature."))
    #expect(install.outcome(of: busy, now: start.addingTimeInterval(700)) == .notFinished)
  }

  @Test func theDockFollowsOnlyAnInstallationUntilItEnds() {
    let installing = Self.status(installed: "3.1.0 (180)", state: "installing", progressPercent: 42)
    let reading = ServerUpdateDockReading(
      status: installing, followingInstall: true, followingSomething: true, reconnecting: false)
    #expect(reading?.fraction == 0.42)
    // Picked up while the server installs, without a click on this Mac.
    #expect(
      ServerUpdateDockReading(
        status: installing, followingInstall: false, followingSomething: false,
        reconnecting: false) != nil)
    // A check, a failure and a finished update show nothing.
    let checking = Self.status(installed: "3.1.0 (180)", state: "checking", progressPercent: 50)
    #expect(
      ServerUpdateDockReading(
        status: checking, followingInstall: false, followingSomething: true, reconnecting: false)
        == nil)
    let failed = Self.status(installed: "3.1.0 (180)", state: "failed")
    #expect(
      ServerUpdateDockReading(
        status: failed, followingInstall: true, followingSomething: true, reconnecting: false)
        == nil)
    #expect(
      ServerUpdateDockReading(
        status: Self.status(installed: "3.2.0 (183)"), followingInstall: false,
        followingSomething: false, reconnecting: false) == nil)
  }

  @Test func theDockBarIsFilledToTheExactFraction() {
    let track = DockProgressBarGeometry.track(in: CGRect(x: 0, y: 0, width: 128, height: 128))
    #expect(track.minX > 0 && track.maxX < 128 && track.minY > 0)
    #expect(DockProgressBarGeometry.fill(of: track, fraction: 0.55).width == track.width * 0.55)
    #expect(DockProgressBarGeometry.fill(of: track, fraction: nil).width == 0)
    #expect(DockProgressBarGeometry.fill(of: track, fraction: 1.4).width == track.width)
    #expect(DockProgressBarGeometry.fill(of: track, fraction: -1).width == 0)
    #expect(DockProgressBarGeometry.fill(of: track, fraction: .nan).width == 0)
  }

  @Test func theDockIsRedrawnAtMostAFewTimesASecond() {
    #expect(DockProgressPacing.wait(sinceLastDraw: nil) == 0)
    #expect(DockProgressPacing.wait(sinceLastDraw: 0.1) == DockProgressPacing.minimumInterval - 0.1)
    #expect(DockProgressPacing.wait(sinceLastDraw: 2) == 0)
  }

  @Test func aCheckSaysWhatItFound() {
    let start = Date(timeIntervalSince1970: 1000)
    let before = "2026-12-01T00:43:19+00:00"
    let now = "2026-12-01T14:25:39+00:00"
    let check = ServerUpdateOperation(
      kind: .check, before: Self.status(installed: "2.12.0 (161)", checkedAt: before),
      startedAt: start)
    #expect(
      check.outcome(
        of: Self.status(installed: "2.12.0 (161)", state: "checking"),
        now: start.addingTimeInterval(5)) == nil)
    #expect(
      check.outcome(
        of: Self.status(installed: "2.12.0 (161)", checkedAt: now),
        now: start.addingTimeInterval(9))
        == .upToDate("2.12.0 (161)"))
    #expect(
      check.outcome(
        of: Self.status(
          installed: "2.12.0 (161)", newest: "2.13.0 (162)", available: true, checkedAt: now),
        now: start.addingTimeInterval(9))
        == .available("2.13.0 (162)"))
    #expect(ServerUpdateResult.upToDate("2.12.0 (161)").text.hasPrefix("No new version found"))
    #expect(ServerUpdateResult.installed("2.12.0 (161)").text.contains("installed and running"))
  }

  /// The owner's server found 3.5.0 (186) while this Mac had already said "No new version
  /// found": it read the previous check's answer before the server's updater took the request.
  @Test func aCheckNeverAnswersWithThePreviousChecksResult() {
    let start = Date(timeIntervalSince1970: 1000)
    let earlier = "2026-12-01T00:43:19+00:00"
    let check = ServerUpdateOperation(
      kind: .check,
      before: Self.status(installed: "3.4.0 (185)", newest: "3.4.0 (185)", checkedAt: earlier),
      startedAt: start)
    let previous = Self.status(installed: "3.4.0 (185)", newest: "3.4.0 (185)", checkedAt: earlier)
    #expect(check.outcome(of: previous, now: start.addingTimeInterval(1.5)) == nil)
    #expect(check.outcome(of: previous, now: start.addingTimeInterval(12)) == nil)
    let found = Self.status(
      installed: "3.4.0 (185)", newest: "3.5.0 (186)", available: true,
      checkedAt: "2026-12-01T14:25:39+00:00")
    #expect(
      check.outcome(of: found, now: start.addingTimeInterval(13)) == .available("3.5.0 (186)"))
    // An earlier failure that still stands is not this check's answer either.
    let oldFailure = Self.status(
      installed: "3.4.0 (185)", state: "failed", checkedAt: earlier, message: "Offline.")
    #expect(check.outcome(of: oldFailure, now: start.addingTimeInterval(2)) == nil)
    let newFailure = Self.status(installed: "3.4.0 (185)", state: "failed", message: "Offline.")
    #expect(check.outcome(of: newFailure, now: start.addingTimeInterval(4)) == .failed("Offline."))
    // A server whose updater never answers anew is believed after half a minute.
    #expect(
      check.outcome(of: previous, now: start.addingTimeInterval(31)) == .upToDate("3.4.0 (185)"))
  }

  @Test func onlyANewVersionLooksLikeNews() {
    #expect(ServerUpdateResult.upToDate("3.5.0 (186)").tone == .quiet)
    #expect(ServerUpdateResult.available("3.5.0 (186)").tone == .news)
    #expect(ServerUpdateResult.installed("3.5.0 (186)").tone == .done)
    #expect(ServerUpdateResult.unanswered.tone == .problem)
    let newer = Self.status(installed: "3.4.0 (185)", newest: "3.5.0 (186)", available: true)
    #expect(ServerUpdateResult.upToDate("3.4.0 (185)").contradicts(newer))
    #expect(!ServerUpdateResult.available("3.5.0 (186)").contradicts(newer))
    #expect(
      ServerUpdateResult.available("3.5.0 (186)").contradicts(Self.status(installed: "3.5.0 (186)"))
    )
  }

  @Test func thePageLooksAgainWhenTheLastAnswerIsOld() {
    let now = Date(timeIntervalSince1970: 1_796_135_144)
    let recent = ISO8601DateFormatter().string(from: now.addingTimeInterval(-600))
    let old = ISO8601DateFormatter().string(from: now.addingTimeInterval(-7200))
    #expect(
      !ServerUpdateOperation.wantsFreshCheck(
        Self.status(installed: "1", checkedAt: recent), now: now))
    #expect(
      ServerUpdateOperation.wantsFreshCheck(Self.status(installed: "1", checkedAt: old), now: now))
    #expect(ServerUpdateOperation.wantsFreshCheck(Self.status(installed: "1"), now: now))
    #expect(
      !ServerUpdateOperation.wantsFreshCheck(
        Self.status(installed: "1", state: "installing"), now: now))
  }

  @Test func progressFractionAndPhaseTextFollowServerStepsAndReconnection() throws {
    let before = Self.status(installed: "2.11.0 (160)", newest: "2.12.0 (161)", available: true)
    let operation = ServerUpdateOperation(kind: .install, before: before)

    let checking = Self.status(
      installed: "2.11.0 (160)", state: "checking", progressPercent: 20, phase: "checking")
    #expect(checking.progressFraction() == 0.2)
    #expect(checking.displayPercent() == 20)
    #expect(checking.phaseText() == "Checking GitHub for updates…")

    let verifying = Self.status(
      installed: "2.11.0 (160)", state: "installing", progressPercent: 30, phase: "verifying")
    #expect(verifying.phaseText() == "Verifying release signature…")

    let downloading = Self.status(
      installed: "2.11.0 (160)", newest: "2.12.0 (161)", available: true, state: "installing",
      progressPercent: 54, phase: "downloading")
    #expect(downloading.progressFraction() == 0.54)
    #expect(downloading.displayPercent() == 54)
    #expect(
      operation.progressText(status: downloading, reconnecting: false)
        == "Downloading server update… 54%")

    let unpacking = Self.status(
      installed: "2.11.0 (160)", state: "installing", progressPercent: 82, phase: "unpacking")
    #expect(unpacking.phaseText() == "Verifying checksum and unpacking…")

    let restarting = Self.status(
      installed: "2.11.0 (160)", state: "installing", progressPercent: 92, phase: "restarting")
    #expect(restarting.phaseText() == "Installing and restarting server…")
    #expect(restarting.progressFraction(reconnecting: true) == 0.95)
    #expect(restarting.displayPercent(reconnecting: true) == 95)
    #expect(
      operation.progressText(status: restarting, reconnecting: true)
        == "Waiting for server to restart…")

    // Older servers omit progressPercent and phase; clamping handles out-of-range numbers.
    let older = try JSONDecoder().decode(
      ServerUpdateStatus.self,
      from: Data(
        #"{"available":true,"installed":"2.11.0","newest":"2.12.0","updateAvailable":true,"state":"installing","checkedAt":null,"message":null}"#
          .utf8))
    #expect(older.progressFraction() == nil)
    #expect(older.displayPercent() == nil)
    #expect(older.progressFraction(reconnecting: true) == 0.95)
    let over = Self.status(installed: "2.11.0", state: "installing", progressPercent: 140)
    #expect(over.clampedPercent == 100)
  }
}
