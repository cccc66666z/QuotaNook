import Foundation
import Security
import SwiftUI
import XCTest
@testable import APIWallet

final class KeychainStoreRegressionTests: XCTestCase {
    func testSavePropagatesUpdateFailureWithoutTryingToAdd() {
        var addWasCalled = false
        let operations = KeychainStore.Operations(
            add: { _ in addWasCalled = true; return errSecSuccess },
            update: { _, _ in errSecInteractionNotAllowed },
            delete: { _ in errSecSuccess },
            read: { _, _ in errSecItemNotFound }
        )

        XCTAssertThrowsError(try KeychainStore.save("test-key", for: "fixture", using: operations)) { error in
            guard case KeychainStore.KeychainError.unexpectedStatus(let status) = error else {
                return XCTFail("Expected an unexpected Keychain status, got \(error)")
            }
            XCTAssertEqual(status, errSecInteractionNotAllowed)
        }
        XCTAssertFalse(addWasCalled)
    }

    func testSaveAddsWhenUpdateReportsItemMissing() throws {
        var addedAttributes: [String: Any]?
        let operations = KeychainStore.Operations(
            add: { attributes in addedAttributes = attributes; return errSecSuccess },
            update: { _, _ in errSecItemNotFound },
            delete: { _ in errSecSuccess },
            read: { _, _ in errSecItemNotFound }
        )

        try KeychainStore.save("test-key", for: "fixture", using: operations)

        XCTAssertEqual(addedAttributes?[kSecValueData as String] as? Data, Data("test-key".utf8))
        XCTAssertNotNil(addedAttributes?[kSecAttrAccessible as String])
    }

    func testDeletePropagatesKeychainFailure() {
        let operations = KeychainStore.Operations(
            add: { _ in errSecSuccess },
            update: { _, _ in errSecSuccess },
            delete: { _ in errSecInteractionNotAllowed },
            read: { _, _ in errSecItemNotFound }
        )

        XCTAssertThrowsError(try KeychainStore.delete(for: "fixture", using: operations)) { error in
            guard case KeychainStore.KeychainError.unexpectedStatus(let status) = error else {
                return XCTFail("Expected an unexpected Keychain status, got \(error)")
            }
            XCTAssertEqual(status, errSecInteractionNotAllowed)
        }
    }

    func testDeleteTreatsMissingItemAsAlreadyDeleted() {
        let operations = KeychainStore.Operations(
            add: { _ in errSecSuccess },
            update: { _, _ in errSecSuccess },
            delete: { _ in errSecItemNotFound },
            read: { _, _ in errSecItemNotFound }
        )

        XCTAssertNoThrow(try KeychainStore.delete(for: "fixture", using: operations))
    }

    func testWalletStoreKeepsAccountWhenKeychainDeleteFails() async throws {
        let suiteName = "QuotaNookRegressionTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let operations = KeychainStore.Operations(
            add: { _ in errSecSuccess },
            update: { _, _ in errSecSuccess },
            delete: { _ in errSecInteractionNotAllowed },
            read: { _, _ in errSecItemNotFound }
        )

        try await MainActor.run {
            let store = WalletStore(keychainOperations: operations, defaults: defaults)
            try store.addAccount(
                name: "Test provider",
                baseURL: "https://example.com",
                apiKey: "fixture-key",
                providerID: nil,
                monitoringEnabled: false
            )
            let account = try XCTUnwrap(store.accounts.first)

            XCTAssertThrowsError(try store.deleteAccount(account))
            XCTAssertEqual(store.accounts.map(\.id), [account.id])
        }
    }
}

final class APIKeyRedirectRegressionTests: XCTestCase {
    func testAPIKeySessionDoesNotFollowRedirect() async throws {
        RedirectingURLProtocol.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RedirectingURLProtocol.self]
        let session = APIKeyRequestSession.make(configuration: configuration)
        defer { session.invalidateAndCancel() }

