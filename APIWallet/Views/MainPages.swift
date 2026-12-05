import SwiftUI
import Charts
import UIKit
import UniformTypeIdentifiers

struct HomeView: View {
    @EnvironmentObject private var store: WalletStore
    @State private var alertMessage: String?
    @State private var isShowingAlert = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                pageHeader
                balanceSummary
                overviewStats
                accountEntry
                Text("仅读取已启用账户的官方数据；余额与用量分开展示。")
                    .font(.footnote)
                    .foregroundStyle(WalletColors.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 3)
                Spacer(minLength: 8)
            }
            .padding(.horizontal, 22)
            .padding(.top, 18)
            .padding(.bottom, 56)
        }
        .alert("QuotaNook", isPresented: $isShowingAlert) {
            Button("好", role: .cancel) { alertMessage = nil }
        } message: { Text(alertMessage ?? "") }
    }

    private var overviewStats: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeading(title: "账户概览", trailing: "\(store.accounts.count) 个")
            WalletCard {
                HStack(spacing: 0) {
                    summaryMetric(title: "账户", value: "\(store.accounts.count)", symbol: "key.horizontal")
                    Divider().overlay(WalletColors.stroke).frame(height: 38).padding(.horizontal, 12)
                    summaryMetric(title: "启用读取", value: "\(store.accounts.filter(\.monitoringEnabled).count)", symbol: "arrow.triangle.2.circlepath")
                    Divider().overlay(WalletColors.stroke).frame(height: 38).padding(.horizontal, 12)
                    summaryMetric(title: "已同步", value: "\(store.accounts.filter { $0.lastUpdated != nil }.count)", symbol: "checkmark.circle")
                }
            }
        }
    }

    private func summaryMetric(title: String, value: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(WalletColors.accent)
            Text(value).font(.system(size: 20, weight: .semibold, design: .rounded)).foregroundStyle(WalletColors.primaryText)
            Text(title).font(.system(size: 10, weight: .medium)).foregroundStyle(WalletColors.muted).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var accountEntry: some View {
        Button { store.selectedTab = .accounts } label: {
            HStack(spacing: 12) {
                Image(systemName: store.accounts.isEmpty ? "plus" : "square.stack.3d.up")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(WalletColors.accent)
                    .frame(width: 38, height: 38)
                    .background(WalletColors.panelLight, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(store.accounts.isEmpty ? "添加第一个 API 账户" : "管理 API 账户")
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                    Text(store.accounts.isEmpty ? "在账户页保存 Key 并选择服务商" : "查看账户状态、Key 与单账户用量")
                        .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                }
                Spacer(minLength: 4)
                Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(WalletColors.muted)
            }
            .padding(14)
            .background(WalletColors.panel, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous).stroke(WalletColors.stroke.opacity(0.7), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var pageHeader: some View {
        HStack(spacing: 9) {
            Text("Q").font(.system(size: 15, weight: .black, design: .rounded))
                .foregroundStyle(WalletColors.background).frame(width: 34, height: 34)
                .background(WalletColors.accent, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text("QuotaNook").font(.system(size: 21, weight: .bold)).foregroundStyle(WalletColors.primaryText)
                Text("账户与用量概览").font(.system(size: 9, weight: .medium)).foregroundStyle(WalletColors.muted)
            }
            Spacer()
            Button {
                Task { await refreshBalancesAndReport() }
            } label: {
                HStack(spacing: 6) {
                    if store.isRefreshing {
                        ProgressView().tint(WalletColors.accent)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                    Text(store.isRefreshing ? "刷新中" : "刷新")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(WalletColors.accent)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(WalletColors.stroke, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(store.isRefreshing)
            .accessibilityLabel("手动刷新官方数据")
            .accessibilityHint("查询已启用账户的余额、Key 用量、账户字段、Fireworks SELF 费用或 Together 组织级月用量")
        }
        .padding(.vertical, 6)
    }

    @MainActor
    private func refreshBalancesAndReport() async {
        guard !store.isRefreshing else { return }
        alertMessage = await store.refreshBalances()
        isShowingAlert = alertMessage != nil
    }

    private var balanceSummary: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("官方账户余额").font(.system(size: 14, weight: .medium)).foregroundStyle(WalletColors.primaryText.opacity(0.82))
                Spacer()
                Text("按币种分列").font(.system(size: 11, weight: .semibold)).foregroundStyle(WalletColors.primaryText.opacity(0.84))
                    .padding(.horizontal, 12).padding(.vertical, 6).background(WalletColors.primaryText.opacity(0.10), in: Capsule())
            }
            if store.currencyBalanceTotals.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("暂无官方余额数据")
                        .font(.system(size: 21, weight: .semibold, design: .rounded)).foregroundStyle(WalletColors.primaryText)
                    Text("未返回不代表余额为 0；Key 额度见账户卡片。")
                        .font(.footnote).foregroundStyle(WalletColors.primaryText.opacity(0.72))
                }
                .padding(.top, 13)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 12) {
                    ForEach(store.currencyBalanceTotals) { total in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(total.currency).font(.system(size: 10, weight: .semibold)).foregroundStyle(WalletColors.accent)
                            Text(total.formattedAmount)
                                .font(.system(.title3, design: .rounded, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                                .lineLimit(1).minimumScaleFactor(0.78)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.top, 14)
            }
            Text("仅汇总官方返回的余额，按原币种展示、不换算；Key 额度、组织用量和未知单位字段分开显示。")
                .font(.footnote).foregroundStyle(WalletColors.primaryText.opacity(0.66))
                .fixedSize(horizontal: false, vertical: true).lineSpacing(2).padding(.top, 8)
            Rectangle().fill(WalletColors.primaryText.opacity(0.12)).frame(height: 1).padding(.vertical, 16)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("已更新账户").font(.system(size: 12)).foregroundStyle(WalletColors.primaryText.opacity(0.68))
                    Text("\(store.accounts.filter { $0.lastUpdated != nil }.count) / \(store.accounts.count)")
                        .font(.system(size: 20, weight: .semibold, design: .rounded)).foregroundStyle(WalletColors.primaryText)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Label(store.isRefreshing ? "读取中" : "手动读取", systemImage: store.isRefreshing ? "arrow.triangle.2.circlepath" : "checkmark.arrow.trianglehead.counterclockwise")
                        .font(.system(size: 11)).foregroundStyle(WalletColors.accent)
                    Text("不读取账单消费").font(.system(size: 10)).foregroundStyle(WalletColors.primaryText.opacity(0.66))
                }
            }
        }
        .padding(18)
        .background {
            LinearGradient(colors: [WalletColors.accent.opacity(0.22), WalletColors.panel], startPoint: .topLeading, endPoint: .bottomTrailing)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(WalletColors.stroke, lineWidth: 1))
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
                        Text("账户余额、Key 额度、认证主体费用和组织级用量保持分开显示；官方未返回的币种或单位不会推算为 0。")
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
            "账户管理",
            isPresented: $isShowingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("删除账户和 Key", role: .destructive) {
                if let account = accountPendingDelete {
                    do { try store.deleteAccount(account) }
                    catch {
                        alertMessage = "密钥删除失败，账户仍保留。\(error.localizedDescription)"
                        isShowingAlert = true
                    }
                }
                accountPendingDelete = nil
            }
            Button("取消", role: .cancel) { accountPendingDelete = nil }
        } message: {
            Text(accountPendingDelete?.name ?? "")
        }
        .alert("QuotaNook", isPresented: $isShowingAlert) {
            Button("好", role: .cancel) { alertMessage = nil }
        } message: { Text(alertMessage ?? "") }
    }

    private var pageHeader: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("账户").font(.system(size: 27, weight: .bold, design: .rounded)).foregroundStyle(WalletColors.primaryText)
                Text("管理 API Key，点账户查看数据与趋势").font(.system(size: 11)).foregroundStyle(WalletColors.muted)
            }
            Spacer()
            Button { showingAdd = true } label: {
                Label("添加", systemImage: "plus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WalletColors.background)
                    .padding(.horizontal, 13).padding(.vertical, 10)
                    .background(WalletColors.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("添加 API 账户")
        }
        .padding(.vertical, 5)
    }

    private var emptyState: some View {
        WalletCard {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: "key.horizontal").font(.system(size: 27)).foregroundStyle(WalletColors.accent)
                Text("还没有 API 账户").font(.system(size: 17, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                Text("先添加一个服务商账户。API Key 只保存在本机 Keychain。")
                    .font(.system(size: 12)).foregroundStyle(WalletColors.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Button { showingAdd = true } label: {
                    Label("添加账户", systemImage: "plus")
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
                        Text("模型目录").font(.system(size: 14, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                        Text("搜索 OpenRouter、DeepSeek、OpenAI、Anthropic 与 Google")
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
                alertMessage = "这个账户还没有保存 API Key。添加账户时可在本机保存密钥。"
                isShowingAlert = true
                return
            }
            UIPasteboard.general.setItems(
                [[UTType.utf8PlainText.identifier: key]],
                options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)]
            )
            alertMessage = "API Key 已复制到剪贴板。"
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
        alertMessage = "API Base URL 已复制到剪贴板。"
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
                    Text("账户已不存在").font(.system(size: 17, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                    Text("它可能已从账户列表中删除。返回后可选择其他账户。")
                        .font(.system(size: 12)).foregroundStyle(WalletColors.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(24)
                .background(WalletColors.background.ignoresSafeArea())
            }
        }
        .navigationTitle(account?.name ?? "账户详情")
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

    private var metricTitle: String {
        if account.isFireworksAccount { return "近 30 日 · SELF" }
        if account.isOpenRouterAccount { return account.openRouterMetrics?.effectiveBudgetScope == nil ? "Key 额度余量" : "生效预算余量" }
        if account.isSiliconFlowAccount { return "totalBalance · 单位未知" }
        if account.isTogetherAIAccount { return "本月组织用量" }
        return "当前余额"
    }

    private var metricValue: String {
        if account.isFireworksAccount {
            guard let metrics = account.fireworksUsageMetrics else { return "未同步" }
            return metrics.dailyCosts.isEmpty ? "无费用记录" : metrics.formattedTotalsByCurrency
        }
        if account.isOpenRouterAccount {
            guard let metrics = account.openRouterMetrics else { return "未同步" }
            if metrics.effectiveBudgetScope != nil { return money(metrics.effectiveBudgetRemaining) }
            return metrics.limitRemaining.map { money($0) } ?? "未设上限"
        }
        if account.isSiliconFlowAccount {
            guard let value = account.siliconFlowMetrics?.totalBalance else { return "未同步" }
            return value.formatted(.number.precision(.fractionLength(0...6)))
        }
        if account.isTogetherAIAccount {
            guard let value = account.togetherUsageMetrics?.totalCostUSD else { return "未同步" }
            return money(value)
        }
        return account.formattedBalance()
    }

    private var statusText: String {
        if !hasKey { return "无 Key" }
        if !account.monitoringEnabled { return "仅保存" }
        if account.lastSyncError != nil { return "读取失败" }
        return account.lastUpdated == nil ? "待刷新" : "已同步"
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
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 11) {
                            ProviderBadge(name: account.name, providerID: account.providerIconID, size: 40)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(account.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                                Text(account.baseURL).font(.system(size: 10)).foregroundStyle(WalletColors.muted).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(WalletColors.muted)
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(metricTitle).font(.system(size: 10, weight: .medium)).foregroundStyle(WalletColors.muted)
                            Spacer(minLength: 4)
                            Text(metricValue).font(.system(size: 15, weight: .semibold, design: .rounded))
                                .foregroundStyle(WalletColors.primaryText).lineLimit(1).minimumScaleFactor(0.72)
                        }
                        HStack(spacing: 6) {
                            Circle().fill(statusColor).frame(width: 6, height: 6)
                            Text(statusText).font(.system(size: 10, weight: .medium)).foregroundStyle(statusColor)
                            Spacer()
                            Text(account.lastUpdated.map(WalletDateFormat.localDateTime) ?? "尚未同步")
                                .font(.system(size: 9)).foregroundStyle(WalletColors.muted).lineLimit(1)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Menu {
                    Button(action: onCopy) { Label("复制 API Key", systemImage: "doc.on.doc") }
                    Button(action: onCopyBaseURL) { Label("复制 API Base URL", systemImage: "doc.on.doc") }
                    Button(action: onEdit) { Label("编辑账户", systemImage: "pencil") }
                    Button(role: .destructive, action: onDelete) { Label("删除账户和 Key", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(WalletColors.muted)
                        .frame(width: 32, height: 32)
                        .background(WalletColors.panelLight, in: Circle())
                }
                .accessibilityLabel("管理账户")
            }
        }
    }

    private func money(_ value: Double) -> String {
        "US$\(value.formatted(.number.precision(.fractionLength(2))))"
    }
    private func money(_ value: Double?) -> String {
        guard let value else { return "—" }
        return money(value)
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
                            .accessibilityLabel("复制 API Key")
                            Menu {
                                Button(action: onEdit) {
                                    Label("编辑账户", systemImage: "pencil")
                                }
                                Button(role: .destructive, action: onDelete) {
                                    Label("删除账户和 Key", systemImage: "trash")
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(WalletColors.muted)
                                    .padding(8)
                                    .background(WalletColors.panelLight, in: Circle())
                            }
                            .accessibilityLabel("管理账户")
                        }
                    }
                }
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        if account.isFireworksAccount {
                            Text("近 30 日费用总额 · SELF")
                                .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            Text(account.fireworksUsageMetrics.map { $0.dailyCosts.isEmpty ? "无费用记录" : $0.formattedTotalsByCurrency } ?? "未同步")
                                .font(.system(.title3, design: .rounded, weight: .semibold))
                                .foregroundStyle(account.fireworksUsageMetrics == nil ? WalletColors.muted : WalletColors.primaryText)
                                .lineLimit(1).minimumScaleFactor(0.72)
                            Text("当前认证主体 · 非余额")
                                .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                        } else if account.isOpenRouterAccount {
                            Text(account.openRouterMetrics?.effectiveBudgetScope == nil ? "Key 额度余量" : "生效预算余量")
                                .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            Text(openRouterRemainingText)
                                .font(.system(.title3, design: .rounded, weight: .semibold))
                                .foregroundStyle(account.openRouterMetrics == nil ? WalletColors.muted : WalletColors.primaryText)
                                .lineLimit(1).minimumScaleFactor(0.78)
                            Text("本月用量  \(money(account.openRouterMetrics?.usageMonthly))")
                                .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                        } else if account.isSiliconFlowAccount {
                            Text("totalBalance · 单位未注明")
                                .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            Text(account.siliconFlowMetrics == nil ? "未同步" : rawMetric(account.siliconFlowMetrics?.totalBalance))
                                .font(.system(.title3, design: .rounded, weight: .semibold))
                                .foregroundStyle(account.siliconFlowMetrics == nil ? WalletColors.muted : WalletColors.primaryText)
                                .lineLimit(1).minimumScaleFactor(0.78)
                            Text("SiliconFlow 官方原始字段")
                                .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                        } else if account.isTogetherAIAccount {
                            Text("组织当月用量 · USD")
                                .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            Text(account.togetherUsageMetrics.map { money($0.totalCostUSD) } ?? "未同步")
                                .font(.system(.title3, design: .rounded, weight: .semibold))
                                .foregroundStyle(account.togetherUsageMetrics == nil ? WalletColors.muted : WalletColors.primaryText)
                                .lineLimit(1).minimumScaleFactor(0.78)
                            Text("组织级 · 非单 Key 用量 · Beta")
                                .font(.system(size: 10)).foregroundStyle(WalletColors.warning)
                        } else {
                            Text("当前余额").font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            Text(account.formattedBalance())
                                .font(.system(.title3, weight: .semibold)).foregroundStyle(account.primaryBalance == nil ? WalletColors.muted : WalletColors.primaryText)
                                .lineLimit(1).minimumScaleFactor(0.78)
                            if let primary = account.primaryBalance {
                                Text("赠额 \(primary.symbol)\(String(format: "%.2f", primary.grantedBalance)) · 充值 \(primary.symbol)\(String(format: "%.2f", primary.toppedUpBalance))")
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
                            Text("按 UTC 日").font(.system(size: 9)).foregroundStyle(WalletColors.muted)
                        }
                        .frame(width: 72, height: 30)
                    } else if account.isOpenRouterAccount {
                        VStack(alignment: .trailing, spacing: 3) {
                            Text("UTC").font(.system(size: 10, weight: .semibold)).foregroundStyle(WalletColors.accent)
                            Text("日 · 周 · 月").font(.system(size: 9)).foregroundStyle(WalletColors.muted)
                        }
                        .frame(width: 72, height: 30)
                    } else if account.isSiliconFlowAccount {
                        VStack(alignment: .trailing, spacing: 3) {
                            Image(systemName: "info.circle").font(.system(size: 14)).foregroundStyle(WalletColors.accent)
                            Text("单位未知").font(.system(size: 9)).foregroundStyle(WalletColors.muted)
                        }
                        .frame(width: 72, height: 30)
                    } else if account.isTogetherAIAccount {
                        VStack(alignment: .trailing, spacing: 3) {
                            Text("USD").font(.system(size: 10, weight: .semibold)).foregroundStyle(WalletColors.accent)
                            Text("组织 · Beta").font(.system(size: 9)).foregroundStyle(WalletColors.muted)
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
                    metadataCell(account.isOpenRouterAccount || account.isTogetherAIAccount || account.isFireworksAccount ? "用量读取" : account.isSiliconFlowAccount ? "账户字段" : "余额快照", value: account.isFireworksAccount ? (account.fireworksUsageMetrics == nil ? "SELF 待查" : "认证主体费用") : account.isOpenRouterAccount ? (account.openRouterMetrics == nil ? "未同步" : "官方 Key") : account.isSiliconFlowAccount ? (account.siliconFlowMetrics == nil ? "未同步" : "官方 API") : account.isTogetherAIAccount ? (account.togetherUsageMetrics == nil ? "Beta 待查" : "组织级 USD") : "\(account.balanceSnapshots.count) 次")
                    Divider().overlay(WalletColors.stroke).frame(height: 28)
                    metadataCell("调用状态", value: availabilityText)
                    Divider().overlay(WalletColors.stroke).frame(height: 28)
                    metadataCell("最近同步", value: account.lastUpdated.map(WalletDateFormat.localDateTime) ?? "未同步")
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
            text = "无密钥"
            color = WalletColors.muted
        } else if !account.monitoringEnabled {
            text = "仅保存"
            color = WalletColors.muted
        } else if account.isFireworksAccount, account.lastSyncError != nil {
            text = "读取失败"
            color = WalletColors.warning
        } else if account.isFireworksAccount, account.fireworksUsageMetrics != nil {
            text = "SELF 成本"
            color = WalletColors.mint
        } else if account.isFireworksAccount {
            text = "SELF 待查"
            color = WalletColors.accent
        } else if account.isOpenRouterAccount, account.openRouterMetrics != nil {
            text = "已读取"
            color = WalletColors.mint
        } else if account.isSiliconFlowAccount, account.siliconFlowMetrics != nil {
            text = "已读取"
            color = WalletColors.mint
        } else if account.isTogetherAIAccount, account.lastSyncError != nil {
            text = "读取失败"
            color = WalletColors.warning
        } else if account.isTogetherAIAccount, account.togetherUsageMetrics != nil {
            text = "组织数据"
            color = WalletColors.mint
        } else if account.isTogetherAIAccount {
            text = account.monitoringEnabled ? "Beta 待查" : "未启用"
            color = account.monitoringEnabled ? WalletColors.accent : WalletColors.muted
        } else if let available = account.isAvailableForRequests {
            text = available ? "可调用" : "余额不足"
            color = available ? WalletColors.mint : WalletColors.warning
        } else {
            text = (account.isDeepSeekAccount || account.isOpenRouterAccount || account.isSiliconFlowAccount || account.isTogetherAIAccount || account.isFireworksAccount) ? "待刷新" : "仅保存"
            color = (account.isDeepSeekAccount || account.isOpenRouterAccount || account.isSiliconFlowAccount || account.isTogetherAIAccount || account.isFireworksAccount) ? WalletColors.accent : WalletColors.muted
        }
        return Text(text).font(.system(size: 10, weight: .medium)).foregroundStyle(color)
            .padding(.horizontal, 9).padding(.vertical, 6)
            .background(WalletColors.panelLight, in: Capsule())
    }

    private var availabilityText: String {
        if account.isFireworksAccount {
            return account.fireworksUsageMetrics == nil ? (account.monitoringEnabled ? "SELF 待查" : "未启用") : "SELF 认证主体"
        }
        if account.isOpenRouterAccount {
            return account.openRouterMetrics == nil ? "未查询" : "Key 级数据"
        }
        if account.isSiliconFlowAccount {
            return account.siliconFlowMetrics == nil ? "未查询" : "官方账户字段"
        }
        if account.isTogetherAIAccount {
            return account.togetherUsageMetrics == nil ? (account.monitoringEnabled ? "Beta 待查" : "未启用") : "组织级 USD"
        }
        guard let available = account.isAvailableForRequests else { return "未查询" }
        return available ? "可用" : "不足"
    }

    private var openRouterRemainingText: String {
        guard let metrics = account.openRouterMetrics else { return "未同步" }
        if metrics.effectiveBudgetScope != nil {
            return metrics.effectiveBudgetRemaining.map { money($0) } ?? "—"
        }
        guard let remaining = metrics.limitRemaining else { return "Key 未设上限" }
        return money(remaining)
    }

    private func money(_ value: Double?) -> String {
        guard let value else { return "—" }
        return "US$\(value.formatted(.number.precision(.fractionLength(2))))"
    }

    private func metadataCell(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 9)).foregroundStyle(WalletColors.muted)
            Text(value).font(.system(size: 10, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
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
        .accessibilityLabel(values.count > 1 ? "余额历史趋势" : "尚无余额趋势")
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
                        pageTitle("模型")
                        Spacer()
                        if !models.isEmpty {
                            Text("已加载 \(models.count) 个")
                                .font(.system(size: 11, weight: .medium)).foregroundStyle(WalletColors.muted)
                        }
                    }
                    Text("搜索五家热门服务商的官方模型目录。")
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
                        TextField("搜索模型名称、ID 或描述", text: $searchText)
                            .font(.system(size: 13))
                            .foregroundStyle(WalletColors.primaryText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if !searchText.isEmpty {
                            Button { searchText = "" } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(WalletColors.muted)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("清除搜索")
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(WalletColors.stroke, lineWidth: 1))

                    WalletCard {
                        VStack(alignment: .leading, spacing: 13) {
                            HStack(spacing: 11) {
                                ProviderBadge(name: selectedProvider.name, size: 42)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(selectedProvider.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                                    Text(selectedProvider.catalogRequiresAPIKey ? "官方只读目录 · 需已保存该厂商 Key" : "官方公开目录 · 无需 API Key")
                                        .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                                }
                                Spacer()
                            }
                            Divider().overlay(WalletColors.stroke)
                            copyRow("API 基础地址", value: selectedProvider.baseURL)
                            copyRow("模型目录 API", value: selectedProvider.officialModelsURL)
                            HStack(spacing: 10) {
                                Link(destination: URL(string: selectedProvider.officialDocsURL)!) {
                                    Label("官方文档", systemImage: "book.closed")
                                }
                                Link(destination: URL(string: selectedProvider.apiKeyURL)!) {
                                    Label("注册 / 管理 Key", systemImage: "arrow.up.right.square")
                                }
                            }
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(WalletColors.accent)
                        }
                    }

                    if selectedProviderID == "openrouter" {
                        Toggle(isOn: $showFreeOnly) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("只显示免费模型").font(.system(size: 13, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                                Text("按官方 :free 标识或输入、输出价格均为 0 筛选")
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
                            Text(isLoading ? "读取官方目录中…" : models.isEmpty ? "读取官方模型目录" : "刷新官方模型目录")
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
                                Text(fetchedAt == nil ? "尚未加载模型清单" : "官方目录暂时为空")
                                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                                Text(fetchedAt != nil
                                     ? "官方接口已成功返回，但当前没有可显示的模型。可稍后手动刷新重试。"
                                     : selectedProvider.catalogRequiresAPIKey
                                        ? "保存该厂商的 API Key 后，点上方按钮读取官方只读模型目录。不会调用模型推理，也不会自动测试密钥。"
                                        : "OpenRouter 模型目录无需 Key。点上方按钮即可读取官方模型名称、ID 和价格信息。")
                                    .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        SectionHeading(title: "模型", trailing: "显示 \(visibleModels.count) / \(models.count) 个")
                        if visibleModels.isEmpty {
                            WalletCard {
                                Text(searchText.isEmpty
                                     ? "当前目录没有符合免费筛选条件的模型；可关闭筛选查看完整清单。"
                                     : "没有匹配的模型，试试更短的名称或模型 ID。")
                                    .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            }
                        }
                        ForEach(visibleModels) { model in
                            modelCard(model)
                        }
                        if let fetchedAt {
                            Text("目录更新时间：\(WalletDateFormat.localDateTime(fetchedAt)) · 来源：\(selectedProvider.officialModelsURL)")
                                .font(.system(size: 9)).foregroundStyle(WalletColors.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Text("模型列表只在你点击刷新时读取；API Key 只从本机 Keychain 取出，并只发往对应厂商官方 HTTPS 主机。免费标记仅对 OpenRouter 按其官方目录字段判断；其他厂商没有可直接套用的统一免费字段。")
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
        .alert("剪贴板", isPresented: $isShowingCopyAlert) {
            Button("好", role: .cancel) { copyMessage = nil }
        } message: { Text(copyMessage ?? "") }
    }

    private func copyRow(_ title: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 10, weight: .medium)).foregroundStyle(WalletColors.muted)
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
            .accessibilityLabel("复制\(title)")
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
                            Text("免费").font(.system(size: 9, weight: .bold)).foregroundStyle(WalletColors.background)
                                .padding(.horizontal, 7).padding(.vertical, 4).background(WalletColors.accent, in: Capsule())
                        }
                    }
                    Text(model.id).font(.system(size: 10, design: .monospaced)).foregroundStyle(WalletColors.accent)
                        .textSelection(.enabled).lineLimit(2).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                Button { copy(model.id, label: "模型 ID") } label: {
                    Label("复制", systemImage: "doc.on.doc")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(WalletColors.accent)
                        .padding(.horizontal, 9).padding(.vertical, 7)
                        .background(WalletColors.panelLight, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("复制模型 ID")
                .accessibilityHint("将 \(model.id) 复制到剪贴板")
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
        .background(WalletColors.panel, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).stroke(WalletColors.stroke.opacity(0.7), lineWidth: 1))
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
        copyMessage = "已复制\(label)。"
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
            SectionHeading(title: "跨服务商用量趋势", trailing: "原始口径分列")
            if trendAccounts.isEmpty {
                WalletCard {
                    Text("目前还没有已支持用量趋势的账户。OpenRouter、Together AI 和 Fireworks 的数据可在成功刷新后显示。")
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
            Text("OpenRouter 是 Key 级 UTC 日用量观测；Together 是组织级当月 USD 成本观测；Fireworks 是当前认证主体 SELF 的 UTC 日成本。各曲线不跨服务商相加。OpenRouter 与 Together 的本机历史从本版本后的成功刷新开始，不回填；空白不代表 0。")
                .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct SnapshotUsageTrendCard: View {
    let account: ProviderAccount
    let metric: UsageTrendMetric

    private var title: String {
        metric == .openRouterDailyUsage ? "Key 级 · UTC 日用量观测" : "组织级 · 当月 USD 用量观测"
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
                        Text(title).font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                    }
                    Spacer(minLength: 4)
                    Text("USD").font(.system(size: 10, weight: .semibold)).foregroundStyle(WalletColors.accent)
                }
                if let latest {
                    HStack(alignment: .firstTextBaseline) {
                        Text("US$\(latest.valueUSD.formatted(.number.precision(.fractionLength(2))))")
                            .font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(WalletColors.primaryText)
                        Spacer()
                        Text("最近 \(points.count) 次采样")
                            .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                    }
                    if points.count > 1 {
                        Chart(points) { point in
                            LineMark(x: .value("采样时间", point.capturedAt), y: .value("USD", point.valueUSD))
                                .interpolationMethod(.catmullRom)
                                .foregroundStyle(WalletColors.accent)
                            PointMark(x: .value("采样时间", point.capturedAt), y: .value("USD", point.valueUSD))
                                .foregroundStyle(WalletColors.accent)
                        }
                        .chartYScale(domain: .automatic(includesZero: true))
                        .chartXAxis {
                            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                                AxisGridLine().foregroundStyle(WalletColors.stroke.opacity(0.6))
                                AxisValueLabel(format: .dateTime.month(.twoDigits).day().locale(Locale(identifier: "zh_CN")))
                                    .foregroundStyle(WalletColors.muted)
                            }
                        }
                        .frame(height: 112)
                    } else {
                        Text("首条观测已保存；后续成功刷新会逐步形成趋势。")
                            .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                    }
                    Text("更新时间：\(WalletDateFormat.localDateTime(latest.capturedAt)) · 官方范围保持不变")
                        .font(.system(size: 9)).foregroundStyle(WalletColors.muted)
                } else {
                    Text(account.monitoringEnabled
                         ? "尚无成功采样；下一次刷新后从此刻开始记录，不回填历史。"
                         : "此账户未启用实时读取；启用并成功刷新后才会开始本机留存。")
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
                        Text("SELF · 近 30 个 UTC 日成本").font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                    }
                    Spacer(minLength: 4)
                    Text("按币种分列").font(.system(size: 9, weight: .semibold)).foregroundStyle(WalletColors.accent)
                }
                if let metrics, !metrics.dailyCosts.isEmpty {
                    Text(metrics.formattedTotalsByCurrency)
                        .font(.system(size: 17, weight: .semibold, design: .rounded)).foregroundStyle(WalletColors.primaryText)
                    ForEach(currencies, id: \.self) { currency in
                        let dailyPoints = points(for: currency)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(currency).font(.system(size: 9, weight: .semibold)).foregroundStyle(WalletColors.muted)
                            Chart(dailyPoints) { point in
                                BarMark(x: .value("UTC 日", point.day), y: .value(currency, point.amount))
                                    .foregroundStyle(WalletColors.accent)
                            }
                            .chartYScale(domain: .automatic(includesZero: true))
                            .chartXAxis {
                                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                                    AxisGridLine().foregroundStyle(WalletColors.stroke.opacity(0.6))
                                    AxisValueLabel(format: Date.FormatStyle(date: .omitted, time: .omitted, locale: Locale(identifier: "zh_CN"), calendar: Calendar(identifier: .gregorian), timeZone: TimeZone(secondsFromGMT: 0)!).month(.twoDigits).day())
                                        .foregroundStyle(WalletColors.muted)
                                }
                            }
                            .frame(height: 92)
                        }
                    }
                    Text("当前认证主体 SELF · 非余额；费用可能延迟，当前 UTC 日可能不完整。")
                        .font(.system(size: 9)).foregroundStyle(WalletColors.muted)
                } else {
                    Text(account.monitoringEnabled
                         ? "尚无成功的 Fireworks 成本读取；刷新后会显示官方近 30 日数据。"
                         : "此账户未启用实时读取；启用并成功刷新后才会显示官方近 30 日数据。")
                        .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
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
                    pageTitle("用量与余额")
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
                    if account.isFireworksAccount {
                        FireworksTrendCard(account: account)
                    } else if account.isOpenRouterAccount {
                        SnapshotUsageTrendCard(account: account, metric: .openRouterDailyUsage)
                    } else if account.isTogetherAIAccount {
                        SnapshotUsageTrendCard(account: account, metric: .togetherMonthToDate)
                    }
                }
                Text(selectedAccount?.isFireworksAccount == true
                     ? "近 30 日 Fireworks SELF 成本，按 UTC 日汇总。属于当前认证主体，不是单 Key 或组织余额；数据可能延迟。"
                     : selectedAccount?.isOpenRouterAccount == true
                     ? "显示当前 Key 的额度余量及 UTC 日／周／月用量，不是账户余额。"
                     : selectedAccount?.isSiliconFlowAccount == true
                        ? "保留 SiliconFlow 官方原始字段；公开 Schema 未注明单位，不加货币符号或纳入余额合计。"
                     : selectedAccount?.isDeepSeekAccount == true
                            ? "余额快照仅反映变化，不是账单消费；充值或赠额也会影响差额。"
                     : selectedAccount?.isTogetherAIAccount == true
                                ? "Beta 组织级当月 USD 用量，不是单 Key／项目账单；数据可能延迟，且与余额分开。"
                                : "此服务商尚未接入官方用量接口；API Key 仅保存在本机。")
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
                    title: selectedAccount?.isFireworksAccount == true ? "Fireworks SELF 按日成本" : selectedAccount?.isOpenRouterAccount == true ? "OpenRouter 官方用量" : selectedAccount?.isSiliconFlowAccount == true ? "SiliconFlow 账户字段" : selectedAccount?.isTogetherAIAccount == true ? "Together 组织级用量" : selectedAccount?.isDeepSeekAccount == true ? "DeepSeek 余额趋势" : "实时数据",
                    trailing: selectedAccount?.isFireworksAccount == true ? "SELF · 按接口币种" : selectedAccount?.isTogetherAIAccount == true ? "USD · Beta" : selectedAccount?.isOpenRouterAccount == true ? "USD" : selectedAccount?.isSiliconFlowAccount == true ? "单位未注明" : selectedAccount?.isDeepSeekAccount == true ? "\(currency)" : "待接入"
                )
                WalletCard {
                    if selectedAccount?.isFireworksAccount == true {
                        if let metrics = selectedAccount?.fireworksUsageMetrics {
                            FireworksUsageSummary(metrics: metrics)
                        } else {
                            VStack(alignment: .leading, spacing: 10) {
                                Image(systemName: "chart.xyaxis.line").font(.system(size: 26)).foregroundStyle(WalletColors.accent)
                                Text("尚无 Fireworks SELF 成本数据").font(.system(size: 15, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                                Text("填写 Account ID 和 API Key 后，在总览手动刷新；只会读取当前认证主体的按日费用。")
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
                                Text("还没有官方用量数据").font(.system(size: 15, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                                Text("添加 OpenRouter API Key 后，在总览手动刷新即可读取当前 Key 的额度与用量。")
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
                                Text("还没有官方账户字段").font(.system(size: 15, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                                Text("添加 SiliconFlow API Key 后，在总览手动刷新即可读取。字段单位未在公开 Schema 中注明。")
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
                                Text("尚无组织级用量数据").font(.system(size: 15, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                                Text("先在添加账户页明确开启实时数据，再从首页手动刷新。此 Beta 接口需 Together 为组织开通；未开通通常返回 404。")
                                    .font(.system(size: 12)).foregroundStyle(WalletColors.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, minHeight: 170, alignment: .leading)
                        }
                    } else if selectedAccount?.isDeepSeekAccount != true {
                        VStack(alignment: .leading, spacing: 10) {
                            Image(systemName: "lock.shield").font(.system(size: 26)).foregroundStyle(WalletColors.accent)
                            Text(selectedAccount == nil ? "暂无服务商" : "尚未接入官方数据")
                                .font(.system(size: 15, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                            Text("目前此账户只作为本地 Keychain 条目保存，不会尝试调用自定义接口。")
                                .font(.system(size: 12)).foregroundStyle(WalletColors.muted)
                        }
                        .frame(maxWidth: .infinity, minHeight: 170, alignment: .leading)
                    } else if history.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Image(systemName: "chart.xyaxis.line").font(.system(size: 26)).foregroundStyle(WalletColors.accent)
                            Text(selectedAccount == nil ? "暂无账户" : "还没有余额快照")
                                .font(.system(size: 15, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                            Text("添加 DeepSeek API Key 后，在总览手动刷新即可建立第一条记录。")
                                .font(.system(size: 12)).foregroundStyle(WalletColors.muted)
                        }
                        .frame(maxWidth: .infinity, minHeight: 170, alignment: .leading)
                    } else {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(history.last.map { amountSymbol + String(format: "%.2f", $0.amount) } ?? "—")
                                    .font(.system(size: 25, weight: .bold, design: .rounded)).foregroundStyle(WalletColors.primaryText)
                                Spacer()
                                Text("\(history.count) 次快照").font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            }
                            Chart(history) { point in
                                LineMark(x: .value("时间", point.date), y: .value("余额", point.amount))
                                    .interpolationMethod(.catmullRom)
                                    .foregroundStyle(WalletColors.accent)
                                PointMark(x: .value("时间", point.date), y: .value("余额", point.amount))
                                    .foregroundStyle(WalletColors.accent)
                            }
                            .chartYScale(domain: .automatic(includesZero: false))
                            .chartXAxis {
                                AxisMarks(values: .automatic) { _ in
                                    AxisGridLine().foregroundStyle(WalletColors.stroke.opacity(0.6))
                                    AxisValueLabel(format: .dateTime.month(.twoDigits).day().locale(Locale(identifier: "zh_CN")))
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
                    SectionHeading(title: "最近快照", trailing: "最多显示 10 条")
                    if history.isEmpty {
                        WalletCard {
                            Text("刷新后会显示每条快照及与上一次记录的余额差额。")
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
                                            Text("余额快照").font(.system(size: 10)).foregroundStyle(WalletColors.muted)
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
                                                Text("首次记录").font(.system(size: 10)).foregroundStyle(WalletColors.muted)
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
                        Label("差额只能作为余额变化估算，不等于实际消费。充值、赠额发放或到期都可能改变余额。", systemImage: "info.circle")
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
        guard let value else { return "官方未返回" }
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
                Text("单位未注明")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(WalletColors.accent)
                    .padding(.horizontal, 9).padding(.vertical, 6).background(WalletColors.panelLight, in: Capsule())
            }
            Divider().overlay(WalletColors.stroke)
            fieldRow("balance", value: metrics.balance)
            fieldRow("chargeBalance", value: metrics.chargeBalance)
            Text("字段名保持官方 JSON 原文。官方 Schema 未注明这三项数据的币种或计量单位，因此不加货币符号，也不纳入 USD／CAD／CNY 合计。")
                .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                .fixedSize(horizontal: false, vertical: true)
            Text("数据更新时间：\(WalletDateFormat.localDateTime(metrics.fetchedAt))")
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
                    Text("本月组织用量成本").font(.system(size: 11, weight: .medium)).foregroundStyle(WalletColors.muted)
                    Text(formattedTotal).font(.system(size: 27, weight: .bold, design: .rounded)).foregroundStyle(WalletColors.primaryText)
                }
                Spacer()
                Text("USD · Beta")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(WalletColors.warning)
                    .padding(.horizontal, 9).padding(.vertical, 6).background(WalletColors.panelLight, in: Capsule())
            }
            HStack(spacing: 7) {
                Image(systemName: "building.2.fill").foregroundStyle(WalletColors.accent)
                Text("组织级 · 非当前 Key／项目专属用量").foregroundStyle(WalletColors.muted)
            }
            .font(.system(size: 11, weight: .medium))
            Divider().overlay(WalletColors.stroke)
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("账期").font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                    Text(metrics.billingPeriod).font(.system(size: 13, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("用量明细行").font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                    Text("\(metrics.lineItemCount)").font(.system(size: 13, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                }
            }
            Text("按 UTC 日窗口汇总官方 cost 字段；Beta 按组织开通，当月数据可能延迟最多约 1 小时。此数值是用量成本合计，不是账户余额或扣除抵扣后的应付账单。")
                .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                .fixedSize(horizontal: false, vertical: true)
            Text("数据更新时间：\(WalletDateFormat.localDateTime(metrics.fetchedAt))")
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
                    Text("近 30 个 UTC 日费用").font(.system(size: 11, weight: .medium)).foregroundStyle(WalletColors.muted)
                    Text(metrics.dailyCosts.isEmpty ? "无费用记录" : metrics.formattedTotalsByCurrency)
                        .font(.system(size: 23, weight: .bold, design: .rounded)).foregroundStyle(WalletColors.primaryText)
                        .lineLimit(2).minimumScaleFactor(0.75)
                }
                Spacer(minLength: 8)
                Text("SELF")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(WalletColors.accent)
                    .padding(.horizontal, 9).padding(.vertical, 6).background(WalletColors.panelLight, in: Capsule())
            }
            Text("当前认证主体成本；不是单 API Key 或整个组织成本。费用不计入余额合计。")
                .font(.system(size: 11, weight: .medium)).foregroundStyle(WalletColors.muted)
                .fixedSize(horizontal: false, vertical: true)
            Divider().overlay(WalletColors.stroke)
            if metrics.dailyCosts.isEmpty {
                Text("所选 UTC 日期范围内没有返回费用明细。")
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
                Label("Fireworks 标记此报告的历史归属可能不完整。", systemImage: "exclamationmark.circle")
                    .font(.system(size: 10)).foregroundStyle(WalletColors.warning)
            }
            Text("查询区间：\(formattedDay(metrics.startTime)) 至 \(formattedTimestampUTC(metrics.endTime))；当前 UTC 日可能只是部分数据，成本汇总也可能延迟。更新时间：\(WalletDateFormat.localDateTime(metrics.fetchedAt))。")
                .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct OpenRouterUsageSummary: View {
    let metrics: OpenRouterMetrics

    private var hasEffectiveBudget: Bool { metrics.effectiveBudgetScope != nil }

    private var remainingTitle: String {
        hasEffectiveBudget ? "当前生效预算余量" : "此 Key 剩余额度"
    }

    private var remainingText: String {
        if hasEffectiveBudget {
            return money(metrics.effectiveBudgetRemaining)
        }
        guard let remaining = metrics.limitRemaining else { return "Key 未设上限" }
        return money(remaining)
    }

    private var resetPeriodText: String {
        let interval = hasEffectiveBudget ? metrics.effectiveBudgetResetInterval : metrics.limitReset
        switch interval?.lowercased() {
        case "daily": return "每日重置"
        case "weekly": return "每周重置"
        case "monthly": return "每月重置"
        case .some(let value): return "周期：\(value)"
        case .none: return "未提供重置周期"
        }
    }

    private func money(_ value: Double?) -> String {
        guard let value else { return "—" }
        return "US$\(value.formatted(.number.precision(.fractionLength(2))))"
    }

    private func usageCell(_ title: String, value: Double?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 10, weight: .medium)).foregroundStyle(WalletColors.muted)
            Text(money(value)).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(WalletColors.primaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(remainingTitle).font(.system(size: 11, weight: .medium)).foregroundStyle(WalletColors.muted)
                    Text(remainingText).font(.system(size: 27, weight: .bold, design: .rounded)).foregroundStyle(WalletColors.primaryText)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 5) {
                    Text(hasEffectiveBudget ? "生效预算" : "Key 上限").font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                    Text(hasEffectiveBudget
                         ? (metrics.effectiveBudgetLimit.map { money($0) } ?? "官方未返回")
                         : (metrics.limit.map { money($0) } ?? "Key 未设上限"))
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(WalletColors.accent)
                    Text(resetPeriodText)
                        .font(.system(size: 9)).foregroundStyle(WalletColors.muted)
                    if hasEffectiveBudget, let scope = metrics.effectiveBudgetScope {
                        Text("官方范围：\(scope)")
                            .font(.system(size: 9)).foregroundStyle(WalletColors.muted)
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Divider().overlay(WalletColors.stroke)
            HStack(spacing: 8) {
                usageCell("今天 · UTC", value: metrics.usageDaily)
                usageCell("本周 · UTC", value: metrics.usageWeekly)
                usageCell("本月 · UTC", value: metrics.usageMonthly)
            }
            if let used = metrics.freeModelDailyUsed, let limit = metrics.freeModelDailyLimit {
                Label("免费模型请求：\(used) / \(limit) 次（UTC 今日）", systemImage: "sparkles")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(WalletColors.accent)
            }
            Text("额度优先显示 OpenRouter 官方返回的当前生效预算及范围；未提供时显示此 Key 的限额。这些是预算／限额，不是账户余额；用量仅为此 Key 的统计。数据更新时间：\(WalletDateFormat.localDateTime(metrics.fetchedAt))。")
                .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct SettingsView: View {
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
                            alertMessage = "系统未授权通知。你可以在 iPhone 的“设置 > 通知”中允许 QuotaNook 通知后再开启。"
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
                pageTitle("设置")
                SectionHeading(title: "默认服务商与外观")
                WalletCard {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("新增账户默认服务商").font(.system(size: 14, weight: .medium)).foregroundStyle(WalletColors.primaryText)
                            Text("热门列表只包含 OpenRouter、DeepSeek、OpenAI、Anthropic 和 Google。")
                                .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            Picker("默认服务商", selection: $defaultProviderID) {
                                ForEach(ProviderTemplate.popular) { provider in
                                    Text(provider.name).tag(provider.id)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(WalletColors.accent)
                        }
                        Divider().overlay(WalletColors.stroke)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("外观").font(.system(size: 14, weight: .medium)).foregroundStyle(WalletColors.primaryText)
                            Text("跟随 iOS 浅／深色模式，或固定使用下列深色主题。")
                                .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            Picker("外观", selection: $themeMode) {
                                ForEach(WalletThemeMode.allCases) { mode in
                                    Text(mode.title).tag(mode.rawValue)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(WalletColors.accent)
                        }
                    }
                }
                SectionHeading(title: "低余额提醒")
                WalletCard {
                    VStack(alignment: .leading, spacing: 14) {
                        ToggleRow(
                            title: "余额提醒",
                            subtitle: "手动刷新 DeepSeek 后检查 CNY 余额",
                            isOn: notificationsBinding
                        )
                        Divider().overlay(WalletColors.stroke)
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("提醒阈值").font(.system(size: 14, weight: .medium)).foregroundStyle(WalletColors.primaryText)
                                Text("低于此人民币余额时提醒").font(.system(size: 11)).foregroundStyle(WalletColors.muted)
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
                Text("不会在后台定时联网；仅你手动刷新且余额首次跌破阈值时，才发送本机通知。若余额维持在阈值以下，不会每次重复提醒。")
                    .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 3).padding(.top, -12)
                SectionHeading(title: "数据与隐私")
                WalletCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("API Key 保存在此设备的 Keychain", systemImage: "lock.shield")
                            .font(.system(size: 14, weight: .medium)).foregroundStyle(WalletColors.primaryText)
                        Text("API Key 只保存在本机 Keychain。模型目录仅在你手动刷新时访问五家厂商的官方 HTTPS 接口：OpenRouter 目录公开；DeepSeek、OpenAI、Anthropic 和 Google 只从对应官方主机取出匹配账户的 Key。自定义主机的密钥不会转发，跨主机重定向会被阻止。已有 DeepSeek、OpenRouter、SiliconFlow、Together 和 Fireworks 的官方余额／用量同步仍保留；Together 是需显式开启的组织级数据。应用没有自己的服务器。")
                            .font(.system(size: 12)).foregroundStyle(WalletColors.muted).fixedSize(horizontal: false, vertical: true)
                    }
                }
                SectionHeading(title: "关于")
                WalletCard {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("QuotaNook").font(.system(size: 14, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                            Spacer()
                        Text("0.8.0 · Preview").font(.system(size: 12)).foregroundStyle(WalletColors.muted)
                        }
                        Text("余额接口不提供精确账单消费数据；余额差额只作估算线索。SiliconFlow 单位未注明；Together 是 Beta 组织级用量，不代表单 Key 用量或应付账单。")
                            .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                    }
                }
                Spacer(minLength: 20)
            }
            .padding(.horizontal, 22).padding(.top, 22).padding(.bottom, 22)
        }
        .alert("QuotaNook", isPresented: $isShowingAlert) {
            Button("好", role: .cancel) { alertMessage = nil }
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
                Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(WalletColors.primaryText)
                Text(subtitle).font(.system(size: 11)).foregroundStyle(WalletColors.muted)
            }
            Spacer()
            Toggle(title, isOn: $isOn).labelsHidden().tint(WalletColors.accent)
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
        .accessibilityLabel("\(name) 图标")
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
    Text(title).font(.system(size: 25, weight: .bold)).foregroundStyle(WalletColors.primaryText)
}
