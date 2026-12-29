import Foundation
import Combine
import UserNotifications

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
    func catalogAPIKey(for provider: ProviderTemplate) -> String? {
        guard provider.catalogRequiresAPIKey,
              let officialURL = URL(string: provider.baseURL),
              let officialHost = officialURL.host?.lowercased() else { return nil }

        for account in accounts {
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
        case "openrouter": return account.isOpenRouterAccount
        case "deepseek": return account.isDeepSeekAccount
        default: return URL(string: account.baseURL)?.host?.lowercased() == URL(string: provider.baseURL)?.host?.lowercased()
        }
    }

    func addAccount(name: String, baseURL: String, apiKey: String, providerID: String?, monitoringEnabled: Bool, fireworksAccountID: String? = nil) throws {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let keychainKey = UUID().uuidString
        if !trimmedKey.isEmpty {
            try KeychainStore.save(trimmedKey, for: keychainKey, using: keychainOperations)
        }
        let account = ProviderAccount(
            providerID: providerID,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            baseURL: baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            keychainKey: keychainKey,
            monitoringEnabled: monitoringEnabled,
            fireworksAccountID: fireworksAccountID?.trimmingCharacters(in: .whitespacesAndNewlines)
        )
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
        updated.monitoringEnabled = monitoringEnabled
        updated.fireworksAccountID = cleanFireworksID

        if providerChanged {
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

enum APIKeyRequestSession {
    static let shared = make()

    static func make(configuration: URLSessionConfiguration = .ephemeral) -> URLSession {
        URLSession(configuration: configuration, delegate: APIKeyRequestRedirectGuard(), delegateQueue: nil)
    }
}

final class APIKeyRequestRedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        // API Key 只应发送给代码中固定的官方接口，不跟随任何服务端重定向。
        completionHandler(nil)
    }
}

private enum DeepSeekBalanceService {
    static func fetch(apiKey: String, session: URLSession) async throws -> DeepSeekBalanceResponse {
        // 固定使用官方主机，避免把保存的 API Key 发往用户填写的任意地址。
        let url = URL(string: "https://api.deepseek.com/user/balance")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.httpMethod = "GET"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw DeepSeekBalanceError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            switch httpResponse.statusCode {
            case 401: throw DeepSeekBalanceError.unauthorized
            case 403: throw DeepSeekBalanceError.forbidden
            default: throw DeepSeekBalanceError.httpStatus(httpResponse.statusCode)
            }
        }
        do {
            return try JSONDecoder().decode(DeepSeekBalanceResponse.self, from: data)
        } catch {
            throw DeepSeekBalanceError.invalidResponse
        }
    }
}

private enum OpenRouterKeyService {
    static func fetch(apiKey: String) async throws -> OpenRouterMetrics {
        // 固定官方主机，绝不向用户填写的 Base URL 转发 OpenRouter Key。
        let url = URL(string: "https://openrouter.ai/api/v1/key")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.httpMethod = "GET"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await APIKeyRequestSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw OpenRouterKeyError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            switch httpResponse.statusCode {
            case 401: throw OpenRouterKeyError.unauthorized
            case 403: throw OpenRouterKeyError.forbidden
            case 429: throw OpenRouterKeyError.rateLimited
            default: throw OpenRouterKeyError.httpStatus(httpResponse.statusCode)
            }
        }

        do {
            let payload = try JSONDecoder().decode(OpenRouterKeyResponse.self, from: data).data
            let now = Date()
            return OpenRouterMetrics(
                limit: payload.limit,
                limitRemaining: payload.limitRemaining,
                limitReset: payload.limitReset,
                effectiveBudgetScope: payload.effectiveBudget?.scope,
                effectiveBudgetLimit: payload.effectiveBudget?.limitUSD,
                effectiveBudgetRemaining: payload.effectiveBudget?.remainingUSD,
                effectiveBudgetResetInterval: payload.effectiveBudget?.resetInterval,
                usage: payload.usage,
                usageDaily: payload.usageDaily,
                usageWeekly: payload.usageWeekly,
                usageMonthly: payload.usageMonthly,
                freeModelDailyUsed: payload.freeModelDailyRequests?.used,
                freeModelDailyLimit: payload.freeModelDailyRequests?.limit,
                fetchedAt: now
            )
        } catch {
            throw OpenRouterKeyError.invalidResponse
        }
    }
}

