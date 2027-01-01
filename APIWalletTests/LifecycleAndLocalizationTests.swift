import Foundation
import Security
import SwiftUI
import XCTest
@testable import APIWallet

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
        XCTAssertEqual(AppTab.allCases.map(\.rawValue), ["home", "accounts", "plans", "settings"])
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
