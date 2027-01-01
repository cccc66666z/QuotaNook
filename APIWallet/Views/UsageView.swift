import SwiftUI
import Charts
import UIKit

private struct BalanceHistoryPoint: Identifiable {
    let id: UUID
    let date: Date
    let amount: Double
}

private struct BalanceOutlook: View {
    let account: ProviderAccount
    @AppStorage("apiwallet.forecastDays") private var warningDays = 3

    var body: some View {
        WalletCard {
            VStack(alignment: .leading, spacing: 14) {
                Label("Balance outlook", systemImage: "chart.line.downtrend.xyaxis")
                    .font(.headline).foregroundStyle(WalletColors.accent)
                ForEach(account.balanceInfos) { balance in
                    let forecast = account.forecast(for: balance)
                    let warning = forecast.warns(within: warningDays)
                    Divider()
                    HStack {
                        Text(balance.currency.uppercased()).font(.headline)
                        Spacer()
                        if warning {
                            Label("Running low", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(WalletColors.warning).font(.subheadline.bold())
                        }
                    }
                    switch forecast {
                    case .estimate(let drop, let days):
                        Text(AppLocalization.format("About %@ days left", days.formatted(.number.precision(.fractionLength(1)))))
                            .font(.system(.title2, design: .rounded, weight: .bold))
                            .foregroundStyle(warning ? WalletColors.warning : WalletColors.primaryText)
                        Text(AppLocalization.format("Average daily decline: %@", drop.formatted(.number.precision(.fractionLength(2...6)))))
                            .font(.subheadline)
                    case .depleted: Text("Balance exhausted")
                    case .stale: Text("Refresh to update this estimate.")
                    case .insufficient: Text("Needs 3 readings spanning 24 hours since the last increase.")
                    case .flat: Text("No net decline observed.")
                    }
                }
                Text("Based on up to 7 days of balance changes at the last successful read. Actual usage may vary.")
                    .font(.footnote).foregroundStyle(WalletColors.muted)
            }
        }
    }
}

struct UsageView: View {
    @EnvironmentObject private var store: WalletStore
    private let pinnedAccountID: UUID?
    @State private var selectedAccountID: UUID? = nil
    @State private var selectedCurrency: String?

    init(pinnedAccountID: UUID? = nil) {
        self.pinnedAccountID = pinnedAccountID
    }

    private var selectedAccount: ProviderAccount? {
        if let pinnedAccountID {
            return store.accounts.first(where: { $0.id == pinnedAccountID })
        }
        if let selectedAccountID, let match = store.accounts.first(where: { $0.id == selectedAccountID }) { return match }
        return store.accounts.first
    }

    private var availableCurrencies: [String] {
        guard let selectedAccount else { return [] }
        let values = selectedAccount.balanceInfos.map(\.currency)
            + selectedAccount.balanceSnapshots.flatMap(\.balances).map(\.currency)
        return Array(Set(values.map { $0.uppercased() })).sorted { left, right in
            let priority = ["CNY": 0, "USD": 1, "CAD": 2]
            let leftPriority = priority[left] ?? 10
            let rightPriority = priority[right] ?? 10
            return leftPriority == rightPriority ? left < right : leftPriority < rightPriority
        }
    }

    private var currency: String {
        if let selectedCurrency, availableCurrencies.contains(selectedCurrency) { return selectedCurrency }
        return selectedAccount?.primaryBalance?.currency.uppercased() ?? availableCurrencies.first ?? "CNY"
    }

    private var history: [BalanceHistoryPoint] {
        guard let selectedAccount else { return [] }
        return selectedAccount.balanceSnapshots.compactMap { snapshot in
            guard let info = snapshot.balances.first(where: { $0.currency.caseInsensitiveCompare(currency) == .orderedSame }) else { return nil }
            return BalanceHistoryPoint(id: snapshot.id, date: snapshot.capturedAt, amount: info.totalBalance)
        }
        .sorted { $0.date < $1.date }
    }

