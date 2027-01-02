import SwiftUI

struct SiliconFlowAccountSummary: View {
    let metrics: SiliconFlowMetrics

    private func rawValue(_ value: Double?) -> String {
        guard let value else { return "Not returned by the official API" }
        return value.formatted(.number.precision(.fractionLength(0...6)))
    }

    private func fieldRow(_ name: String, value: Double?) -> some View {
        HStack {
            Text(name).font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundStyle(WalletColors.muted)
            Spacer()
            Text(rawValue(value)).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(WalletColors.primaryText)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("totalBalance").font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(WalletColors.muted)
                    Text(rawValue(metrics.totalBalance)).font(.system(size: 27, weight: .bold, design: .rounded)).foregroundStyle(WalletColors.primaryText)
                }
                Spacer()
                Text("Unit not specified")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(WalletColors.accent)
                    .padding(.horizontal, 9).padding(.vertical, 6).background(WalletColors.panelLight, in: Capsule())
            }
            Divider().overlay(WalletColors.stroke)
            fieldRow("balance", value: metrics.balance)
            fieldRow("chargeBalance", value: metrics.chargeBalance)
            Text("Field names remain exactly as in the official JSON. The official Schema does not specify the currency or unit for these three values, so no currency symbol is added and they are excluded from USD/CAD/CNY totals.")
                .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                .fixedSize(horizontal: false, vertical: true)
            Text(AppLocalization.format("Data updated: %@", WalletDateFormat.localDateTime(metrics.fetchedAt)))
                .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
        }
    }
}

struct TogetherUsageSummary: View {
    @Environment(\.fx) private var fx
    let metrics: TogetherUsageMetrics

    private var formattedTotal: String {
        fx.money(Decimal(metrics.totalCostUSD), "USD")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Organization usage cost this month").font(.system(size: 11, weight: .medium)).foregroundStyle(WalletColors.muted)
                    Text(formattedTotal).font(.system(size: 27, weight: .bold, design: .rounded)).foregroundStyle(WalletColors.primaryText)
                }
                Spacer()
                Text("Beta")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(WalletColors.warning)
                    .padding(.horizontal, 9).padding(.vertical, 6).background(WalletColors.panelLight, in: Capsule())
            }
            HStack(spacing: 7) {
                Image(systemName: "building.2.fill").foregroundStyle(WalletColors.accent)
                Text("Organization-level · not usage specific to the current key/project").foregroundStyle(WalletColors.muted)
            }
            .font(.system(size: 11, weight: .medium))
            Divider().overlay(WalletColors.stroke)
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Billing period").font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                    Text(metrics.billingPeriod).font(.system(size: 13, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("Usage line items").font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                    Text("\(metrics.lineItemCount)").font(.system(size: 13, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                }
            }
            Text("The official cost field is totaled by UTC-day window; the Beta feature is enabled per organization, and current-month data may be delayed by up to about 1 hour. This is total usage cost, not an account balance or a payable bill after credits.")
                .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                .fixedSize(horizontal: false, vertical: true)
            Text(AppLocalization.format("Data updated: %@", WalletDateFormat.localDateTime(metrics.fetchedAt)))
                .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
        }
    }
}

struct FireworksUsageSummary: View {
    @Environment(\.fx) private var fx
    let metrics: FireworksUsageMetrics

    private func formattedDay(_ date: Date) -> String {
        WalletDateFormat.utcDay(date)
    }

    private func formattedTimestampUTC(_ date: Date) -> String {
        WalletDateFormat.utcDateTime(date)
    }

