import Foundation

enum AppTab: String, CaseIterable, Identifiable {
    case home
    case accounts
    case plans
    case settings

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .home: return "Overview"
        case .accounts: return "Accounts"
        case .plans: return "Plans"
        case .settings: return "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .home: return "square.grid.2x2.fill"
        case .accounts: return "key.horizontal.fill"
        case .plans: return "calendar.badge.clock"
        case .settings: return "gearshape.fill"
        }
    }
}

enum AppLocalization {
    static func count(_ number: Int, singular: String, plural: String) -> String {
        format(number == 1 ? singular : plural, String(number))
    }

    static func string(_ key: String) -> String {
        NSLocalizedString(key, tableName: "Localizable", bundle: .main, value: key, comment: "")
    }

    static func string(_ key: String, language: String) -> String {
        guard let url = Bundle.main.url(forResource: language, withExtension: "lproj"),
              let bundle = Bundle(url: url) else { return key }
        return bundle.localizedString(forKey: key, value: key, table: "Localizable")
    }

    static func format(_ key: String, _ arguments: CVarArg...) -> String {
        String(
            format: string(key),
            locale: Locale.autoupdatingCurrent,
            arguments: arguments
        )
    }

    static func format(_ key: String, language: String, arguments: [CVarArg]) -> String {
        String(
            format: string(key, language: language),
            locale: Locale(identifier: language),
            arguments: arguments
        )
    }
}

enum WalletDateFormat {
    static func localDateTime(_ date: Date, locale: Locale = .autoupdatingCurrent) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    static func utcDay(_ date: Date, locale: Locale = .autoupdatingCurrent) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateStyle = .long
        formatter.timeStyle = .none
        return "\(formatter.string(from: date)) UTC"
    }

    static func utcDateTime(_ date: Date, locale: Locale = .autoupdatingCurrent) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateStyle = .long
        formatter.timeStyle = .short
        return "\(formatter.string(from: date)) UTC"
    }
}

struct BalanceInfo: Codable, Identifiable, Equatable {
    var currency: String
    var totalBalance: Double
    var grantedBalance: Double
    var toppedUpBalance: Double

    var id: String { currency }

    var symbol: String {
        switch currency.uppercased() {
        case "CNY": return "¥"
        case "USD": return "$"
        case "CAD": return "CA$"
        case "AUD": return "A$"
        case "EUR": return "€"
        case "GBP": return "£"
        case "JPY": return "¥"
        default: return "\(currency) "
        }
    }

    var formattedTotal: String {
        "\(symbol)\(totalBalance.formatted(.number.precision(.fractionLength(2))))"
    }
}

struct CurrencyBalanceTotal: Identifiable, Equatable {
    var currency: String
    var amount: Double

    var id: String { currency }

    var symbol: String {
        switch currency.uppercased() {
        case "CNY", "JPY": return "¥"
        case "USD": return "$"
        case "CAD": return "CA$"
        case "AUD": return "A$"
        case "EUR": return "€"
        case "GBP": return "£"
        default: return "\(currency.uppercased()) "
        }
    }

    var formattedAmount: String {
        "\(symbol)\(amount.formatted(.number.precision(.fractionLength(2))))"
    }
}

struct BalanceSnapshot: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var capturedAt: Date = Date()
    var balances: [BalanceInfo]
}

/// OpenRouter GET /api/v1/key 返回的 Key 级额度和滚动用量，不代表整个账户余额。
struct OpenRouterMetrics: Codable, Equatable {
    var limit: Double?
    var limitRemaining: Double?
    var limitReset: String?
    var effectiveBudgetScope: String?
    var effectiveBudgetLimit: Double?
    var effectiveBudgetRemaining: Double?
    var effectiveBudgetResetInterval: String?
    var usage: Double?
    var usageDaily: Double?
    var usageWeekly: Double?
    var usageMonthly: Double?
    var freeModelDailyUsed: Int?
    var freeModelDailyLimit: Int?
    var fetchedAt: Date = Date()

    var normalizedEffectiveBudgetScope: String? {
        guard let scope = effectiveBudgetScope?.trimmingCharacters(in: .whitespacesAndNewlines), !scope.isEmpty else { return nil }
        return scope
    }