private enum SiliconFlowUserInfoService {
    static func fetch(apiKey: String, apiHost: String) async throws -> SiliconFlowMetrics {
        // Only use the two official hosts; never send a saved key to a user-entered arbitrary endpoint.
        guard apiHost == "api.siliconflow.com" || apiHost == "api.siliconflow.cn",
              let url = URL(string: "https://\(apiHost)/v1/user/info") else {
            throw SiliconFlowUserInfoError.invalidResponse
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.httpMethod = "GET"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await APIKeyRequestSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw SiliconFlowUserInfoError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            switch httpResponse.statusCode {
            case 401: throw SiliconFlowUserInfoError.unauthorized
            case 403: throw SiliconFlowUserInfoError.forbidden
            case 429: throw SiliconFlowUserInfoError.rateLimited
            default: throw SiliconFlowUserInfoError.httpStatus(httpResponse.statusCode)
            }
        }

        do {
            let payload = try JSONDecoder().decode(SiliconFlowUserInfoResponse.self, from: data).data
            guard payload.balance != nil || payload.chargeBalance != nil || payload.totalBalance != nil else {
                throw SiliconFlowUserInfoError.invalidResponse
            }
            return SiliconFlowMetrics(
                balance: payload.balance,
                chargeBalance: payload.chargeBalance,
                totalBalance: payload.totalBalance
            )
        } catch let error as SiliconFlowUserInfoError {
            throw error
        } catch {
            throw SiliconFlowUserInfoError.invalidResponse
        }
    }
}

private enum TogetherBillingUsageService {
    static func fetch(apiKey: String, organizationID: String?) async throws -> TogetherUsageMetrics {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let dateParts = calendar.dateComponents([.year, .month], from: Date())
        guard let year = dateParts.year, let month = dateParts.month else {
            throw TogetherBillingUsageError.invalidResponse
        }
        let billingPeriod = String(format: "%04d-%02d", year, month)

        // 固定发送至 Together 官方主机。按 UTC 日粒度读取本月，最多 31 个窗口。
        var components = URLComponents(string: "https://api.together.ai/v1/billing/usage")!
        var queryItems = [
            URLQueryItem(name: "month", value: billingPeriod),
            URLQueryItem(name: "granularity", value: "day"),
            URLQueryItem(name: "limit", value: "1000")
        ]
        if let organizationID, !organizationID.isEmpty {
            queryItems.append(URLQueryItem(name: "organization_id", value: organizationID))
        }
        components.queryItems = queryItems
        guard let url = components.url else { throw TogetherBillingUsageError.invalidResponse }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.httpMethod = "GET"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await APIKeyRequestSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw TogetherBillingUsageError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            switch httpResponse.statusCode {
            case 401: throw TogetherBillingUsageError.unauthorized
            case 403: throw TogetherBillingUsageError.forbidden
            case 404: throw TogetherBillingUsageError.notEnabled
            case 429: throw TogetherBillingUsageError.rateLimited
            default: throw TogetherBillingUsageError.httpStatus(httpResponse.statusCode)
            }
        }

        do {
            let report = try JSONDecoder().decode(TogetherBillingUsageReport.self, from: data)
            guard report.currency == "USD", report.billingPeriod == billingPeriod else {
                throw TogetherBillingUsageError.invalidResponse
            }
            guard !report.organizationID.isEmpty,
                  organizationID == nil || organizationID == report.organizationID else {
                throw TogetherBillingUsageError.invalidResponse
            }
            // 不显示可能被分页截断的汇总；每日窗口在 limit=1000 时应完整返回。
            guard report.nextCursor == nil else { throw TogetherBillingUsageError.incompleteReport }
            let lineItems = report.data.flatMap(\.lineItems)
            let total = lineItems.reduce(0.0) { $0 + $1.costUSD }
            guard total.isFinite else { throw TogetherBillingUsageError.invalidResponse }
            return TogetherUsageMetrics(
                billingPeriod: report.billingPeriod,
                totalCostUSD: total,
                lineItemCount: lineItems.count,
                organizationID: report.organizationID
            )
        } catch let error as TogetherBillingUsageError {
            throw error
        } catch {
            throw TogetherBillingUsageError.invalidResponse
        }
    }
}

