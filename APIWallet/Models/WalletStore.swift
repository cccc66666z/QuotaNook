import Foundation
import Combine

extension ProviderAccount {
    var canRefreshLiveData: Bool {
        monitoringEnabled && (isDeepSeekAccount || isOpenRouterAccount || isSiliconFlowAccount ||
            isTogetherAIAccount || isFireworksAccount)
    }
}

enum RefreshScope {
    case all
    case failed
    case account(UUID)

    func includes(_ account: ProviderAccount) -> Bool {
        guard account.canRefreshLiveData else { return false }
        switch self {
        case .all: return true
        case .failed: return account.lastSyncError != nil
        case .account(let id): return account.id == id
        }
    }
}

struct RefreshProgress {
    let completed: Int
    let total: Int
}

@MainActor
final class WalletStore: ObservableObject {
    @Published var plans: [Subscription] {
        didSet {
            if let data = try? JSONEncoder().encode(plans) {
                defaults.set(data, forKey: "apiwallet.plans.v1")
            }
        }
    }

    @Published var unreadCodexIDs: [UUID] = []
    var authorizingDevice = false
    @Published var deviceBusy = false
    @Published var deviceFailed = false
    @Published var codexBusy = false
    @Published var codexFailed = false
    @Published var codexConnected = false
    @Published var selectedTab: AppTab = .home
    @Published var accounts: [ProviderAccount] {
        didSet { persistAccounts() }
    }
    @Published private(set) var refreshProgress: RefreshProgress?
    var isRefreshing: Bool { refreshProgress != nil }

    static let notificationsEnabledKey = "apiwallet.notifications.enabled"
    static let lowBalanceThresholdKey = "apiwallet.lowBalanceThresholdCNY"
    static let defaultProviderIDKey = "apiwallet.defaultProviderID"

    private let storageKey = "apiwallet.accounts.v1"
    private let keychainOperations: KeychainStore.Operations
    private let defaults: UserDefaults
    private let deepSeekRequestSession: URLSession

    init(
        keychainOperations: KeychainStore.Operations = .system,
        defaults: UserDefaults = .standard,
        deepSeekRequestSession: URLSession = APIKeyRequestSession.shared
    ) {
        self.keychainOperations = keychainOperations
        self.defaults = defaults
        plans = defaults.data(forKey: "apiwallet.plans.v1").flatMap {
            try? JSONDecoder().decode([Subscription].self, from: $0)
        } ?? []
        self.deepSeekRequestSession = deepSeekRequestSession
        if let data = defaults.data(forKey: storageKey),
           let saved = try? JSONDecoder().decode([ProviderAccount].self, from: data) {
            accounts = saved
        } else {
            // 首次启动显示真正的空状态；已有账户数据仍按旧模型原样读取。
            accounts = []
        }
    }

    var currencyBalanceTotals: [CurrencyBalanceTotal] {
        // 当前只有 DeepSeek 接入官方币种余额接口；Key 额度、用量及来源不明的旧字段均不计入。
        let balances = accounts.filter { $0.isDeepSeekAccount }.flatMap(\.balanceInfos)
        let grouped = Dictionary(grouping: balances) { $0.currency.uppercased() }
        let totals = grouped.map { entry in
            CurrencyBalanceTotal(
                currency: entry.key,
                amount: entry.value.reduce(0) { $0 + $1.totalBalance }
            )
        }
        let priority = ["CNY": 0, "USD": 1, "CAD": 2]
        return totals.sorted { left, right in
            let leftPriority = priority[left.currency] ?? 10
            let rightPriority = priority[right.currency] ?? 10
            return leftPriority == rightPriority ? left.currency < right.currency : leftPriority < rightPriority
        }
    }

    var cnyBalanceTotal: Double? {
        currencyBalanceTotals.first(where: { $0.currency == "CNY" })?.amount
    }

    var monitoredAccountCount: Int {
        accounts.filter(RefreshScope.all.includes).count
    }

    func keyExists(for account: ProviderAccount) -> Bool {
        (try? KeychainStore.read(for: account.keychainKey, using: keychainOperations)) != nil
    }