    var hasEffectiveBudget: Bool {
        normalizedEffectiveBudgetScope != nil || effectiveBudgetLimit != nil || effectiveBudgetRemaining != nil || effectiveBudgetResetInterval != nil
    }

    var preferredRemainingAmount: Double? {
        hasEffectiveBudget ? effectiveBudgetRemaining : limitRemaining
    }
}

/// SiliconFlow /v1/user/info exposes these raw values, but its public schema does not declare a currency or unit.
struct SiliconFlowMetrics: Codable, Equatable {
    var balance: Double?
    var chargeBalance: Double?
    var totalBalance: Double?
    var fetchedAt: Date = Date()

    private enum CodingKeys: String, CodingKey {
        case balance, chargeBalance, totalBalance, fetchedAt
    }

    init(balance: Double?, chargeBalance: Double?, totalBalance: Double?, fetchedAt: Date = Date()) {
        self.balance = balance
        self.chargeBalance = chargeBalance
        self.totalBalance = totalBalance
        self.fetchedAt = fetchedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        balance = try Self.decodeNumber(from: container, key: .balance)
        chargeBalance = try Self.decodeNumber(from: container, key: .chargeBalance)
        totalBalance = try Self.decodeNumber(from: container, key: .totalBalance)
        fetchedAt = try container.decodeIfPresent(Date.self, forKey: .fetchedAt) ?? Date()
    }

    private static func decodeNumber(from container: KeyedDecodingContainer<CodingKeys>, key: CodingKeys) throws -> Double? {
        if let text = try? container.decode(String.self, forKey: key) {
            guard let value = Double(text), value.isFinite else {
                throw DecodingError.dataCorruptedError(forKey: key, in: container, debugDescription: "Invalid SiliconFlow value")
            }
            return value
        }
        if let value = try? container.decode(Double.self, forKey: key) {
            guard value.isFinite else {
                throw DecodingError.dataCorruptedError(forKey: key, in: container, debugDescription: "Invalid SiliconFlow value")
            }
            return value
        }
        return nil
    }
}

/// Together billing usage is organization-wide USD usage, not balance or per-key usage.
struct TogetherUsageMetrics: Codable, Equatable {
    var billingPeriod: String
    var totalCostUSD: Double
    var lineItemCount: Int
    var organizationID: String?
    var fetchedAt: Date = Date()
}

/// Fireworks SELF-scope rated costs grouped by UTC day; currency is preserved per API response.
struct FireworksDailyCost: Codable, Identifiable, Equatable {
    var day: Date
    var currencyCode: String
    var units: Int64
    var nanos: Int32

    var id: String { "\(day.timeIntervalSince1970)-\(currencyCode)" }
    var amount: Decimal { Decimal(units) + Decimal(nanos) / Decimal(1_000_000_000) }
}

struct FireworksUsageMetrics: Codable, Equatable {
    var startTime: Date
    var endTime: Date
    var dailyCosts: [FireworksDailyCost]
    var attributionCompleteness: String?
    var fetchedAt: Date = Date()

    /// Totals remain separated by currency; they are never treated as account balances.
    var formattedTotalsByCurrency: String {
        let grouped = Dictionary(grouping: dailyCosts) { $0.currencyCode }
        return grouped.keys.sorted().map { currency in
            let total = grouped[currency, default: []].reduce(Decimal.zero) { $0 + $1.amount }
            return "\(currency) \(total.formatted(.number.precision(.fractionLength(0...9))))"
        }.joined(separator: " · ")
    }
}

enum UsageTrendMetric: String, Codable, CaseIterable {
    case openRouterDailyUsage
    case togetherMonthToDate
}

struct UsageTrendSnapshot: Codable, Identifiable, Equatable {
    var id: UUID
    var capturedAt: Date
    var metric: UsageTrendMetric
    var valueUSD: Double
    var periodKey: String?

    init?(id: UUID = UUID(), capturedAt: Date = Date(), metric: UsageTrendMetric, valueUSD: Double, periodKey: String? = nil) {
        guard valueUSD.isFinite else { return nil }
        self.id = id
        self.capturedAt = capturedAt
        self.metric = metric
        self.valueUSD = valueUSD
        self.periodKey = periodKey
    }
}