    private func formattedAmount(_ cost: FireworksDailyCost) -> String {
        "\(cost.currencyCode) \(cost.amount.formatted(.number.precision(.fractionLength(0...9))))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Costs for the past 30 UTC days").font(.system(size: 11, weight: .medium)).foregroundStyle(WalletColors.muted)
                    Text(AppLocalization.string(metrics.dailyCosts.isEmpty ? "No cost records" : fx.fireworks(metrics)))
                        .font(.system(size: 23, weight: .bold, design: .rounded)).foregroundStyle(WalletColors.primaryText)
                        .lineLimit(2).minimumScaleFactor(0.75)
                }
                Spacer(minLength: 8)
                Text("SELF")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(WalletColors.accent)
                    .padding(.horizontal, 9).padding(.vertical, 6).background(WalletColors.panelLight, in: Capsule())
            }
            Text("Current authenticated-subject costs; not the cost of a single API key or the entire organization. Costs are excluded from balance totals.")
                .font(.system(size: 11, weight: .medium)).foregroundStyle(WalletColors.muted)
                .fixedSize(horizontal: false, vertical: true)
            Divider().overlay(WalletColors.stroke)
            if metrics.dailyCosts.isEmpty {
                Text("No cost details were returned for the selected UTC date range.")
                    .font(.system(size: 12)).foregroundStyle(WalletColors.muted)
            } else {
                ForEach(metrics.dailyCosts.reversed()) { cost in
                    HStack {
                        Text(formattedDay(cost.day)).font(.system(size: 11, weight: .medium)).foregroundStyle(WalletColors.muted)
                        Spacer()
                        Text(formattedAmount(cost)).font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(WalletColors.primaryText)
                    }
                }
            }
            if metrics.attributionCompleteness?.uppercased() == "INCOMPLETE" {
                Label("Fireworks marked the historical attribution in this report as potentially incomplete.", systemImage: "exclamationmark.circle")
                    .font(.system(size: 10)).foregroundStyle(WalletColors.warning)
            }
            Text(AppLocalization.format(
                "Query range: %@ to %@; the current UTC day may contain partial data, and cost totals may also be delayed. Updated: %@.",
                formattedDay(metrics.startTime),
                formattedTimestampUTC(metrics.endTime),
                WalletDateFormat.localDateTime(metrics.fetchedAt)
            ))
                .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct OpenRouterUsageSummary: View {
    @Environment(\.fx) private var fx
    let metrics: OpenRouterMetrics

    private var hasEffectiveBudget: Bool { metrics.hasEffectiveBudget }

    private var remainingTitle: String {
        hasEffectiveBudget ? "Remaining current effective budget" : "Remaining limit for this key"
    }

    private var remainingText: String {
        guard let remaining = metrics.preferredRemainingAmount else { return hasEffectiveBudget ? "—" : "No limit set for this key" }
        return money(remaining)
    }

    private var resetPeriodText: String {
        let interval = hasEffectiveBudget ? metrics.effectiveBudgetResetInterval : metrics.limitReset
        let key = AccountDetailBudgetResetPeriodDisplay.localizationKey(
            for: interval,
            hasEffectiveBudget: hasEffectiveBudget
        )
        if key.contains("%@"), let interval {
            return AppLocalization.format(key, interval)
        }
        return AppLocalization.string(key)
    }

    private func money(_ value: Double?) -> String {
        guard let value else { return "—" }
        return fx.money(Decimal(value), "USD")
    }

    private func usageCell(_ title: String, value: Double?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(AppLocalization.string(title)).font(.system(size: 10, weight: .medium)).foregroundStyle(WalletColors.muted)
            Text(money(value)).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(WalletColors.primaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(AppLocalization.string(remainingTitle)).font(.system(size: 11, weight: .medium)).foregroundStyle(WalletColors.muted)
                    Text(AppLocalization.string(remainingText)).font(.system(size: 27, weight: .bold, design: .rounded)).foregroundStyle(WalletColors.primaryText)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 5) {
                    Text(AppLocalization.string(hasEffectiveBudget ? "Effective budget limit" : "Limit for this Key")).font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                    Text(AppLocalization.string(hasEffectiveBudget
                         ? (metrics.effectiveBudgetLimit.map { money($0) } ?? "Not returned by the official API")
                         : (metrics.limit.map { money($0) } ?? "No limit set for this key")))
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(WalletColors.accent)
                    Text(resetPeriodText)
                        .font(.system(size: 9)).foregroundStyle(WalletColors.muted)
                    if hasEffectiveBudget {
                        switch AccountDetailBudgetScopeDisplayState(scope: metrics.effectiveBudgetScope) {
                        case .keyLimit:
                            Text(AppLocalization.string("Current effective budget scope: this API Key"))
                                .font(.system(size: 9)).foregroundStyle(WalletColors.muted)
                                .multilineTextAlignment(.trailing)
                                .fixedSize(horizontal: false, vertical: true)
                        case .notReturned:
                            Text(AppLocalization.string("Official scope not returned"))
                                .font(.system(size: 9)).foregroundStyle(WalletColors.muted)
                                .multilineTextAlignment(.trailing)
                                .fixedSize(horizontal: false, vertical: true)
                        case .hidden:
                            EmptyView()
                        }
                    }
                }
            }
            Divider().overlay(WalletColors.stroke)
            HStack(spacing: 8) {
                usageCell("Today · UTC", value: metrics.usageDaily)
                usageCell("This week · UTC", value: metrics.usageWeekly)
                usageCell("This month · UTC", value: metrics.usageMonthly)
            }
            if let used = metrics.freeModelDailyUsed, let limit = metrics.freeModelDailyLimit {
                Label(AppLocalization.format("Free-model requests: %@ / %@ (today UTC)", String(used), String(limit)), systemImage: "sparkles")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(WalletColors.accent)
            }
            Text(AppLocalization.format(
                "When effective budget data is returned, the remaining amount uses OpenRouter's official effective_budget.remaining_usd first; if missing, “—” is shown rather than falling back to this key's remaining amount. If effective budget data is not returned, the key's remaining amount is shown; blank or missing scope is treated as not provided. Budgets/limits are not account balances; usage is counted for this key only. Data updated: %@.",
                WalletDateFormat.localDateTime(metrics.fetchedAt)
            ))
                .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
