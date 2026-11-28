import Foundation
import Testing

@Suite("Apple TV starts with a chosen profile")
struct TVDefaultProfileTests {
  private func profile(_ name: String, needsPinSetup: Bool = false, closedUntil: String? = nil)
    -> TVWatchingProfile
  {
    TVWatchingProfile(
      id: UUID(), name: name, role: "user", needsPinSetup: needsPinSetup, closedUntil: closedUntil)
  }

  @Test func startsWithTheChosenProfileOrTheOnlyOne() {
    let anna = profile("Anna")
    let ben = profile("Ben")
    #expect(TVDefaultProfile.starting(in: [anna, ben], chosen: []) == nil)
    #expect(TVDefaultProfile.starting(in: [anna, ben], chosen: [ben.id]) == ben)
    #expect(TVDefaultProfile.starting(in: [anna], chosen: []) == anna)
    #expect(TVDefaultProfile.starting(in: [anna, ben], chosen: [UUID()]) == nil)
    let closed = profile("Kid", closedUntil: "2026-11-29T07:00:00Z")
    #expect(TVDefaultProfile.starting(in: [closed, anna], chosen: [closed.id]) == nil)
    #expect(TVDefaultProfile.starting(in: [profile("New", needsPinSetup: true)], chosen: []) == nil)
  }

  @Test func eachServerKeepsOneDefault() throws {
    let defaults = try #require(
      UserDefaults(suiteName: "TVDefaultProfileTests-\(UUID().uuidString)"))
    let anna = profile("Anna")
    let ben = profile("Ben")
    let otherServer = UUID()
    defaults.set([otherServer.uuidString], forKey: TVDefaultProfile.storageKey)
    TVDefaultProfile.set(anna, isDefault: true, among: [anna, ben], defaults)
    #expect(TVDefaultProfile.chosen(defaults) == [anna.id, otherServer])
    TVDefaultProfile.set(ben, isDefault: true, among: [anna, ben], defaults)
    #expect(TVDefaultProfile.chosen(defaults) == [ben.id, otherServer])
    TVDefaultProfile.set(ben, isDefault: false, among: [anna, ben], defaults)
    #expect(TVDefaultProfile.chosen(defaults) == [otherServer])
  }
}
