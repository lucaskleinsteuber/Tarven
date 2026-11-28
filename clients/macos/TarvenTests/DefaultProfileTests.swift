import Foundation
import Testing

@testable import Tarven

struct DefaultProfileTests {
  private func profile(
    _ name: String, needsPinSetup: Bool = false, closedUntil: String? = nil
  ) -> WatchingProfile {
    WatchingProfile(
      id: UUID(), name: name, role: .user, needsPinSetup: needsPinSetup, closedUntil: closedUntil)
  }

  @Test func startsWithTheChosenProfileOrTheOnlyOne() {
    let anna = profile("Anna")
    let ben = profile("Ben")
    #expect(DefaultProfile.starting(in: [anna, ben], chosen: []) == nil)
    #expect(DefaultProfile.starting(in: [anna, ben], chosen: [ben.id]) == ben)
    #expect(DefaultProfile.starting(in: [anna], chosen: []) == anna)
    // A profile of another server doesn't count here.
    #expect(DefaultProfile.starting(in: [anna, ben], chosen: [UUID()]) == nil)
  }

  @Test func aProfileThatCannotOpenIsNotStarted() {
    let closed = profile("Kid", closedUntil: "2026-11-29T07:00:00Z")
    let waiting = profile("New", needsPinSetup: true)
    #expect(DefaultProfile.starting(in: [closed, profile("Anna")], chosen: [closed.id]) == nil)
    #expect(DefaultProfile.starting(in: [waiting], chosen: []) == nil)
  }

  @Test func eachServerKeepsOneDefault() {
    let anna = profile("Anna")
    let ben = profile("Ben")
    let otherServer = UUID()
    var chosen = DefaultProfile.choosing(
      anna, isDefault: true, among: [anna, ben], chosen: [otherServer])
    #expect(chosen == [anna.id, otherServer])
    chosen = DefaultProfile.choosing(ben, isDefault: true, among: [anna, ben], chosen: chosen)
    #expect(chosen == [ben.id, otherServer])
    chosen = DefaultProfile.choosing(ben, isDefault: false, among: [anna, ben], chosen: chosen)
    #expect(chosen == [otherServer])
  }

  @Test func isKeptInThisMacsSettings() throws {
    let defaults = try #require(UserDefaults(suiteName: "DefaultProfileTests-\(UUID().uuidString)"))
    let anna = profile("Anna")
    #expect(!DefaultProfile.isDefault(anna, defaults))
    DefaultProfile.set(anna, isDefault: true, among: [anna], defaults)
    #expect(DefaultProfile.isDefault(anna, defaults))
    DefaultProfile.set(anna, isDefault: false, among: [anna], defaults)
    #expect(DefaultProfile.chosen(defaults).isEmpty)
  }
}
