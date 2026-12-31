import Foundation
import Security
import SwiftUI
import XCTest
@testable import APIWallet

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
