import Foundation
import Testing

/// What the Apple TV still manages (owner, 01.12.2026: no server settings on the TV): a title's
/// subtitles with one-time approvals, and unlocking on another device. A fake server only.
@Suite struct TVAdministrationTests {
  private let fingerprint = String(repeating: "B", count: 64)

  @Test func aProtectedChangeGetsOneApprovalAndIsSentOnceMore() async throws {
    let transport = TVAdminTestTransport(responses: [
      problem(403, "approval_required"),
      raw(#"{"token":"\#(String(repeating: "T", count: 43))","expiresAt":"2099-01-01T00:00:00Z"}"#),
      raw("{}"),
    ])
    let media = UUID(uuidString: "77000000-0000-0000-0000-000000000001")!
    let subtitle = UUID(uuidString: "77000000-0000-0000-0000-000000000003")!
    try await api(transport).removeSubtitle(id: media, subtitle: subtitle)
    let requests = await transport.requests
    #expect(requests.count == 3)
    #expect(requests[1].url?.path == "/api/v1/management/approval")
    let confirmation = try JSONDecoder().decode(
      [String: String].self, from: requests[1].httpBody ?? Data())
    #expect(
      confirmation["action"]
        == "DELETE /api/v1/media/\(media.uuidString.lowercased())/subtitles/\(subtitle.uuidString.lowercased())"
    )
    #expect(confirmation["payloadHash"] == TVApprovalExecutor.payloadHash(nil))
    #expect(requests[2].value(forHTTPHeaderField: "X-Tarven-Approval")?.count == 43)
  }

  @Test func lockedManagementIsReportedForTheUnlockScreen() async throws {
    let transport = TVAdminTestTransport(responses: [problem(403, "management_locked")])
    await #expect {
      _ = try await api(transport).downloadedSubtitles(id: UUID())
    } throws: { error in
      (error as? TVCoreError)?.isManagementLocked == true
    }
    #expect(await transport.requests.count == 1)
  }

  @Test func confirmingOnAnotherDeviceShowsACodeAndWaits() async throws {
    let transport = TVAdminTestTransport(responses: [
      raw(
        #"{"id":"77000000-0000-0000-0000-000000000002","code":"4821","expiresAt":"2099-01-01T00:00:00Z"}"#
      ),
      raw(#"{"state":"pending","expiresAt":"2099-01-01T00:00:00Z","managementExpiresAt":null}"#),
      raw(
        #"{"state":"approved","expiresAt":"2099-01-01T00:00:00Z","managementExpiresAt":"2099-01-01T00:10:00Z"}"#
      ),
    ])
    let client = api(transport)
    let started = try await client.requestRemoteUnlock()
    #expect(started.code == "4821")
    let waiting = try await client.remoteUnlockStatus(id: started.id)
    #expect(!waiting.isFinished && !waiting.unlocked)
    #expect(waiting.text.hasPrefix("Waiting for confirmation"))
    let approved = try await client.remoteUnlockStatus(id: started.id)
    #expect(approved.unlocked)
    #expect(
      TVRemoteUnlockStatus(state: "denied", expiresAt: "x", managementExpiresAt: nil).isFinished)
    let paths = await transport.requests.map { $0.url?.path ?? "" }
    #expect(paths[0] == "/api/v1/management/remote-unlock")
    #expect(paths[1] == "/api/v1/management/remote-unlock/\(started.id.uuidString.lowercased())")
  }

  @Test func onlyOwnersAndAdministratorsManage() {
    #expect(TVAdminPermissions(role: "admin", accessMode: nil).administrator)
    #expect(!TVAdminPermissions(role: "admin", accessMode: nil).owner)
    #expect(!TVAdminPermissions(role: "user", accessMode: nil).administrator)
  }

  // MARK: Helpers

  private func api(_ transport: TVAdminTestTransport) -> TVAPIClient {
    let connection = TVStoredConnection(
      serverID: UUID(), name: "Synthetic server",
      baseURL: URL(string: "https://fixture.invalid:43111")!, fingerprint: fingerprint,
      deviceToken: String(repeating: "D", count: 43), deviceSessionID: UUID())
    let session = TVProfileSession(
      user: TVUser(id: UUID(), username: "Owner", role: "owner"),
      sessionId: UUID(), token: String(repeating: "P", count: 43),
      expiresAt: "2099-01-01T00:00:00Z")
    return TVAPIClient(connection: connection, session: session, transport: transport)
  }
  private func raw(_ text: String) -> TVHTTPResponse {
    TVHTTPResponse(
      statusCode: 200, headers: ["Content-Type": "application/json"], body: Data(text.utf8),
      fingerprint: fingerprint)
  }
  private func problem(_ status: Int, _ code: String) -> TVHTTPResponse {
    TVHTTPResponse(
      statusCode: status, headers: ["Content-Type": "application/json"],
      body: Data(#"{"code":"\#(code)","message":"Synthetic refusal."}"#.utf8),
      fingerprint: fingerprint)
  }
}

private actor TVAdminTestTransport: TVHTTPTransport {
  private var responses: [TVHTTPResponse]
  private(set) var requests: [URLRequest] = []
  init(responses: [TVHTTPResponse]) { self.responses = responses }
  func execute(_ request: URLRequest, trust: TVTrustMode) async throws -> TVHTTPResponse {
    requests.append(request)
    guard !responses.isEmpty else { throw TVCoreError.invalidResponse }
    return responses.removeFirst()
  }
}

/// Chapters and scene notes in the Apple TV player. Invented times only.
@Suite struct TVChaptersAndNotesTests {
  private let chapters = [
    TVPlaybackChapter(
      index: 0, title: "Opening", timeOffsetMilliseconds: 0, durationMilliseconds: 60_000),
    TVPlaybackChapter(
      index: 1, title: "Middle", timeOffsetMilliseconds: 60_000, durationMilliseconds: 60_000),
    TVPlaybackChapter(
      index: 2, title: "End", timeOffsetMilliseconds: 150_000, durationMilliseconds: 50_000),
  ]

  @Test func theCurrentChapterAndItsMarks() {
    #expect(TVChapterPolicy.current(chapters, position: 90_000)?.title == "Middle")
    #expect(TVChapterPolicy.current(chapters, position: 0)?.title == "Opening")
    #expect(TVChapterPolicy.markers(chapters, duration: 200_000) == [0.3, 0.75])
    #expect(TVChapterPolicy.markers(Array(chapters.prefix(1)), duration: 200_000).isEmpty)
  }

  @Test func aSceneNoteShowsAtItsMoment() {
    let note = TVSceneNote(
      id: UUID(), mediaId: UUID(), startMilliseconds: 30_000, endMilliseconds: nil,
      text: "Invented line", revision: 1)
    #expect(TVSceneNotePolicy.cue([note], position: 33_000)?.text == "Invented line")
    #expect(TVSceneNotePolicy.cue([note], position: 40_000) == nil)
  }
}
