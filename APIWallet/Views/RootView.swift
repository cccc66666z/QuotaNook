import SwiftUI
import UIKit

struct RootView: View {
    @EnvironmentObject private var store: WalletStore
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("apiwallet.themeMode") private var themeMode = WalletThemeMode.system.rawValue
    @State private var refreshPolicy = ForegroundRefreshPolicy()

    var body: some View {
        ZStack {
            WalletColors.background.ignoresSafeArea()
            TabView(selection: $store.selectedTab) {
                HomeView()
                    .tabItem { Label(AppLocalization.string(AppTab.home.titleKey), systemImage: AppTab.home.symbol) }
                    .tag(AppTab.home)
                AccountsView()
                    .tabItem { Label(AppLocalization.string(AppTab.accounts.titleKey), systemImage: AppTab.accounts.symbol) }
                    .tag(AppTab.accounts)
                PlansView()
                    .tabItem { Label(AppLocalization.string(AppTab.plans.titleKey), systemImage: AppTab.plans.symbol) }
                    .tag(AppTab.plans)
                SettingsView()
                    .tabItem { Label(AppLocalization.string(AppTab.settings.titleKey), systemImage: AppTab.settings.symbol) }
                    .tag(AppTab.settings)
            }
            .tint(WalletColors.accent)
        }
        .preferredColorScheme(themeMode == WalletThemeMode.system.rawValue ? nil : .dark)
        .task {
            _ = await store.refreshBalances()
            if refreshPolicy.finishInitialRefresh() {
                Task { await store.refreshBalances() }
            }
        }
        .onChange(of: scenePhase, initial: true) { _, newPhase in
            guard refreshPolicy.shouldRefresh(on: newPhase) else { return }
            Task { await store.refreshBalances() }
        }
    }
}
enum WalletThemeMode: String, CaseIterable, Identifiable {
    case system
    case forest
    case midnight

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return AppLocalization.string("System")
        case .forest: return AppLocalization.string("Dark · Forest")
        case .midnight: return AppLocalization.string("Dark · Midnight Blue")
        }
    }
}

enum WalletColors {
    private static var mode: WalletThemeMode {
        WalletThemeMode(rawValue: UserDefaults.standard.string(forKey: "apiwallet.themeMode") ?? WalletThemeMode.system.rawValue) ?? .system
    }

