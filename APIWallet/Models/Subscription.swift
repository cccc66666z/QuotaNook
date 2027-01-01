import Foundation

struct Subscription: Identifiable, Codable, Equatable {
    static let presets = ["ChatGPT Plus", "ChatGPT Pro", "Claude Pro", "Claude Max", "Google AI Pro", "Google AI Ultra"]
    static let currencies = ["USD", "CNY", "EUR", "GBP", "JPY", "HKD", "TWD", "CAD", "AUD", "INR", "KRW", "SGD"]
    var id = UUID()
    var name = "ChatGPT Plus"
    var price: Decimal = 0
    var currency = "USD"
    var annual = false
    var renewal = Date()
    var anchorDay: Int?
    var remainingPercent: Int?
    var reset: Date?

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
        plans.reduce(into: [:]) { $0[$1.currency, default: 0] += $1.monthlyPrice }
    }
}