private enum FireworksUsageCostsService {
    private static let officialHost = "api.fireworks.ai"
    private static let maximumPages = 101

    static func fetch(apiKey: String, accountID: String) async throws -> FireworksUsageMetrics {
        guard !accountID.isEmpty,
              let encodedAccountID = accountID.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")),
              let url = URL(string: "https://\(officialHost)/v1/accounts/\(encodedAccountID)/usageCosts:query") else {
            throw FireworksUsageCostsError.invalidResponse
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let endTime = Date()
        let today = calendar.startOfDay(for: endTime)
        guard let startTime = calendar.date(byAdding: .day, value: -29, to: today) else {
            throw FireworksUsageCostsError.invalidResponse
        }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var pageToken: String?
        var seenPageTokens = Set<String>()
        var allCosts: [FireworksDailyCost] = []
        var attributionCompleteness: String?
        var pageCount = 0

        repeat {
            pageCount += 1
            guard pageCount <= maximumPages else { throw FireworksUsageCostsError.incompleteReport }
            var body: [String: Any] = [
                "startTime": formatter.string(from: startTime),
                "endTime": formatter.string(from: endTime),
                "scope": "SELF",
                "groupBy": ["DAY"],
                "pageSize": 1000
            ]
            if let pageToken { body["pageToken"] = pageToken }

            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
            request.httpMethod = "POST"
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)

            let (data, response) = try await APIKeyRequestSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw FireworksUsageCostsError.invalidResponse
            }
            guard (200..<300).contains(httpResponse.statusCode) else {
                switch httpResponse.statusCode {
                case 401: throw FireworksUsageCostsError.unauthorized
                case 403: throw FireworksUsageCostsError.forbidden
                case 404: throw FireworksUsageCostsError.accountNotFound
                case 429: throw FireworksUsageCostsError.rateLimited
                default: throw FireworksUsageCostsError.httpStatus(httpResponse.statusCode)
                }
            }

            let page: FireworksUsageCostsPage
            do {
                page = try JSONDecoder().decode(FireworksUsageCostsPage.self, from: data)
            } catch {
                throw FireworksUsageCostsError.invalidResponse
            }
            for row in page.rows {
                guard let day = parseDate(row.dimensions.startTime) else {
                    throw FireworksUsageCostsError.invalidResponse
                }
                allCosts.append(FireworksDailyCost(
                    day: day,
                    currencyCode: row.subtotal.currencyCode,
                    units: row.subtotal.units,
                    nanos: row.subtotal.nanos
                ))
            }
            if let value = page.attributionCompleteness, !value.isEmpty {
                attributionCompleteness = value
            }
            pageToken = page.nextPageToken?.isEmpty == false ? page.nextPageToken : nil
            if let pageToken, !seenPageTokens.insert(pageToken).inserted {
                throw FireworksUsageCostsError.incompleteReport
            }
        } while pageToken != nil

        return FireworksUsageMetrics(
            startTime: startTime,
            endTime: endTime,
            dailyCosts: allCosts.sorted { $0.day < $1.day },
            attributionCompleteness: attributionCompleteness
        )
    }

    private static func parseDate(_ value: String?) -> Date? {
        guard let value else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: value) ?? {
            formatter.formatOptions = [.withInternetDateTime]
            return formatter.date(from: value)
        }()
    }
}

private struct FireworksUsageCostsPage: Decodable {
    var rows: [FireworksUsageCostRow]
    var nextPageToken: String?
    var attributionCompleteness: String?

    enum CodingKeys: String, CodingKey {
        case rows, nextPageToken, attributionCompleteness
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        rows = try container.decodeIfPresent([FireworksUsageCostRow].self, forKey: .rows) ?? []
        nextPageToken = try container.decodeIfPresent(String.self, forKey: .nextPageToken)
        attributionCompleteness = try container.decodeIfPresent(String.self, forKey: .attributionCompleteness)
    }
}

