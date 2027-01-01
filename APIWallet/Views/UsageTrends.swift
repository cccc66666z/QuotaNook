import SwiftUI
import Charts

struct CrossProviderUsageTrends: View {
    let accounts: [ProviderAccount]

    private var trendAccounts: [ProviderAccount] {
        accounts.filter { $0.isOpenRouterAccount || $0.isTogetherAIAccount || $0.isFireworksAccount }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            SectionHeading(title: "Cross-provider usage trends", trailing: "Separate original metrics")
            if trendAccounts.isEmpty {
                WalletCard {
                    Text("No accounts with supported usage trends yet. OpenRouter, Together AI, and Fireworks data will appear after a successful refresh.")
                        .font(.system(size: 12)).foregroundStyle(WalletColors.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                ForEach(trendAccounts) { account in
                    if account.isFireworksAccount {
                        FireworksTrendCard(account: account)
                    } else {
                        SnapshotUsageTrendCard(
                            account: account,
                            metric: account.isOpenRouterAccount ? .openRouterDailyUsage : .togetherMonthToDate
                        )
                    }
                }
            }
            Text("OpenRouter shows key-level daily UTC usage; Together shows organization-level USD costs for the current month; Fireworks shows the current authenticated subject's daily UTC SELF costs. Curves are not added across providers. Local OpenRouter and Together history begins with successful refreshes after this version and is not backfilled; blank does not mean 0.")
                .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct SnapshotUsageTrendCard: View {
    let account: ProviderAccount
    let metric: UsageTrendMetric

    private var title: String {
        metric == .openRouterDailyUsage ? "Key-level · daily UTC usage" : "Organization-level · USD usage this month"
    }

    private var points: [UsageTrendSnapshot] {
        let candidates = account.usageTrendSnapshots
            .filter { $0.metric == metric }
            .sorted { $0.capturedAt < $1.capturedAt }
        let currentPeriod = candidates.last?.periodKey
        let visible = metric == .togetherMonthToDate && currentPeriod != nil
            ? candidates.filter { $0.periodKey == currentPeriod }
            : candidates
        return Array(visible.suffix(30))
    }

    private var latest: UsageTrendSnapshot? { points.last }

    var body: some View {
        WalletCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    ProviderBadge(name: account.name, providerID: account.providerIconID, size: 34)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(account.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                        Text(AppLocalization.string(title)).font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                    }
                    Spacer(minLength: 4)
                    Text("USD").font(.system(size: 10, weight: .semibold)).foregroundStyle(WalletColors.accent)
                }
                if let latest {
                    HStack(alignment: .firstTextBaseline) {
                        Text("US$\(latest.valueUSD.formatted(.number.precision(.fractionLength(2))))")
                            .font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(WalletColors.primaryText)
                        Spacer()
                        Text(AppLocalization.format("Last %@ samples", String(points.count)))
                            .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                    }
                    if points.count > 1 {
                        Chart(points) { point in
                            LineMark(x: .value("Sample time", point.capturedAt), y: .value("USD", point.valueUSD))
                                .interpolationMethod(.catmullRom)
                                .foregroundStyle(WalletColors.accent)
                            PointMark(x: .value("Sample time", point.capturedAt), y: .value("USD", point.valueUSD))
                                .foregroundStyle(WalletColors.accent)
                        }
                        .chartYScale(domain: .automatic(includesZero: true))
                        .chartXAxis {
                            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                                AxisGridLine().foregroundStyle(WalletColors.stroke.opacity(0.6))
                                AxisValueLabel(format: .dateTime.month(.twoDigits).day().locale(.autoupdatingCurrent))
                                    .foregroundStyle(WalletColors.muted)
                            }
                        }
                        .frame(height: 112)
                    } else {
                        Text("The first observation is saved; subsequent successful refreshes will gradually form a trend.")
                            .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                    }
                    Text(AppLocalization.format("Updated: %@ · Official scope unchanged", WalletDateFormat.localDateTime(latest.capturedAt)))
                        .font(.system(size: 9)).foregroundStyle(WalletColors.muted)
                } else {
                    Text(AppLocalization.string(account.monitoringEnabled
                        ? "No successful samples yet; recording will begin at the next refresh, with no historical backfill."
                        : "Live reading is not enabled for this account; local history begins after it is enabled and refreshed successfully."))
                        .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

private struct FireworksTrendPoint: Identifiable {
    let day: Date
    let amount: Double
    var id: Date { day }
}

struct FireworksTrendCard: View {
    let account: ProviderAccount

    private var metrics: FireworksUsageMetrics? { account.fireworksUsageMetrics }

    private var currencies: [String] {
        Array(Set(metrics?.dailyCosts.map(\.currencyCode) ?? [])).sorted()
    }

    private func points(for currency: String) -> [FireworksTrendPoint] {
        guard let metrics else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let grouped = Dictionary(grouping: metrics.dailyCosts.filter { $0.currencyCode == currency }) {
            calendar.startOfDay(for: $0.day)
        }
        return grouped.map { day, costs in
            let total = costs.reduce(Decimal.zero) { $0 + $1.amount }
            return FireworksTrendPoint(day: day, amount: NSDecimalNumber(decimal: total).doubleValue)
        }.sorted { $0.day < $1.day }
    }

    var body: some View {
        WalletCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    ProviderBadge(name: account.name, providerID: account.providerIconID, size: 34)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(account.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                        Text("SELF · Costs for the past 30 UTC days").font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                    }
                    Spacer(minLength: 4)
                    Text("Separate by currency").font(.system(size: 9, weight: .semibold)).foregroundStyle(WalletColors.accent)
                }
                if let metrics, !metrics.dailyCosts.isEmpty {
                    Text(metrics.formattedTotalsByCurrency)
                        .font(.system(size: 17, weight: .semibold, design: .rounded)).foregroundStyle(WalletColors.primaryText)
                    ForEach(currencies, id: \.self) { currency in
                        let dailyPoints = points(for: currency)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(currency).font(.system(size: 9, weight: .semibold)).foregroundStyle(WalletColors.muted)
                            Chart(dailyPoints) { point in
                                BarMark(x: .value("UTC day", point.day), y: .value(currency, point.amount))
                                    .foregroundStyle(WalletColors.accent)
                            }
                            .chartYScale(domain: .automatic(includesZero: true))
                            .chartXAxis {
                                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                                    AxisGridLine().foregroundStyle(WalletColors.stroke.opacity(0.6))
                                    AxisValueLabel(format: Date.FormatStyle(date: .omitted, time: .omitted, locale: .autoupdatingCurrent, calendar: Calendar(identifier: .gregorian), timeZone: TimeZone(secondsFromGMT: 0)!).month(.twoDigits).day())
                                        .foregroundStyle(WalletColors.muted)
                                }
                            }
                            .frame(height: 92)
                        }
                    }
                    Text("Current authenticated subject SELF · not a balance; costs may be delayed, and the current UTC day may be incomplete.")
                        .font(.system(size: 9)).foregroundStyle(WalletColors.muted)
                } else {
                    Text(account.monitoringEnabled
                         ? "No successful Fireworks cost read yet; official data for the past 30 days will appear after refresh."
                         : "Live reading is not enabled for this account; official data for the past 30 days will appear after it is enabled and refreshed successfully.")
                        .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