struct ProviderAccount: Identifiable, Codable {
    var id: UUID = UUID()
    var providerID: String?
    var name: String
    var baseURL: String
    var space: AccountSpace?
    var displayName: String {
        providerIconID == "openai" || URL(string: baseURL)?.host?.lowercased() == "api.openai.com"
            ? (space ?? .unassigned).labelled(name) : name
    }
    var budget: APIBudget?
    var keychainKey: String
    var balanceInfos: [BalanceInfo]
    var isAvailableForRequests: Bool?
    var monitoringEnabled: Bool
    var createdAt: Date = Date()
    var lastUpdated: Date?
    var lastSyncError: String?
    var balanceSnapshots: [BalanceSnapshot]
    var openRouterMetrics: OpenRouterMetrics?
    var siliconFlowMetrics: SiliconFlowMetrics?
    var togetherUsageMetrics: TogetherUsageMetrics?
    var fireworksAccountID: String?
    var fireworksUsageMetrics: FireworksUsageMetrics?
    var usageTrendSnapshots: [UsageTrendSnapshot]

    init(
        id: UUID = UUID(),
        providerID: String? = nil,
        name: String,
        baseURL: String,
        keychainKey: String,
        balanceInfos: [BalanceInfo] = [],
        isAvailableForRequests: Bool? = nil,
        monitoringEnabled: Bool,
        createdAt: Date = Date(),
        lastUpdated: Date? = nil,
        lastSyncError: String? = nil,
        balanceSnapshots: [BalanceSnapshot] = [],
        openRouterMetrics: OpenRouterMetrics? = nil,
        siliconFlowMetrics: SiliconFlowMetrics? = nil,
        togetherUsageMetrics: TogetherUsageMetrics? = nil,
        fireworksAccountID: String? = nil,
        fireworksUsageMetrics: FireworksUsageMetrics? = nil,
        usageTrendSnapshots: [UsageTrendSnapshot] = []
    ) {
        self.id = id
        self.providerID = providerID
        self.name = name
        self.baseURL = baseURL
        self.keychainKey = keychainKey
        self.balanceInfos = balanceInfos
        self.isAvailableForRequests = isAvailableForRequests
        self.monitoringEnabled = monitoringEnabled
        self.createdAt = createdAt
        self.lastUpdated = lastUpdated
        self.lastSyncError = lastSyncError
        self.balanceSnapshots = balanceSnapshots
        self.openRouterMetrics = openRouterMetrics
        self.siliconFlowMetrics = siliconFlowMetrics
        self.togetherUsageMetrics = togetherUsageMetrics
        self.fireworksAccountID = fireworksAccountID
        self.fireworksUsageMetrics = fireworksUsageMetrics
        self.usageTrendSnapshots = usageTrendSnapshots
    }

    /// 仅 DeepSeek 有官方币种余额接口；其他服务商的额度／用量不作为账户余额显示。
    var primaryBalance: BalanceInfo? {
        guard isDeepSeekAccount else { return nil }
        // Keep the API's currency order and spotlight its first non-zero native balance.
        return balanceInfos.first(where: { $0.totalBalance != 0 }) ?? balanceInfos.first
    }

    var balance: Double? { primaryBalance?.totalBalance }
    var balanceCurrency: String? { primaryBalance?.currency }

    var isDeepSeekAccount: Bool {
        if providerID == "deepseek" { return true }
        return URL(string: baseURL)?.host?.lowercased() == "api.deepseek.com"
    }

    var isOpenRouterAccount: Bool {
        if providerID == "openrouter" { return true }
        return URL(string: baseURL)?.host?.lowercased() == "openrouter.ai"
    }

    var isSiliconFlowAccount: Bool {
        if providerID == "siliconflow" { return true }
        let host = URL(string: baseURL)?.host?.lowercased()
        return host == "api.siliconflow.com" || host == "api.siliconflow.cn"
    }

    var isTogetherAIAccount: Bool {
        if providerID == "together" { return true }
        return URL(string: baseURL)?.host?.lowercased() == "api.together.ai"
    }

    var isFireworksAccount: Bool {
        if providerID == "fireworks" { return true }
        return URL(string: baseURL)?.host?.lowercased() == "api.fireworks.ai"
    }

    var providerIconID: String {
        if let providerID,
           ["openrouter", "deepseek", "openai", "anthropic", "gemini", "groq", "mistral", "siliconflow", "together", "fireworks"].contains(providerID.lowercased()) {
            return providerID.lowercased()
        }
        if isDeepSeekAccount { return "deepseek" }
        if isOpenRouterAccount { return "openrouter" }
        if isSiliconFlowAccount { return "siliconflow" }
        if isTogetherAIAccount { return "together" }
        if isFireworksAccount { return "fireworks" }
        return name.lowercased()
    }

