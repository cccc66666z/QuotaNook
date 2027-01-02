import SwiftUI
import Charts
import UIKit

enum OverviewFilter: String, CaseIterable {
    case all = "All accounts"
    case live = "Live queries"
    case synced = "Synced"
    case pending = "Awaiting refresh"
    case failed = "Failed reads"
    case stored = "Stored only"
    case budget = "Budget alerts"

    static func status(of account: ProviderAccount) -> Self {
        guard account.canRefreshLiveData else { return .stored }
        if account.lastSyncError != nil { return .failed }
        guard account.lastUpdated != nil else { return .pending }
        if account.isDeepSeekAccount && account.balanceInfos.isEmpty { return .pending }
        if account.isOpenRouterAccount && account.openRouterMetrics == nil { return .pending }
        if account.isTogetherAIAccount && account.togetherUsageMetrics == nil { return .pending }
        if account.isFireworksAccount && account.fireworksUsageMetrics == nil { return .pending }
        if account.isSiliconFlowAccount && account.siliconFlowMetrics == nil { return .pending }
        return .synced
    }

    func matches(_ account: ProviderAccount, search: String) -> Bool {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.isEmpty || account.name.localizedStandardContains(query) ||
            account.providerIconID.localizedStandardContains(query) else { return false }
        if self == .budget { return account.hasBudgetWarning(at: Date()) }
        return self == .all || (self == .live && account.canRefreshLiveData) || self == Self.status(of: account)
    }
}

struct HomeView: View {
    @EnvironmentObject private var store: WalletStore
    @AppStorage("quota.planOrder") private var order = PlanOrder.saved.rawValue
    @State private var search = ""
    @State private var filter = OverviewFilter.all
    @State private var editingPlan: Subscription?
    @State private var showingAdd = false
    @State private var report: String?
    @State private var sortByName = false