        var request = URLRequest(url: URL(string: "https://api.example.test/read-only")!)
        request.setValue("Bearer fixture-key", forHTTPHeaderField: "Authorization")
        let (_, response) = try await session.data(for: request)

        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 302)
        let requests = RedirectingURLProtocol.recordedRequests
        XCTAssertEqual(requests.count, 1, "The redirected destination must never receive a request.")
        XCTAssertEqual(requests.first?.value(forHTTPHeaderField: "Authorization"), "Bearer fixture-key")
    }
}

final class OfficialHTTPSOriginRegressionTests: XCTestCase {
    func testRedirectOriginMustMatchHTTPSHostAndPort() throws {
        let official = try XCTUnwrap(URL(string: "https://api.example.test/v1/models"))

        XCTAssertTrue(OfficialHTTPSOrigin.matches(try XCTUnwrap(URL(string: "https://api.example.test:443/redirected")), expected: official))
        XCTAssertFalse(OfficialHTTPSOrigin.matches(try XCTUnwrap(URL(string: "https://api.example.test:8443/redirected")), expected: official))
        XCTAssertFalse(OfficialHTTPSOrigin.matches(try XCTUnwrap(URL(string: "http://api.example.test/v1/models")), expected: official))
        XCTAssertFalse(OfficialHTTPSOrigin.matches(try XCTUnwrap(URL(string: "https://attacker.example/v1/models")), expected: official))
    }
}

final class ForegroundRefreshPolicyRegressionTests: XCTestCase {
    func testInitialActivationDoesNotQueueDuplicateRefresh() {
        var policy = ForegroundRefreshPolicy()
        XCTAssertFalse(policy.shouldRefresh(on: .inactive))
        XCTAssertFalse(policy.shouldRefresh(on: .active))
        XCTAssertFalse(policy.finishInitialRefresh())
        XCTAssertFalse(policy.shouldRefresh(on: .active))
    }

    func testBackgroundThenInactiveThenActiveRefreshesOnce() {
        var policy = ForegroundRefreshPolicy()
        XCTAssertFalse(policy.shouldRefresh(on: .active))
        XCTAssertFalse(policy.finishInitialRefresh())

        XCTAssertFalse(policy.shouldRefresh(on: .background))
        XCTAssertFalse(policy.shouldRefresh(on: .inactive))
        XCTAssertTrue(policy.shouldRefresh(on: .active))
        XCTAssertFalse(policy.shouldRefresh(on: .active))
    }

    func testInactiveInterruptionAloneDoesNotRefresh() {
        var policy = ForegroundRefreshPolicy()
        XCTAssertFalse(policy.shouldRefresh(on: .active))
        XCTAssertFalse(policy.finishInitialRefresh())

        XCTAssertFalse(policy.shouldRefresh(on: .inactive))
        XCTAssertFalse(policy.shouldRefresh(on: .active))
    }

    func testBackgroundReturnDuringInitialRefreshQueuesOneRefreshAtCompletion() {
        var policy = ForegroundRefreshPolicy()
        XCTAssertFalse(policy.shouldRefresh(on: .active))
        XCTAssertFalse(policy.shouldRefresh(on: .background))
        XCTAssertFalse(policy.shouldRefresh(on: .active))

        XCTAssertTrue(policy.finishInitialRefresh())
        XCTAssertFalse(policy.shouldRefresh(on: .active))
    }

    func testInitialRefreshFinishingInBackgroundRefreshesOnNextActivation() {
        var policy = ForegroundRefreshPolicy()
        XCTAssertFalse(policy.shouldRefresh(on: .active))
        XCTAssertFalse(policy.shouldRefresh(on: .background))
        XCTAssertFalse(policy.finishInitialRefresh())

        XCTAssertTrue(policy.shouldRefresh(on: .active))
        XCTAssertFalse(policy.shouldRefresh(on: .active))
    }
}

