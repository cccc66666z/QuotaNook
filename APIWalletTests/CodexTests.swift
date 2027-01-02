import XCTest
@testable import APIWallet

final class CodexTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 2_000_000_000)
    let id = UUID()

    func sample(_ space: String, _ plan: String, used: Int = 25) -> CodexSnapshot {
        CodexSnapshot(space: space, workspace: "Studio", plan: plan, timestamp: now.timeIntervalSince1970, windows: [
            .init(bucket: "codex", slot: "primary", minutes: 10080, used: 98, reset: nil),
            .init(bucket: "codex", slot: "secondary", minutes: 300, used: used, reset: now.timeIntervalSince1970 + 60),
            .init(bucket: "other", slot: "primary", minutes: 300, used: 40, reset: nil)
        ])
    }

    func testIndependentPeriodsAndModelBuckets() throws {
        let plan = try sample("personal", "plus").subscription(id: id, previous: nil, now: now)
        XCTAssertEqual(plan.fiveHour?.remaining(at: now), 75)
        XCTAssertNil(plan.fiveHour?.remaining(at: now.addingTimeInterval(60)))
        XCTAssertEqual(plan.weekly?.percent, 2)
        XCTAssertEqual(plan.additional?.first?.reading.percent, 60)
        XCTAssertFalse(plan.tracksBilling)
    }

    func testRejectCrossWorkspaceAndManualOverwrites() throws {
        let work = sample("work", "business")
        var existing = try work.subscription(id: id, previous: nil, now: now)
        existing.pinned = true
        XCTAssertEqual(try work.subscription(id: id, previous: existing, now: now).pinned, true)
        XCTAssertThrowsError(try work.subscription(id: UUID(), previous: existing, now: now))
        XCTAssertThrowsError(try work.subscription(id: id, previous: Subscription(), now: now))
        XCTAssertThrowsError(try sample("personal", "pro").subscription(id: id, previous: existing, now: now))
        XCTAssertThrowsError(try sample("personal", "business").subscription(id: id, previous: nil, now: now))
        XCTAssertThrowsError(try sample("work", "unknown").subscription(id: id, previous: nil, now: now))
    }

    func testRejectStaleOrInvalidReadings() {
        XCTAssertThrowsError(try sample("work", "team", used: 101).subscription(id: id, previous: nil, now: now))
        XCTAssertThrowsError(try sample("work", "team").subscription(id: id, previous: nil, now: now.addingTimeInterval(600)))
    }

    func testRequireCleanHTTPSOrigin() {
        let key = String(repeating: "k", count: 43)
        XCTAssertNoThrow(try CodexBridge(address: "https://mac.example.com", key: key))
        for address in ["http://mac.example.com", "https://user@example.com", "https://example.com/?x=1", "https://example.com/path"] {
            XCTAssertThrowsError(try CodexBridge(address: address, key: key))
        }
    }
}

extension CodexTests {
    func testDeviceAuthorizationAndRotationOffline() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [DeviceStub.self]
        let api = CodexDevice(session: APIKeyRequestSession.make(configuration: config))
        let challenge = try await api.start()
        XCTAssertEqual(challenge.code, "EXAMPLE")
        XCTAssertEqual(challenge.interval, 5)
        let immediate = CodexDevice.Challenge(code: challenge.code, handle: challenge.handle,
                                              interval: 0, deadline: challenge.deadline)
        let initial = try await api.authorize(immediate, space: "work")
        XCTAssertEqual(initial.account, "work-01")
        var rotated: CodexDevice.Credentials?
        let result = try await api.read(initial) { rotated = $0 }
        XCTAssertEqual(rotated?.refresh, "rotated")
        XCTAssertEqual(rotated?.id, initial.id)
        let item = try result.subscription(id: initial.id, previous: nil, now: Date())
        XCTAssertEqual(item.group, .work)
        XCTAssertEqual(item.fiveHour?.percent, 81)
        XCTAssertEqual(item.weekly?.percent, 60)
        XCTAssertEqual(item.additional?.first?.reading.percent, 99)
        try await api.revoke(try XCTUnwrap(rotated))
    }

    func testRejectResponseFromDifferentAccount() {
        let credentials = CodexDevice.Credentials(id: UUID(), account: "a", subject: "u", space: "personal",
                                                   access: "test", refresh: "test")
        let data = Data(#"{"account_id":"b","plan_type":"plus","rate_limit":{}}"#.utf8)
        XCTAssertThrowsError(try CodexDevice.decodeUsage(data, credentials: credentials))
    }
}