    private var visible: [ProviderAccount] {
        let results = store.accounts.filter { filter.matches($0, search: search) }
        return sortByName ? results.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } : results
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    header
                    if !store.plans.isEmpty || store.accounts.contains(where: { $0.budget != nil }) {
                        TimelineView(.everyMinute) { context in
                            dashboardLinks(now: context.date)
                        }
                    }
                    if store.accounts.isEmpty && store.plans.isEmpty {
                        ContentUnavailableView {
                            Label("No API accounts yet", systemImage: "wallet.pass")
                        } description: {
                            Text("Add an API account for balances or use Plans for memberships.")
                        }
                    } else if !store.accounts.isEmpty {
                        if store.accounts.count > 1 {
                            SyncOverview(accounts: store.accounts, filter: $filter, search: $search)
                            controls
                        }
                        refreshStatus
                        let results = store.accounts.count > 1 ? visible : store.accounts
                        if results.isEmpty {
                            Button(AppLocalization.string("No matches · Clear filters")) {
                                filter = .all
                                search = ""
                            }
                            .frame(maxWidth: .infinity, minHeight: 60)
                        }
                        ForEach(results) { account in
                            HomeAccountSnapshotCard(account: account, isRefreshing: store.isRefreshing) {
                                Task { await refresh(.account(account.id)) }
                            }
                        }
                    }
                }
                .padding(18).padding(.bottom, 36)
            }
            .background(WalletColors.background.ignoresSafeArea())
            .scrollDismissesKeyboard(.immediately)
            .refreshable {
                if store.monitoredAccountCount > 0 { await refresh(.all) }
                await store.refreshCodex()
            }
            .navigationDestination(for: UUID.self) { AccountDetailView(accountID: $0) }
            .toolbar(.hidden, for: .navigationBar)
        }
        .planEditor($editingPlan)
        .sheet(isPresented: $showingAdd) { AddAccountView() }
    }

    private func dashboardLinks(now: Date) -> some View {
        let plans = Subscription.ordered(store.plans, by: PlanOrder(rawValue: order) ?? .saved, now: now)
        let alerts = store.accounts.filter { $0.hasBudgetWarning(at: now) }.count
        return VStack(spacing: 10) {
            if !store.plans.isEmpty {
                WalletCard {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(plans) { plan in
                            if plan.id != plans.first?.id { Divider() }
                            Button { editingPlan = plan } label: {
                                HomePlanRow(plan: plan, now: now)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint(Text(plan.codexID == nil ? AppLocalization.string("Edit") : "Codex"))
                        }
                    }
                }
            }
            if alerts > 0 && store.accounts.count > 1 {
                Button {
                    search = ""
                    filter = filter == .budget ? .all : .budget
                } label: {
                    Label(AppLocalization.format("Budget alerts (%@)", String(alerts)),
                          systemImage: "exclamationmark.circle.fill")
                        .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(WalletColors.warning)
                        .background(WalletColors.warning.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            BrandMark()
            Text("QuotaNook").font(.system(.title, design: .rounded, weight: .bold))
                .foregroundStyle(WalletColors.primaryText)
            Spacer()
            if store.monitoredAccountCount > 1 {
                Button { Task { await refresh(.all) } } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
                        .background(WalletColors.panelLight, in: Circle())
                }
                .accessibilityLabel("Manually refresh official data")
                .disabled(store.isRefreshing)
            }
            Menu {
                Button { editingPlan = Subscription(billingEnabled: false) } label: {
                    Label("Add plan", systemImage: "calendar.badge.plus")
                }
                Button { showingAdd = true } label: {
                    Label("Add API account", systemImage: "key.horizontal")
                }
            } label: {
                Image(systemName: "plus").font(.headline).foregroundStyle(WalletColors.background)
                    .frame(width: 44, height: 44).background(WalletColors.accent, in: Circle())
            }.accessibilityLabel("Add")
        }
    }

    @MainActor
    private func refresh(_ scope: RefreshScope) async {
        guard !store.isRefreshing else { return }
        report = nil
        report = await store.refreshBalances(scope: scope)
    }

    @ViewBuilder private var refreshStatus: some View {
        if let progress = store.refreshProgress {
            ProgressView(value: Double(progress.completed), total: Double(progress.total)) {
                Text("\(progress.completed) / \(progress.total)")
                    .font(.subheadline.monospacedDigit())
            }
        } else {
            if let report {
                HStack {
                    Text(report).font(.footnote).foregroundStyle(WalletColors.muted)
                    Spacer()
                    Button { self.report = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel("OK")
                }
            }
            let count = store.accounts.filter(RefreshScope.failed.includes).count
            if count > 0 {
                Button { Task { await refresh(.failed) } } label: {
                    Label(AppLocalization.format("Retry all failed reads (%@)", String(count)),
                          systemImage: "arrow.clockwise.circle.fill")
                        .font(.subheadline.bold()).foregroundStyle(WalletColors.warning)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(WalletColors.warning.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
                }
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            HStack {
                Menu {
                    Picker("Account Overview", selection: $filter) {
                        ForEach(OverviewFilter.allCases, id: \.self) { item in
                            Text(AppLocalization.string(item.rawValue)).tag(item)
                        }
                    }
                } label: {
                    Label(AppLocalization.string(filter.rawValue), systemImage: "line.3.horizontal.decrease.circle")
                        .font(.headline)
                }
                Spacer()
                Button { sortByName.toggle() } label: {
                    Label(AppLocalization.string(sortByName ? "Name A–Z" : "Default order"),
                          systemImage: "arrow.up.arrow.down").font(.subheadline)
                }
            }
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(WalletColors.muted)
                TextField(AppLocalization.string("Search accounts or providers"), text: $search)
                    .autocorrectionDisabled().submitLabel(.search)
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel(Text(AppLocalization.string("Clear search")))
                }
            }
            .padding(12)
            .background(WalletColors.panelLight, in: RoundedRectangle(cornerRadius: 14))
        }
    }
}

private struct SyncOverview: View {
    let accounts: [ProviderAccount]
    @Binding var filter: OverviewFilter
    @Binding var search: String

    private func count(_ status: OverviewFilter) -> Int {
        accounts.filter { status.matches($0, search: "") }.count
    }

    var body: some View {
        let live = count(.live)
        let synced = count(.synced)
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Account Overview").font(.headline)
                    Text(AppLocalization.count(accounts.count, singular: "%@ account", plural: "%@ accounts"))
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    Text(AppLocalization.count(live, singular: "%@ live query", plural: "%@ live queries"))
                        .font(.subheadline)
                }
                Spacer()
                ZStack {
                    Circle().stroke(WalletColors.mint.opacity(0.18), lineWidth: 9)
                    Circle().trim(from: 0, to: CGFloat(synced) / CGFloat(max(1, live)))
                        .stroke(WalletColors.mint, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "waveform.path.ecg").font(.title).foregroundStyle(WalletColors.mint)
                }
                .frame(width: 76, height: 76).padding(6)
                .accessibilityHidden(true)
            }
            HStack(spacing: 6) {
                tile(.synced, color: WalletColors.mint)
                tile(.pending, color: WalletColors.blue)
                tile(.failed, color: WalletColors.warning)
            }
        }
        .padding(18)
        .foregroundStyle(WalletColors.primaryText)
        .background(LinearGradient(colors: [WalletColors.accent.opacity(0.18), WalletColors.panel],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 26))
        .overlay(RoundedRectangle(cornerRadius: 26).stroke(WalletColors.stroke))
    }

    private func tile(_ status: OverviewFilter, color: Color) -> some View {
        Button {
            search = ""
            filter = filter == status ? .all : status
        } label: {
            VStack(spacing: 5) {
                Text(String(count(status))).font(.title2.bold().monospacedDigit()).foregroundStyle(color)
                Text(AppLocalization.string(status.rawValue)).font(.caption).multilineTextAlignment(.center)
            }
            .padding(.vertical, 10).frame(maxWidth: .infinity)
            .background(color.opacity(filter == status ? 0.22 : 0.07), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(filter == status ? color : .clear))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(filter == status ? .isSelected : [])
    }
}

