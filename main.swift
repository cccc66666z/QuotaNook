import Foundation
enum AppLocalization {
 static func string(_ key: String) -> String { key }
 static func format(_ key: String, _ args: CVarArg...) -> String { key }
}
extension Subscription {
    static func grouped(_ plans: [Self], by sort: PlanOrder, now: Date) -> [Self] {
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
        // Stable groups for pinned and unpinned percentages with missing data last in each.
        let groups = plans.indices.map { index -> Int in
            let rank = ranks[index]
            return (plans[index].pinned == true ? 0 : 102) + (rank.isFinite ? Int(rank) : 101)
        }
        var offsets = Array(repeating: 0, count: 205)
        for key in groups { offsets[key + 1] += 1 }
        for i in 1..<offsets.count { offsets[i] += offsets[i - 1] }
        var order = Array(repeating: 0, count: plans.count)
        for (index, key) in groups.enumerated() {
            order[offsets[key]] = index
            offsets[key] += 1
        }
        return order.map { plans[$0] }
    }

    static func old(_ plans: [Self], by sort: PlanOrder, now: Date) -> [Self] {
        plans.sorted { first, second in
            if (first.pinned == true) != (second.pinned == true) { return first.pinned == true }
            switch sort {
            case .saved: return false
            case .remaining:
                return first.lowest(at: now) < second.lowest(at: now)
            case .reset:
                return first.nextReset(at: now) < second.nextReset(at: now)
            }
        }
    }

    private func lowest(at now: Date) -> Int {
        readings.compactMap { $0.reading.remaining(at: now) }.min() ?? 101
    }

    private func nextReset(at now: Date) -> Date {
        readings.compactMap { $0.reading.reset }.filter { $0 > now }.min() ?? .distantFuture
    }

}
let now = Date()
for n in [20, 1000, 5000] {
 var input = [Subscription]()
 for i in 0..<n {
    var p = Subscription()
    p.pinned = i % 13 == 0
    p.weekly = QuotaReading(percent: i*97%101, reset: now.addingTimeInterval(200))
    p.fiveHour = QuotaReading(percent: i*17%101, reset: now.addingTimeInterval(3600))
    p.additional = [NamedQuota(name:"model",reading:QuotaReading(percent:i*3%101))]
    input.append(p)
 }
 let expected = Subscription.old(input, by:.remaining, now:now)
 for f in [Subscription.ordered, Subscription.grouped] {
   var timings = [Double]()
   for _ in 0..<21 {
      let start = DispatchTime.now().uptimeNanoseconds
      let out = f(input,.remaining,now)
      timings.append(Double(DispatchTime.now().uptimeNanoseconds - start)/1000000)
      precondition(out == expected)
   }
   print("SORTBENCH", n, timings.sorted()[10], "ms")
 }
}