private struct FireworksUsageCostRow: Decodable {
    var dimensions: FireworksUsageCostDimensions
    var subtotal: FireworksMoneyPayload
}

private struct FireworksUsageCostDimensions: Decodable {
    var startTime: String?
}

private struct FireworksMoneyPayload: Decodable {
    var currencyCode: String
    var units: Int64
    var nanos: Int32

    enum CodingKeys: String, CodingKey {
        case currencyCode, units, nanos
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        currencyCode = try container.decode(String.self, forKey: .currencyCode)
        if let value = try? container.decode(Int64.self, forKey: .units) {
            units = value
        } else if let text = try? container.decode(String.self, forKey: .units), let value = Int64(text) {
            units = value
        } else {
            throw DecodingError.dataCorruptedError(forKey: .units, in: container, debugDescription: "Invalid Fireworks money units")
        }
        if let value = try? container.decode(Int32.self, forKey: .nanos) {
            nanos = value
        } else if let text = try? container.decode(String.self, forKey: .nanos), let value = Int32(text) {
            nanos = value
        } else {
            throw DecodingError.dataCorruptedError(forKey: .nanos, in: container, debugDescription: "Invalid Fireworks money nanos")
        }
        guard (-999_999_999...999_999_999).contains(nanos) else {
            throw DecodingError.dataCorruptedError(forKey: .nanos, in: container, debugDescription: "Fireworks money nanos out of range")
        }
    }
}

private enum FireworksUsageCostsError: LocalizedError {
    case unauthorized
    case forbidden
    case accountNotFound
    case rateLimited
    case httpStatus(Int)
    case incompleteReport
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .unauthorized: return AppLocalization.string("Fireworks rejected this API Key (401). Check that the key is valid.")
        case .forbidden: return AppLocalization.string("Fireworks does not allow this API Key to read SELF costs for the current authenticated principal (403).")
        case .accountNotFound: return AppLocalization.string("Fireworks could not recognize the Account ID (404); check the account ID.")
        case .rateLimited: return AppLocalization.string("Fireworks has temporarily rate-limited requests (429); try again later.")
        case .httpStatus(let status): return AppLocalization.format("The Fireworks SELF cost query failed (HTTP %@).", String(status))
        case .incompleteReport: return AppLocalization.string("Fireworks returned incomplete paginated results; nothing was updated to avoid showing partial costs.")
        case .invalidResponse: return AppLocalization.string("The data format returned by Fireworks could not be recognized.")
        }
    }
}

private struct TogetherBillingUsageReport: Decodable {
    let billingPeriod: String
    let organizationID: String
    let currency: String
    let data: [TogetherBillingUsageWindow]
    let nextCursor: String?

    enum CodingKeys: String, CodingKey {
        case currency, data
        case billingPeriod = "billing_period"
        case organizationID = "organization_id"
        case nextCursor = "next_cursor"
    }
}

private struct TogetherBillingUsageWindow: Decodable {
    let lineItems: [TogetherBillingUsageLineItem]

    enum CodingKeys: String, CodingKey {
        case lineItems = "line_items"
    }
}

private struct TogetherBillingUsageLineItem: Decodable {
    let costUSD: Double

    enum CodingKeys: String, CodingKey {
        case cost
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let text = try? container.decode(String.self, forKey: .cost),
           let value = Double(text), value.isFinite {
            costUSD = value
            return
        }
        if let value = try? container.decode(Double.self, forKey: .cost), value.isFinite {
            costUSD = value
            return
        }
        throw DecodingError.dataCorruptedError(forKey: .cost, in: container, debugDescription: "Invalid Together cost")
    }
}

private enum TogetherBillingUsageError: LocalizedError {
    case unauthorized
    case forbidden
    case notEnabled
    case rateLimited
    case httpStatus(Int)
    case incompleteReport
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .unauthorized: return AppLocalization.string("Together rejected this API Key (401). Check that the key is valid.")
        case .forbidden: return AppLocalization.string("Together does not allow this API Key to read organization-level usage (403).")
        case .notEnabled: return AppLocalization.string("Together organization-level billing usage Beta is not enabled for this organization (404).")
        case .rateLimited: return AppLocalization.string("Together has temporarily rate-limited requests (429); try again later.")
        case .httpStatus(let status): return AppLocalization.format("The Together organization-level usage query failed (HTTP %@).", String(status))
        case .incompleteReport: return AppLocalization.string("Together returned only part of the paginated report; nothing was updated to avoid showing an incomplete total.")
        case .invalidResponse: return AppLocalization.string("The data format or billing period returned by the Together Beta endpoint could not be recognized.")
        }
    }
}

