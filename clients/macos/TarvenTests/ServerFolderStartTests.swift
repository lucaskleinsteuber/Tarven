import XCTest

@testable import Tarven

/// Storage Location Moved opens the server's folder browser at the old folder or above it.
final class ServerFolderStartTests: XCTestCase {
  func testItTriesTheFolderThenEachFolderAboveIt() {
    XCTAssertEqual(
      ServerFolderStart.candidates("/mnt/media/Movies & Shows/"),
      ["/mnt/media/Movies & Shows", "/mnt/media", "/mnt"])
    XCTAssertEqual(ServerFolderStart.candidates("/"), [])
    XCTAssertEqual(ServerFolderStart.candidates(nil), [])
    XCTAssertEqual(ServerFolderStart.candidates("relative/path"), [])
  }

  func testAddressesAreNamedByWhereTheyReachTheServer() {
    XCTAssertEqual(ServerAddressText.label("https://tarven.local:43111"), "By Name")
    XCTAssertEqual(ServerAddressText.label("https://100.101.5.7:43111"), "Tailscale")
    XCTAssertEqual(ServerAddressText.label("https://192.168.178.20:43111"), "Home Network")
    XCTAssertEqual(ServerAddressText.label("https://100.200.5.7:43111"), "Home Network")
  }
}
