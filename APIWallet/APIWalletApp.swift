import SwiftUI
import UIKit
import UserNotifications

@main
struct APIWalletApp: App {
    @UIApplicationDelegateAdaptor(APIWalletAppDelegate.self) private var appDelegate
    @StateObject private var store = WalletStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
        }
    }
}

struct ForegroundRefreshPolicy {
    private(set) var isSceneActive = false
    private(set) var hasEnteredBackground = false
    private(set) var initialRefreshFinished = false

    mutating func finishInitialRefresh() -> Bool {
        initialRefreshFinished = true
        guard isSceneActive, hasEnteredBackground else { return false }
        hasEnteredBackground = false
        return true
    }

    mutating func shouldRefresh(on phase: ScenePhase) -> Bool {
        switch phase {
        case .background:
            isSceneActive = false
            hasEnteredBackground = true
            return false
        case .inactive:
            isSceneActive = false
            return false
        case .active:
            isSceneActive = true
            guard hasEnteredBackground, initialRefreshFinished else { return false }
            hasEnteredBackground = false
            return true
        @unknown default:
            return false
        }
    }
}

final class APIWalletAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}
