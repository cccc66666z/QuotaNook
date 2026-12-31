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
            pricingText: AppLocalization.format("Input %@ · Output %@ USD/token", "0", "0")
        )

        XCTAssertTrue(model.matchesSearchTerm("example chat"))
        XCTAssertTrue(model.matchesSearchTerm("EXAMPLE-MODEL"))
        XCTAssertTrue(model.matchesSearchTerm("reasoning"))
        XCTAssertTrue(model.matchesSearchTerm("USD/token"))
        XCTAssertTrue(model.matchesSearchTerm("  "))
        XCTAssertFalse(model.matchesSearchTerm("nonexistent"))
    }

    func testSearchAcrossThousandSyntheticModelsPreservesCaseAndWhitespaceBehavior() {
        let catalogSize = 1_000
        let matchingIndex = 537
        let catalog = (0..<catalogSize).map { index in
            let isMatch = index == matchingIndex
            return ProviderModelRecord(
                id: isMatch ? "vendor/IdNeedle537:latest" : "vendor/synthetic-model-\(index)",
                displayName: isMatch ? "Synthetic NameNeedle 537" : "Synthetic Display \(index)",
                description: isMatch ? "Contains DescriptionNeedle 537" : "Synthetic description \(index)",
                isOfficiallyFree: false,
                pricingText: isMatch ? "Input $0.4 / Output $1.2 PriceNeedle 537" : "Input $\(index) / Output $\(index) USD/token"
            )
        }
        let expectedID = "vendor/IdNeedle537:latest"

        XCTAssertEqual(catalog.count, catalogSize)
        XCTAssertEqual(catalog.filter { $0.matchesSearchTerm("  nAmEnEeDlE  ") }.map(\.id), [expectedID])
        XCTAssertEqual(catalog.filter { $0.matchesSearchTerm("\t iDnEeDlE537 \n") }.map(\.id), [expectedID])
        XCTAssertEqual(catalog.filter { $0.matchesSearchTerm("  dEsCrIpTiOnNeEdLe  ") }.map(\.id), [expectedID])
        XCTAssertEqual(catalog.filter { $0.matchesSearchTerm(" pRiCeNeEdLe\t") }.map(\.id), [expectedID])
        XCTAssertEqual(catalog.filter { $0.matchesSearchTerm(" \n\t ") }.count, catalogSize)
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

final class OpenRouterEffectiveBudgetRegressionTests: XCTestCase {
    func testEffectiveBudgetRemainingTakesPrecedenceEvenWhenScopeIsMissing() {
        let metrics = makeMetrics(
            limitRemaining: 8,
            effectiveBudgetLimit: 20,
            effectiveBudgetRemaining: 3.25
        )

        XCTAssertTrue(metrics.hasEffectiveBudget)
        XCTAssertNil(metrics.effectiveBudgetScope)
        XCTAssertEqual(metrics.preferredRemainingAmount, 3.25)
    }

    func testWhitespaceOnlyScopeAloneIsTreatedAsMissing() {
        let metrics = makeMetrics(limitRemaining: 8, effectiveBudgetScope: " \t\n ")

        XCTAssertNil(metrics.normalizedEffectiveBudgetScope)
        XCTAssertFalse(metrics.hasEffectiveBudget)
        XCTAssertEqual(metrics.preferredRemainingAmount, 8)
    }

    func testWhitespaceOnlyScopeDoesNotEnableKeyFallbackWhenEffectiveBudgetExists() {
        let metrics = makeMetrics(
            limitRemaining: 8,
            effectiveBudgetScope: " \t ",
            effectiveBudgetLimit: 20
        )

        XCTAssertNil(metrics.normalizedEffectiveBudgetScope)
        XCTAssertTrue(metrics.hasEffectiveBudget)
        XCTAssertNil(metrics.preferredRemainingAmount)
    }

    func testKeyRemainingIsUsedWhenNoEffectiveBudgetWasReturned() {
        let metrics = makeMetrics(limitRemaining: 8)

        XCTAssertFalse(metrics.hasEffectiveBudget)
        XCTAssertEqual(metrics.preferredRemainingAmount, 8)
    }

    func testMissingEffectiveRemainingDoesNotFallBackToKeyRemaining() {
        let metrics = makeMetrics(
            limitRemaining: 8,
            effectiveBudgetScope: "account",
            effectiveBudgetLimit: 20
        )

        XCTAssertTrue(metrics.hasEffectiveBudget)
        XCTAssertNil(metrics.preferredRemainingAmount)
    }

    private func makeMetrics(
        limitRemaining: Double? = nil,
        effectiveBudgetScope: String? = nil,
        effectiveBudgetLimit: Double? = nil,
        effectiveBudgetRemaining: Double? = nil
    ) -> OpenRouterMetrics {
        OpenRouterMetrics(
            limit: 25,
            limitRemaining: limitRemaining,
            limitReset: "monthly",
            effectiveBudgetScope: effectiveBudgetScope,
            effectiveBudgetLimit: effectiveBudgetLimit,
            effectiveBudgetRemaining: effectiveBudgetRemaining,
            effectiveBudgetResetInterval: nil,
            usage: 0,
            usageDaily: 0,
            usageWeekly: 0,
            usageMonthly: 0,
            freeModelDailyUsed: nil,
            freeModelDailyLimit: nil
        )
    }
}

final class HomeBudgetScopeDisplayStateRegressionTests: XCTestCase {
    func testKeyLimitMapsToItsDedicatedDisplayState() {
        XCTAssertEqual(HomeBudgetScopeDisplayState(scope: "key_limit"), .keyLimit)
    }

    func testMissingAndWhitespaceScopesUseTheNotReturnedState() {
        XCTAssertEqual(HomeBudgetScopeDisplayState(scope: nil), .notReturned)
        XCTAssertEqual(HomeBudgetScopeDisplayState(scope: " \t\n "), .notReturned)
    }

    func testUnknownScopeIsHiddenInsteadOfExposingItsRawValue() {
        XCTAssertEqual(HomeBudgetScopeDisplayState(scope: "account"), .hidden)
    }

    func testKeyLimitCopyIsLocalizedInEnglishAndSimplifiedChinese() {
        XCTAssertEqual(
            AppLocalization.string("Budget applies to this API Key", language: "en"),
            "Budget applies to this API Key"
        )
        XCTAssertEqual(
            AppLocalization.string("Budget applies to this API Key", language: "zh-Hans"),
            "预算适用于此 API Key"
        )
    }
}

final class AccountDetailBudgetScopeDisplayStateRegressionTests: XCTestCase {
    func testKeyLimitMapsToItsDedicatedDisplayState() {
        XCTAssertEqual(AccountDetailBudgetScopeDisplayState(scope: "key_limit"), .keyLimit)
        XCTAssertEqual(AccountDetailBudgetScopeDisplayState(scope: " key_limit "), .keyLimit)
    }

    func testMissingAndWhitespaceScopesUseTheNotReturnedState() {
        XCTAssertEqual(AccountDetailBudgetScopeDisplayState(scope: nil), .notReturned)
        XCTAssertEqual(AccountDetailBudgetScopeDisplayState(scope: " \t\n "), .notReturned)
    }

    func testUnknownScopeIsHiddenInsteadOfExposingItsRawValue() {
        XCTAssertEqual(AccountDetailBudgetScopeDisplayState(scope: "account"), .hidden)
    }
}

final class AccountDetailBudgetResetPeriodDisplayRegressionTests: XCTestCase {
    func testBudgetTitlesAndScopeCopyAreLocalized() {
        XCTAssertEqual(AppLocalization.string("Effective budget limit", language: "en"), "Effective budget limit")
        XCTAssertEqual(AppLocalization.string("Effective budget limit", language: "zh-Hans"), "生效预算上限")
        XCTAssertEqual(AppLocalization.string("Limit for this Key", language: "en"), "Limit for this Key")
        XCTAssertEqual(AppLocalization.string("Limit for this Key", language: "zh-Hans"), "此 Key 限额上限")
        XCTAssertEqual(
            AppLocalization.string("Current effective budget scope: this API Key", language: "en"),
            "Current effective budget scope: this API Key"
        )
        XCTAssertEqual(
            AppLocalization.string("Current effective budget scope: this API Key", language: "zh-Hans"),
            "当前生效预算范围：此 API Key"
        )
    }

    func testKnownResetPeriodsIdentifyTheirOwnerAndIntervalInBothLanguages() {
        let intervals = ["daily", "weekly", "monthly"]
        for interval in intervals {
            let effectiveBudgetKey = AccountDetailBudgetResetPeriodDisplay.localizationKey(
                for: interval,
                hasEffectiveBudget: true
            )
            let keyLimitKey = AccountDetailBudgetResetPeriodDisplay.localizationKey(
                for: interval,
                hasEffectiveBudget: false
            )

            XCTAssertEqual(AppLocalization.string(effectiveBudgetKey, language: "en"), "Effective budget reset period: \(interval)")
            XCTAssertEqual(AppLocalization.string(keyLimitKey, language: "en"), "Key limit reset period: \(interval)")
            XCTAssertEqual(
                AccountDetailBudgetResetPeriodDisplay.localizationKey(for: interval.uppercased(), hasEffectiveBudget: true),
                effectiveBudgetKey
            )
        }

        XCTAssertEqual(
            AppLocalization.string(
                AccountDetailBudgetResetPeriodDisplay.localizationKey(for: "daily", hasEffectiveBudget: true),
                language: "zh-Hans"
            ),
            "生效预算重置周期：每日"
        )
        XCTAssertEqual(
            AppLocalization.string(
                AccountDetailBudgetResetPeriodDisplay.localizationKey(for: "weekly", hasEffectiveBudget: true),
                language: "zh-Hans"
            ),
            "生效预算重置周期：每周"
        )
        XCTAssertEqual(
            AppLocalization.string(
                AccountDetailBudgetResetPeriodDisplay.localizationKey(for: "monthly", hasEffectiveBudget: true),
                language: "zh-Hans"
            ),
            "生效预算重置周期：每月"
        )
        XCTAssertEqual(
            AppLocalization.string(
                AccountDetailBudgetResetPeriodDisplay.localizationKey(for: "daily", hasEffectiveBudget: false),
                language: "zh-Hans"
            ),
            "此 Key 限额重置周期：每日"
        )
        XCTAssertEqual(
            AppLocalization.string(
                AccountDetailBudgetResetPeriodDisplay.localizationKey(for: "weekly", hasEffectiveBudget: false),
                language: "zh-Hans"
            ),
            "此 Key 限额重置周期：每周"
        )
        XCTAssertEqual(
            AppLocalization.string(
                AccountDetailBudgetResetPeriodDisplay.localizationKey(for: "monthly", hasEffectiveBudget: false),
                language: "zh-Hans"
            ),
            "此 Key 限额重置周期：每月"
        )
    }

    func testUnknownAndMissingResetPeriodsKeepTheirOwnerClear() {
        let effectiveBudgetCycleKey = AccountDetailBudgetResetPeriodDisplay.localizationKey(
            for: "biweekly",
            hasEffectiveBudget: true
        )
        let keyLimitCycleKey = AccountDetailBudgetResetPeriodDisplay.localizationKey(
            for: "biweekly",
            hasEffectiveBudget: false
        )
        XCTAssertEqual(
            AppLocalization.format(effectiveBudgetCycleKey, language: "en", arguments: ["biweekly"]),
            "Effective budget cycle: biweekly"
        )
        XCTAssertEqual(
            AppLocalization.format(effectiveBudgetCycleKey, language: "zh-Hans", arguments: ["biweekly"]),
            "生效预算周期：biweekly"
        )
        XCTAssertEqual(
            AppLocalization.format(keyLimitCycleKey, language: "en", arguments: ["biweekly"]),
            "Key limit cycle: biweekly"
        )
        XCTAssertEqual(
            AppLocalization.format(keyLimitCycleKey, language: "zh-Hans", arguments: ["biweekly"]),
            "此 Key 限额周期：biweekly"
        )
        XCTAssertEqual(
            AppLocalization.string(
                AccountDetailBudgetResetPeriodDisplay.localizationKey(for: nil, hasEffectiveBudget: true),
                language: "en"
            ),
            "Effective budget reset period not provided"
        )
        XCTAssertEqual(
            AppLocalization.string(
                AccountDetailBudgetResetPeriodDisplay.localizationKey(for: nil, hasEffectiveBudget: true),
                language: "zh-Hans"
            ),
            "未提供生效预算重置周期"
        )
        XCTAssertEqual(
            AppLocalization.string(
                AccountDetailBudgetResetPeriodDisplay.localizationKey(for: nil, hasEffectiveBudget: false),
                language: "en"
            ),
            "Key limit reset period not provided"
        )
        XCTAssertEqual(
            AppLocalization.string(
                AccountDetailBudgetResetPeriodDisplay.localizationKey(for: nil, hasEffectiveBudget: false),
                language: "zh-Hans"
            ),
            "未提供此 Key 限额重置周期"
        )
    }
}

final class AppLocalizationRegressionTests: XCTestCase {
    func testEnglishAndSimplifiedChineseResourcesResolve() {
        XCTAssertEqual(AppLocalization.string("Overview", language: "en"), "Overview")
        XCTAssertEqual(AppLocalization.string("Overview", language: "zh-Hans"), "总览")
        XCTAssertEqual(AppLocalization.string("Add API account", language: "zh-Hans"), "添加 API 账户")
    }

    func testProviderJSONFieldNamesFallBackUntranslated() {
        XCTAssertEqual(AppLocalization.string("balance", language: "zh-Hans"), "balance")
        XCTAssertEqual(AppLocalization.string("chargeBalance", language: "zh-Hans"), "chargeBalance")
        XCTAssertEqual(AppLocalization.string("totalBalance", language: "zh-Hans"), "totalBalance")
    }

    func testDynamicFormattingPreservesArgumentsInBothLanguages() {
        XCTAssertEqual(
            AppLocalization.format("Live accounts refreshed: %@", language: "en", arguments: ["2"]),
            "Live accounts refreshed: 2"
        )
        XCTAssertEqual(
            AppLocalization.format("Live accounts refreshed: %@", language: "zh-Hans", arguments: ["2"]),
            "已刷新实时账户：2 个"
        )
        XCTAssertEqual(
            AppLocalization.format("Showing %@ of %@", language: "zh-Hans", arguments: ["2", "9"]),
            "显示 2 / 9 个"
        )
    }

    func testRefreshSummaryPunctuationIsLocalized() {
        let englishSummary = AppLocalization.format("Live accounts refreshed: %@", language: "en", arguments: ["2"])
            + AppLocalization.string("Refresh summary period", language: "en")
        XCTAssertEqual(englishSummary, "Live accounts refreshed: 2.")
        XCTAssertEqual(AppLocalization.string("Refresh summary separator", language: "en"), "; ")

        let simplifiedChineseSummary = AppLocalization.format("Live accounts refreshed: %@", language: "zh-Hans", arguments: ["2"])
            + AppLocalization.string("Refresh summary period", language: "zh-Hans")
        XCTAssertEqual(simplifiedChineseSummary, "已刷新实时账户：2 个。")
        XCTAssertEqual(AppLocalization.string("Refresh summary separator", language: "zh-Hans"), "；")
    }

    func testTabsKeepStableIdentifiersAndLocalizeTitles() {
        XCTAssertEqual(AppTab.allCases.map(\.rawValue), ["home", "accounts", "settings"])
        XCTAssertEqual(AppLocalization.string(AppTab.home.titleKey, language: "zh-Hans"), "总览")
        XCTAssertEqual(AppLocalization.string(AppTab.accounts.titleKey, language: "en"), "Accounts")
    }

    func testUTCDayFormattingUsesRequestedLocale() {
        let date = Date(timeIntervalSince1970: 1_704_067_200)
        let english = WalletDateFormat.utcDay(date, locale: Locale(identifier: "en"))
        let simplifiedChinese = WalletDateFormat.utcDay(date, locale: Locale(identifier: "zh-Hans"))

        XCTAssertTrue(english.contains("UTC"))
        XCTAssertTrue(simplifiedChinese.contains("UTC"))
        XCTAssertFalse(english.contains("年"))
        XCTAssertTrue(simplifiedChinese.contains("年"))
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