private struct SiliconFlowUserInfoResponse: Decodable {
    let data: SiliconFlowUserInfoPayload
}

private struct SiliconFlowUserInfoPayload: Decodable {
    let balance: Double?
    let chargeBalance: Double?
    let totalBalance: Double?

    enum CodingKeys: String, CodingKey {
        case balance, chargeBalance, totalBalance
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        balance = try Self.decodeNumber(from: container, key: .balance)
        chargeBalance = try Self.decodeNumber(from: container, key: .chargeBalance)
        totalBalance = try Self.decodeNumber(from: container, key: .totalBalance)
    }

    private static func decodeNumber(from container: KeyedDecodingContainer<CodingKeys>, key: CodingKeys) throws -> Double? {
        guard container.contains(key) else { return nil }
        if try container.decodeNil(forKey: key) { return nil }
        if let value = try? container.decode(String.self, forKey: key), let parsed = Double(value), parsed.isFinite {
            return parsed
        }
        if let value = try? container.decode(Double.self, forKey: key), value.isFinite {
            return value
        }
        throw DecodingError.dataCorruptedError(forKey: key, in: container, debugDescription: "Invalid SiliconFlow numeric field")
    }
}

private enum SiliconFlowUserInfoError: LocalizedError {
    case unauthorized
    case forbidden
    case rateLimited
    case httpStatus(Int)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .unauthorized: return AppLocalization.string("SiliconFlow rejected this API Key (401). Check that the key is valid.")
        case .forbidden: return AppLocalization.string("SiliconFlow does not allow this API Key to query user information (403).")
        case .rateLimited: return AppLocalization.string("SiliconFlow has temporarily rate-limited requests (429); try again later.")
        case .httpStatus(let status): return AppLocalization.format("The SiliconFlow user information query failed (HTTP %@).", String(status))
        case .invalidResponse: return AppLocalization.string("The data format returned by SiliconFlow could not be recognized.")
        }
    }
}

private struct OpenRouterKeyResponse: Decodable {
    let data: OpenRouterKeyPayload
}

private struct OpenRouterKeyPayload: Decodable {
    let limit: Double?
    let limitRemaining: Double?
    let limitReset: String?
    let effectiveBudget: OpenRouterEffectiveBudgetPayload?
    let usage: Double?
    let usageDaily: Double?
    let usageWeekly: Double?
    let usageMonthly: Double?
    let freeModelDailyRequests: OpenRouterFreeModelRequests?

    enum CodingKeys: String, CodingKey {
        case limit, usage
        case limitRemaining = "limit_remaining"
        case limitReset = "limit_reset"
        case effectiveBudget = "effective_budget"
        case usageDaily = "usage_daily"
        case usageWeekly = "usage_weekly"
        case usageMonthly = "usage_monthly"
        case freeModelDailyRequests = "free_model_daily_requests"
    }
}

private struct OpenRouterEffectiveBudgetPayload: Decodable {
    let scope: String?
    let limitUSD: Double?
    let remainingUSD: Double?
    let resetInterval: String?

    enum CodingKeys: String, CodingKey {
        case scope
        case limitUSD = "limit_usd"
        case remainingUSD = "remaining_usd"
        case resetInterval = "reset_interval"
    }
}

private struct OpenRouterFreeModelRequests: Decodable {
    let used: Int?
    let limit: Int?
}

private enum OpenRouterKeyError: LocalizedError {
    case unauthorized
    case forbidden
    case rateLimited
    case httpStatus(Int)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .unauthorized: return AppLocalization.string("OpenRouter rejected this API Key (401). Check that the key is valid.")
        case .forbidden: return AppLocalization.string("OpenRouter does not allow this API Key to query Key usage (403).")
        case .rateLimited: return AppLocalization.string("OpenRouter has temporarily rate-limited requests (429); try again later.")
        case .httpStatus(let status): return AppLocalization.format("The OpenRouter Key usage query failed (HTTP %@).", String(status))
        case .invalidResponse: return AppLocalization.string("The data format returned by OpenRouter could not be recognized.")
        }
    }
}

