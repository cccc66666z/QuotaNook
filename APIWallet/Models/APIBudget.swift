import Foundation

struct APIBudget: Codable, Equatable {
    var limit: Decimal
    var currency: String
    var useProvider: Bool
    var entered: Decimal
    var period: String

    static func month(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return String(format: "%04d-%02d", calendar.component(.year, from: date),
                      calendar.component(.month, from: date))
    }

    func spent(for account: ProviderAccount, now: Date) -> Decimal? {
        let current = Self.month(now)
        guard useProvider else { return current == period ? entered : nil }
        guard currency == "USD", account.lastSyncError == nil, account.canRefreshLiveData else { return nil }
        if account.isOpenRouterAccount, let metrics = account.openRouterMetrics,
           Self.month(metrics.fetchedAt) == current, let usage = metrics.usageMonthly, usage.isFinite {
            return Decimal(usage)
        }
        if account.isTogetherAIAccount, let metrics = account.togetherUsageMetrics,
           metrics.billingPeriod == current, metrics.totalCostUSD.isFinite {
            return Decimal(metrics.totalCostUSD)
        }
        return nil
    }

    func usageLabel(_ amount: Decimal, locale: Locale = .current) -> String {
        fraction(amount).formatted(.percent.precision(.fractionLength(0...1)).rounded(rule: .down).locale(locale))
    }

    func fraction(_ amount: Decimal) -> Double {
        guard limit > 0 else { return 0 }
        return min(1, max(0, NSDecimalNumber(decimal: amount / limit).doubleValue))
    }
}

extension ProviderAccount {
    func hasBudgetWarning(at date: Date) -> Bool {
        guard let budget, let used = budget.spent(for: self, now: date) else { return false }
        return used >= budget.limit * 0.8
    }
}
