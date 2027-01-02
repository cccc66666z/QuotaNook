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
    @State private var connect = false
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
                        VStack(alignment: .leading, spacing: 18) {
                            Image(systemName: "gauge.with.dots.needle.67percent").font(.largeTitle)
                            Text("Track a subscription").font(.title2.bold())
                            Button { connect = true } label: {
                                Label("Connect ChatGPT", systemImage: "arrow.up.right.circle.fill")
                                    .font(.headline).padding(14).frame(maxWidth: .infinity)
                                    .foregroundStyle(Color(ink: 0x263678)).background(.white, in: Capsule())
                            }
                            Button("Manual quota") { editingPlan = Subscription(billingEnabled: false) }
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }.padding(22).foregroundStyle(.white)
                        .background(TideSurface()).clipShape(RoundedRectangle(cornerRadius: 26))
                        Button { showingAdd = true } label: {
                            WalletCard { Label("Add API account", systemImage: "key.horizontal.fill").font(.headline) }
                        }
                    } else if !store.accounts.isEmpty {
                        HStack {
                            Text("API accounts").font(.title3.bold())
                            Text(String(store.accounts.count)).font(.subheadline.bold()).foregroundStyle(WalletColors.muted)
                            Spacer()
                        }.padding(.top, 4)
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
        .sheet(isPresented: $connect) { CodexView() }
        .planEditor($editingPlan)
        .sheet(isPresented: $showingAdd) { AddAccountView() }
    }

    private func dashboardLinks(now: Date) -> some View {
        let plans = Subscription.ordered(store.plans, by: PlanOrder(rawValue: order) ?? .saved, now: now)
        let alerts = store.accounts.filter { $0.hasBudgetWarning(at: now) }.count
        return VStack(spacing: 10) {
            if let first = plans.first {
                Button { editingPlan = first } label: {
                    FeaturedQuota(plan: first, now: now)
                }.buttonStyle(.plain)
                if plans.count > 1 {
                    WalletCard {
                        VStack(alignment: .leading, spacing: 15) {
                            ForEach(Array(plans.dropFirst())) { plan in
                                if plan.id != plans[1].id { Divider() }
                                Button { editingPlan = plan } label: {
                                    HomePlanRow(plan: plan, now: now).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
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
            if store.deviceBusy || store.codexBusy {
                ProgressView()
            } else if store.deviceFailed || store.codexFailed {
                Button { store.selectedTab = .plans } label: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(WalletColors.warning)
                        .frame(width: 44, height: 44)
                }.accessibilityLabel("Sync failed")
            }
            if store.monitoredAccountCount > 1 {
                Button { Task { await refresh(.all) } } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
                        .background(WalletColors.panelLight, in: Circle())
                }
                .accessibilityLabel("Manually refresh official data")
                .disabled(store.isRefreshing)
            }
            if !store.plans.isEmpty || !store.accounts.isEmpty {
                Menu {
                    Button { connect = true } label: {
                        Label("Connect ChatGPT", systemImage: "person.crop.circle.badge.plus")
                    }
                    Button { editingPlan = Subscription(billingEnabled: false) } label: {
                        Label("Manual quota", systemImage: "calendar.badge.plus")
                    }
                    Button { showingAdd = true } label: {
                        Label("Add API account", systemImage: "key.horizontal")
                    }
                } label: { AddGlyph() }.accessibilityLabel("Add")
            }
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
        HStack(spacing: 8) {
            tile(.synced, color: WalletColors.mint)
            tile(.pending, color: WalletColors.blue)
            tile(.failed, color: WalletColors.warning)
        }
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
                            Label(date.formatted(.dateTime.month().day().hour().minute()), systemImage: "clock")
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

private struct FeaturedQuota: View {
    let plan: Subscription
    let now: Date
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 21) {
            HStack(spacing: 12) {
                ProviderBadge(name: plan.name, size: 38)
                    .environment(\.colorScheme, .light)
                    .padding(3).background(Color.white.opacity(0.96), in: RoundedRectangle(cornerRadius: 15))
                VStack(alignment: .leading, spacing: 4) {
                    Text(plan.name).font(.headline)
                    HStack(spacing: 6) {
                        if plan.group != .other {
                            Label(AppLocalization.string(plan.group.rawValue),
                                  systemImage: plan.group == .work ? "briefcase.fill" : "person.fill")
                        }
                        if let date = plan.codexUpdated {
                            Text(AppLocalization.format("Synced · %@", date.formatted(.dateTime.month().day().hour().minute())))
                                .foregroundStyle(now.timeIntervalSince(date) > 900 ? Color(ink: 0xFFCB92) : .white)
                        } else if plan.group == .other { Text("Manual") }
                    }.font(.caption.weight(.medium)).opacity(0.9)
                }
                Spacer(minLength: 0)
                Image(systemName: plan.pinned == true ? "pin.fill" : "arrow.up.right")
                    .font(.subheadline.bold()).frame(width: 32, height: 32)
                    .background(.white.opacity(0.14), in: Circle())
            }
            if plan.readings.isEmpty {
                if plan.tracksBilling {
                    LabeledContent("Next renewal") { Text(plan.renewal, style: .date) }
                } else { Text("No quota recorded") }
            } else {
                let columns = typeSize.isAccessibilitySize || plan.readings.count > 2
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 22))
                columns {
                    ForEach(plan.readings) { item in
                        gauge(item)
                    }
                }
            }
        }.padding(21).frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .background(TideSurface()).clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: WalletColors.heroStart.opacity(0.16), radius: 12, y: 6)
    }

    private func gauge(_ item: QuotaItem) -> some View {
        let percent = item.reading.remaining(at: now)
        let color = (percent ?? 100) <= 20 ? Color(ink: 0xFFBD88)
            : Color(ink: item.window == .weekly ? 0x90DEFF : 0x6CF5CE)
        return VStack(alignment: .leading, spacing: 7) {
            Text(item.title).font(.subheadline.weight(.semibold))
            let amount = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 4))
            amount {
                Text(percent.map { String($0) + "%" } ?? "—")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.68)
                if percent != nil { Text("Remaining").font(.caption2.bold()).lineLimit(1).minimumScaleFactor(0.75).opacity(0.9) }
            }
            GeometryReader { proxy in
                Capsule().fill(.white.opacity(0.24)).overlay(alignment: .leading) {
                    Capsule().fill(color).frame(width: proxy.size.width * CGFloat(percent ?? 0) / 100)
                }
            }.frame(height: 7).accessibilityHidden(true)
            if percent == nil {
                Text("Update reading").font(.caption.bold()).foregroundStyle(Color(ink: 0xFFCB92))
            } else if let time = item.reading.countdown(at: now) {
                Text(AppLocalization.format("Resets in %@", time)).font(.caption.monospacedDigit())
            } else { Text("No reset time").font(.caption) }
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}
