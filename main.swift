import Foundation
enum AppLocalization {
 static func string(_ key: String) -> String { key }
 static func format(_ key: String, _ args: CVarArg...) -> String { key }
}
extension Subscription {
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
 for f in [Subscription.old, Subscription.ordered] {
   var timings = [Double]()
   for _ in 0..<7 {
      let start = DispatchTime.now().uptimeNanoseconds
      let out = f(input,.remaining,now)
      timings.append(Double(DispatchTime.now().uptimeNanoseconds - start)/1000000)
      precondition(out == expected)
   }
   print("SORTBENCH", n, timings.sorted()[3], "ms")
 }
}