private struct DeepSeekBalanceResponse: Decodable {
    let isAvailable: Bool
    let balanceInfos: [DeepSeekBalanceInfoPayload]

    enum CodingKeys: String, CodingKey {
        case isAvailable = "is_available"
        case balanceInfos = "balance_infos"
    }
}

private struct DeepSeekBalanceInfoPayload: Decodable {
    let currency: String
    let totalBalance: Double
    let grantedBalance: Double
    let toppedUpBalance: Double

    enum CodingKeys: String, CodingKey {
        case currency
        case totalBalance = "total_balance"
        case grantedBalance = "granted_balance"
        case toppedUpBalance = "topped_up_balance"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        currency = try container.decode(String.self, forKey: .currency)
        totalBalance = try Self.decodeAmount(from: container, key: .totalBalance)
        grantedBalance = try Self.decodeAmount(from: container, key: .grantedBalance)
        toppedUpBalance = try Self.decodeAmount(from: container, key: .toppedUpBalance)
    }

    private static func decodeAmount(from container: KeyedDecodingContainer<CodingKeys>, key: CodingKeys) throws -> Double {
        if let text = try? container.decode(String.self, forKey: key), let value = Double(text), value.isFinite {
            return value
        }
        if let value = try? container.decode(Double.self, forKey: key), value.isFinite {
            return value
        }
        throw DecodingError.dataCorruptedError(forKey: key, in: container, debugDescription: "Invalid balance amount")
    }
}

private enum DeepSeekBalanceError: LocalizedError {
    case unauthorized
    case forbidden
    case httpStatus(Int)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .unauthorized: return AppLocalization.string("DeepSeek rejected this API Key (401). Check that the key is valid.")
        case .forbidden: return AppLocalization.string("DeepSeek does not allow this API Key to query the balance (403).")
        case .httpStatus(let status): return AppLocalization.format("The DeepSeek balance query failed (HTTP %@).", String(status))
        case .invalidResponse: return AppLocalization.string("The data format returned by DeepSeek could not be recognized.")
        }
    }
}

enum LocalBalanceNotifications {
    static func requestAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                continuation.resume(returning: granted)
            }
        }
    }

    static func sendLowBalance(accountName: String, balance: Double, threshold: Double) async {
        let content = UNMutableNotificationContent()
        content.title = AppLocalization.string("Low API Balance")
        content.body = AppLocalization.format(
            "CNY balance for %@ is approximately ¥%@, below the alert threshold of ¥%@.",
            accountName,
            balance.formatted(.number.precision(.fractionLength(2))),
            threshold.formatted(.number.precision(.fractionLength(2)))
        )
        content.sound = .default
        let request = UNNotificationRequest(identifier: "apiwallet.lowbalance.\(UUID().uuidString)", content: content, trigger: nil)
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().add(request) { _ in continuation.resume() }
        }
    }
}


struct ProviderModelRecord: Identifiable, Equatable {
    let id: String
    let displayName: String
    let description: String?
    let isOfficiallyFree: Bool
    let pricingText: String?

    func matchesSearchTerm(_ term: String) -> Bool {
        let query = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return [displayName, id, description ?? "", pricingText ?? ""]
            .contains { $0.localizedCaseInsensitiveContains(query) }
    }
}

enum OfficialHTTPSOrigin {
    static func matches(_ candidate: URL, expected: URL) -> Bool {
        guard expected.scheme?.lowercased() == "https",
              candidate.scheme?.lowercased() == "https",
              expected.user == nil, expected.password == nil,
              candidate.user == nil, candidate.password == nil,
              let expectedHost = expected.host?.lowercased(),
              let candidateHost = candidate.host?.lowercased() else { return false }
        return expectedHost == candidateHost && effectivePort(expected) == effectivePort(candidate)
    }

    private static func effectivePort(_ url: URL) -> Int {
        url.port ?? 443
    }
}