    private var amountSymbol: String {
        switch currency.uppercased() {
        case "CNY": return "¥"
        case "USD": return "$"
        default: return "\(currency) "
        }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                if pinnedAccountID == nil {
                    pageTitle("Usage and Balances")
                    CrossProviderUsageTrends(accounts: store.accounts)
                } else if let account = selectedAccount {
                    HomeAccountCard(
                        account: account,
                        hasKey: store.keyExists(for: account),
                        onCopy: {},
                        onEdit: {},
                        onDelete: {},
                        showsActions: false
                    )
                }
                if pinnedAccountID != nil, let account = selectedAccount {
                    if account.canRefreshLiveData {
                        HStack {
                            if let date = account.lastUpdated {
                                VStack(alignment: .leading) {
                                    Text("Last successful read").foregroundStyle(WalletColors.muted)
                                    Text(date.formatted(date: .abbreviated, time: .shortened))
                                }.font(.caption)
                            }
                            Spacer()
                            Button {
                                Task { _ = await store.refreshBalances(scope: .account(account.id)) }
                            } label: {
                                Label("Refresh", systemImage: "arrow.clockwise")
                            }
                            .buttonStyle(.bordered).disabled(store.isRefreshing)
                        }
                    }
                    BudgetView(account: account)
                    if account.isDeepSeekAccount && account.canRefreshLiveData && !account.balanceInfos.isEmpty {
                        BalanceOutlook(account: account)
                    }
                    if account.isFireworksAccount {
                        FireworksTrendCard(account: account)
                    } else if account.isOpenRouterAccount {
                        SnapshotUsageTrendCard(account: account, metric: .openRouterDailyUsage)
                    } else if account.isTogetherAIAccount {
                        SnapshotUsageTrendCard(account: account, metric: .togetherMonthToDate)
                    }
                }
                Text(AppLocalization.string(selectedAccount?.isFireworksAccount == true
                     ? "Fireworks SELF costs for the past 30 days, totaled by UTC day. They belong to the current authenticated subject, not an individual key or organization balance; data may be delayed."
                     : selectedAccount?.isOpenRouterAccount == true
                     ? "Shows the current key's remaining limit and daily/weekly/monthly UTC usage, not the account balance."
                     : selectedAccount?.isSiliconFlowAccount == true
                        ? "Preserves SiliconFlow's official raw fields; the public Schema does not specify units, so no currency symbol is added and the values are excluded from balance totals."
                     : selectedAccount?.isDeepSeekAccount == true
                            ? "Balance snapshots reflect changes only, not billed spend; top-ups or grants can also affect the difference."
                     : selectedAccount?.isTogetherAIAccount == true
                                ? "Beta organization-level USD usage for the month, not an individual-key or project bill; data may be delayed and is separate from balances."
                                : "This provider has no official usage API integration yet; the API key is stored only locally."))
                    .font(.footnote).foregroundStyle(WalletColors.muted)
                    .fixedSize(horizontal: false, vertical: true).lineSpacing(2)
                if pinnedAccountID == nil && store.accounts.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(store.accounts) { account in
                                Button { selectedAccountID = account.id } label: {
                                    Text(account.name)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle((selectedAccount?.id ?? store.accounts.first?.id) == account.id ? WalletColors.background : WalletColors.muted)
                                        .padding(.horizontal, 13).padding(.vertical, 9)
                                        .background((selectedAccount?.id ?? store.accounts.first?.id) == account.id ? WalletColors.accent : WalletColors.panelLight, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                if selectedAccount?.isDeepSeekAccount == true, availableCurrencies.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(availableCurrencies, id: \.self) { code in
                                Button { selectedCurrency = code } label: {
                                    Text(code)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(currency == code ? WalletColors.background : WalletColors.muted)
                                        .padding(.horizontal, 12).padding(.vertical, 8)
                                        .background(currency == code ? WalletColors.accent : WalletColors.panelLight, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                SectionHeading(
                    title: selectedAccount?.isFireworksAccount == true ? "Fireworks SELF daily costs" : selectedAccount?.isOpenRouterAccount == true ? "Official OpenRouter usage" : selectedAccount?.isSiliconFlowAccount == true ? "SiliconFlow account fields" : selectedAccount?.isTogetherAIAccount == true ? "Together organization-level usage" : selectedAccount?.isDeepSeekAccount == true ? "DeepSeek balance trend" : "Live data",
                    trailing: selectedAccount?.isFireworksAccount == true ? "SELF · By API currency" : selectedAccount?.isTogetherAIAccount == true ? "USD · Beta" : selectedAccount?.isOpenRouterAccount == true ? "USD" : selectedAccount?.isSiliconFlowAccount == true ? "Unit not specified" : selectedAccount?.isDeepSeekAccount == true ? "\(currency)" : "Not integrated yet",
                    trailingIsLocalized: selectedAccount?.isDeepSeekAccount != true
                )
                WalletCard {
                    if selectedAccount?.isFireworksAccount == true {
                        if let metrics = selectedAccount?.fireworksUsageMetrics {
                            FireworksUsageSummary(metrics: metrics)
                        } else {
                            VStack(alignment: .leading, spacing: 10) {
                                Image(systemName: "chart.xyaxis.line").font(.system(size: 26)).foregroundStyle(WalletColors.accent)
                                Text("No Fireworks SELF cost data yet").font(.system(size: 15, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                                Text("After entering the Account ID and API key, manually refresh from the overview; only the current authenticated subject's daily costs will be read.")
                                    .font(.system(size: 12)).foregroundStyle(WalletColors.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, minHeight: 170, alignment: .leading)
                        }
                    } else if selectedAccount?.isOpenRouterAccount == true {
                        if let metrics = selectedAccount?.openRouterMetrics {
                            OpenRouterUsageSummary(metrics: metrics)
                        } else {
                            VStack(alignment: .leading, spacing: 10) {
                                Image(systemName: "chart.xyaxis.line").font(.system(size: 26)).foregroundStyle(WalletColors.accent)
                                Text("No official usage data yet").font(.system(size: 15, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                                Text("After adding an OpenRouter API key, manually refresh from the overview to read this key's limit and usage.")
                                    .font(.system(size: 12)).foregroundStyle(WalletColors.muted)
                            }
                            .frame(maxWidth: .infinity, minHeight: 170, alignment: .leading)
                        }
                    } else if selectedAccount?.isSiliconFlowAccount == true {
                        if let metrics = selectedAccount?.siliconFlowMetrics {
                            SiliconFlowAccountSummary(metrics: metrics)
                        } else {
                            VStack(alignment: .leading, spacing: 10) {
                                Image(systemName: "chart.xyaxis.line").font(.system(size: 26)).foregroundStyle(WalletColors.accent)
                                Text("No official account fields yet").font(.system(size: 15, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                                Text("After adding a SiliconFlow API key, manually refresh from the overview to read them. Field units are not specified in the public Schema.")
                                    .font(.system(size: 12)).foregroundStyle(WalletColors.muted)
                            }
                            .frame(maxWidth: .infinity, minHeight: 170, alignment: .leading)
                        }
                    } else if selectedAccount?.isTogetherAIAccount == true {
                        if let metrics = selectedAccount?.togetherUsageMetrics {
                            TogetherUsageSummary(metrics: metrics)
                        } else {
                            VStack(alignment: .leading, spacing: 10) {
                                Image(systemName: "building.2.crop.circle").font(.system(size: 26)).foregroundStyle(WalletColors.warning)
                                Text("No organization-level usage data yet").font(.system(size: 15, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                                Text("First explicitly enable live data on the Add Account page, then manually refresh from the home page. This Beta API must be enabled by Together for the organization; when unavailable, it typically returns 404.")
                                    .font(.system(size: 12)).foregroundStyle(WalletColors.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, minHeight: 170, alignment: .leading)
                        }
                    } else if selectedAccount?.isDeepSeekAccount != true {
                        VStack(alignment: .leading, spacing: 10) {
                            Image(systemName: "lock.shield").font(.system(size: 26)).foregroundStyle(WalletColors.accent)
                            Text(AppLocalization.string(selectedAccount == nil ? "No provider" : "Official data not integrated yet"))
                                .font(.system(size: 15, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                            Text("This account is currently stored only as a local Keychain entry; custom endpoints will not be called.")
                                .font(.system(size: 12)).foregroundStyle(WalletColors.muted)
                        }
                        .frame(maxWidth: .infinity, minHeight: 170, alignment: .leading)
                    } else if history.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Image(systemName: "chart.xyaxis.line").font(.system(size: 26)).foregroundStyle(WalletColors.accent)
                            Text(AppLocalization.string(selectedAccount == nil ? "No account" : "No balance snapshots yet"))
                                .font(.system(size: 15, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                            Text("After adding a DeepSeek API key, manually refresh from the overview to create the first record.")
                                .font(.system(size: 12)).foregroundStyle(WalletColors.muted)
                        }
                        .frame(maxWidth: .infinity, minHeight: 170, alignment: .leading)
                    } else {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(history.last.map { amountSymbol + $0.amount.formatted(.number.precision(.fractionLength(2))) } ?? "—")
                                    .font(.system(size: 25, weight: .bold, design: .rounded)).foregroundStyle(WalletColors.primaryText)
                                Spacer()
                                Text(AppLocalization.format("Snapshots: %@", String(history.count))).font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            }
                            Chart(history) { point in
                                LineMark(x: .value("Time", point.date), y: .value("Balance", point.amount))
                                    .interpolationMethod(.catmullRom)
                                    .foregroundStyle(WalletColors.accent)
                                PointMark(x: .value("Time", point.date), y: .value("Balance", point.amount))
                                    .foregroundStyle(WalletColors.accent)
                            }
                            .chartYScale(domain: .automatic(includesZero: false))
                            .chartXAxis {
                                AxisMarks(values: .automatic) { _ in
                                    AxisGridLine().foregroundStyle(WalletColors.stroke.opacity(0.6))
                                    AxisValueLabel(format: .dateTime.month(.twoDigits).day().locale(.autoupdatingCurrent))
                                        .foregroundStyle(WalletColors.muted)
                                }
                            }
                            .chartYAxis {
                                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                                    AxisGridLine().foregroundStyle(WalletColors.stroke.opacity(0.6))
                                    AxisValueLabel().foregroundStyle(WalletColors.muted)
                                }
                            }
                            .frame(height: 190)
                        }
                    }
                }
                if selectedAccount?.isDeepSeekAccount == true {
                    SectionHeading(title: "Recent snapshots", trailing: "Up to 10 shown")
                    if history.isEmpty {
                        WalletCard {
                            Text("After refresh, each snapshot and its balance difference from the previous record will be shown.")
                                .font(.system(size: 12)).foregroundStyle(WalletColors.muted)
                        }
                    } else {
                        WalletCard {
                            VStack(spacing: 0) {
                                ForEach(Array(history.suffix(10).reversed()), id: \.id) { point in
                                    let index = history.firstIndex(where: { $0.id == point.id }) ?? 0
                                    let delta = index > 0 ? point.amount - history[index - 1].amount : nil
                                    HStack(spacing: 12) {
                                        Image(systemName: "clock.arrow.circlepath").foregroundStyle(WalletColors.accent)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(WalletDateFormat.localDateTime(point.date))
                                                .font(.system(size: 12, weight: .medium)).foregroundStyle(WalletColors.primaryText)
                                            Text("Balance snapshot").font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                                        }
                                        Spacer()
                                        VStack(alignment: .trailing, spacing: 3) {
                                            Text("\(amountSymbol)\(point.amount, specifier: "%.2f")")
                                                .font(.system(size: 13, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                                            if let delta {
                                                Text("\(delta >= 0 ? "+" : "")\(amountSymbol)\(delta, specifier: "%.2f")")
                                                    .font(.system(size: 10, weight: .medium))
                                                    .foregroundStyle(delta < 0 ? WalletColors.warning : WalletColors.mint)
                                            } else {
                                                Text("First record").font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                                            }
                                        }
                                    }
                                    .padding(.vertical, 11)
                                    if point.id != history.suffix(10).first?.id { Divider().overlay(WalletColors.stroke) }
                                }
                            }
                        }
                    }
                    WalletCard {
                        Label("The difference is only an estimate of balance change, not actual spend. Top-ups, grants, or expirations can change the balance.", systemImage: "info.circle")
                            .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 18)
            }
            .padding(.horizontal, 22).padding(.top, 22).padding(.bottom, 72)
        }
    }
}