final class UsageTrendSnapshotRegressionTests: XCTestCase {
    func testLegacyAccountDecodesWithoutTrendHistory() throws {
        let data = Data(#"{"name":"Legacy OpenRouter","baseURL":"https://openrouter.ai/api/v1","keychainKey":"legacy-key","monitoringEnabled":true}"#.utf8)

        let account = try JSONDecoder().decode(ProviderAccount.self, from: data)

        XCTAssertEqual(account.name, "Legacy OpenRouter")
        XCTAssertTrue(account.usageTrendSnapshots.isEmpty)
    }

    func testTrendHistoryKeepsLatest500ObservationsPerMetric() {
        var account = ProviderAccount(
            name: "OpenRouter",
            baseURL: "https://openrouter.ai/api/v1",
            keychainKey: "fixture-key",
            monitoringEnabled: true
        )
        let observations = (0...500).compactMap { index in
            UsageTrendSnapshot(
                capturedAt: Date(timeIntervalSince1970: TimeInterval(index)),
                metric: .openRouterDailyUsage,
                valueUSD: Double(index)
            )
        }

        account.appendUsageTrendSnapshots(observations)

        XCTAssertEqual(account.usageTrendSnapshots.count, 500)
        XCTAssertEqual(account.usageTrendSnapshots.first?.valueUSD, 1)
        XCTAssertEqual(account.usageTrendSnapshots.last?.valueUSD, 500)
    }

    func testDecodingOversizedTrendHistoryKeepsLatest500ObservationsPerMetric() throws {
        let observations = (0...500).compactMap { index in
            UsageTrendSnapshot(
                capturedAt: Date(timeIntervalSince1970: TimeInterval(index)),
                metric: .openRouterDailyUsage,
                valueUSD: Double(index)
            )
        }
        let storedAccount = ProviderAccount(
            name: "OpenRouter",
            baseURL: "https://openrouter.ai/api/v1",
            keychainKey: "fixture-key",
            monitoringEnabled: true,
            usageTrendSnapshots: observations
        )
        let data = try JSONEncoder().encode(storedAccount)

        let account = try JSONDecoder().decode(ProviderAccount.self, from: data)

        XCTAssertEqual(account.usageTrendSnapshots.count, 500)
        XCTAssertEqual(account.usageTrendSnapshots.first?.valueUSD, 1)
        XCTAssertEqual(account.usageTrendSnapshots.last?.valueUSD, 500)
    }

    func testTrendSnapshotRejectsNonFiniteValues() {
        XCTAssertNil(UsageTrendSnapshot(metric: .openRouterDailyUsage, valueUSD: .infinity))
    }
}

final class ProviderModelSearchRegressionTests: XCTestCase {
    func testSearchFindsModelByNameIDDescriptionAndPrice() {
        let model = ProviderModelRecord(
            id: "vendor/Example-Model:free",
            displayName: "Example Chat",
            description: "Fast reasoning model",
            isOfficiallyFree: true,
            pricingText: "输入 0 · 输出 0 USD/token"
        )

        XCTAssertTrue(model.matchesSearchTerm("example chat"))
        XCTAssertTrue(model.matchesSearchTerm("EXAMPLE-MODEL"))
        XCTAssertTrue(model.matchesSearchTerm("reasoning"))
        XCTAssertTrue(model.matchesSearchTerm("USD/token"))
        XCTAssertTrue(model.matchesSearchTerm("  "))
        XCTAssertFalse(model.matchesSearchTerm("nonexistent"))
    }
}

final class WalletStoreAccountEditingRegressionTests: XCTestCase {
    func testBlankAPIKeyPreservesKeyAndNonblankKeyReplacesItInPlace() async throws {
        let suiteName = "QuotaNookAccountEditingTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var storedKeyData: Data?
        let operations = KeychainStore.Operations(
            add: { attributes in
                storedKeyData = attributes[kSecValueData as String] as? Data
                return errSecSuccess
            },
            update: { _, attributes in
                guard storedKeyData != nil else { return errSecItemNotFound }
                storedKeyData = attributes[kSecValueData as String] as? Data
                return errSecSuccess
            },
            delete: { _ in errSecSuccess },
            read: { _, _ in errSecItemNotFound }
        )

        try await MainActor.run {
            let store = WalletStore(keychainOperations: operations, defaults: defaults)
            try store.addAccount(
                name: "OpenRouter",
                baseURL: "https://openrouter.ai/api/v1",
                apiKey: "original-fixture-key",
                providerID: "openrouter",
                monitoringEnabled: true
            )
            let account = try XCTUnwrap(store.accounts.first)
            let originalKeychainKey = account.keychainKey

            try store.updateAccount(
                account,
                name: "Personal OpenRouter",
                baseURL: account.baseURL,
                apiKey: "",
                providerID: "openrouter",
                monitoringEnabled: false,
                fireworksAccountID: nil
            )
            XCTAssertEqual(storedKeyData, Data("original-fixture-key".utf8))
            XCTAssertEqual(store.accounts.first?.name, "Personal OpenRouter")
            XCTAssertFalse(try XCTUnwrap(store.accounts.first).monitoringEnabled)

            let editedAccount = try XCTUnwrap(store.accounts.first)
            try store.updateAccount(
                editedAccount,
                name: editedAccount.name,
                baseURL: editedAccount.baseURL,
                apiKey: "replacement-fixture-key",
                providerID: "openrouter",
                monitoringEnabled: false,
                fireworksAccountID: nil
            )
            XCTAssertEqual(storedKeyData, Data("replacement-fixture-key".utf8))
            XCTAssertEqual(store.accounts.first?.keychainKey, originalKeychainKey)
        }
    }

