import XCTest
@testable import APIWallet

final class UpgradeTests: XCTestCase {
    private let data = Data("""
    [{"base":"USD","quote":"CNY","rate":7,"date":"2026-01-02"},
     {"base":"USD","quote":"EUR","rate":0.8,"date":"2026-01-02"},
     {"base":"USD","quote":"CNY","rate":6,"date":"2026-01-01"}]
    """.utf8)

    func testCrossRatesAndFailClosed() throws {
        let rates = try ExchangeRates(data: data, target: "EUR")
        XCTAssertEqual(rates.converted(70, from: "CNY"), 8)
        XCTAssertEqual(rates.converted(10, from: "USD"), 8)
        XCTAssertNil(rates.converted(1, from: "XYZ"))
        XCTAssertFalse(rates.money(1, "XYZ").contains("≈"))
        XCTAssertThrowsError(try ExchangeRates(data: data, target: "JPY"))
        XCTAssertEqual(rates.totals(["CNY": 70, "EUR": 2]).count, 1)
        XCTAssertEqual(rates.totals(["CNY": 70, "XYZ": 2]).count, 2)
        XCTAssertEqual(ExchangeRates.native.totals(["CNY": 70, "USD": 2]).count, 2)
    }

    func testDeepSeekZeroAndMixedBalances() throws {
        var account = ProviderAccount(name: "DeepSeek", baseURL: "https://api.deepseek.com",
                                      keychainKey: "demo", monitoringEnabled: true)
        account.balanceInfos = [
            BalanceInfo(currency: "USD", totalBalance: 0, grantedBalance: 0, toppedUpBalance: 0),
            BalanceInfo(currency: "CNY", totalBalance: 14, grantedBalance: 0, toppedUpBalance: 14)
        ]
        XCTAssertEqual(ExchangeRates.native.balance(account), ExchangeRates.native.money(14, "CNY"))
        let rates = try ExchangeRates(data: data, target: "USD")
        XCTAssertEqual(rates.balance(account), rates.money(14, "CNY"))
        account.balanceInfos[0].totalBalance = 3
        XCTAssertEqual(rates.balance(account), "≈ " + rates.money(5, "USD"))
        XCTAssertEqual(account.balanceInfos[1].totalBalance, 14)
    }

    func testClaudeAndGeminiUnits() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let claude = Data(#"{"rate_limits":{"five_hour":{"used_percentage":21,"resets_at":1800000000},"seven_day":{"used_percentage":100}}}"#.utf8)
        let imported = try UsageImport(data: claude, claude: true, now: now)
        XCTAssertEqual(imported.short?.percent, 79)
        XCTAssertEqual(imported.weekly?.percent, 0)
        XCTAssertThrowsError(try UsageImport(data: claude, claude: true, now: Date(timeIntervalSince1970: 1_800_000_001)))
        let gemini = Data(#"{"buckets":[{"modelId":"gemini-pro","remainingFraction":0.53,"resetTime":"2030-01-02T00:00:00Z"}]}"#.utf8)
        let result = try UsageImport(data: gemini, claude: false, now: now)
        XCTAssertEqual(result.models.first?.reading.percent, 53)
        XCTAssertNil(result.short)
        for invalid in [#"{"buckets":[{"modelId":"pro","remainingFraction":53}]}"#, "{}"] {
            XCTAssertThrowsError(try UsageImport(data: Data(invalid.utf8), claude: false, now: now))
        }
    }

    func testRankingIsStableAndIgnoresExpiredReadings() {
        let now = Date()
        var plans = [Subscription(), Subscription(), Subscription(), Subscription()]
        plans[0].fiveHour = QuotaReading(percent: 1, reset: now)
        plans[1].weekly = QuotaReading(percent: 20, reset: now.addingTimeInterval(30))
        plans[2].additional = [NamedQuota(name: "Extra", reading: QuotaReading(percent: 20, reset: now.addingTimeInterval(20)))]
        plans[3].pinned = true
        XCTAssertEqual(Subscription.ordered(plans, by: .remaining, now: now), [plans[3], plans[1], plans[2], plans[0]])
        XCTAssertEqual(Subscription.ordered(plans, by: .reset, now: now), [plans[3], plans[2], plans[1], plans[0]])
    }
}