    var siliconFlowAPIHost: String? {
        guard isSiliconFlowAccount else { return nil }
        guard let host = URL(string: baseURL)?.host?.lowercased() else { return nil }
        switch host {
        case "api.siliconflow.com", "api.siliconflow.cn": return host
        default: return nil
        }
    }

    func balanceInfo(for currency: String) -> BalanceInfo? {
        balanceInfos.first { $0.currency.caseInsensitiveCompare(currency) == .orderedSame }
    }

    func formattedBalance(for currency: String? = nil) -> String {
        let info = currency.flatMap { balanceInfo(for: $0) } ?? primaryBalance
        return info?.formattedTotal ?? AppLocalization.string("Not synced")
    }

    mutating func appendUsageTrendSnapshots(_ snapshots: [UsageTrendSnapshot], limitPerMetric: Int = 500) {
        guard !snapshots.isEmpty else { return }
        usageTrendSnapshots.append(contentsOf: snapshots)
        trimUsageTrendSnapshots(limitPerMetric: limitPerMetric)
    }

    private mutating func trimUsageTrendSnapshots(limitPerMetric: Int = 500) {
        let keepCount = max(limitPerMetric, 0)
        for metric in UsageTrendMetric.allCases {
            let retainedIDs = Set(
                usageTrendSnapshots
                    .filter { $0.metric == metric }
                    .sorted { $0.capturedAt < $1.capturedAt }
                    .suffix(keepCount)
                    .map(\.id)
            )
            usageTrendSnapshots.removeAll { $0.metric == metric && !retainedIDs.contains($0.id) }
        }
        usageTrendSnapshots.sort { $0.capturedAt < $1.capturedAt }
    }

    private enum CodingKeys: String, CodingKey {
        case space, budget, id, providerID, name, baseURL, keychainKey, balanceInfos, balance
        case isAvailableForRequests, monitoringEnabled, createdAt, lastUpdated, lastSyncError, balanceSnapshots
        case openRouterMetrics, siliconFlowMetrics, togetherUsageMetrics, fireworksAccountID, fireworksUsageMetrics, usageTrendSnapshots
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decode(String.self, forKey: .name)
        baseURL = try container.decode(String.self, forKey: .baseURL)
        space = try container.decodeIfPresent(AccountSpace.self, forKey: .space)
        budget = try container.decodeIfPresent(APIBudget.self, forKey: .budget)
        keychainKey = try container.decode(String.self, forKey: .keychainKey)
        providerID = try container.decodeIfPresent(String.self, forKey: .providerID)
            ?? (URL(string: baseURL)?.host?.lowercased() == "api.deepseek.com" ? "deepseek" : nil)
        balanceInfos = try container.decodeIfPresent([BalanceInfo].self, forKey: .balanceInfos) ?? []
        let legacyDeepSeekAccount = providerID == "deepseek" || URL(string: baseURL)?.host?.lowercased() == "api.deepseek.com"
        if balanceInfos.isEmpty, legacyDeepSeekAccount, let oldBalance = try container.decodeIfPresent(Double.self, forKey: .balance) {
            balanceInfos = [BalanceInfo(currency: "CNY", totalBalance: oldBalance, grantedBalance: 0, toppedUpBalance: 0)]
        }
        isAvailableForRequests = try container.decodeIfPresent(Bool.self, forKey: .isAvailableForRequests)
        monitoringEnabled = try container.decodeIfPresent(Bool.self, forKey: .monitoringEnabled) ?? false
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        lastUpdated = try container.decodeIfPresent(Date.self, forKey: .lastUpdated)
        lastSyncError = try container.decodeIfPresent(String.self, forKey: .lastSyncError)
        balanceSnapshots = try container.decodeIfPresent([BalanceSnapshot].self, forKey: .balanceSnapshots) ?? []
        openRouterMetrics = try container.decodeIfPresent(OpenRouterMetrics.self, forKey: .openRouterMetrics)
        siliconFlowMetrics = try container.decodeIfPresent(SiliconFlowMetrics.self, forKey: .siliconFlowMetrics)
        togetherUsageMetrics = try container.decodeIfPresent(TogetherUsageMetrics.self, forKey: .togetherUsageMetrics)
        fireworksAccountID = try container.decodeIfPresent(String.self, forKey: .fireworksAccountID)
        fireworksUsageMetrics = try container.decodeIfPresent(FireworksUsageMetrics.self, forKey: .fireworksUsageMetrics)
        usageTrendSnapshots = try container.decodeIfPresent([UsageTrendSnapshot].self, forKey: .usageTrendSnapshots) ?? []
        trimUsageTrendSnapshots()
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(providerID, forKey: .providerID)
        try container.encode(name, forKey: .name)
        try container.encode(baseURL, forKey: .baseURL)
        try container.encodeIfPresent(space, forKey: .space)
        try container.encodeIfPresent(budget, forKey: .budget)
        try container.encode(keychainKey, forKey: .keychainKey)
        try container.encode(balanceInfos, forKey: .balanceInfos)
        // Keep the old field readable by v0.1 builds if the user temporarily downgrades.
        try container.encodeIfPresent(balance, forKey: .balance)
        try container.encodeIfPresent(isAvailableForRequests, forKey: .isAvailableForRequests)
        try container.encode(monitoringEnabled, forKey: .monitoringEnabled)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encodeIfPresent(lastUpdated, forKey: .lastUpdated)
        try container.encodeIfPresent(lastSyncError, forKey: .lastSyncError)
        try container.encode(balanceSnapshots, forKey: .balanceSnapshots)
        try container.encodeIfPresent(openRouterMetrics, forKey: .openRouterMetrics)
        try container.encodeIfPresent(siliconFlowMetrics, forKey: .siliconFlowMetrics)
        try container.encodeIfPresent(togetherUsageMetrics, forKey: .togetherUsageMetrics)
        try container.encodeIfPresent(fireworksAccountID, forKey: .fireworksAccountID)
        try container.encodeIfPresent(fireworksUsageMetrics, forKey: .fireworksUsageMetrics)
        try container.encode(usageTrendSnapshots, forKey: .usageTrendSnapshots)
    }
}

