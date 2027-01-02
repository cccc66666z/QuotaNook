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