    /// 只为模型目录读取属于该厂商且 Base URL 主机精确匹配官方主机的 Key。
    /// 目录调用由用户手动触发；自定义端点的密钥不会被转发到官方或其他主机。
    var openAICatalogAccounts: [ProviderAccount] {
        accounts.filter {
            guard let url = URL(string: $0.baseURL), let base = URL(string: "https://api.openai.com") else { return false }
            return ($0.providerID == nil || $0.providerID == "openai") && OfficialHTTPSOrigin.matches(url, expected: base)
        }
    }

    func catalogAPIKey(for provider: ProviderTemplate, accountID: UUID? = nil) -> String? {
        guard provider.catalogRequiresAPIKey,
              let officialURL = URL(string: provider.baseURL),
              let officialHost = officialURL.host?.lowercased() else { return nil }

        let candidates = provider.id == "openai" ? openAICatalogAccounts : accounts
        if provider.id == "openai" && candidates.count > 1 && accountID == nil { return nil }
        for account in candidates {
            if let accountID, account.id != accountID { continue }
            guard let accountURL = URL(string: account.baseURL),
                  accountURL.scheme?.lowercased() == "https",
                  accountURL.port == nil || accountURL.port == 443,
                  accountURL.host?.lowercased() == officialHost,
                  accountBelongs(to: provider, account: account),
                  let apiKey = try? KeychainStore.read(for: account.keychainKey, using: keychainOperations),
                  !apiKey.isEmpty else { continue }
            return apiKey
        }
        return nil
    }

    private func accountBelongs(to provider: ProviderTemplate, account: ProviderAccount) -> Bool {
        if account.providerID == provider.id { return true }
        switch provider.id {
        case "groq", "mistral": return false
        case "openrouter": return account.isOpenRouterAccount
        case "deepseek": return account.isDeepSeekAccount
        default: return URL(string: account.baseURL)?.host?.lowercased() == URL(string: provider.baseURL)?.host?.lowercased()
        }
    }