struct ProviderTemplate: Identifiable, Hashable {
    let id: String
    let name: String
    let baseURL: String
    let symbol: String
    let tintName: String
    let supportsBalance: Bool
    let supportsUsage: Bool

    var supportsLiveData: Bool { supportsBalance || supportsUsage }
    var supportsModelCatalog: Bool { Self.popularIDs.contains(id) }

    var officialModelsURL: String {
        switch id {
        case "openrouter": return "https://openrouter.ai/api/v1/models"
        case "deepseek": return "https://api.deepseek.com/models"
        case "groq": return "https://api.groq.com/openai/v1/models"
        case "mistral": return "https://api.mistral.ai/v1/models"
        case "openai": return "https://api.openai.com/v1/models"
        case "anthropic": return "https://api.anthropic.com/v1/models"
        case "gemini": return "https://generativelanguage.googleapis.com/v1beta/models"
        default: return baseURL
        }
    }

    var officialDocsURL: String {
        switch id {
        case "groq": return "https://console.groq.com/docs/models"
        case "mistral": return "https://docs.mistral.ai/api/endpoint/models"
        case "openrouter": return "https://openrouter.ai/docs/api-reference/models"
        case "deepseek": return "https://api-docs.deepseek.com/api/list-models/"
        case "openai": return "https://developers.openai.com/api/reference/resources/models/methods/list"
        case "anthropic": return "https://docs.anthropic.com/en/api/models-list"
        case "gemini": return "https://ai.google.dev/api/rest/v1beta/models/list"
        default: return officialModelsURL
        }
    }

    var apiKeyURL: String {
        switch id {
        case "openrouter": return "https://openrouter.ai/settings/keys"
        case "deepseek": return "https://platform.deepseek.com/api_keys"
        case "groq": return "https://console.groq.com/keys"
        case "mistral": return "https://console.mistral.ai/api-keys"
        case "openai": return "https://platform.openai.com/api-keys"
        case "anthropic": return "https://console.anthropic.com/settings/keys"
        case "gemini": return "https://aistudio.google.com/apikey"
        default: return officialDocsURL
        }
    }

    var catalogRequiresAPIKey: Bool { supportsModelCatalog && id != "openrouter" }