enum ModelCatalogService {
    private static let maximumPages = 100

    static func fetch(provider: ProviderTemplate, apiKey: String?) async throws -> [ProviderModelRecord] {
        if provider.catalogRequiresAPIKey, apiKey?.isEmpty != false {
            throw ModelCatalogError.missingAPIKey(provider.name)
        }
        guard let officialURL = URL(string: provider.officialModelsURL),
              let baseURL = URL(string: provider.baseURL),
              OfficialHTTPSOrigin.matches(officialURL, expected: baseURL),
              let officialHost = officialURL.host?.lowercased() else {
            throw ModelCatalogError.invalidConfiguration
        }

        var collected: [ProviderModelRecord] = []
        var seenIDs = Set<String>()
        var pageToken: String?
        var lastToken: String?
        var finished = false

        for _ in 0..<maximumPages {
            let url = try makeURL(provider: provider, pageToken: pageToken)
            guard OfficialHTTPSOrigin.matches(url, expected: officialURL),
                  url.host?.lowercased() == officialHost else { throw ModelCatalogError.invalidConfiguration }
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
            request.httpMethod = "GET"
            request.setValue("application/json", forHTTPHeaderField: "Accept")

            switch provider.id {
            case "deepseek", "openai":
                request.setValue("Bearer \(apiKey ?? "")", forHTTPHeaderField: "Authorization")
            case "anthropic":
                request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
                request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            case "gemini":
                request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
            default:
                break
            }

            let redirectGuard = OfficialCatalogRedirectGuard(allowedOrigin: officialURL)
            let session = URLSession(configuration: .ephemeral, delegate: redirectGuard, delegateQueue: nil)
            defer { session.finishTasksAndInvalidate() }
            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await session.data(for: request)
            } catch {
                throw ModelCatalogError.network
            }
            guard let httpResponse = response as? HTTPURLResponse else { throw ModelCatalogError.invalidResponse }
            guard (200..<300).contains(httpResponse.statusCode) else {
                switch httpResponse.statusCode {
                case 401, 403: throw ModelCatalogError.unauthorized(provider.name)
                case 429: throw ModelCatalogError.rateLimited(provider.name)
                default: throw ModelCatalogError.httpStatus(provider.name, httpResponse.statusCode)
                }
            }

            let payload: [String: Any]
            do {
                guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    throw ModelCatalogError.invalidResponse
                }
                payload = object
            } catch let error as ModelCatalogError {
                throw error
            } catch {
                throw ModelCatalogError.invalidResponse
            }

            guard let rows = (provider.id == "gemini" ? payload["models"] : payload["data"]) as? [[String: Any]] else {
                throw ModelCatalogError.invalidResponse
            }
            for row in rows {
                guard let record = makeRecord(row, providerID: provider.id), seenIDs.insert(record.id).inserted else { continue }
                collected.append(record)
            }

            let next: String?
            if provider.id == "gemini" {
                next = payload["nextPageToken"] as? String
            } else if provider.id == "anthropic", (payload["has_more"] as? Bool) == true {
                guard let cursor = payload["last_id"] as? String, !cursor.isEmpty else {
                    throw ModelCatalogError.incompleteResults
                }
                next = cursor
            } else if provider.id == "openai", (payload["has_more"] as? Bool) == true {
                guard let cursor = payload["last_id"] as? String ?? payload["lastID"] as? String,
                      !cursor.isEmpty else {
                    throw ModelCatalogError.incompleteResults
                }
                next = cursor
            } else {
                next = nil
            }

