import Foundation
import Security
import SwiftUI
import XCTest
@testable import APIWallet

final class CurrencyBalanceRegressionTests: XCTestCase {
    func testCNYAccountKeepsOnlyTheReturnedCNYBalance() async throws {
        let suiteName = "QuotaNookCNYBalanceTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        try await MainActor.run {
            let store = WalletStore(defaults: defaults)
            let account = Self.deepSeekAccount(balanceInfos: [
                BalanceInfo(currency: "CNY", totalBalance: 12.5, grantedBalance: 2.5, toppedUpBalance: 10)
            ])
            store.accounts = [account]

            XCTAssertEqual(account.primaryBalance?.currency, "CNY")
            XCTAssertEqual(store.currencyBalanceTotals, [CurrencyBalanceTotal(currency: "CNY", amount: 12.5)])
            XCTAssertTrue(account.primaryBalance?.formattedTotal.hasPrefix("¥") == true)
        }
    }

    func testUSDAccountUsesItsReturnedUSDValueAsTheDefault() async throws {
        let suiteName = "QuotaNookUSDBalanceTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        try await MainActor.run {
            let store = WalletStore(defaults: defaults)
            let account = Self.deepSeekAccount(balanceInfos: [
                BalanceInfo(currency: "USD", totalBalance: 1.07, grantedBalance: 0.07, toppedUpBalance: 1)
            ])
            store.accounts = [account]

            XCTAssertEqual(account.primaryBalance?.currency, "USD")
            XCTAssertEqual(store.currencyBalanceTotals, [CurrencyBalanceTotal(currency: "USD", amount: 1.07)])
            XCTAssertTrue(account.formattedBalance().hasPrefix("$"))
            XCTAssertTrue(store.currencyBalanceTotals[0].formattedAmount.hasPrefix("$"))
        }
    }

    func testMixedCurrencyAccountsKeepAndSumEachNativeCurrencySeparately() async throws {
        let suiteName = "QuotaNookMixedCurrencyBalanceTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        try await MainActor.run {
            let store = WalletStore(defaults: defaults)
            let accounts = [
                Self.deepSeekAccount(balanceInfos: [
                    BalanceInfo(currency: "CNY", totalBalance: 0, grantedBalance: 0, toppedUpBalance: 0),
                    BalanceInfo(currency: "USD", totalBalance: 0.64, grantedBalance: 0, toppedUpBalance: 0.64)
                ]),
                Self.deepSeekAccount(balanceInfos: [
                    BalanceInfo(currency: "CNY", totalBalance: 8.5, grantedBalance: 0, toppedUpBalance: 8.5),
                    BalanceInfo(currency: "USD", totalBalance: 0.36, grantedBalance: 0, toppedUpBalance: 0.36)
                ])
            ]
            store.accounts = accounts

            let totals = Dictionary(uniqueKeysWithValues: store.currencyBalanceTotals.map { ($0.currency, $0.amount) })
            XCTAssertEqual(totals.count, 2)
            XCTAssertEqual(totals["CNY"] ?? .nan, 8.5, accuracy: 0.000_001)
            XCTAssertEqual(totals["USD"] ?? .nan, 1.0, accuracy: 0.000_001)
            XCTAssertEqual(accounts[0].balanceInfos.map(\.currency), ["CNY", "USD"], "The API's native currency entries must remain intact.")
            XCTAssertEqual(accounts[0].primaryBalance?.currency, "USD", "A zero CNY entry must not hide the non-zero USD balance.")
            XCTAssertTrue(store.currencyBalanceTotals.first(where: { $0.currency == "CNY" })?.formattedAmount.hasPrefix("¥") == true)
            XCTAssertTrue(store.currencyBalanceTotals.first(where: { $0.currency == "USD" })?.formattedAmount.hasPrefix("$") == true)
        }
    }

    func testMixedCurrencyHTTPResponseSurvivesRefreshAndSnapshotPersistence() async throws {
        let suiteName = "QuotaNookMixedCurrencyHTTPRefreshTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let responseBody = Data(
            """
            {
              "is_available": true,
              "balance_infos": [
                {"currency": "CNY", "total_balance": "0", "granted_balance": "0", "topped_up_balance": "0"},
                {"currency": "USD", "total_balance": "1.07", "granted_balance": "0.07", "topped_up_balance": "1"}
              ]
            }
            """.utf8
        )
        DeepSeekBalanceStubURLProtocol.configure(responseBody: responseBody)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DeepSeekBalanceStubURLProtocol.self]
        let session = APIKeyRequestSession.make(configuration: configuration)
        defer { session.invalidateAndCancel() }

        let keyData = Data("fixture-key".utf8)
        let operations = KeychainStore.Operations(
            add: { _ in errSecSuccess },
            update: { _, _ in errSecItemNotFound },
            delete: { _ in errSecSuccess },
            read: { _, result in
                result.pointee = keyData as CFTypeRef
                return errSecSuccess
            }
        )
        let store = await MainActor.run {
            WalletStore(keychainOperations: operations, defaults: defaults, deepSeekRequestSession: session)
        }
        try await MainActor.run {
            try store.addAccount(
                name: "DeepSeek",
                baseURL: "https://api.deepseek.com",
                apiKey: "fixture-key",
                providerID: "deepseek",
                monitoringEnabled: true
            )
        }

        let refreshMessage = await store.refreshBalances()

        try await MainActor.run {
            let account = try XCTUnwrap(store.accounts.first)
            XCTAssertEqual(
                refreshMessage,
                AppLocalization.format("Live accounts refreshed: %@", "1")
                    + AppLocalization.string("Refresh summary period")
            )
            XCTAssertEqual(account.balanceInfos.map(\.currency), ["CNY", "USD"])
            XCTAssertEqual(account.primaryBalance?.currency, "USD")
            XCTAssertEqual(account.balanceSnapshots.count, 1)
            XCTAssertEqual(account.balanceSnapshots.last?.balances, account.balanceInfos)
            XCTAssertNil(account.lastSyncError)

            let totals = store.currencyBalanceTotals
            XCTAssertEqual(totals.map(\.currency), ["CNY", "USD"])
            XCTAssertEqual(totals.first(where: { $0.currency == "CNY" })?.amount ?? .nan, 0, accuracy: 0.000_001)
            XCTAssertEqual(totals.first(where: { $0.currency == "USD" })?.amount ?? .nan, 1.07, accuracy: 0.000_001)

            let reloadedAccount = try XCTUnwrap(WalletStore(defaults: defaults).accounts.first)
            XCTAssertEqual(reloadedAccount.balanceInfos, account.balanceInfos)
            XCTAssertEqual(reloadedAccount.balanceSnapshots.last?.balances, account.balanceInfos)
        }

        let requests = DeepSeekBalanceStubURLProtocol.recordedRequests
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests.first?.url?.absoluteString, "https://api.deepseek.com/user/balance")
        XCTAssertEqual(requests.first?.value(forHTTPHeaderField: "Authorization"), "Bearer fixture-key")
    }

    private static func deepSeekAccount(balanceInfos: [BalanceInfo]) -> ProviderAccount {
        ProviderAccount(
            name: "DeepSeek",
            baseURL: "https://api.deepseek.com",
            keychainKey: "currency-fixture",
            balanceInfos: balanceInfos,
            monitoringEnabled: false
        )
    }
}

private final class DeepSeekBalanceStubURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var responseBody = Data()
    private static var requests: [URLRequest] = []

    static var recordedRequests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }

    static func configure(responseBody: Data) {
        lock.lock()
        defer { lock.unlock() }
        self.responseBody = responseBody
        requests = []
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.requests.append(request)
        let body = Self.responseBody
        Self.lock.unlock()

        guard let url = request.url,
              let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
              ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class BalanceForecastTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func forecast(_ amounts: [Double], step: Double = 43200, age: Double = 0) -> BalanceForecast {
        var account = ProviderAccount(name: "Test", baseURL: "https://api.deepseek.com",
                                      keychainKey: "test", monitoringEnabled: true)
        for (index, amount) in amounts.enumerated() {
            let date = now.addingTimeInterval(-age - Double(amounts.count - index - 1) * step)
            let balance = BalanceInfo(currency: "USD", totalBalance: amount, grantedBalance: 0, toppedUpBalance: amount)
            let other = BalanceInfo(currency: "CNY", totalBalance: 999, grantedBalance: 0, toppedUpBalance: 999)
            account.balanceSnapshots.append(BalanceSnapshot(capturedAt: date, balances: [other, balance]))
            account.lastUpdated = date
            account.balanceInfos = [balance]
        }
        return account.forecast(for: account.balanceInfos[0], now: now)
    }

    func testWindowAndCurrencyIsolation() {
        let result = forecast([8, 7, 6])
        XCTAssertEqual(result, .estimate(dailyDrop: 2, daysLeft: 3))
        XCTAssertTrue(result.warns(within: 3))
        XCTAssertFalse(result.warns(within: 1))
        XCTAssertFalse(result.warns(within: 0))
        XCTAssertEqual(forecast([0]), .depleted)
        XCTAssertEqual(forecast([8, 8, 8]), .flat)
    }

    func testRejectsStaleSparseOrInterruptedSamples() {
        XCTAssertEqual(forecast([8, 7, 6], age: 86401), .stale)
        XCTAssertEqual(forecast([8, 7, 6], step: 3600), .insufficient)
        XCTAssertEqual(forecast([8, 7, 6], step: 4 * 86400), .insufficient)
        XCTAssertEqual(forecast([10, 2, 9, 8]), .insufficient)
        XCTAssertEqual(forecast([10, 2, 9, 8, 7]), .estimate(dailyDrop: 2, daysLeft: 3.5))
    }
}
