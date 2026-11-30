import XCTest

@testable import Tarven

/// Settings › Performance: the server's measurements decode, and the page never stays empty.
final class ServerPerformanceTests: XCTestCase {
  func testTheServersAnswerDecodes() throws {
    let json = #"""
      {"since":"2026-11-23T18:45:13.1234567+00:00","slowRequestMilliseconds":500,
       "slowQueryMilliseconds":100,"requests":1234,"p95Milliseconds":48.5,
       "endpoints":[{"method":"GET","route":"/api/v1/catalog/items/{mediaId:guid}","count":12,
         "errors":0,"slowCount":1,"medianMilliseconds":8,"p95Milliseconds":620.4,
         "maxMilliseconds":900,"queriesPerRequest":3.5}],
       "slowQueries":[{"at":"2026-11-30T18:00:00+00:00","milliseconds":140.2,"kind":"SELECT",
         "statement":"SELECT 1","endpoint":null,"warmUp":true}]}
      """#
    let performance = try JSONDecoder().decode(
      ServerPerformanceResponse.self, from: Data(json.utf8))
    XCTAssertEqual(performance.requests, 1234)
    XCTAssertEqual(performance.endpoints.first?.route, "/api/v1/catalog/items/{mediaId:guid}")
    XCTAssertEqual(
      ServerPerformanceText.route(performance.endpoints[0].route), "/catalog/items/‹mediaId›")
    XCTAssertNil(performance.slowQueries.first?.endpoint)
  }

  func testACutOffLoadIsRetriedOnceThenExplained() {
    XCTAssertNil(
      ServerPerformanceLoadState.failure(for: CancellationError(), message: nil, attempt: 0))
    XCTAssertEqual(
      ServerPerformanceLoadState.failure(for: CancellationError(), message: nil, attempt: 1),
      .failed("The measurements couldn't be loaded."))
    XCTAssertEqual(
      ServerPerformanceLoadState.failure(
        for: URLError(.timedOut), message: "Timed out.", attempt: 0),
      .failed("Timed out."))
  }
}
