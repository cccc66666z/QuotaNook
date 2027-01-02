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
    var fiveHour: QuotaReading?
    var weekly: QuotaReading?
    // Previous releases stored one unlabelled reading. Keep its original scope.
    var remainingPercent: Int?
    var reset: Date?

    var tracksBilling: Bool { billingEnabled ?? true }

    var readings: [(window: QuotaWindow, reading: QuotaReading)] {
        var result: [(QuotaWindow, QuotaReading)] = []
        if let fiveHour { result.append((.fiveHour, fiveHour)) }
        if let weekly { result.append((.weekly, weekly)) }
        if let remainingPercent {
            result.append((.other, QuotaReading(percent: remainingPercent, reset: reset)))
        }
        return result
    }

    func priorityReading(at date: Date) -> (window: QuotaWindow, reading: QuotaReading)? {
        readings.min { lhs, rhs in
            let a = lhs.reading.remaining(at: date) ?? 101
            let b = rhs.reading.remaining(at: date) ?? 101
            if a != b { return a < b }
            return (lhs.reading.reset ?? .distantFuture) < (rhs.reading.reset ?? .distantFuture)
        }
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

struct QuotaReading: Codable, Equatable {
    var percent: Int
    var reset: Date?

    func remaining(at date: Date) -> Int? {
        guard (0...100).contains(percent), reset.map({ $0 > date }) ?? true else { return nil }
        return percent
    }

    func countdown(at date: Date) -> String? {
        guard let reset, reset > date else { return nil }
        let minutes = Int(ceil(reset.timeIntervalSince(date) / 60))
        if minutes >= 1440 {
            return AppLocalization.format("%@d %@h", String(minutes / 1440), String(minutes / 60 % 24))
        }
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
