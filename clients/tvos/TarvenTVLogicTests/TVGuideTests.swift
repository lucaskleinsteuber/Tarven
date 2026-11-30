import Foundation
import Testing

struct TVGuideTests {
  @Test func theTourCoversWhatTarvenDoes() {
    let viewer = TVGuide.pages(owner: false)
    let owner = TVGuide.pages(owner: true)
    #expect(owner.count == viewer.count + 1)
    #expect(viewer.first?.id == "home")
    #expect(viewer.contains { $0.text.contains("Still watching") })
    #expect(viewer.allSatisfy { !$0.title.isEmpty && !$0.symbol.isEmpty })
  }
}