    static let presets: [ProviderTemplate] = [
        .init(id: "openrouter", name: "OpenRouter", baseURL: "https://openrouter.ai/api/v1", symbol: "point.3.connected.trianglepath.dotted", tintName: "purple", supportsBalance: false, supportsUsage: true),
        .init(id: "deepseek", name: "DeepSeek", baseURL: "https://api.deepseek.com", symbol: "sparkles", tintName: "blue", supportsBalance: true, supportsUsage: false),
        .init(id: "openai", name: "OpenAI", baseURL: "https://api.openai.com/v1", symbol: "circle.hexagongrid.fill", tintName: "mint", supportsBalance: false, supportsUsage: false),
        .init(id: "anthropic", name: "Anthropic", baseURL: "https://api.anthropic.com", symbol: "asterisk", tintName: "orange", supportsBalance: false, supportsUsage: false),
        .init(id: "gemini", name: "Google Gemini", baseURL: "https://generativelanguage.googleapis.com/v1beta", symbol: "sparkle", tintName: "cyan", supportsBalance: false, supportsUsage: false),
        .init(id: "groq", name: "Groq", baseURL: "https://api.groq.com/openai/v1", symbol: "bolt.fill", tintName: "orange", supportsBalance: false, supportsUsage: false),
        .init(id: "mistral", name: "Mistral AI", baseURL: "https://api.mistral.ai/v1", symbol: "wind", tintName: "orange", supportsBalance: false, supportsUsage: false),
        .init(id: "siliconflow", name: "SiliconFlow", baseURL: "https://api.siliconflow.com/v1", symbol: "waveform.path", tintName: "cyan", supportsBalance: false, supportsUsage: true),
        .init(id: "together", name: "Together AI", baseURL: "https://api.together.ai/v1", symbol: "person.3.sequence.fill", tintName: "mint", supportsBalance: false, supportsUsage: true),
        .init(id: "fireworks", name: "Fireworks AI", baseURL: "https://api.fireworks.ai/inference/v1", symbol: "flame.fill", tintName: "orange", supportsBalance: false, supportsUsage: true)
    ]

    static let popularIDs: Set<String> = ["openrouter", "deepseek", "openai", "anthropic", "gemini", "groq", "mistral"]
    static var popular: [ProviderTemplate] { presets.filter { popularIDs.contains($0.id) } }
    static var otherSupported: [ProviderTemplate] { presets.filter { !popularIDs.contains($0.id) } }
}

/// A projection of net balance changes, never billed usage.
enum BalanceForecast: Equatable {
    case stale, insufficient, flat, depleted
    case estimate(dailyDrop: Double, daysLeft: Double)

    func warns(within days: Int) -> Bool {
        guard days > 0 else { return false }
        switch self {
        case .depleted: return true
        case .estimate(_, let remaining): return remaining <= Double(days)
        default: return false
        }
    }
}

extension ProviderAccount {
    func forecast(for balance: BalanceInfo, now: Date = Date()) -> BalanceForecast {
        let day = 86400.0
        guard isDeepSeekAccount, canRefreshLiveData, lastSyncError == nil,
              let end = balanceSnapshots.last?.capturedAt, end == lastUpdated,
              (0...day).contains(now.timeIntervalSince(end)) else { return .stale }
        guard balance.totalBalance > 0 else { return .depleted }
        var oldest = end
        var amount = balance.totalBalance
        var samples = 0
        for snapshot in balanceSnapshots.reversed() {
            guard snapshot.capturedAt <= oldest, end.timeIntervalSince(snapshot.capturedAt) <= 7 * day,
                  let reading = snapshot.balances.first(where: { $0.id.uppercased() == balance.id.uppercased() }),
                  reading.totalBalance >= amount else { break }
            if samples > 0 && snapshot.capturedAt == oldest { continue }
            oldest = snapshot.capturedAt
            amount = reading.totalBalance
            samples += 1
        }
        let span = end.timeIntervalSince(oldest) / day
        guard samples >= 3, span >= 1 else { return .insufficient }
        let drop = (amount - balance.totalBalance) / span
        guard drop > 0, drop.isFinite else { return .flat }
        let days = balance.totalBalance / drop
        guard days.isFinite else { return .insufficient }
        return .estimate(dailyDrop: drop, daysLeft: days)
    }
}