    func testChangingProviderClearsOldProviderReadings() async throws {
        let suiteName = "QuotaNookAccountProviderChangeTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var keychainAddCalled = false
        var keychainDeleteCalled = false
        let operations = KeychainStore.Operations(
            add: { _ in keychainAddCalled = true; return errSecSuccess },
            update: { _, _ in errSecItemNotFound },
            delete: { _ in keychainDeleteCalled = true; return errSecSuccess },
            read: { _, _ in errSecItemNotFound }
        )

        try await MainActor.run {
            let store = WalletStore(keychainOperations: operations, defaults: defaults)
            try store.addAccount(
                name: "OpenRouter",
                baseURL: "https://openrouter.ai/api/v1",
                apiKey: "fixture-key",
                providerID: "openrouter",
                monitoringEnabled: true
            )
            let account = try XCTUnwrap(store.accounts.first)
            store.accounts[0].balanceSnapshots = [BalanceSnapshot(balances: [])]
            store.accounts[0].appendUsageTrendSnapshots([
                try XCTUnwrap(UsageTrendSnapshot(metric: .openRouterDailyUsage, valueUSD: 1))
            ])

            try store.updateAccount(
                account,
                name: "DeepSeek",
                baseURL: "https://api.deepseek.com",
                apiKey: "",
                providerID: "deepseek",
                monitoringEnabled: true,
                fireworksAccountID: nil
            )

            XCTAssertTrue(keychainAddCalled)
            XCTAssertTrue(keychainDeleteCalled, "Switching providers with a blank API Key must delete the previous Keychain entry.")
            XCTAssertFalse(store.isCurrentRefreshTarget(account))
            let staleWriteApplied = store.updateAccount(account, apiKey: "fixture-key") {
                $0.lastUpdated = Date()
            }
            XCTAssertFalse(staleWriteApplied, "A result fetched for the old provider must not update the edited account.")

            let updated = try XCTUnwrap(store.accounts.first)
            XCTAssertTrue(updated.balanceSnapshots.isEmpty)
            XCTAssertTrue(updated.usageTrendSnapshots.isEmpty)
            XCTAssertNil(updated.lastUpdated)
            XCTAssertNil(updated.openRouterMetrics)
        }
    }
}

private final class RedirectingURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var requests: [URLRequest] = []

    static var recordedRequests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }

    static func reset() {
        lock.lock()
        defer { lock.unlock() }
        requests = []
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.requests.append(request)
        Self.lock.unlock()

        guard let url = request.url,
              let response = HTTPURLResponse(
                url: url,
                statusCode: 302,
                httpVersion: "HTTP/1.1",
                headerFields: ["Location": "https://attacker.example/collect"]
              ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data())
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
