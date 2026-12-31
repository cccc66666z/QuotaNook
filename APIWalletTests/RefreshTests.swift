import Foundation
import Security
import SwiftUI
import XCTest
@testable import APIWallet

final class ScopedRefreshTests: XCTestCase {
    private func fixture(_ key: String, host: String = "api.deepseek.com") -> ProviderAccount {
        ProviderAccount(name: "Team West", baseURL: "https://" + host,
                        keychainKey: key, monitoringEnabled: true)
    }

    func testEligibilityAndSearch() {
        for host in ["api.deepseek.com", "openrouter.ai", "api.siliconflow.cn",
                     "api.siliconflow.com", "api.together.ai", "api.fireworks.ai"] {
            XCTAssertTrue(RefreshScope.all.includes(fixture("live", host: host)))
        }
        var account = fixture("test")
        XCTAssertTrue(OverviewFilter.live.matches(account, search: "  DEEPseek "))
        XCTAssertTrue(OverviewFilter.all.matches(account, search: "west"))
        XCTAssertFalse(OverviewFilter.failed.matches(account, search: ""))
        account.lastSyncError = "fixture"
        XCTAssertTrue(OverviewFilter.failed.matches(account, search: "team"))
        XCTAssertFalse(OverviewFilter.failed.matches(account, search: "other"))
        account.monitoringEnabled = false
        XCTAssertFalse(RefreshScope.account(account.id).includes(account))
        XCTAssertFalse(OverviewFilter.failed.matches(account, search: ""))
        XCTAssertTrue(OverviewFilter.all.matches(account, search: " "))
    }

    @MainActor
    func testScopedRefreshOnlyTouchesSelectedAccountsAndClearsProgress() async throws {
        let suite = "ScopedRefreshTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let operations = KeychainStore.Operations(
            add: { _ in errSecSuccess }, update: { _, _ in errSecSuccess },
            delete: { _ in errSecSuccess }, read: { _, _ in errSecItemNotFound }
        )
        let store = WalletStore(keychainOperations: operations, defaults: defaults)
        let first = fixture("one")
        var failed = fixture("two")
        failed.lastSyncError = "previous"
        failed.lastUpdated = Date(timeIntervalSince1970: 123)
        var paused = fixture("paused")
        paused.monitoringEnabled = false
        paused.lastSyncError = "paused"
        var catalog = fixture("catalog", host: "api.openai.com")
        catalog.lastSyncError = "catalog"
        store.accounts = [first, failed, paused, catalog]

        _ = await store.refreshBalances(scope: .failed)
        let missing = AppLocalization.string("No API Key has been saved.")
        XCTAssertEqual(store.accounts.map(\.lastSyncError), [nil, missing, "paused", "catalog"])
        XCTAssertEqual(store.accounts[1].lastUpdated, failed.lastUpdated)
        XCTAssertNil(store.refreshProgress)

        store.accounts[1] = failed
        _ = await store.refreshBalances(scope: .account(first.id))
        XCTAssertEqual(store.accounts.map(\.lastSyncError), [missing, "previous", "paused", "catalog"])
        XCTAssertFalse(store.isRefreshing)
    }
}

final class HomeOverviewTests: XCTestCase {
    private func balance(_ amount: Double, _ currency: String = "USD") -> BalanceInfo {
        BalanceInfo(currency: currency, totalBalance: amount, grantedBalance: 0, toppedUpBalance: amount)
    }

    func testAccountMovesBetweenExclusiveDashboardStates() {
        var account = ProviderAccount(name: "Work", baseURL: "https://api.deepseek.com",
                                      keychainKey: "fixture", monitoringEnabled: true)
        account.lastUpdated = Date()
        XCTAssertEqual(OverviewFilter.status(of: account), .pending)
        account.balanceInfos = [balance(0)]
        XCTAssertEqual(OverviewFilter.status(of: account), .synced)
        account.lastSyncError = "fixture"
        XCTAssertEqual(OverviewFilter.status(of: account), .failed)
        XCTAssertFalse(OverviewFilter.synced.matches(account, search: "Work"))
        account.monitoringEnabled = false
        XCTAssertEqual(OverviewFilter.status(of: account), .stored)
        XCTAssertFalse(OverviewFilter.live.matches(account, search: ""))
    }

    func testMiniChartUsesLastThirtySnapshotsAndSkipsMissingCurrencies() {
        var account = ProviderAccount(name: "Work", baseURL: "https://api.deepseek.com",
                                      keychainKey: "fixture", monitoringEnabled: true)
        for index in 0...30 {
            var balances = [balance(Double(index))]
            if index == 12 { balances.append(balance(8, "CNY")) }
            account.balanceSnapshots.append(BalanceSnapshot(balances: balances))
        }
        XCTAssertEqual(account.recentBalances(currency: "usd"), (1...30).map { Double($0) })
        XCTAssertEqual(account.recentBalances(currency: "CNY"), [8])
        XCTAssertTrue(account.recentBalances(currency: "EUR").isEmpty)
    }
}

private final class ConcurrentReadStub: URLProtocol {
    private static let lock = NSLock()
    private static var active = 0
    private static var peak = 0

    static var maximum: Int {
        lock.lock()
        defer { lock.unlock() }
        return peak
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        Self.lock.lock()
        Self.active += 1
        Self.peak = max(Self.peak, Self.active)
        Self.lock.unlock()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) {
            Self.lock.lock()
            Self.active -= 1
            Self.lock.unlock()
            let body = Data(#"{"is_available":true,"balance_infos":[{"currency":"USD","total_balance":"8","granted_balance":"0","topped_up_balance":"8"}]}"#.utf8)
            let response = HTTPURLResponse(url: self.request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            self.client?.urlProtocol(self, didLoad: body)
            self.client?.urlProtocolDidFinishLoading(self)
        }
    }
}

final class ConcurrentRefreshTests: XCTestCase {
    @MainActor
    func testBoundedRefreshRefillsAndPersistsAllResults() async throws {
        let suite = "ConcurrentRefresh." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ConcurrentReadStub.self]
        let session = APIKeyRequestSession.make(configuration: config)
        defer { session.invalidateAndCancel() }
        let keys = KeychainStore.Operations(
            add: { _ in errSecSuccess }, update: { _, _ in errSecSuccess },
            delete: { _ in errSecSuccess }, read: { _, value in
                value.pointee = Data("fixture".utf8) as CFTypeRef
                return errSecSuccess
            })
        let store = WalletStore(keychainOperations: keys, defaults: defaults, deepSeekRequestSession: session)
        store.accounts = (0..<7).map {
            ProviderAccount(name: "Test \($0)", baseURL: "https://api.deepseek.com",
                            keychainKey: "fixture-\($0)", monitoringEnabled: true)
        }
        _ = await store.refreshBalances()
        XCTAssertEqual(ConcurrentReadStub.maximum, 3)
        XCTAssertNil(store.refreshProgress)
        let restored = WalletStore(keychainOperations: keys, defaults: defaults)
        XCTAssertEqual(restored.accounts.map { $0.balanceSnapshots.count }, Array(repeating: 1, count: 7))
    }
}
