import Foundation

struct Subscription: Identifiable, Codable, Equatable {
    static let presets = ["ChatGPT Plus", "ChatGPT Pro", "ChatGPT Business", "ChatGPT Enterprise", "Claude Pro", "Claude Max", "Google AI Pro", "Google AI Ultra"]
    static let currencies = ["USD", "CNY", "EUR", "GBP", "JPY", "HKD", "TWD", "CAD", "AUD", "INR", "KRW", "SGD"]
    var id = UUID()
    var name = "ChatGPT Plus"
    var price: Decimal = 0
    var currency = "USD"
    var annual = false
    var renewal = Date()
    var anchorDay: Int?
    var space: AccountSpace?
    var isOpenAI: Bool {
        ["chatgpt", "openai", "codex", "gpt", "opai"].contains { name.localizedCaseInsensitiveContains($0) }
    }

    var group: AccountSpace { space ?? (isOpenAI ? .unassigned : .other) }
    var displayName: String { group.labelled(name) }
    var billingEnabled: Bool?
    var pinned: Bool?
    var codexID: UUID?
    var onDevice: Bool?
    var codexUpdated: Date?
    var additional: [NamedQuota]?
    var legacyUpdatedAt: Date?
    var fiveHour: QuotaReading?
    var weekly: QuotaReading?
    // Previous releases stored one unlabelled reading. Keep its original scope.
    var remainingPercent: Int?
    var reset: Date?

    var tracksBilling: Bool { billingEnabled ?? true }

    var readings: [QuotaItem] {
        var result: [QuotaItem] = []
        if let fiveHour { result.append(QuotaItem(window: .fiveHour, reading: fiveHour)) }
        if let weekly { result.append(QuotaItem(window: .weekly, reading: weekly)) }
        if let remainingPercent {
            let value = QuotaReading(percent: remainingPercent, reset: reset, updatedAt: legacyUpdatedAt)
            result.append(QuotaItem(window: .other, reading: value))
        }
        for entry in additional ?? [] {
            result.append(QuotaItem(window: .other, reading: entry.reading, custom: entry))
        }
        return result
    }

    static func ordered(_ plans: [Self], by sort: PlanOrder, now: Date) -> [Self] {
        if sort == .saved {
            guard plans.contains(where: { $0.pinned == true }) else { return plans }
            return plans.filter { $0.pinned == true } + plans.filter { $0.pinned != true }
        }

        // Rank once per plan, without building display rows inside the comparator.
        let ranks = plans.map { plan -> Double in
            var rank = Double.infinity
            func include(_ percent: Int?, _ reset: Date?) {
                guard let percent, reset.map({ $0 > now }) ?? true else { return }
                if sort == .reset {
                    if let reset { rank = min(rank, reset.timeIntervalSinceReferenceDate) }
                } else if (0...100).contains(percent) {
                    rank = min(rank, Double(percent))
                }
            }
            include(plan.fiveHour?.percent, plan.fiveHour?.reset)
            include(plan.weekly?.percent, plan.weekly?.reset)
            include(plan.remainingPercent, plan.reset)
            for entry in plan.additional ?? [] { include(entry.reading.percent, entry.reading.reset) }
            return rank
        }
        return plans.indices.sorted { a, b in
            let first = plans[a].pinned == true
            if first != (plans[b].pinned == true) { return first }
            return ranks[a] < ranks[b]
        }.map { plans[$0] }
    }

    var monthlyPrice: Decimal { annual ? price / 12 : price }

    func daysUntilRenewal(from date: Date, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                to: calendar.startOfDay(for: renewal)).day ?? 0
    }

    mutating func advance(calendar: Calendar = .current) {
        let anchor = anchorDay ?? calendar.component(.day, from: renewal)
        guard let next = calendar.date(byAdding: .month, value: annual ? 12 : 1, to: renewal),
              let range = calendar.range(of: .day, in: .month, for: next),
              let start = calendar.dateInterval(of: .month, for: next)?.start,
              let date = calendar.date(byAdding: .day, value: min(anchor, range.count) - 1, to: start) else { return }
        anchorDay = anchor
        renewal = date
    }

    func remaining(at date: Date) -> Int? {
        if let reset, reset <= date { return nil }
        return remainingPercent
    }

    static func monthlyTotals(_ plans: [Self]) -> [String: Decimal] {
        plans.filter(\.tracksBilling).reduce(into: [:]) { $0[$1.currency, default: 0] += $1.monthlyPrice }
    }
}

enum QuotaWindow: String {
    case fiveHour = "5 hours"
    case weekly = "Weekly"
    case other = "Other quota"
}

enum PlanOrder: String, CaseIterable {
    case saved = "Default order"
    case remaining = "Lowest remaining"
    case reset = "Next reset"
}

struct NamedQuota: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var reading: QuotaReading
}

struct QuotaItem: Identifiable {
    let window: QuotaWindow
    let reading: QuotaReading
    var custom: NamedQuota?
    var id: String { custom?.id.uuidString ?? window.rawValue }
    var title: String { custom?.name ?? AppLocalization.string(window.rawValue) }
}

struct QuotaReading: Codable, Equatable {
    var percent: Int
    var reset: Date?
    var updatedAt: Date?

    func remaining(at date: Date) -> Int? {
        guard (0...100).contains(percent), reset.map({ $0 > date }) ?? true else { return nil }
        return percent
    }

    func countdown(at date: Date) -> String? {
        guard let reset, reset > date else { return nil }
        let minutes = Int(ceil(reset.timeIntervalSince(date) / 60))
        if minutes.isMultiple(of: 1440) { return AppLocalization.format("%@ d", String(minutes / 1440)) }
        if minutes >= 1440 {
            return AppLocalization.format("%@d %@h", String(minutes / 1440), String(minutes / 60 % 24))
        }
        if minutes.isMultiple(of: 60) { return AppLocalization.format("%@ hr", String(minutes / 60)) }
        if minutes >= 60 {
            return AppLocalization.format("%@h %@m", String(minutes / 60), String(minutes % 60))
        }
        return AppLocalization.format("%@m", String(minutes))
    }
}

enum AccountSpace: String, Codable, CaseIterable {
    case personal = "Personal"
    case work = "Work"
    case unassigned = "Unconfirmed"
    case other = "Other plans"

    func labelled(_ name: String) -> String {
        self == .other ? name : name + " · " + AppLocalization.string(rawValue)
    }
}
