import Foundation
import Testing

/// A title's Subtitles with AI ("ai-tasks-v1") and Settings › AI Subtitles › Tasks on iPhone and
/// iPad, as on the Mac: the sheet's choices, what it sends, the task list's words and its
/// requests. Invented titles and a fake server only.
@Suite struct IOSAITaskTests {
  private let fingerprint = String(repeating: "B", count: 64)
  private let media = UUID(uuidString: "76000000-0000-0000-0000-000000000001")!

  @Test func intoNeverStartsAtTheSameLanguageAsFrom() {
    #expect(IOSAITaskText.preferredLanguage("de") == "de")
    #expect(IOSAITaskText.preferredLanguage("xx") == "en")
    #expect(IOSAITaskText.preferredLanguage(nil) == "en")
    #expect(IOSAITaskText.translationTarget("de", from: "en") == "de")
    #expect(IOSAITaskText.translationTarget("en", from: "en") == "de")
    #expect(IOSAITaskText.translationTarget("de", from: "de") == "en")
    #expect(
      !IOSAITaskText.canStart(kind: .translate, anySource: false, source: "en", language: "en"))
    #expect(IOSAITaskText.canStart(kind: .translate, anySource: true, source: "en", language: "en"))
    #expect(IOSAITaskText.canStart(kind: .speech, anySource: false, source: "en", language: "en"))
  }

  @Test func onlyASeriesSendsItsSeason() {
    let season = IOSAITaskTarget(
      mediaId: media, title: "Invented Show", kind: .series, seasonNumber: 2, task: .translate)
    #expect(season.title == "Invented Show · Season 2")
    #expect(season.seasonNumber == 2)
    #expect(season.isSeries)
    let specials = IOSAITaskTarget(
      mediaId: media, title: "Invented Show", kind: .series, seasonNumber: 0, task: .speech)
    #expect(specials.title == "Invented Show · Specials")
    let episode = IOSAITaskTarget(
      mediaId: media, title: "Pilot", kind: .episode, seasonNumber: 1, task: .translate)
    #expect(episode.seasonNumber == nil)
    #expect(episode.title == "Pilot")
    #expect(!episode.isSeries)
    #expect(IOSAITaskTarget.offers(.movie) && IOSAITaskTarget.offers(.episode))
    #expect(!IOSAITaskTarget.offers(.extra) && !IOSAITaskTarget.offers(.trailer))
  }

  @Test func theRequestLeavesOutWhatDoesNotApply() {
    let season = IOSAITaskTarget(
      mediaId: media, title: "Invented Show", kind: .series, seasonNumber: 2, task: .translate)
    #expect(
      IOSAITaskText.startRequest(
        target: season, language: "de", anySource: false, source: "en", again: true,
        quality: .accurate)
        == IOSStartAITaskRequest(
          mediaId: media, kind: .translate, language: "de", seasonNumber: 2, sourceLanguage: "en",
          includeTitlesWithSubtitles: true, quality: .accurate))
    #expect(
      IOSAITaskText.startRequest(
        target: season, language: "de", anySource: true, source: "en", again: false,
        quality: .fast
      ).sourceLanguage == nil)
    let movie = IOSAITaskTarget(
      mediaId: media, title: "Invented Film", kind: .movie, seasonNumber: nil, task: .speech)
    let speech = IOSAITaskText.startRequest(
      target: movie, language: "fr", anySource: false, source: "en", again: false,
      quality: .accurate)
    #expect(speech.sourceLanguage == nil)
    #expect(speech.quality == .fast)
    #expect(speech.seasonNumber == nil)
  }

  @Test func queuedWorkSaysWhereToFollowIt() {
    #expect(
      IOSAITaskText.queued(IOSStartAITaskResponse(queued: 1))
        == "Queued. Follow it in Settings › AI Subtitles.")
    #expect(
      IOSAITaskText.queued(IOSStartAITaskResponse(queued: 12))
        == "12 titles queued. Follow them in Settings › AI Subtitles.")
    #expect(
      IOSAITaskText.queued(
        IOSStartAITaskResponse(
          queued: 0,
          skipped: [
            IOSAITaskSkip(title: "Invented Film", reason: "It has German subtitles already.")
          ]
        )) == "Nothing was queued: It has German subtitles already.")
    #expect(IOSAITaskText.queued(IOSStartAITaskResponse(queued: 0)) == "Nothing was queued.")
  }

  @Test func theTaskListReadsTheServersAnswerAndSaysWhatEachTaskDoes() throws {
    let tasks = try JSONDecoder().decode(
      IOSAITasksResponse.self,
      from: Data(
        """
        {"items":[
        {"mediaId":"\(media.uuidString)","title":"Invented Film","kind":"translate","language":"de",
         "state":"working","progress":0.426,"pausedForPlayback":false,"message":null,"pausedBecause":null},
        {"mediaId":"\(media.uuidString)","title":"Invented Film","kind":"speech","language":"en",
         "state":"waiting","progress":0,"pausedForPlayback":true,"message":null,"pausedBecause":"playback"},
        {"mediaId":"76000000-0000-0000-0000-000000000002","title":"Quiet Orbit","kind":"speech","language":"fr",
         "state":"failed","progress":0,"pausedForPlayback":false,"message":"The file could not be read."}],
        "speechWorker":"Studio Mac","translationWorker":"server","preparing":0,"paused":false}
        """.utf8))
    #expect(tasks.items.count == 3)
    #expect(tasks.refreshSeconds == 2)
    let working = tasks.items[0]
    #expect(IOSAITaskText.what(working) == "Translate → German")
    #expect(IOSAITaskText.state(working) == "43 %")
    #expect(IOSAITaskText.symbol(working) == "character.book.closed")
    let waiting = tasks.items[1]
    #expect(IOSAITaskText.state(waiting) == "Paused")
    #expect(IOSAITaskText.detail(waiting) == "Waits while someone watches.")
    let failed = tasks.items[2]
    #expect(!failed.isActive)
    #expect(IOSAITaskText.state(failed) == "Failed")
    #expect(IOSAITaskText.detail(failed) == "The file could not be read.")
    #expect(IOSAITaskText.worker(tasks.speechWorker) == "Studio Mac")
    #expect(IOSAITaskText.worker(tasks.translationWorker) == "This server")
    #expect(Set(tasks.items.map(\.id)).count == 3)
    #expect(IOSAITasksResponse(paused: true).refreshSeconds == 15)
  }

  @Test func rulesInWords() {
    #expect(
      IOSAITaskText.rule(
        IOSAITaskRule(
          kind: .translate, language: "de", sourceLanguage: "en", movies: true, episodes: true,
          quality: .accurate))
        == "Translate English subtitles into German for new movies and episodes, accurately")
    #expect(
      IOSAITaskText.rule(
        IOSAITaskRule(
          kind: .speech, language: "fr", sourceLanguage: nil, movies: false, episodes: true))
        == "Write French subtitles from speech for new episodes")
  }

  @Test func requestsGoWhereTheMacSendsThem() async throws {
    let transport = IOSAITaskTestTransport(responses: [
      raw(#"{"queued":2,"skipped":[]}"#),
      raw(
        #"{"items":[],"speechWorker":"server","translationWorker":"server","preparing":0,"paused":true}"#
      ),
      IOSHTTPResponse(statusCode: 204, headers: [:], body: Data(), fingerprint: fingerprint),
      raw(
        #"{"rules":[{"kind":"speech","language":"de","sourceLanguage":null,"movies":true,"episodes":false,"quality":"fast"}]}"#
      ),
    ])
    let client = api(transport)
    let answer = try await client.startAITask(
      IOSStartAITaskRequest(
        mediaId: media, kind: .translate, language: "de", seasonNumber: 1, sourceLanguage: nil,
        includeTitlesWithSubtitles: false, quality: .fast))
    #expect(answer.queued == 2)
    let paused = try await client.setAITasksPaused(true)
    #expect(paused.paused)
    try await client.cancelAITask(mediaId: media, kind: .speech)
    let rules = try await client.saveAITaskRules(
      IOSAITaskRules(rules: [
        IOSAITaskRule(
          kind: .speech, language: "de", sourceLanguage: nil, movies: true, episodes: false)
      ]))
    #expect(rules.rules.count == 1)

    let requests = await transport.requests
    #expect(requests.map(\.httpMethod) == ["POST", "POST", "DELETE", "PUT"])
    #expect(requests[0].url?.path == "/api/v1/server/ai/tasks")
    let body =
      try JSONSerialization.jsonObject(with: requests[0].httpBody ?? Data()) as? [String: Any]
    #expect(body?["kind"] as? String == "translate")
    #expect(body?["quality"] as? String == "fast")
    #expect(body?["seasonNumber"] as? Int == 1)
    #expect(body?["includeTitlesWithSubtitles"] as? Bool == false)
    #expect(requests[1].url?.path == "/api/v1/server/ai/tasks/pause")
    #expect(requests[2].url?.path == "/api/v1/server/ai/tasks/\(media.uuidString.lowercased())")
    #expect(requests[2].url?.query == "kind=speech")
    #expect(requests[3].url?.path == "/api/v1/server/ai/rules")
  }

  @Test func theAISubtitlesPageShowsForTheOwnerWhenTheServerHasTasks() {
    let owner = IOSSettingsPage.Visibility(
      permissions: IOSAdminPermissions(role: "owner", accessMode: nil), supportsAI: true)
    #expect(owner.shows(.aiSubtitles))
    let admin = IOSSettingsPage.Visibility(
      permissions: IOSAdminPermissions(role: "admin", accessMode: nil), supportsAI: true)
    #expect(!admin.shows(.aiSubtitles))
    let capabilities = IOSCapabilities(
      formatVersion: 1, minimumClientVersion: "1.0.0", capabilities: ["ai-tasks-v1"])
    #expect(capabilities.supportsAITasks)
  }

  // MARK: Helpers

  private func api(_ transport: IOSAITaskTestTransport) -> IOSAPIClient {
    let connection = IOSStoredConnection(
      serverID: UUID(), name: "Synthetic server",
      baseURL: URL(string: "https://fixture.invalid:43111")!, fingerprint: fingerprint,
      deviceToken: String(repeating: "D", count: 43), deviceSessionID: UUID())
    let session = IOSProfileSession(
      user: IOSUser(id: UUID(), username: "Owner", role: "owner"),
      sessionId: UUID(), token: String(repeating: "P", count: 43),
      expiresAt: "2099-01-01T00:00:00Z")
    return IOSAPIClient(connection: connection, session: session, transport: transport)
  }
  private func raw(_ text: String) -> IOSHTTPResponse {
    IOSHTTPResponse(
      statusCode: 200, headers: ["Content-Type": "application/json"], body: Data(text.utf8),
      fingerprint: fingerprint)
  }
}

private actor IOSAITaskTestTransport: IOSHTTPTransport {
  private var responses: [IOSHTTPResponse]
  private(set) var requests: [URLRequest] = []
  init(responses: [IOSHTTPResponse]) { self.responses = responses }
  func execute(_ request: URLRequest, trust: IOSTrustMode) async throws -> IOSHTTPResponse {
    requests.append(request)
    guard !responses.isEmpty else { throw IOSCoreError.invalidResponse }
    return responses.removeFirst()
  }
}
