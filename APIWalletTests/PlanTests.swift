import Security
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

final class BudgetDashboardTests: XCTestCase {
    func testWarningStartsAtEightyPercentAndClearsAfterRollover() {
        let date = Date(timeIntervalSince1970: 1704067200)
        var account = ProviderAccount(name: "Custom", baseURL: "https://example.org", keychainKey: "fixture", monitoringEnabled: false)
        account.budget = APIBudget(limit: 100, currency: "EUR", useProvider: false, entered: 79.99, period: "2024-01")
        XCTAssertFalse(account.hasBudgetWarning(at: date))
        account.budget?.entered = 80
        XCTAssertTrue(account.hasBudgetWarning(at: date))
        XCTAssertFalse(account.hasBudgetWarning(at: date.addingTimeInterval(32 * 86400)))
    }

    func testTogetherUsesOrganizationPeriodAndRejectsCurrencyMismatch() {
        let date = Date(timeIntervalSince1970: 1704067200)
        var account = ProviderAccount(name: "Together", baseURL: "https://api.together.ai", keychainKey: "fixture", monitoringEnabled: true)
        account.togetherUsageMetrics = TogetherUsageMetrics(billingPeriod: "2024-01", totalCostUSD: 36, lineItemCount: 2)
        var budget = APIBudget(limit: 40, currency: "USD", useProvider: true, entered: 0, period: "2024-01")
        XCTAssertEqual(budget.spent(for: account, now: date), 36)
        budget.currency = "CNY"
        XCTAssertNil(budget.spent(for: account, now: date))
    }
}

final class DashboardLabelTests: XCTestCase {
    func testCountsChooseSingularOnlyForOne() {
        for count in [0, 1, 2] {
            let title = AppLocalization.count(count, singular: "%@ account", plural: "%@ accounts")
            let key = count == 1 ? "%@ account" : "%@ accounts"
            XCTAssertEqual(title, AppLocalization.format(key, String(count)))
        }
    }

    func testWarningShowsUsageWithoutRoundingUpToLimit() {
        let budget = APIBudget(limit: 80, currency: "USD", useProvider: false, entered: 65, period: "2027-01")
        let locale = Locale(identifier: "en_US")
        XCTAssertEqual(budget.usageLabel(65, locale: locale), "81.2%")
        XCTAssertEqual(budget.usageLabel(79.99, locale: locale), "99.9%")
    }
}

final class QuotaWindowTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1800000000)

    func testExpiryIsIndependentAndDoesNotAssumeFullQuota() {
        var plan = Subscription()
        plan.fiveHour = QuotaReading(percent: 0, reset: now.addingTimeInterval(60))
        plan.weekly = QuotaReading(percent: 42, reset: now.addingTimeInterval(7200))
        XCTAssertEqual(plan.readings.map(\.window), [.fiveHour, .weekly])
        XCTAssertEqual(plan.fiveHour?.remaining(at: now), 0)
        let after = now.addingTimeInterval(60)
        XCTAssertNil(plan.fiveHour?.remaining(at: after))
        XCTAssertEqual(plan.readings.map { $0.reading.remaining(at: after) }, [nil, 42])
        XCTAssertEqual(plan.weekly?.remaining(at: after), 42)
        XCTAssertNil(plan.weekly?.remaining(at: now.addingTimeInterval(7200)))
    }

    func testExistingGenericReadingRetainsScopeAndBilling() throws {
        var old = Subscription()
        old.price = 20
        old.remainingPercent = 37
        old.reset = now
        let data = try JSONEncoder().encode(old)
        var restored = try JSONDecoder().decode(Subscription.self, from: data)
        XCTAssertEqual(restored.readings.map(\.window), [.other])
        XCTAssertTrue(restored.tracksBilling)
        restored.fiveHour = QuotaReading(percent: 100)
        restored.weekly = QuotaReading(percent: 77, reset: now)
        let roundTrip = try JSONDecoder().decode(Subscription.self, from: JSONEncoder().encode(restored))
        XCTAssertEqual(roundTrip, restored)
        restored.billingEnabled = false
        XCTAssertTrue(Subscription.monthlyTotals([restored]).isEmpty)
    }

    func testChangingQuotaInputPreservesRemainingAndReset() {
        let saved = QuotaReading(percent: 19, reset: now)
        var draft = QuotaDraft(saved)
        draft.showUsed(true)
        XCTAssertEqual(draft.text, "81")
        XCTAssertEqual(draft.reading, saved)
        draft.text = "100"
        XCTAssertEqual(draft.reading?.percent, 0)
        draft.showUsed(false)
        XCTAssertEqual(draft.text, "0")
        XCTAssertEqual(draft.reset, now)
        var empty = QuotaDraft(nil)
        empty.showUsed(true)
        XCTAssertNil(empty.reading)
        empty.text = "0"
        XCTAssertEqual(empty.reading?.percent, 100)
    }

    func testManualEntriesValidateAndAllowClearing() {
        var draft = QuotaDraft(QuotaReading(percent: 12, reset: now))
        XCTAssertTrue(draft.valid(at: now))
        draft.text = "25"
        XCTAssertFalse(draft.valid(at: now))
        draft.reset = now.addingTimeInterval(60)
        XCTAssertTrue(draft.valid(at: now))
        for value in ["-1", "101", "3.5", "hello"] {
            draft.text = value
            XCTAssertFalse(draft.valid(at: now))
        }
        draft.text = ""
        XCTAssertNil(draft.reading)
        XCTAssertTrue(draft.valid(at: now))
    }

    func testCountdownRoundsUpUntilTheDeadline() {
        var reading = QuotaReading(percent: 70)
        XCTAssertNil(reading.countdown(at: now))
        reading.reset = now.addingTimeInterval(1)
        XCTAssertEqual(reading.countdown(at: now), AppLocalization.format("%@m", "1"))
        reading.reset = now.addingTimeInterval(18000)
        XCTAssertEqual(reading.countdown(at: now), AppLocalization.format("%@h %@m", "5", "0"))
        reading.reset = now.addingTimeInterval(604800)
        XCTAssertEqual(reading.countdown(at: now), AppLocalization.format("%@d %@h", "7", "0"))
        XCTAssertNil(reading.countdown(at: now.addingTimeInterval(604800)))
    }
}