    func addAccount(name: String, baseURL: String, apiKey: String, providerID: String?, space: AccountSpace? = nil, monitoringEnabled: Bool, fireworksAccountID: String? = nil) throws {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let keychainKey = UUID().uuidString
        if !trimmedKey.isEmpty {
            try KeychainStore.save(trimmedKey, for: keychainKey, using: keychainOperations)
        }
        var account = ProviderAccount(
            providerID: providerID,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            baseURL: baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            keychainKey: keychainKey,
            monitoringEnabled: monitoringEnabled,
            fireworksAccountID: fireworksAccountID?.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        account.space = providerID == "openai" ? space : nil
        accounts.insert(account, at: 0)
    }

    func deleteAccount(_ account: ProviderAccount) throws {
        try KeychainStore.delete(for: account.keychainKey, using: keychainOperations)
        accounts.removeAll { $0.id == account.id }
    }

    func updateAccount(
        _ account: ProviderAccount,
        name: String,
        baseURL: String,
        apiKey: String,
        providerID: String?,
        space: AccountSpace? = nil,
        monitoringEnabled: Bool,
        fireworksAccountID: String?,
        removeAPIKey: Bool = false
    ) throws {
        guard let index = accounts.firstIndex(where: { $0.id == account.id }) else { return }

        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBaseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanFireworksID = fireworksAccountID?.trimmingCharacters(in: .whitespacesAndNewlines)
        var updated = accounts[index]
        let previousProviderID = updated.providerID ?? ProviderTemplate.presets.first {
            URL(string: $0.baseURL)?.host?.lowercased() == URL(string: updated.baseURL)?.host?.lowercased()
        }?.id
        let nextProviderID = providerID ?? ProviderTemplate.presets.first {
            URL(string: $0.baseURL)?.host?.lowercased() == URL(string: cleanBaseURL)?.host?.lowercased()
        }?.id
        let providerIdentityChanged = providerIdentity(providerID: updated.providerID, baseURL: updated.baseURL)
            != providerIdentity(providerID: providerID, baseURL: cleanBaseURL)
        let providerChanged = previousProviderID != nextProviderID || updated.baseURL != cleanBaseURL
        let fireworksAccountChanged = updated.fireworksAccountID != cleanFireworksID

        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedKey.isEmpty {
            try KeychainStore.save(trimmedKey, for: updated.keychainKey, using: keychainOperations)
        } else if removeAPIKey || providerIdentityChanged {
            // 切换服务商却留空时，不得把旧服务商的密钥继续绑定到新配置。
            try KeychainStore.delete(for: updated.keychainKey, using: keychainOperations)
        }

        updated.name = cleanName
        updated.baseURL = cleanBaseURL
        updated.providerID = providerID
        updated.space = providerID == "openai" ? (updated.space ?? space) : nil
        updated.monitoringEnabled = monitoringEnabled
        updated.fireworksAccountID = cleanFireworksID

        if providerChanged {
            updated.budget = nil
            updated.balanceInfos = []
            updated.isAvailableForRequests = nil
            updated.lastUpdated = nil
            updated.lastSyncError = nil
            updated.balanceSnapshots = []
            updated.openRouterMetrics = nil
            updated.siliconFlowMetrics = nil
            updated.togetherUsageMetrics = nil
            updated.fireworksUsageMetrics = nil
            updated.usageTrendSnapshots = []
        } else if fireworksAccountChanged, updated.isFireworksAccount {
            updated.fireworksUsageMetrics = nil
            updated.lastUpdated = nil
            updated.lastSyncError = nil
        }

        accounts[index] = updated
    }

    private func providerIdentity(providerID: String?, baseURL: String) -> String {
        if let providerID { return "provider:\(providerID)" }
        let url = URL(string: baseURL)
        if let host = url?.host?.lowercased(),
           let preset = ProviderTemplate.presets.first(where: { URL(string: $0.baseURL)?.host?.lowercased() == host }) {
            return "provider:\(preset.id)"
        }
        let scheme = url?.scheme?.lowercased() ?? ""
        let host = url?.host?.lowercased() ?? baseURL.lowercased()
        let port = url?.port ?? (scheme == "https" ? 443 : nil)
        let portText = port.map { String($0) } ?? ""
        return "custom:\(scheme)://\(host):\(portText)"
    }

    /// 只访问已接入服务商的固定官方只读接口；其他服务商及自定义端点只保存密钥。
    func refreshBalances(scope: RefreshScope = .all) async -> String {
        guard !isRefreshing else { return AppLocalization.string("Balance refresh is already in progress.") }
        let targets = accounts.filter(scope.includes)
        guard !targets.isEmpty else {
            if case .failed = scope { return AppLocalization.string("No failed reads") }
            return AppLocalization.string("No accounts have live queries enabled.")
        }

        defer { refreshProgress = nil }

        var succeeded = 0
        var failed = 0
        var notified = 0
        let defaults = self.defaults
        let notificationsEnabled = defaults.bool(forKey: Self.notificationsEnabledKey)
        let threshold = defaults.object(forKey: Self.lowBalanceThresholdKey) == nil
            ? 10.0
            : defaults.double(forKey: Self.lowBalanceThresholdKey)

        refreshProgress = RefreshProgress(completed: 0, total: targets.count)
        await withTaskGroup(of: RefreshResult.self) { group in
            var completed = 0
            var pending = targets.dropFirst(3).makeIterator()
            for target in targets.prefix(3) {
                if group.isCancelled { break }
                group.addTask {
                    await self.refreshOne(target, notificationsEnabled: notificationsEnabled, threshold: threshold)
                }
            }
            while let result = await group.next() {
                succeeded += result.succeeded
                failed += result.failed
                notified += result.notified
                completed += 1
                refreshProgress = RefreshProgress(completed: completed, total: targets.count)
                if !group.isCancelled, let target = pending.next() {
                    group.addTask {
                        await self.refreshOne(target, notificationsEnabled: notificationsEnabled, threshold: threshold)
                    }
                }
            }
        }

        var parts = [AppLocalization.format("Live accounts refreshed: %@", String(succeeded))]
        if failed > 0 { parts.append(AppLocalization.format("Failed or missing keys: %@", String(failed))) }
        if notified > 0 { parts.append(AppLocalization.format("Low-balance alerts sent: %@", String(notified))) }
        return parts.joined(separator: AppLocalization.string("Refresh summary separator")) + AppLocalization.string("Refresh summary period")
    }

    private struct RefreshResult: Sendable {
        var succeeded = 0
        var failed = 0
        var notified = 0
    }

    private func refreshOne(_ target: ProviderAccount, notificationsEnabled: Bool, threshold: Double) async -> RefreshResult {
        var result = RefreshResult()
        guard !Task.isCancelled else { return result }
        guard isCurrentRefreshTarget(target) else { return result }
        let apiKey: String
        do {
            guard let savedKey = try KeychainStore.read(for: target.keychainKey, using: keychainOperations), !savedKey.isEmpty else {
                markSyncError(AppLocalization.string("No API Key has been saved."), for: target)
                result.failed = 1
                return result
            }
            apiKey = savedKey
        } catch {
            markSyncError(AppLocalization.string("Unable to read the API Key from Keychain."), for: target)
            result.failed = 1
            return result
        }

        do {
            if target.isDeepSeekAccount {
                let response = try await DeepSeekBalanceService.fetch(
                    apiKey: apiKey,
                    session: deepSeekRequestSession
                )
                guard !response.balanceInfos.isEmpty else {
                    markSyncError(AppLocalization.string("The balance endpoint returned no usable currencies."), for: target, apiKey: apiKey)
                    result.failed = 1
                    return result
                }

                let previousCNY = target.balanceInfo(for: "CNY")?.totalBalance
                let fetchedBalances = response.balanceInfos.map {
                    BalanceInfo(currency: $0.currency, totalBalance: $0.totalBalance, grantedBalance: $0.grantedBalance, toppedUpBalance: $0.toppedUpBalance)
                }
                let now = Date()
                let snapshot = BalanceSnapshot(capturedAt: now, balances: fetchedBalances)
                guard updateAccount(target, apiKey: apiKey, change: { account in
                    account.balanceInfos = fetchedBalances
                    account.isAvailableForRequests = response.isAvailable
                    account.lastUpdated = now
                    account.lastSyncError = nil
                    account.balanceSnapshots.append(snapshot)
                    // 保留最近 500 次手动快照，避免本地元数据无限增长。
                    if account.balanceSnapshots.count > 500 {
                        account.balanceSnapshots.removeFirst(account.balanceSnapshots.count - 500)
                    }
                }) else { return result }
                result.succeeded = 1

                if notificationsEnabled, threshold > 0,
                   let currentCNY = fetchedBalances.first(where: { $0.currency.uppercased() == "CNY" })?.totalBalance,
                   currentCNY < threshold,
                   (previousCNY.map { $0 >= threshold } ?? true) {
                    await LocalBalanceNotifications.sendLowBalance(
                        accountName: target.name,
                        balance: currentCNY,
                        threshold: threshold
                    )
                    result.notified = 1
                }
            } else if target.isOpenRouterAccount {
                let metrics = try await OpenRouterKeyService.fetch(apiKey: apiKey)
                let trendSnapshot = metrics.usageDaily.flatMap {
                    UsageTrendSnapshot(capturedAt: metrics.fetchedAt, metric: .openRouterDailyUsage, valueUSD: $0)
                }
                guard updateAccount(target, apiKey: apiKey, change: { account in
                    account.openRouterMetrics = metrics
                    account.lastUpdated = metrics.fetchedAt
                    account.lastSyncError = nil
                    if let trendSnapshot { account.appendUsageTrendSnapshots([trendSnapshot]) }
                }) else { return result }
                result.succeeded = 1
            } else if target.isSiliconFlowAccount {
                guard let apiHost = target.siliconFlowAPIHost else {
                    markSyncError(AppLocalization.string("SiliconFlow queries support only the official api.siliconflow.com or api.siliconflow.cn hosts."), for: target)
                    result.failed = 1
                    return result
                }
                let metrics = try await SiliconFlowUserInfoService.fetch(apiKey: apiKey, apiHost: apiHost)
                guard updateAccount(target, apiKey: apiKey, change: { account in
                    account.siliconFlowMetrics = metrics
                    account.lastUpdated = metrics.fetchedAt
                    account.lastSyncError = nil
                }) else { return result }
                result.succeeded = 1
            } else if target.isTogetherAIAccount {
                guard URL(string: target.baseURL)?.host?.lowercased() == "api.together.ai" else {
                    markSyncError(AppLocalization.string("Together usage queries support only the official api.together.ai host."), for: target)
                    result.failed = 1
                    return result
                }
                let metrics = try await TogetherBillingUsageService.fetch(
                    apiKey: apiKey,
                    organizationID: target.togetherUsageMetrics?.organizationID
                )
                let trendSnapshot = UsageTrendSnapshot(
                    capturedAt: metrics.fetchedAt,
                    metric: .togetherMonthToDate,
                    valueUSD: metrics.totalCostUSD,
                    periodKey: metrics.billingPeriod
                )
                guard updateAccount(target, apiKey: apiKey, change: { account in
                    account.togetherUsageMetrics = metrics
                    account.lastUpdated = metrics.fetchedAt
                    account.lastSyncError = nil
                    if let trendSnapshot { account.appendUsageTrendSnapshots([trendSnapshot]) }
                }) else { return result }
                result.succeeded = 1
            } else if target.isFireworksAccount {
                guard URL(string: target.baseURL)?.host?.lowercased() == "api.fireworks.ai" else {
                    markSyncError(AppLocalization.string("Fireworks usage queries support only the official api.fireworks.ai host."), for: target)
                    result.failed = 1
                    return result
                }
                guard let accountID = target.fireworksAccountID?.trimmingCharacters(in: .whitespacesAndNewlines), !accountID.isEmpty else {
                    markSyncError(AppLocalization.string("Enter the Fireworks Account ID; it is not an API Key."), for: target)
                    result.failed = 1
                    return result
                }
                let metrics = try await FireworksUsageCostsService.fetch(apiKey: apiKey, accountID: accountID)
                guard updateAccount(target, apiKey: apiKey, change: { account in
                    account.fireworksUsageMetrics = metrics
                    account.lastUpdated = metrics.fetchedAt
                    account.lastSyncError = nil
                }) else { return result }
                result.succeeded = 1
            }
        } catch {
            guard !Task.isCancelled, isCurrentRefreshTarget(target, apiKey: apiKey) else { return result }
            markSyncError(error.localizedDescription, for: target)
            result.failed = 1
        }
        return result
    }

    private func markSyncError(_ message: String, for target: ProviderAccount, apiKey: String? = nil) {
        updateAccountIfCurrent(target, apiKey: apiKey) { $0.lastSyncError = message }
    }

    func isCurrentRefreshTarget(_ target: ProviderAccount, apiKey: String? = nil) -> Bool {
        guard let current = accounts.first(where: { $0.id == target.id }),
              current.providerID == target.providerID,
              current.baseURL == target.baseURL,
              current.keychainKey == target.keychainKey,
              current.monitoringEnabled == target.monitoringEnabled,
              current.fireworksAccountID == target.fireworksAccountID else { return false }
        if let apiKey {
            guard let currentKey = try? KeychainStore.read(for: current.keychainKey, using: keychainOperations),
                  currentKey == apiKey else { return false }
        }
        return true
    }

    @discardableResult
    func updateAccount(_ target: ProviderAccount, apiKey: String, change: (inout ProviderAccount) -> Void) -> Bool {
        guard isCurrentRefreshTarget(target, apiKey: apiKey),
              let index = accounts.firstIndex(where: { $0.id == target.id }) else { return false }
        var updated = accounts[index]
        change(&updated)
        accounts[index] = updated
        return true
    }

    private func updateAccountIfCurrent(_ target: ProviderAccount, apiKey: String? = nil, change: (inout ProviderAccount) -> Void) {
        guard isCurrentRefreshTarget(target, apiKey: apiKey),
              let index = accounts.firstIndex(where: { $0.id == target.id }) else { return }
        var updated = accounts[index]
        change(&updated)
        accounts[index] = updated
    }

    private func persistAccounts() {
        guard let data = try? JSONEncoder().encode(accounts) else { return }
        defaults.set(data, forKey: storageKey)
    }
}