private final class DeviceStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        var status = 200
        let body: String
        switch url.absoluteString {
        case "https://auth.openai.com/api/accounts/deviceauth/usercode":
            body = #"{"device_auth_id":"sample","user_code":"EXAMPLE","interval":"5"}"#
        case "https://auth.openai.com/api/accounts/deviceauth/token":
            body = #"{"authorization_code":"code","code_verifier":"proof"}"#
        case "https://auth.openai.com/oauth/token":
            if request.value(forHTTPHeaderField: "Content-Type") == "application/json" {
                body = #"{"access_token":"new","refresh_token":"rotated"}"#
            } else {
                let claims = Data(#"{"chatgpt_account_id":"work-01","sub":"user"}"#.utf8).base64EncodedString()
                body = #"{"access_token":"old","refresh_token":"initial","id_token":"test.\#(claims).test"}"#
            }
        case "https://chatgpt.com/backend-api/wham/usage":
            XCTAssertEqual(request.value(forHTTPHeaderField: "ChatGPT-Account-Id"), "work-01")
            if request.value(forHTTPHeaderField: "Authorization") == "Bearer old" {
                status = 401
                body = "{}"
            } else {
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer new")
                body = """
                {"account_id":"work-01","plan_type":"business","rate_limit":{
                "primary_window":{"limit_window_seconds":18000,"used_percent":19},
                "secondary_window":{"limit_window_seconds":604800,"used_percent":40}},
                "additional_rate_limits":[{"limit_name":"Extra","rate_limit":{"primary_window":{"used_percent":1}}}]}
                """
            }
        case "https://auth.openai.com/oauth/revoke": body = "{}"
        default:
            XCTFail("Unexpected origin")
            status = 400
            body = "{}"
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

extension CodexTests {
    func testRetryOnlyTransientPollingFailures() {
        XCTAssertTrue(LoginIssue.retryPolling(.networkConnectionLost))
        XCTAssertTrue(LoginIssue.retryPolling(.timedOut))
        XCTAssertFalse(LoginIssue.retryPolling(.cancelled))
        XCTAssertFalse(LoginIssue.retryPolling(.serverCertificateUntrusted))
    }

    func testQuotaRejectionAfterSuccessfulLoginIsNotReportedAsLoginDenial() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [DeviceStub.self]
        let api = CodexDevice(session: APIKeyRequestSession.make(configuration: config))
        let profile = CodexDevice.Credentials(id: UUID(), account: "work-01", subject: "test",
                                              space: "work", access: "old", refresh: "private")
        do {
            _ = try await api.read(profile)
            XCTFail("Expected rejection")
        } catch let issue as LoginIssue {
            XCTAssertEqual(issue.stage, .limits)
            XCTAssertEqual(issue.status, 401)
            XCTAssertFalse(issue.display.contains("work-01"))
            XCTAssertFalse(issue.display.contains("private"))
        }
    }

    func testExpiredChallengeReportsExpiry() async throws {
        let expired = CodexDevice.Challenge(code: "unused", handle: "test", interval: 3, deadline: .distantPast)
        do {
            _ = try await CodexDevice().authorize(expired, space: "personal")
            XCTFail("Expired challenge accepted")
        } catch let issue as LoginIssue {
            XCTAssertEqual(issue.stage, .expired)
        }
    }
}
