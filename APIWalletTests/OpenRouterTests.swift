import Foundation
import Security
import SwiftUI
import XCTest
@testable import APIWallet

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
