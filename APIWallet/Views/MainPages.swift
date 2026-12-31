import SwiftUI
import Charts
import UIKit
import UniformTypeIdentifiers

enum OverviewFilter: String, CaseIterable {
    case all = "All accounts"
    case live = "Live queries"
    case synced = "Synced"
    case pending = "Awaiting refresh"
    case failed = "Failed reads"
    case stored = "Stored only"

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
        return self == .all || (self == .live && account.canRefreshLiveData) || self == Self.status(of: account)
    }
}

struct HomeView: View {
    @EnvironmentObject private var store: WalletStore
    @State private var search = ""
    @State private var filter = OverviewFilter.all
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
                    if store.accounts.isEmpty {
                        ContentUnavailableView {
                            Label("No API accounts yet", systemImage: "wallet.pass")
                        } description: {
                        Text("Only official data from enabled accounts is read; balances and usage are shown separately.")
                    } actions: {
                            Button("Add Account") { showingAdd = true }.buttonStyle(.borderedProminent)
                        }
                    } else {
                        SyncOverview(accounts: store.accounts, filter: $filter, search: $search)
                        refreshStatus
                        controls
                        let results = visible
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
                        Text("Only official data from enabled accounts is read; balances and usage are shown separately.")
                            .font(.footnote).foregroundStyle(WalletColors.muted)
                    }
                }
                .padding(18)
            }
            .background(WalletColors.background.ignoresSafeArea())
            .scrollDismissesKeyboard(.immediately)
            .refreshable { await refresh(.all) }
            .navigationDestination(for: UUID.self) { AccountDetailView(accountID: $0) }
            .toolbar(.hidden, for: .navigationBar)
        }
        .sheet(isPresented: $showingAdd) { AddAccountView() }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("QuotaNook").font(.system(.title, design: .rounded, weight: .bold))
                .foregroundStyle(WalletColors.primaryText)
            Spacer()
            Button { Task { await refresh(.all) } } label: {
                Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
                    .background(WalletColors.panelLight, in: Circle())
            }
            .accessibilityLabel("Manually refresh official data")
            .disabled(store.isRefreshing || store.monitoredAccountCount == 0)
            Button { showingAdd = true } label: {
                Image(systemName: "plus").font(.headline).foregroundStyle(WalletColors.background)
                    .frame(width: 44, height: 44).background(WalletColors.accent, in: Circle())
            }
            .accessibilityLabel("Add Account")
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
                    Text(AppLocalization.format("%@ accounts", String(accounts.count)))
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    Text(AppLocalization.format("%@ live queries", String(live)))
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
                            Text(account.name).font(.headline).foregroundStyle(WalletColors.primaryText)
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

