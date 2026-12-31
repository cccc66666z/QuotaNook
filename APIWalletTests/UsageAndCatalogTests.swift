import Foundation
import Security
import SwiftUI
import XCTest
@testable import APIWallet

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