final class WorkspaceIsolationTests: XCTestCase {
    func testPersonalAndWorkKeepIndependentWindowsAndCosts() throws {
        var personal = Subscription()
        XCTAssertEqual(personal.group, .unassigned)
        personal.space = .personal
        personal.price = 20
        personal.fiveHour = QuotaReading(percent: 35)
        var work = Subscription()
        work.space = .work
        work.price = 30
        work.weekly = QuotaReading(percent: 82)
        let data = try JSONEncoder().encode([personal, work])
        let saved = try JSONDecoder().decode([Subscription].self, from: data)
        XCTAssertNotEqual(saved[0].id, saved[1].id)
        XCTAssertNotEqual(saved[0].displayName, saved[1].displayName)
        XCTAssertNil(saved[0].weekly)
        XCTAssertNil(saved[1].fiveHour)
        XCTAssertEqual(Subscription.monthlyTotals(saved.filter { $0.group == .personal }), ["USD": 20])
        XCTAssertEqual(Subscription.monthlyTotals(saved.filter { $0.group == .work }), ["USD": 30])
    }

    @MainActor
    func testCatalogNeverFallsBackToAnotherWorkspace() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let keys = KeychainStore.Operations(
            add: { _ in errSecSuccess }, update: { _, _ in errSecSuccess },
            delete: { _ in errSecSuccess }, read: { query, result in
                guard query[kSecAttrAccount as String] as? String == "work" else { return errSecItemNotFound }
                result.pointee = Data("fixture".utf8) as CFTypeRef
                return errSecSuccess
            })
        let store = WalletStore(keychainOperations: keys, defaults: defaults)
        let provider = try XCTUnwrap(ProviderTemplate.popular.first { $0.id == "openai" })
        var personal = ProviderAccount(providerID: "openai", name: "OpenAI", baseURL: provider.baseURL,
                                       keychainKey: "personal", monitoringEnabled: false)
        personal.space = .personal
        var work = ProviderAccount(providerID: "openai", name: "OpenAI", baseURL: provider.baseURL,
                                   keychainKey: "work", monitoringEnabled: false)
        work.space = .work
        store.accounts = [work, personal]
        XCTAssertNil(store.catalogAPIKey(for: provider))
        XCTAssertNil(store.catalogAPIKey(for: provider, accountID: personal.id))
        XCTAssertEqual(store.catalogAPIKey(for: provider, accountID: work.id), "fixture")
        let restored = WalletStore(keychainOperations: keys, defaults: defaults)
        XCTAssertEqual(restored.accounts.map(\.space), [.work, .personal])
    }
}

extension PlanTests {
    func testManualUpdateOnlyStampsChangedReading() {
        let now = Date()
        let old = now.addingTimeInterval(-500)
        var draft = QuotaDraft(QuotaReading(percent: 60, updatedAt: old))
        draft.showUsed(true)
        XCTAssertEqual(draft.saved(at: now)?.updatedAt, old)
        draft.text = "75"
        XCTAssertEqual(draft.saved(at: now), QuotaReading(percent: 25, updatedAt: now))
    }

    func testNamedQuotaRoundTripAndOrdering() throws {
        let now = Date()
        var work = Subscription()
        work.space = .work
        work.additional = [
            NamedQuota(name: "A", reading: QuotaReading(percent: 1, reset: now)),
            NamedQuota(name: "B", reading: QuotaReading(percent: 45, reset: now.addingTimeInterval(10)))
        ]
        let copy = try JSONDecoder().decode(Subscription.self, from: JSONEncoder().encode(work))
        XCTAssertEqual(copy, work)
        XCTAssertEqual(Set(copy.readings.map(\.id)).count, 2)
        var personal = Subscription()
        personal.space = .personal
        personal.weekly = QuotaReading(percent: 20, reset: now.addingTimeInterval(30))
        XCTAssertEqual(Subscription.ordered([work, personal], by: .remaining, now: now).first, personal)
        XCTAssertEqual(Subscription.ordered([personal, work], by: .reset, now: now).first, work)
        work.pinned = true
        XCTAssertEqual(Subscription.ordered([personal, work], by: .remaining, now: now).first, work)
    }
}

extension PlanTests {
    func testThemeMigrationPreservesPreviousAppearance() {
        XCTAssertEqual(WalletThemeMode.allCases.count, 2)
        for value in ["forest", "midnight", "night"] {
            XCTAssertEqual(WalletThemeMode.resolve(value, dark: false), .night)
        }
        XCTAssertEqual(WalletThemeMode.resolve("system", dark: true), .night)
        XCTAssertEqual(WalletThemeMode.resolve("system", dark: false), .porcelain)
        XCTAssertEqual(WalletThemeMode.resolve("daylight", dark: true), .porcelain)
        XCTAssertEqual(WalletThemeMode.resolve("porcelain", dark: true), .porcelain)
    }
}