struct AccountsView: View {
    @EnvironmentObject private var store: WalletStore
    @State private var showingAdd = false
    @State private var accountBeingEdited: ProviderAccount?
    @State private var accountPendingDelete: ProviderAccount?
    @State private var isShowingDeleteConfirmation = false
    @State private var alertMessage: String?
    @State private var isShowingAlert = false

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 17) {
                    pageHeader
                    if store.accounts.isEmpty {
                        emptyState
                    } else {
                        VStack(spacing: 10) {
                            ForEach(store.accounts) { account in
                                AccountListCard(
                                    account: account,
                                    hasKey: store.keyExists(for: account),
                                    onCopy: { copyKey(for: account) },
                                    onCopyBaseURL: { copyBaseURL(for: account) },
                                    onEdit: { accountBeingEdited = account },
                                    onDelete: {
                                        accountPendingDelete = account
                                        isShowingDeleteConfirmation = true
                                    }
                                )
                            }
                        }
                    }
                    modelCatalogEntry
                    if !store.accounts.isEmpty {
                        Text("Account balances, key limits, authenticated-subject costs, and organization-level usage remain separate; currencies or units not returned officially are not assumed to be 0.")
                            .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                            .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 3)
                    }
                    Spacer(minLength: 14)
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 24)
            }
            .navigationDestination(for: UUID.self) { accountID in
                AccountDetailView(accountID: accountID)
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .sheet(isPresented: $showingAdd) {
            AddAccountView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $accountBeingEdited) { account in
            AddAccountView(account: account)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            "Account Management",
            isPresented: $isShowingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete account and key", role: .destructive) {
                if let account = accountPendingDelete {
                    do { try store.deleteAccount(account) }
                    catch {
                        alertMessage = AppLocalization.format("Failed to delete the key; the account was retained. %@", error.localizedDescription)
                        isShowingAlert = true
                    }
                }
                accountPendingDelete = nil
            }
            Button("Cancel", role: .cancel) { accountPendingDelete = nil }
        } message: {
            Text(accountPendingDelete?.name ?? "")
        }
        .alert("QuotaNook", isPresented: $isShowingAlert) {
            Button("OK", role: .cancel) { alertMessage = nil }
        } message: { Text(alertMessage ?? "") }
    }

    private var pageHeader: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Accounts").font(.system(size: 27, weight: .bold, design: .rounded)).foregroundStyle(WalletColors.primaryText)
                Text("Manage API keys; tap an account to view data and trends").font(.system(size: 11)).foregroundStyle(WalletColors.muted)
            }
            Spacer()
            Button { showingAdd = true } label: {
                Label("Add", systemImage: "plus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WalletColors.background)
                    .padding(.horizontal, 13).padding(.vertical, 10)
                    .background(WalletColors.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add API account")
        }
        .padding(.vertical, 5)
    }

    private var emptyState: some View {
        WalletCard {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: "key.horizontal").font(.system(size: 27)).foregroundStyle(WalletColors.accent)
                Text("No API accounts yet").font(.system(size: 17, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                Text("Add a provider account first. API keys are stored only in the local Keychain.")
                    .font(.system(size: 12)).foregroundStyle(WalletColors.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Button { showingAdd = true } label: {
                    Label("Add account", systemImage: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WalletColors.background)
                        .padding(.horizontal, 13).padding(.vertical, 10)
                        .background(WalletColors.accent, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var modelCatalogEntry: some View {
        NavigationLink {
            ModelDirectoryView()
        } label: {
            WalletCard {
                HStack(spacing: 12) {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 16, weight: .semibold)).foregroundStyle(WalletColors.accent)
                        .frame(width: 38, height: 38)
                        .background(WalletColors.panelLight, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Model Directory").font(.system(size: 14, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                        Text("Search OpenRouter, DeepSeek, OpenAI, Anthropic, and Google")
                            .font(.system(size: 10)).foregroundStyle(WalletColors.muted).lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(WalletColors.muted)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func copyKey(for account: ProviderAccount) {
        do {
            guard let key = try KeychainStore.read(for: account.keychainKey), !key.isEmpty else {
                alertMessage = AppLocalization.string("This account has no saved API key. You can save a key locally when adding the account.")
                isShowingAlert = true
                return
            }
            UIPasteboard.general.setItems(
                [[UTType.utf8PlainText.identifier: key]],
                options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)]
            )
            alertMessage = AppLocalization.string("API key copied to the clipboard.")
            isShowingAlert = true
        } catch {
            alertMessage = error.localizedDescription
            isShowingAlert = true
        }
    }

    private func copyBaseURL(for account: ProviderAccount) {
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: account.baseURL]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)]
        )
        alertMessage = AppLocalization.string("API Base URL copied to the clipboard.")
        isShowingAlert = true
    }
}

private struct AccountDetailView: View {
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
        .navigationTitle(account?.name ?? AppLocalization.string("Account Details"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}

private struct AccountListCard: View {
    let account: ProviderAccount
    let hasKey: Bool
    let onCopy: () -> Void
    let onCopyBaseURL: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    private var providerName: String {
        if let providerID = account.providerID?.lowercased(),
           let provider = ProviderTemplate.presets.first(where: { $0.id == providerID }) {
            return provider.name
        }
        if let host = URL(string: account.baseURL)?.host?.lowercased(),
           let provider = ProviderTemplate.presets.first(where: { URL(string: $0.baseURL)?.host?.lowercased() == host }) {
            return provider.name
        }
        return URL(string: account.baseURL)?.host ?? AppLocalization.string("Provider")
    }

    private var statusText: String {
        if !hasKey { return "No key" }
        if !account.monitoringEnabled { return "Stored only" }
        if account.lastSyncError != nil { return "Read failed" }
        return account.lastUpdated == nil ? "Awaiting refresh" : "Synced"
    }

    private var statusColor: Color {
        if !hasKey { return WalletColors.muted }
        if account.lastSyncError != nil { return WalletColors.warning }
        return account.lastUpdated == nil || !account.monitoringEnabled ? WalletColors.accent : WalletColors.mint
    }

    var body: some View {
        WalletCard {
            HStack(spacing: 10) {
                NavigationLink(value: account.id) {
                    HStack(spacing: 11) {
                        ProviderBadge(name: account.name, providerID: account.providerIconID, size: 38)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(account.name)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(WalletColors.primaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)
                            Text(providerName)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(WalletColors.muted)
                                .lineLimit(1)
                            HStack(spacing: 6) {
                                Circle().fill(statusColor).frame(width: 6, height: 6)
                                Text(AppLocalization.string(statusText))
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(statusColor)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(WalletColors.muted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Menu {
                    Button(action: onCopy) { Label("Copy API key", systemImage: "doc.on.doc") }
                    Button(action: onCopyBaseURL) { Label("Copy API Base URL", systemImage: "doc.on.doc") }
                    Button(action: onEdit) { Label("Edit account", systemImage: "pencil") }
                    Button(role: .destructive, action: onDelete) { Label("Delete account and key", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(WalletColors.muted)
                        .frame(width: 32, height: 32)
                        .background(WalletColors.panelLight, in: Circle())
                }
                .accessibilityLabel("Manage account")
            }
        }
    }
}

private struct HomeAccountCard: View {
    let account: ProviderAccount
    let hasKey: Bool
    let onCopy: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    let showsActions: Bool

    private var cnyHistory: [Double] {
        account.balanceSnapshots.compactMap { snapshot in
            snapshot.balances.first(where: { $0.currency.uppercased() == "CNY" })?.totalBalance
        }
    }

    var body: some View {
        WalletCard {
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 12) {
                        ProviderBadge(name: account.name, providerID: account.providerIconID, size: 42)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(account.name).font(.headline.weight(.semibold)).foregroundStyle(WalletColors.primaryText)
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
                            Text(AppLocalization.string(account.fireworksUsageMetrics.map { $0.dailyCosts.isEmpty ? "No cost records" : $0.formattedTotalsByCurrency } ?? "Not synced"))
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
                            Text("Organization usage this month · USD")
                                .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            Text(AppLocalization.string(account.togetherUsageMetrics.map { money($0.totalCostUSD) } ?? "Not synced"))
                                .font(.system(.title3, design: .rounded, weight: .semibold))
                                .foregroundStyle(account.togetherUsageMetrics == nil ? WalletColors.muted : WalletColors.primaryText)
                                .lineLimit(1).minimumScaleFactor(0.78)
                            Text("Organization-level · not per-key usage · Beta")
                                .font(.system(size: 10)).foregroundStyle(WalletColors.warning)
                        } else {
                            Text("Current balance").font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            Text(account.formattedBalance())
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
                            if account.isDeepSeekAccount, account.balanceInfos.count > 1 {
                                Text(account.balanceInfos.filter { $0.currency.caseInsensitiveCompare(account.balanceCurrency ?? "") != .orderedSame }.map(\.formattedTotal).joined(separator: " · "))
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
                            Text("USD").font(.system(size: 10, weight: .semibold)).foregroundStyle(WalletColors.accent)
                            Text("Organization · Beta").font(.system(size: 9)).foregroundStyle(WalletColors.muted)
                        }
                        .frame(width: 72, height: 30)
                    } else {
                        BalanceSparkline(values: cnyHistory, color: WalletColors.accent).frame(width: 72, height: 30)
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
        return "US$\(value.formatted(.number.precision(.fractionLength(2))))"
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

struct ModelDirectoryView: View {
    @EnvironmentObject private var store: WalletStore
    @AppStorage("apiwallet.defaultProviderID") private var defaultProviderID = "openrouter"
    @State private var selectedProviderID = "openrouter"
    @State private var models: [ProviderModelRecord] = []
    @State private var searchText = ""
    @State private var isLoading = false
    @State private var showFreeOnly = false
    @State private var errorMessage: String?
    @State private var copyMessage: String?
    @State private var isShowingCopyAlert = false
    @State private var fetchedAt: Date?

    private var selectedProvider: ProviderTemplate {
        ProviderTemplate.popular.first(where: { $0.id == selectedProviderID }) ?? ProviderTemplate.popular[0]
    }

    private var visibleModels: [ProviderModelRecord] {
        let candidates = selectedProviderID == "openrouter" && showFreeOnly
            ? models.filter(\.isOfficiallyFree)
            : models
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return candidates }
        return candidates.filter { $0.matchesSearchTerm(query) }
    }

    var body: some View {
        ZStack {
            WalletColors.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .firstTextBaseline) {
                        pageTitle("Models")
                        Spacer()
                        if !models.isEmpty {
                            Text(AppLocalization.format("Models loaded: %@", String(models.count)))
                                .font(.system(size: 11, weight: .medium)).foregroundStyle(WalletColors.muted)
                        }
                    }
                    Text("Search the official model catalogs of five popular providers.")
                        .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(ProviderTemplate.popular) { provider in
                                Button { selectedProviderID = provider.id } label: {
                                    HStack(spacing: 7) {
                                        ProviderBadge(name: provider.name, size: 23)
                                        Text(provider.name)
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(selectedProviderID == provider.id ? WalletColors.background : WalletColors.muted)
                                    }
                                    .padding(.horizontal, 10).padding(.vertical, 8)
                                    .background(selectedProviderID == provider.id ? WalletColors.accent : WalletColors.panelLight, in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .disabled(isLoading)
                            }
                        }
                    }

                    HStack(spacing: 9) {
                        Image(systemName: "magnifyingglass").foregroundStyle(WalletColors.muted)
                        TextField("Search model names, IDs, or descriptions", text: $searchText)
                            .font(.system(size: 13))
                            .foregroundStyle(WalletColors.primaryText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if !searchText.isEmpty {
                            Button { searchText = "" } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(WalletColors.muted)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear search")
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .walletGlass(cornerRadius: 15, tintOpacity: 0.64)

                    WalletCard {
                        VStack(alignment: .leading, spacing: 13) {
                            HStack(spacing: 11) {
                                ProviderBadge(name: selectedProvider.name, size: 42)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(selectedProvider.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                                    Text(AppLocalization.string(selectedProvider.catalogRequiresAPIKey ? "Official read-only catalog · This provider’s saved Key required" : "Official public catalog · No API Key required"))
                                        .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                                }
                                Spacer()
                            }
                            Divider().overlay(WalletColors.stroke)
                            copyRow("API Base URL", value: selectedProvider.baseURL)
                            copyRow("Model Catalog API", value: selectedProvider.officialModelsURL)
                            HStack(spacing: 10) {
                                Link(destination: URL(string: selectedProvider.officialDocsURL)!) {
                                    Label("Official documentation", systemImage: "book.closed")
                                }
                                Link(destination: URL(string: selectedProvider.apiKeyURL)!) {
                                    Label("Register / Manage Key", systemImage: "arrow.up.right.square")
                                }
                            }
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(WalletColors.accent)
                        }
                    }

                    if selectedProviderID == "openrouter" {
                        Toggle(isOn: $showFreeOnly) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Show free models only").font(.system(size: 13, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                                Text("Filter by the official :free tag or zero input and output prices")
                                    .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                            }
                        }
                        .tint(WalletColors.accent)
                        .padding(.horizontal, 4)
                    }

                    Button {
                        Task { await refreshDirectory() }
                    } label: {
                        HStack(spacing: 8) {
                            if isLoading { ProgressView().tint(WalletColors.background) }
                            else { Image(systemName: "arrow.clockwise") }
                            Text(AppLocalization.string(isLoading ? "Loading official catalog…" : models.isEmpty ? "Load official model catalog" : "Refresh official model catalog"))
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WalletColors.background)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(WalletColors.accent, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(isLoading)

                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .font(.system(size: 11)).foregroundStyle(WalletColors.warning)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 3)
                    }

                    if models.isEmpty {
                        WalletCard {
                            VStack(alignment: .leading, spacing: 9) {
                                Image(systemName: selectedProvider.catalogRequiresAPIKey ? "key.horizontal" : "square.stack.3d.up")
                                    .font(.system(size: 25)).foregroundStyle(WalletColors.accent)
                                Text(AppLocalization.string(fetchedAt == nil ? "Model list not loaded yet" : "The official catalog is temporarily empty"))
                                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                                Text(AppLocalization.string(fetchedAt != nil
                                     ? "The official API responded successfully, but there are currently no models to display. Try refreshing manually later."
                                     : selectedProvider.catalogRequiresAPIKey
                                        ? "Save this provider’s API Key, then tap the button above to load its official read-only model catalog. No model inference is performed, and the key is not tested automatically."
                                        : "The OpenRouter model catalog does not require a Key. Tap the button above to load official model names, IDs, and pricing information."))
                                    .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        SectionHeading(title: "Models", trailing: AppLocalization.format("Showing %@ of %@", String(visibleModels.count), String(models.count)))
                        if visibleModels.isEmpty {
                            WalletCard {
                                Text(AppLocalization.string(searchText.isEmpty
                                     ? "No models in the current catalog match the free filter; turn off the filter to see the full list."
                                     : "No matching models. Try a shorter name or model ID."))
                                    .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            }
                        }
                        ForEach(visibleModels) { model in
                            modelCard(model)
                        }
                        if let fetchedAt {
                            Text(AppLocalization.format("Catalog updated: %@ · Source: %@", WalletDateFormat.localDateTime(fetchedAt), selectedProvider.officialModelsURL))
                                .font(.system(size: 9)).foregroundStyle(WalletColors.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Text("The model list is loaded only when you tap Refresh; API Keys are retrieved only from this device’s Keychain and sent only to the corresponding provider’s official HTTPS host. Free status is determined for OpenRouter using its official catalog fields; other providers have no uniform free field that can be applied directly.")
                        .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 3)
                }
                .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 24)
            }
        }
        .toolbar(.visible, for: .navigationBar)
        .onAppear {
            if ProviderTemplate.popular.contains(where: { $0.id == defaultProviderID }) {
                selectedProviderID = defaultProviderID
                showFreeOnly = false
            }
        }
        .onChange(of: selectedProviderID) { _, newValue in
            models = []
            searchText = ""
            errorMessage = nil
            fetchedAt = nil
            showFreeOnly = false
        }
        .alert("Clipboard", isPresented: $isShowingCopyAlert) {
            Button("OK", role: .cancel) { copyMessage = nil }
        } message: { Text(copyMessage ?? "") }
    }

    private func copyRow(_ title: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(AppLocalization.string(title)).font(.system(size: 10, weight: .medium)).foregroundStyle(WalletColors.muted)
                Text(value).font(.system(size: 10, design: .monospaced)).foregroundStyle(WalletColors.primaryText)
                    .textSelection(.enabled).lineLimit(2).minimumScaleFactor(0.78)
            }
            Spacer(minLength: 0)
            Button { copy(value, label: title) } label: {
                Image(systemName: "doc.on.doc").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WalletColors.accent).padding(8)
                    .background(WalletColors.panelLight, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AppLocalization.format("Copy %@", AppLocalization.string(title)))
        }
    }

    private func modelCard(_ model: ProviderModelRecord) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        Text(model.displayName).font(.system(size: 13, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                            .lineLimit(2)
                        if model.isOfficiallyFree {
                            Text("Free").font(.system(size: 9, weight: .bold)).foregroundStyle(WalletColors.background)
                                .padding(.horizontal, 7).padding(.vertical, 4).background(WalletColors.accent, in: Capsule())
                        }
                    }
                    Text(model.id).font(.system(size: 10, design: .monospaced)).foregroundStyle(WalletColors.accent)
                        .textSelection(.enabled).lineLimit(2).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                Button { copy(model.id, label: "Model ID") } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(WalletColors.accent)
                        .padding(.horizontal, 9).padding(.vertical, 7)
                        .background(WalletColors.panelLight, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Copy model ID")
                .accessibilityHint(AppLocalization.format("Copy %@ to the clipboard", model.id))
            }
            if let pricingText = model.pricingText {
                Text(pricingText).font(.system(size: 9)).foregroundStyle(WalletColors.muted)
            }
            if let description = model.description, !description.isEmpty {
                Text(description).font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                    .lineLimit(3).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(13)
        .walletGlass(cornerRadius: 17, tintOpacity: 0.60)
    }

    @MainActor
    private func refreshDirectory() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let apiKey = store.catalogAPIKey(for: selectedProvider)
            let freshModels = try await ModelCatalogService.fetch(provider: selectedProvider, apiKey: apiKey)
            models = freshModels
            fetchedAt = Date()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func copy(_ value: String, label: String) {
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: value]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)]
        )
        copyMessage = AppLocalization.format("Copied %@.", AppLocalization.string(label))
        isShowingCopyAlert = true
    }
}

private struct BalanceHistoryPoint: Identifiable {
    let id: UUID
    let date: Date
    let amount: Double
}

private struct CrossProviderUsageTrends: View {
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

private struct SnapshotUsageTrendCard: View {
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

private struct FireworksTrendCard: View {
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

private struct SiliconFlowAccountSummary: View {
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

private struct TogetherUsageSummary: View {
    let metrics: TogetherUsageMetrics

    private var formattedTotal: String {
        "US$\(metrics.totalCostUSD.formatted(.number.precision(.fractionLength(2))))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Organization usage cost this month").font(.system(size: 11, weight: .medium)).foregroundStyle(WalletColors.muted)
                    Text(formattedTotal).font(.system(size: 27, weight: .bold, design: .rounded)).foregroundStyle(WalletColors.primaryText)
                }
                Spacer()
                Text("USD · Beta")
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

private struct FireworksUsageSummary: View {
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
                    Text(AppLocalization.string(metrics.dailyCosts.isEmpty ? "No cost records" : metrics.formattedTotalsByCurrency))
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

private struct OpenRouterUsageSummary: View {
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
        return "US$\(value.formatted(.number.precision(.fractionLength(2))))"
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

struct SettingsView: View {
    @AppStorage("apiwallet.forecastDays") private var warningDays = 3
    @AppStorage(WalletStore.defaultProviderIDKey) private var defaultProviderID = "openrouter"
    @AppStorage("apiwallet.themeMode") private var themeMode = WalletThemeMode.system.rawValue
    @AppStorage(WalletStore.notificationsEnabledKey) private var notificationsEnabled = false
    @AppStorage(WalletStore.lowBalanceThresholdKey) private var lowBalanceThresholdCNY = 10.0
    @State private var alertMessage: String?
    @State private var isShowingAlert = false

    private var notificationsBinding: Binding<Bool> {
        Binding(
            get: { notificationsEnabled },
            set: { newValue in
                guard newValue != notificationsEnabled else { return }
                if newValue {
                    Task {
                        let granted = await LocalBalanceNotifications.requestAuthorization()
                        if granted {
                            notificationsEnabled = true
                        } else {
                            notificationsEnabled = false
                            alertMessage = AppLocalization.string("System notification permission was not granted. Allow QuotaNook notifications in iPhone Settings > Notifications, then enable this option.")
                            isShowingAlert = true
                        }
                    }
                } else {
                    notificationsEnabled = false
                }
            }
        )
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 22) {
                pageTitle("Settings")
                SectionHeading(title: "Default Provider and Appearance")
                WalletCard {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Default Provider for New Accounts").font(.system(size: 14, weight: .medium)).foregroundStyle(WalletColors.primaryText)
                            Text("The popular list includes only OpenRouter, DeepSeek, OpenAI, Anthropic, and Google.")
                                .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            Picker("Default Provider", selection: $defaultProviderID) {
                                ForEach(ProviderTemplate.popular) { provider in
                                    Text(provider.name).tag(provider.id)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(WalletColors.accent)
                        }
                        Divider().overlay(WalletColors.stroke)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Appearance").font(.system(size: 14, weight: .medium)).foregroundStyle(WalletColors.primaryText)
                            Text("Follow the iOS light/dark mode, or use one of the dark themes below.")
                                .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            ForEach(WalletThemeMode.allCases) { mode in
                                Button {
                                    themeMode = mode.rawValue
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: mode == .system ? "circle.lefthalf.filled" : mode == .forest ? "leaf.fill" : "moon.stars.fill")
                                            .foregroundStyle(mode == .forest ? WalletColors.mint : WalletColors.blue)
                                            .frame(width: 30)
                                        Text(mode.title).foregroundStyle(WalletColors.primaryText)
                                        Spacer()
                                        if themeMode == mode.rawValue {
                                            Image(systemName: "checkmark.circle.fill")
                                        }
                                    }
                                    .padding(.horizontal, 10).frame(minHeight: 46)
                                    .background(themeMode == mode.rawValue ? WalletColors.accent.opacity(0.12) : Color.clear,
                                                in: RoundedRectangle(cornerRadius: 12))
                                }
                                .accessibilityAddTraits(themeMode == mode.rawValue ? .isSelected : [])
                            }
                        }
                    }
                }
                SectionHeading(title: "Balance outlook")
                WalletCard {
                    VStack(alignment: .leading, spacing: 14) {
                        Label("In-app warning window", systemImage: "calendar.badge.clock").font(.headline)
                        Picker("In-app warning window", selection: $warningDays) {
                            Text("Off").tag(0)
                            ForEach([1, 3, 7], id: \.self) { days in
                                Text(AppLocalization.format("%@ d", String(days))).tag(days)
                            }
                        }.pickerStyle(.segmented)
                        Text("Highlights DeepSeek balances projected to run out within this window. No notifications are sent.")
                            .font(.footnote).foregroundStyle(WalletColors.muted)
                    }
                }
                SectionHeading(title: "Low Balance Alert")
                WalletCard {
                    VStack(alignment: .leading, spacing: 14) {
                        ToggleRow(
                            title: "Balance Alert",
                            subtitle: "Check the CNY balance after manually refreshing DeepSeek",
                            isOn: notificationsBinding
                        )
                        Divider().overlay(WalletColors.stroke)
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Alert Threshold").font(.system(size: 14, weight: .medium)).foregroundStyle(WalletColors.primaryText)
                                Text("Alert when the RMB balance falls below this amount").font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            }
                            Spacer()
                            HStack(spacing: 4) {
                                Text("¥").foregroundStyle(WalletColors.muted)
                                TextField("10.00", value: $lowBalanceThresholdCNY, format: .number.precision(.fractionLength(0...2)))
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 76)
                                    .foregroundStyle(WalletColors.primaryText)
                            }
                            .font(.system(size: 14, weight: .semibold))
                        }
                        .padding(.vertical, 5)
                    }
                }
                Text("The app does not connect on a background schedule; a local notification is sent only when you manually refresh and the balance first falls below the threshold. No repeated alerts are sent while the balance remains below it.")
                    .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 3).padding(.top, -12)
                SectionHeading(title: "Data and Privacy")
                WalletCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("API Keys Stored in This Device's Keychain", systemImage: "lock.shield")
                            .font(.system(size: 14, weight: .medium)).foregroundStyle(WalletColors.primaryText)
                        Text("API keys are stored only in this device's Keychain. The model catalog accesses the five providers' official HTTPS APIs only when you manually refresh: the OpenRouter catalog is public; DeepSeek, OpenAI, Anthropic, and Google keys are retrieved only from their corresponding official hosts for the matching account. Keys are not forwarded to custom hosts, and cross-host redirects are blocked. Existing official balance/usage sync for DeepSeek, OpenRouter, SiliconFlow, Together, and Fireworks remains; Together is organization-level data that must be explicitly enabled. The app has no server of its own.")
                            .font(.system(size: 12)).foregroundStyle(WalletColors.muted).fixedSize(horizontal: false, vertical: true)
                    }
                }
                SectionHeading(title: "About")
                WalletCard {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("QuotaNook").font(.system(size: 14, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                            Spacer()
                        Text("0.9.0 · Preview").font(.system(size: 12)).foregroundStyle(WalletColors.muted)
                        }
                        Text("Balance APIs do not provide exact billing-spend data; balance differences are estimation clues only. SiliconFlow's unit is unspecified; Together is Beta organization-level usage and does not represent per-key usage or a payable bill.")
                            .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                    }
                }
                Spacer(minLength: 20)
            }
            .padding(.horizontal, 22).padding(.top, 22).padding(.bottom, 22)
        }
        .alert("QuotaNook", isPresented: $isShowingAlert) {
            Button("OK", role: .cancel) { alertMessage = nil }
        } message: { Text(alertMessage ?? "") }
    }
}

private struct ToggleRow: View {
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(AppLocalization.string(title)).font(.system(size: 14, weight: .medium)).foregroundStyle(WalletColors.primaryText)
                Text(AppLocalization.string(subtitle)).font(.system(size: 11)).foregroundStyle(WalletColors.muted)
            }
            Spacer()
            Toggle(AppLocalization.string(title), isOn: $isOn).labelsHidden().tint(WalletColors.accent)
        }
        .padding(.vertical, 6)
    }
}

struct ProviderBadge: View {
    let name: String
    var providerID: String? = nil
    var size: CGFloat = 42

    private var brandKey: String { (providerID ?? name).lowercased() }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.30, style: .continuous).fill(badgeColor.opacity(0.16))
            Image(systemName: symbol)
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(badgeColor)
        }
        .frame(width: size, height: size)
        .overlay(RoundedRectangle(cornerRadius: size * 0.30, style: .continuous).stroke(badgeColor.opacity(0.22), lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AppLocalization.format("%@ icon", name))
    }

    private var symbol: String {
        switch brandKey {
        case let value where value.contains("deepseek"): return "sparkles"
        case let value where value.contains("openai"): return "circle.hexagongrid.fill"
        case let value where value.contains("anthropic"): return "asterisk"
        case let value where value.contains("gemini") || value.contains("google"): return "sparkle"
        case let value where value.contains("openrouter"): return "point.3.connected.trianglepath.dotted"
        case let value where value.contains("siliconflow"): return "waveform.path"
        case let value where value.contains("together"): return "person.3.sequence.fill"
        case let value where value.contains("fireworks"): return "flame.fill"
        default: return "key.horizontal.fill"
        }
    }

    private var badgeColor: Color {
        switch brandKey {
        case let value where value.contains("deepseek"): return WalletColors.blue
        case let value where value.contains("openai"): return WalletColors.mint
        case let value where value.contains("anthropic"): return WalletColors.warning
        case let value where value.contains("gemini") || value.contains("google"): return WalletColors.cyan
        case let value where value.contains("openrouter"): return WalletColors.purple
        case let value where value.contains("siliconflow"): return WalletColors.cyan
        case let value where value.contains("together"): return WalletColors.mint
        case let value where value.contains("fireworks"): return WalletColors.warning
        default: return WalletColors.accent
        }
    }
}

private func pageTitle(_ title: String) -> some View {
    Text(AppLocalization.string(title)).font(.system(size: 25, weight: .bold)).foregroundStyle(WalletColors.primaryText)
}