            guard let next, !next.isEmpty else {
                finished = true
                break
            }
            guard next != pageToken, next != lastToken else { throw ModelCatalogError.incompleteResults }
            lastToken = pageToken
            pageToken = next
        }

        guard finished else { throw ModelCatalogError.incompleteResults }
        return collected
    }

    private static func makeURL(provider: ProviderTemplate, pageToken: String?) throws -> URL {
        guard var components = URLComponents(string: provider.officialModelsURL) else {
            throw ModelCatalogError.invalidConfiguration
        }
        var queryItems: [URLQueryItem] = []
        switch provider.id {
        case "openai":
            if let pageToken { queryItems.append(URLQueryItem(name: "after", value: pageToken)) }
        case "anthropic":
            queryItems.append(URLQueryItem(name: "limit", value: "1000"))
            if let pageToken { queryItems.append(URLQueryItem(name: "after_id", value: pageToken)) }
        case "gemini":
            queryItems.append(URLQueryItem(name: "pageSize", value: "1000"))
            if let pageToken { queryItems.append(URLQueryItem(name: "pageToken", value: pageToken)) }
        default:
            break
        }
        components.queryItems = queryItems.isEmpty ? nil : queryItems
        guard let url = components.url else { throw ModelCatalogError.invalidConfiguration }
        return url
    }

    private static func makeRecord(_ row: [String: Any], providerID: String) -> ProviderModelRecord? {
        let rawID = row["id"] as? String
        let baseModelID = row["baseModelId"] as? String
        let resourceName = row["name"] as? String
        let id: String
        if providerID == "gemini", let baseModelID, !baseModelID.isEmpty {
            id = baseModelID
        } else if let rawID, !rawID.isEmpty {
            id = rawID
        } else if let resourceName, !resourceName.isEmpty {
            id = resourceName.hasPrefix("models/") ? String(resourceName.dropFirst("models/".count)) : resourceName
        } else {
            return nil
        }

        let name = (row["display_name"] as? String)
            ?? (row["displayName"] as? String)
            ?? (row["name"] as? String)
            ?? id
        let detail = row["description"] as? String
        let pricing = row["pricing"] as? [String: Any]
        let promptPrice = numeric(pricing?["prompt"])
        let completionPrice = numeric(pricing?["completion"])
        let isOpenRouterFree = providerID == "openrouter" && (
            id.hasSuffix(":free") || (promptPrice == 0 && completionPrice == 0)
        )
        let priceText: String?
        if providerID == "openrouter", let promptPrice, let completionPrice {
            priceText = AppLocalization.format(
                "Input %@ · Output %@ USD/token",
                promptPrice.formatted(.number.precision(.fractionLength(0...10))),
                completionPrice.formatted(.number.precision(.fractionLength(0...10)))
            )
        } else {
            priceText = nil
        }
        return ProviderModelRecord(id: id, displayName: name, description: detail, isOfficiallyFree: isOpenRouterFree, pricingText: priceText)
    }

    private static func numeric(_ value: Any?) -> Double? {
        if let text = value as? String { return Double(text) }
        if let number = value as? NSNumber { return number.doubleValue }
        return nil
    }
}

private final class OfficialCatalogRedirectGuard: NSObject, URLSessionTaskDelegate {
    private let allowedOrigin: URL

    init(allowedOrigin: URL) {
        self.allowedOrigin = allowedOrigin
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let redirectURL = request.url,
              OfficialHTTPSOrigin.matches(redirectURL, expected: allowedOrigin) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}

private enum ModelCatalogError: LocalizedError {
    case missingAPIKey(String)
    case unauthorized(String)
    case rateLimited(String)
    case httpStatus(String, Int)
    case network
    case invalidResponse
    case invalidConfiguration
    case incompleteResults

    var errorDescription: String? {
        switch self {
        case .missingAPIKey(let provider): return AppLocalization.format("Add and save the %@ API Key before manually refreshing the official model catalog.", provider)
        case .unauthorized(let provider): return AppLocalization.format("The official %@ model catalog rejected this Key (401/403); check the Key or API permissions.", provider)
        case .rateLimited(let provider): return AppLocalization.format("The official %@ model catalog is temporarily rate-limited (429); try again later.", provider)
        case .httpStatus(let provider, let code): return AppLocalization.format("The official %@ model catalog request failed (HTTP %@).", provider, String(code))
        case .network: return AppLocalization.string("The network connection failed; the key was not sent to a custom host.")
        case .invalidResponse: return AppLocalization.string("The official model catalog returned an unrecognized data format; the last successful result was preserved.")
        case .invalidConfiguration: return AppLocalization.string("This provider's official catalog URL configuration is invalid; no request was made to protect the key.")
        case .incompleteResults: return AppLocalization.string("The official model catalog pagination was incomplete; nothing was updated to avoid showing a partial list.")
        }
    }
}
