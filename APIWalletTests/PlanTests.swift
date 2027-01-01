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

final class BudgetTests: XCTestCase {
    func testManualBudgetResetsAtUTCMonthBoundaryWithoutInventingZero() throws {
        let date = Date(timeIntervalSince1970: 1704067200)
        var account = ProviderAccount(name: "Custom", baseURL: "https://example.org", keychainKey: "fixture", monitoringEnabled: false)
        let budget = APIBudget(limit: 80, currency: "CNY", useProvider: false, entered: 92, period: "2023-12")
        account.budget = budget
        XCTAssertEqual(budget.spent(for: account, now: date.addingTimeInterval(-1)), 92)
        XCTAssertNil(budget.spent(for: account, now: date))
        XCTAssertEqual(budget.fraction(92), 1)
        let encoded = try JSONEncoder().encode(account)
        XCTAssertEqual(try JSONDecoder().decode(ProviderAccount.self, from: encoded).budget, budget)
    }

    func testAutomaticBudgetRejectsStaleAndFailedReadings() {
        let date = Date(timeIntervalSince1970: 1704067200)
        var account = ProviderAccount(name: "Router", baseURL: "https://openrouter.ai", keychainKey: "fixture", monitoringEnabled: true)
        let budget = APIBudget(limit: 50, currency: "USD", useProvider: true, entered: 0, period: "2024-01")
        account.openRouterMetrics = OpenRouterMetrics(usageMonthly: 12, fetchedAt: date)
        XCTAssertEqual(budget.spent(for: account, now: date), 12)
        XCTAssertNil(budget.spent(for: account, now: date.addingTimeInterval(32 * 86400)))
        account.lastSyncError = "fixture"
        XCTAssertNil(budget.spent(for: account, now: date))
    }

    func testCatalogOnlyProvidersArePinnedToOfficialHosts() throws {
        for (id, url) in [("groq", "https://api.groq.com/openai/v1/models"), ("mistral", "https://api.mistral.ai/v1/models")] {
            let provider = try XCTUnwrap(ProviderTemplate.popular.first { $0.id == id })
            XCTAssertEqual(provider.officialModelsURL, url)
            XCTAssertTrue(provider.catalogRequiresAPIKey)
            XCTAssertFalse(provider.supportsLiveData)
        }
    }
}