enum HomeBudgetScopeDisplayState: Equatable {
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

extension ProviderAccount {
    func recentBalances(currency: String) -> [Double] {
        balanceSnapshots.suffix(30).compactMap { snapshot in
            snapshot.balances.first { $0.currency.uppercased() == currency.uppercased() }?.totalBalance
        }
    }
}

private struct HomeAccountSnapshotCard: View {
    @AppStorage("apiwallet.forecastDays") private var warningDays = 3
    let account: ProviderAccount
    let isRefreshing: Bool
    let onRefresh: () -> Void

    private var status: OverviewFilter { OverviewFilter.status(of: account) }
    private var tint: Color {
        switch status {
        case .synced: return WalletColors.mint
        case .failed: return WalletColors.warning
        case .pending: return WalletColors.blue
        default: return WalletColors.muted
        }
    }

    var body: some View {
        WalletCard {
            VStack(alignment: .leading, spacing: 14) {
                NavigationLink(value: account.id) {
                    HStack(spacing: 12) {
                        ProviderBadge(name: account.name, providerID: account.providerIconID, size: 44)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(account.displayName).font(.headline).foregroundStyle(WalletColors.primaryText)
                            Text(AppLocalization.string(status.rawValue))
                                .font(.caption.bold()).foregroundStyle(tint)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(WalletColors.muted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                readings
                if let budget = account.budget { BudgetMeter(account: account, budget: budget) }
                if account.canRefreshLiveData {
                    Divider().overlay(WalletColors.stroke)
                    HStack {
                        if let date = account.lastUpdated {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(AppLocalization.string("Last successful read"))
                                Text(date.formatted(date: .abbreviated, time: .shortened))
                            }
                            .font(.caption).foregroundStyle(WalletColors.muted)
                        }
                        Spacer()
                        Button(action: onRefresh) {
                            Label(AppLocalization.string(status == .failed ? "Retry read" : "Refresh"),
                                  systemImage: "arrow.clockwise")
                                .font(.subheadline.bold()).frame(minHeight: 44)
                        }
                        .disabled(isRefreshing)
                    }
                }
            }
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(AppLocalization.string(title)).font(.caption).foregroundStyle(WalletColors.muted)
            Text(value).font(.system(.title2, design: .rounded, weight: .semibold))
                .monospacedDigit().foregroundStyle(WalletColors.primaryText)
        }
    }

    @ViewBuilder private var readings: some View {
        if account.isDeepSeekAccount {
            ForEach(account.balanceInfos) { balance in
                HStack {
                    VStack(alignment: .leading, spacing: 6) {
                        metric(balance.currency.uppercased(), balance.formattedTotal)
                        if account.forecast(for: balance).warns(within: warningDays) {
                            Label("Running low", systemImage: "exclamationmark.triangle.fill")
                                .font(.caption.bold()).foregroundStyle(WalletColors.warning)
                        }
                    }
                    Spacer()
                    let values = account.recentBalances(currency: balance.currency)
                    if values.count > 1 {
                        Chart(values.indices, id: \.self) { index in
                            LineMark(x: .value("Index", index), y: .value("Balance", values[index]))
                                .foregroundStyle(WalletColors.accent)
                        }
                        .chartXAxis(.hidden).chartYAxis(.hidden)
                        .chartYScale(domain: .automatic(includesZero: false))
                        .frame(width: 100, height: 42)
                        .accessibilityLabel(Text(AppLocalization.string("Recent balances")))
                    }
                }
            }
        } else if account.isOpenRouterAccount, let metrics = account.openRouterMetrics {
            let amount = metrics.preferredRemainingAmount
            let missing = metrics.hasEffectiveBudget || metrics.limit != nil ? "—" : AppLocalization.string("No limit set for this key")
            metric(metrics.hasEffectiveBudget ? "Remaining effective budget" : "Remaining key limit",
                   amount?.formatted(.currency(code: "USD")) ?? missing)
            if metrics.hasEffectiveBudget {
                switch HomeBudgetScopeDisplayState(scope: metrics.effectiveBudgetScope) {
                case .keyLimit: Text("Budget applies to this API Key").font(.caption)
                case .notReturned: Text("Official scope not returned").font(.caption)
                case .hidden: EmptyView()
                }
            }
        } else if account.isSiliconFlowAccount, let metrics = account.siliconFlowMetrics {
            metric("totalBalance · Unit not specified",
                   metrics.totalBalance?.formatted(.number.precision(.fractionLength(0...6))) ?? "—")
        } else if account.isTogetherAIAccount, let metrics = account.togetherUsageMetrics {
            metric("Organization usage this month · USD", metrics.totalCostUSD.formatted(.currency(code: "USD")))
        } else if account.isFireworksAccount, let metrics = account.fireworksUsageMetrics {
            metric("Total costs for the past 30 days · SELF",
                   metrics.dailyCosts.isEmpty ? AppLocalization.string("No cost records") : metrics.formattedTotalsByCurrency)
        }
    }
}
