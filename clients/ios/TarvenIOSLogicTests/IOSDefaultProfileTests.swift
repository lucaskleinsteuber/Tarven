import Foundation
import Testing

@Suite("iPhone and iPad start with a chosen profile")
struct IOSDefaultProfileTests {
  private func profile(_ name: String, needsPinSetup: Bool = false, closedUntil: String? = nil)
    -> IOSWatchingProfile
  {
    IOSWatchingProfile(
      id: UUID(), name: name, role: "user", needsPinSetup: needsPinSetup, closedUntil: closedUntil)
  }

  @Test func startsWithTheChosenProfileOrTheOnlyOne() {
    let anna = profile("Anna")
    let ben = profile("Ben")
    #expect(IOSDefaultProfile.starting(in: [anna, ben], chosen: []) == nil)
    #expect(IOSDefaultProfile.starting(in: [anna, ben], chosen: [ben.id]) == ben)
    #expect(IOSDefaultProfile.starting(in: [anna], chosen: []) == anna)
    #expect(IOSDefaultProfile.starting(in: [anna, ben], chosen: [UUID()]) == nil)
    let closed = profile("Kid", closedUntil: "2026-11-29T07:00:00Z")
    #expect(IOSDefaultProfile.starting(in: [closed, anna], chosen: [closed.id]) == nil)
    #expect(
      IOSDefaultProfile.starting(in: [profile("New", needsPinSetup: true)], chosen: []) == nil)
  }

  @Test func eachServerKeepsOneDefault() throws {
    let defaults = try #require(
      UserDefaults(suiteName: "IOSDefaultProfileTests-\(UUID().uuidString)"))
    let anna = profile("Anna")
    let ben = profile("Ben")
    let otherServer = UUID()
    defaults.set([otherServer.uuidString], forKey: IOSDefaultProfile.storageKey)
    IOSDefaultProfile.set(anna, isDefault: true, among: [anna, ben], defaults)
    #expect(IOSDefaultProfile.chosen(defaults) == [anna.id, otherServer])
    IOSDefaultProfile.set(ben, isDefault: true, among: [anna, ben], defaults)
    #expect(IOSDefaultProfile.chosen(defaults) == [ben.id, otherServer])
    IOSDefaultProfile.set(ben, isDefault: false, among: [anna, ben], defaults)
    #expect(IOSDefaultProfile.chosen(defaults) == [otherServer])
  }
}
