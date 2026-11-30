import Foundation
import Testing

struct IOSGuideTests {
  @Test func theTourCoversWhatTarvenDoes() {
    let viewer = IOSGuide.pages(owner: false)
    let owner = IOSGuide.pages(owner: true)
    #expect(owner.count == viewer.count + 1)
    #expect(viewer.first?.id == "home")
    #expect(viewer.contains { $0.text.contains("Still watching") })
    #expect(viewer.allSatisfy { !$0.title.isEmpty && !$0.symbol.isEmpty })
  }
}

struct IOSServerFolderTextTests {
  @Test func foldersSayHowManyVideosTheyHold() {
    #expect(
      IOSServerFolder(name: "Movies", path: "/m", readable: true, videos: 12).countText
        == "12 videos")
    #expect(
      IOSServerFolder(name: "Locked", path: "/l", readable: false).countText == "Not readable")
    #expect(IOSServerFolder(name: "Old", path: "/o").countText == "")
  }
}
