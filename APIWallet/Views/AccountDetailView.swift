import SwiftUI
import UIKit

enum AccountDetailBudgetScopeDisplayState: Equatable {
    case keyLimit
    case notReturned
    case hidden

    init(scope: String?) {
        guard let scope = scope?.trimmingCharacters(in: .whitespacesAndNewlines), !scope.isEmpty else {
            self = .notReturned
            return
        }
        self = scope == "key_limit" ? .keyLimit : .hidden
    }
}

enum AccountDetailBudgetResetPeriodDisplay {
    static func localizationKey(for interval: String?, hasEffectiveBudget: Bool) -> String {
        let owner = hasEffectiveBudget ? "Effective budget" : "Key limit"
        switch interval?.lowercased() {
        case "daily": return "\(owner) reset period: daily"
        case "weekly": return "\(owner) reset period: weekly"
        case "monthly": return "\(owner) reset period: monthly"
        case .some(_): return "\(owner) cycle: %@"
        case .none: return "\(owner) reset period not provided"
        }
    }
}

struct AccountDetailView: View {
    @EnvironmentObject private var store: WalletStore
    let accountID: UUID

    private var account: ProviderAccount? { store.accounts.first(where: { $0.id == accountID }) }

    var body: some View {
        Group {
            if let account {
                UsageView(pinnedAccountID: account.id)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "person.crop.circle.badge.xmark").font(.system(size: 27)).foregroundStyle(WalletColors.muted)
                    Text("Account no longer exists").font(.system(size: 17, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                    Text("It may have been deleted from the account list. Go back to choose another account.")
                        .font(.system(size: 12)).foregroundStyle(WalletColors.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(24)
                .background(WalletColors.background.ignoresSafeArea())
            }
        }
        .navigationTitle(account?.displayName ?? AppLocalization.string("Account Details"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}

struct HomeAccountCard: View {
    @Environment(\.fx) private var fx
    let account: ProviderAccount
    let hasKey: Bool
    let onCopy: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    let showsActions: Bool

    private var balanceHistory: [Double] {
        account.balanceSnapshots.compactMap { snapshot in
            snapshot.balances.first(where: { $0.currency.uppercased() == account.balanceCurrency?.uppercased() })?.totalBalance
        }
    }

    var body: some View {
        WalletCard {
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 12) {
                        ProviderBadge(name: account.name, providerID: account.providerIconID, size: 42)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(account.displayName).font(.headline.weight(.semibold)).foregroundStyle(WalletColors.primaryText)
                                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                            Text(account.baseURL).font(.caption).foregroundStyle(WalletColors.muted)
                                .lineLimit(2).truncationMode(.middle).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .layoutPriority(1)
                    }
                    HStack(spacing: 8) {
                        statusBadge
                        Spacer(minLength: 4)
                        if showsActions {
                            Button(action: onCopy) {
                                Image(systemName: "doc.on.doc").font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(WalletColors.accent).padding(8)
                                    .background(WalletColors.panelLight, in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Copy API key")
                            Menu {
                                Button(action: onEdit) {
                                    Label("Edit account", systemImage: "pencil")
                                }
                                Button(role: .destructive, action: onDelete) {
                                    Label("Delete account and key", systemImage: "trash")
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(WalletColors.muted)
                                    .padding(8)
                                    .background(WalletColors.panelLight, in: Circle())
                            }
                            .accessibilityLabel("Manage account")
                        }
                    }
                }
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        if account.isFireworksAccount {
                            Text("Total costs for the past 30 days · SELF")
                                .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            Text(AppLocalization.string(account.fireworksUsageMetrics.map { $0.dailyCosts.isEmpty ? "No cost records" : fx.fireworks($0) } ?? "Not synced"))
                                .font(.system(.title3, design: .rounded, weight: .semibold))
                                .foregroundStyle(account.fireworksUsageMetrics == nil ? WalletColors.muted : WalletColors.primaryText)
                                .lineLimit(1).minimumScaleFactor(0.72)
                            Text("Current authenticated subject · not a balance")
                                .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                        } else if account.isOpenRouterAccount {
                            Text(AppLocalization.string(account.openRouterMetrics?.hasEffectiveBudget == true ? "Remaining effective budget" : "Remaining key limit"))
                                .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            Text(AppLocalization.string(openRouterRemainingText))
                                .font(.system(.title3, design: .rounded, weight: .semibold))
                                .foregroundStyle(account.openRouterMetrics == nil ? WalletColors.muted : WalletColors.primaryText)
                                .lineLimit(1).minimumScaleFactor(0.78)
                            Text(AppLocalization.format("Usage this month: %@", money(account.openRouterMetrics?.usageMonthly)))
                                .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                        } else if account.isSiliconFlowAccount {
                            Text("totalBalance · Unit not specified")
                                .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            Text(AppLocalization.string(account.siliconFlowMetrics == nil ? "Not synced" : rawMetric(account.siliconFlowMetrics?.totalBalance)))
                                .font(.system(.title3, design: .rounded, weight: .semibold))
                                .foregroundStyle(account.siliconFlowMetrics == nil ? WalletColors.muted : WalletColors.primaryText)
                                .lineLimit(1).minimumScaleFactor(0.78)
                            Text("Official raw SiliconFlow fields")
                                .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                        } else if account.isTogetherAIAccount {
                            Text("Organization usage cost this month")
                                .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            Text(AppLocalization.string(account.togetherUsageMetrics.map { money($0.totalCostUSD) } ?? "Not synced"))
                                .font(.system(.title3, design: .rounded, weight: .semibold))
                                .foregroundStyle(account.togetherUsageMetrics == nil ? WalletColors.muted : WalletColors.primaryText)
                                .lineLimit(1).minimumScaleFactor(0.78)
                            Text("Organization-level · not per-key usage · Beta")
                                .font(.system(size: 10)).foregroundStyle(WalletColors.warning)
                        } else {
                            Text("Current balance").font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            Text(fx.balance(account))
                                .font(.system(.title3, weight: .semibold)).foregroundStyle(account.primaryBalance == nil ? WalletColors.muted : WalletColors.primaryText)
                                .lineLimit(1).minimumScaleFactor(0.78)
                            if let primary = account.primaryBalance {
                                Text(AppLocalization.format(
                                    "Granted %@%@ · Topped up %@%@",
                                    primary.symbol,
                                    primary.grantedBalance.formatted(.number.precision(.fractionLength(2))),
                                    primary.symbol,
                                    primary.toppedUpBalance.formatted(.number.precision(.fractionLength(2)))
                                ))
                                    .font(.system(size: 9)).foregroundStyle(WalletColors.muted)
                            }
                            if account.isDeepSeekAccount, account.balanceInfos.filter({ $0.totalBalance != 0 }).count > 1 {
                                Text(account.balanceInfos.filter { $0.totalBalance != 0 }.map(\.formattedTotal).joined(separator: " · "))
                                    .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                            }
                        }
                    }
                    Spacer()
                    if account.isFireworksAccount {
                        VStack(alignment: .trailing, spacing: 3) {
                            Text("SELF").font(.system(size: 10, weight: .semibold)).foregroundStyle(WalletColors.accent)
                            Text("By UTC day").font(.system(size: 9)).foregroundStyle(WalletColors.muted)
                        }
                        .frame(width: 72, height: 30)
                    } else if account.isOpenRouterAccount {
                        VStack(alignment: .trailing, spacing: 3) {
                            Text("UTC").font(.system(size: 10, weight: .semibold)).foregroundStyle(WalletColors.accent)
                            Text("Day · week · month").font(.system(size: 9)).foregroundStyle(WalletColors.muted)
                        }
                        .frame(width: 72, height: 30)
                    } else if account.isSiliconFlowAccount {
                        VStack(alignment: .trailing, spacing: 3) {
                            Image(systemName: "info.circle").font(.system(size: 14)).foregroundStyle(WalletColors.accent)
                            Text("Unit unknown").font(.system(size: 9)).foregroundStyle(WalletColors.muted)
                        }
                        .frame(width: 72, height: 30)
                    } else if account.isTogetherAIAccount {
                        VStack(alignment: .trailing, spacing: 3) {
                            Text(fx.target.isEmpty ? "USD" : fx.target).font(.system(size: 10, weight: .semibold)).foregroundStyle(WalletColors.accent)
                            Text("Organization · Beta").font(.system(size: 9)).foregroundStyle(WalletColors.muted)
                        }
                        .frame(width: 72, height: 30)
                    } else if Set(balanceHistory).count > 1 {
                        BalanceSparkline(values: balanceHistory, color: WalletColors.accent).frame(width: 72, height: 30)
                    }
                }
                if account.isSiliconFlowAccount {
                    HStack(spacing: 10) {
                        rawMetricCell("balance", value: account.siliconFlowMetrics?.balance)
                        Divider().overlay(WalletColors.stroke).frame(height: 28)
                        rawMetricCell("chargeBalance", value: account.siliconFlowMetrics?.chargeBalance)
                    }
                }
                if let error = account.lastSyncError {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(.system(size: 10)).foregroundStyle(WalletColors.warning)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    metadataCell(account.isOpenRouterAccount || account.isTogetherAIAccount || account.isFireworksAccount ? "Usage read" : account.isSiliconFlowAccount ? "Account fields" : "Balance snapshot", value: account.isFireworksAccount ? (account.fireworksUsageMetrics == nil ? "SELF pending" : "Authenticated-subject costs") : account.isOpenRouterAccount ? (account.openRouterMetrics == nil ? "Not synced" : "Official key") : account.isSiliconFlowAccount ? (account.siliconFlowMetrics == nil ? "Not synced" : "Official API") : account.isTogetherAIAccount ? (account.togetherUsageMetrics == nil ? "Beta pending" : "Organization-level USD") : "\(account.balanceSnapshots.count) snapshots")
                    Divider().overlay(WalletColors.stroke).frame(height: 28)
                    metadataCell("Availability", value: availabilityText)
                    Divider().overlay(WalletColors.stroke).frame(height: 28)
                    metadataCell("Last synced", value: account.lastUpdated.map { WalletDateFormat.localDateTime($0) } ?? "Not synced")
                }
                .padding(10)
                .background(WalletColors.panelLight.opacity(0.75), in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    private var statusBadge: some View {
        let text: String
        let color: Color
        if !hasKey {
            text = "No key"
            color = WalletColors.muted
        } else if !account.monitoringEnabled {
            text = "Stored only"
            color = WalletColors.muted
        } else if account.isFireworksAccount, account.lastSyncError != nil {
            text = "Read failed"
            color = WalletColors.warning
        } else if account.isFireworksAccount, account.fireworksUsageMetrics != nil {
            text = "SELF costs"
            color = WalletColors.mint
        } else if account.isFireworksAccount {
            text = "SELF pending"
            color = WalletColors.accent
        } else if account.isOpenRouterAccount, account.openRouterMetrics != nil {
            text = "Read"
            color = WalletColors.mint
        } else if account.isSiliconFlowAccount, account.siliconFlowMetrics != nil {
            text = "Read"
            color = WalletColors.mint
        } else if account.isTogetherAIAccount, account.lastSyncError != nil {
            text = "Read failed"
            color = WalletColors.warning
        } else if account.isTogetherAIAccount, account.togetherUsageMetrics != nil {
            text = "Organization data"
            color = WalletColors.mint
        } else if account.isTogetherAIAccount {
            text = account.monitoringEnabled ? "Beta pending" : "Not enabled"
            color = account.monitoringEnabled ? WalletColors.accent : WalletColors.muted
        } else if let available = account.isAvailableForRequests {
            text = available ? "Available for requests" : "Insufficient balance"
            color = available ? WalletColors.mint : WalletColors.warning
        } else {
            text = (account.isDeepSeekAccount || account.isOpenRouterAccount || account.isSiliconFlowAccount || account.isTogetherAIAccount || account.isFireworksAccount) ? "Awaiting refresh" : "Stored only"
            color = (account.isDeepSeekAccount || account.isOpenRouterAccount || account.isSiliconFlowAccount || account.isTogetherAIAccount || account.isFireworksAccount) ? WalletColors.accent : WalletColors.muted
        }
        return Text(AppLocalization.string(text)).font(.system(size: 10, weight: .medium)).foregroundStyle(color)
            .padding(.horizontal, 9).padding(.vertical, 6)
            .background(WalletColors.panelLight, in: Capsule())
    }

    private var availabilityText: String {
        if account.isFireworksAccount {
            return account.fireworksUsageMetrics == nil ? (account.monitoringEnabled ? "SELF pending" : "Not enabled") : "SELF authenticated subject"
        }
        if account.isOpenRouterAccount {
            return account.openRouterMetrics == nil ? "Not queried" : "Key-level data"
        }
        if account.isSiliconFlowAccount {
            return account.siliconFlowMetrics == nil ? "Not queried" : "Official account fields"
        }
        if account.isTogetherAIAccount {
            return account.togetherUsageMetrics == nil ? (account.monitoringEnabled ? "Beta pending" : "Not enabled") : "Organization-level USD"
        }
        guard let available = account.isAvailableForRequests else { return "Not queried" }
        return available ? "Available" : "Insufficient"
    }

    private var openRouterRemainingText: String {
        guard let metrics = account.openRouterMetrics else { return "Not synced" }
        guard let remaining = metrics.preferredRemainingAmount else { return metrics.hasEffectiveBudget || metrics.limit != nil ? "—" : "No limit set for this key" }
        return money(remaining)
    }

    private func money(_ value: Double?) -> String {
        guard let value else { return "—" }
        return fx.money(Decimal(value), "USD")
    }

    private func metadataCell(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(AppLocalization.string(title)).font(.system(size: 9)).foregroundStyle(WalletColors.muted)
            Text(AppLocalization.string(value)).font(.system(size: 10, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rawMetric(_ value: Double?) -> String {
        guard let value else { return "—" }
        return value.formatted(.number.precision(.fractionLength(0...6)))
    }

    private func rawMetricCell(_ title: String, value: Double?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 9)).foregroundStyle(WalletColors.muted).lineLimit(1).minimumScaleFactor(0.75)
            Text(rawMetric(value)).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(WalletColors.primaryText).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct BalanceSparkline: View {
    let values: [Double]
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            if values.count > 1 {
                let minimum = values.min() ?? 0
                let maximum = values.max() ?? 0
                let spread = max(maximum - minimum, 0.0001)
                Path { path in
                    for (index, value) in values.enumerated() {
                        let x = proxy.size.width * CGFloat(index) / CGFloat(values.count - 1)
                        let y = proxy.size.height * (1 - CGFloat((value - minimum) / spread))
                        if index == 0 { path.move(to: CGPoint(x: x, y: y)) }
                        else { path.addLine(to: CGPoint(x: x, y: y)) }
                    }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            } else {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: proxy.size.height / 2))
                    path.addLine(to: CGPoint(x: proxy.size.width, y: proxy.size.height / 2))
                }
                .stroke(WalletColors.stroke, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
        }
        .accessibilityLabel(AppLocalization.string(values.count > 1 ? "Balance history trend" : "No balance trend yet"))
    }
}
