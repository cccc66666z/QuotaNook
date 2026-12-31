import Foundation
import UserNotifications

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