    private static func adaptive(light: UIColor, dark: UIColor, forest: UIColor, midnight: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            switch mode {
            case .system: return traits.userInterfaceStyle == .dark ? dark : light
            case .forest: return forest
            case .midnight: return midnight
            }
        })
    }

    static var background: Color {
        adaptive(
            light: UIColor(red: 0.9608, green: 0.9686, blue: 0.9647, alpha: 1),
            dark: UIColor(red: 0.0667, green: 0.0980, blue: 0.1059, alpha: 1),
            forest: UIColor(red: 0.0588, green: 0.1059, blue: 0.0941, alpha: 1),
            midnight: UIColor(red: 0.0667, green: 0.0941, blue: 0.1647, alpha: 1)
        )
    }

    static var panel: Color {
        adaptive(
            light: UIColor(red: 1.000, green: 1.000, blue: 1.000, alpha: 1),
            dark: UIColor(red: 0.1176, green: 0.1569, blue: 0.1608, alpha: 1),
            forest: UIColor(red: 0.0980, green: 0.1529, blue: 0.1333, alpha: 1),
            midnight: UIColor(red: 0.1098, green: 0.1412, blue: 0.2196, alpha: 1)
        )
    }

    static var panelLight: Color {
        adaptive(
            light: UIColor(red: 0.9137, green: 0.9412, blue: 0.9333, alpha: 1),
            dark: UIColor(red: 0.1608, green: 0.2078, blue: 0.2157, alpha: 1),
            forest: UIColor(red: 0.1373, green: 0.2196, blue: 0.1882, alpha: 1),
            midnight: UIColor(red: 0.1647, green: 0.2078, blue: 0.3137, alpha: 1)
        )
    }

    static var stroke: Color {
        adaptive(
            light: UIColor(red: 0.7843, green: 0.8353, blue: 0.8196, alpha: 1),
            dark: UIColor(red: 0.2510, green: 0.3137, blue: 0.3294, alpha: 1),
            forest: UIColor(red: 0.2275, green: 0.3333, blue: 0.2902, alpha: 1),
            midnight: UIColor(red: 0.2627, green: 0.3216, blue: 0.4510, alpha: 1)
        )
    }

    static var accent: Color {
        adaptive(
            light: UIColor(red: 0.1765, green: 0.4353, blue: 0.3922, alpha: 1),
            dark: UIColor(red: 0.5098, green: 0.7882, blue: 0.7216, alpha: 1),
            forest: UIColor(red: 0.5373, green: 0.7843, blue: 0.6588, alpha: 1),
            midnight: UIColor(red: 0.6157, green: 0.7216, blue: 0.9412, alpha: 1)
        )
    }

    static var muted: Color {
        adaptive(
            light: UIColor(red: 0.3176, green: 0.3765, blue: 0.3608, alpha: 1),
            dark: UIColor(red: 0.6784, green: 0.7294, blue: 0.7216, alpha: 1),
            forest: UIColor(red: 0.6941, green: 0.7529, blue: 0.7059, alpha: 1),
            midnight: UIColor(red: 0.7176, green: 0.7647, blue: 0.8510, alpha: 1)
        )
    }

    static var mint: Color {
        adaptive(
            light: UIColor(red: 0.1765, green: 0.4706, blue: 0.3294, alpha: 1),
            dark: UIColor(red: 0.4471, green: 0.7882, blue: 0.6039, alpha: 1),
            forest: UIColor(red: 0.5020, green: 0.8039, blue: 0.6275, alpha: 1),
            midnight: UIColor(red: 0.4667, green: 0.8078, blue: 0.7176, alpha: 1)
        )
    }

    static var warning: Color {
        adaptive(
            light: UIColor(red: 0.6510, green: 0.3255, blue: 0.1373, alpha: 1),
            dark: UIColor(red: 0.9216, green: 0.6941, blue: 0.4824, alpha: 1),
            forest: UIColor(red: 0.9098, green: 0.6980, blue: 0.4941, alpha: 1),
            midnight: UIColor(red: 0.9216, green: 0.7137, blue: 0.5529, alpha: 1)
        )
    }

    static var blue: Color {
        adaptive(
            light: UIColor(red: 0.1922, green: 0.3725, blue: 0.6118, alpha: 1),
            dark: UIColor(red: 0.6078, green: 0.7490, blue: 0.9608, alpha: 1),
            forest: UIColor(red: 0.5882, green: 0.7255, blue: 0.8863, alpha: 1),
            midnight: UIColor(red: 0.6510, green: 0.7647, blue: 0.9843, alpha: 1)
        )
    }

    static var purple: Color {
        adaptive(
            light: UIColor(red: 0.4039, green: 0.3098, blue: 0.6471, alpha: 1),
            dark: UIColor(red: 0.7647, green: 0.6510, blue: 0.9490, alpha: 1),
            forest: UIColor(red: 0.7490, green: 0.6549, blue: 0.8588, alpha: 1),
            midnight: UIColor(red: 0.7529, green: 0.6745, blue: 0.9686, alpha: 1)
        )
    }

    static var cyan: Color {
        adaptive(
            light: UIColor(red: 0.1412, green: 0.4706, blue: 0.5294, alpha: 1),
            dark: UIColor(red: 0.5333, green: 0.8235, blue: 0.8745, alpha: 1),
            forest: UIColor(red: 0.5020, green: 0.8157, blue: 0.7529, alpha: 1),
            midnight: UIColor(red: 0.5176, green: 0.8275, blue: 0.9020, alpha: 1)
        )
    }

    static var primaryText: Color {
        adaptive(
            light: UIColor(red: 0.1098, green: 0.1569, blue: 0.1451, alpha: 1),
            dark: UIColor(red: 0.9490, green: 0.9647, blue: 0.9569, alpha: 1),
            forest: UIColor(red: 0.9451, green: 0.9647, blue: 0.9490, alpha: 1),
            midnight: UIColor(red: 0.9412, green: 0.9529, blue: 0.9843, alpha: 1)
        )
    }

    static var glassHighlight: Color {
        adaptive(
            light: UIColor.white.withAlphaComponent(0.52),
            dark: UIColor.white.withAlphaComponent(0.10),
            forest: UIColor(red: 0.55, green: 0.82, blue: 0.67, alpha: 0.14),
            midnight: UIColor(red: 0.56, green: 0.68, blue: 0.94, alpha: 0.15)
        )
    }
}

private struct WalletGlassSurfaceStyle: ViewModifier {
    let cornerRadius: CGFloat
    var tintOpacity: Double = 0.58

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                shape.fill(.ultraThinMaterial)
                    .overlay {
                        shape.fill(
                            LinearGradient(
                                colors: [WalletColors.glassHighlight, WalletColors.accent.opacity(0.05), WalletColors.panel.opacity(tintOpacity)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
            }
            .overlay(shape.stroke(
                LinearGradient(
                    colors: [WalletColors.glassHighlight, WalletColors.stroke.opacity(0.78)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1
            ))
    }
}

extension View {
    func walletGlass(cornerRadius: CGFloat, tintOpacity: Double = 0.58) -> some View {
        modifier(WalletGlassSurfaceStyle(cornerRadius: cornerRadius, tintOpacity: tintOpacity))
    }
}

struct WalletCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .walletGlass(cornerRadius: 24, tintOpacity: 0.60)
    }
}

struct SectionHeading: View {
    let title: String
    var trailing: String? = nil
    var trailingIsLocalized: Bool = true

    var body: some View {
        HStack {
            HStack(spacing: 9) {
                Circle().fill(WalletColors.accent).frame(width: 7, height: 7)
                Text(AppLocalization.string(title)).font(.system(size: 18, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
            }
            Spacer()
            if let trailing {
                Text(trailingIsLocalized ? AppLocalization.string(trailing) : trailing).font(.system(size: 13, weight: .medium)).foregroundStyle(WalletColors.accent)
            }
        }
    }
}
