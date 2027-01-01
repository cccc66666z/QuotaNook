import XCTest
@testable import APIWallet

final class PlanTests: XCTestCase {
    func testRenewalKeepsOriginalDayAfterFebruary() {
        let calendar = Calendar(identifier: .gregorian)
        var plan = Subscription()
        plan.renewal = calendar.date(from: DateComponents(year: 2024, month: 1, day: 31))!
        plan.advance(calendar: calendar)
        XCTAssertEqual(calendar.component(.day, from: plan.renewal), 29)
        plan.advance(calendar: calendar)
        XCTAssertEqual(calendar.component(.day, from: plan.renewal), 31)
    }

    func testAnnualCostCurrencyIsolationAndReset() {
        var plan = Subscription()
        plan.price = 120
        plan.annual = true
        plan.remainingPercent = 75
        let date = Date()
        plan.reset = date
        XCTAssertNil(plan.remaining(at: date))
        XCTAssertEqual(plan.remaining(at: date.addingTimeInterval(-1)), 75)
        var other = Subscription()
        other.price = 30
        other.currency = "CNY"
        XCTAssertEqual(Subscription.monthlyTotals([plan, other]), ["USD": 10, "CNY": 30])
    }

    @MainActor
    func testPlansPersistIndependentlyOfAPIAccounts() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = WalletStore(defaults: defaults)
        store.plans.append(Subscription())
        let restored = WalletStore(defaults: defaults)
        XCTAssertEqual(restored.plans, store.plans)
        XCTAssertTrue(restored.accounts.isEmpty)
    }
}
