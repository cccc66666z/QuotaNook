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
                    .tabItem { Label(AppTab.home.rawValue, systemImage: AppTab.home.symbol) }
                    .tag(AppTab.home)
                AccountsView()
                    .tabItem { Label(AppTab.accounts.rawValue, systemImage: AppTab.accounts.symbol) }
                    .tag(AppTab.accounts)
                SettingsView()
                    .tabItem { Label(AppTab.settings.rawValue, systemImage: AppTab.settings.symbol) }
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
        case .system: return "跟随系统"
        case .forest: return "深色 · 森林"
        case .midnight: return "深色 · 午夜蓝"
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
            light: UIColor(red: 0.958, green: 0.968, blue: 0.950, alpha: 1),
            dark: UIColor(red: 0.045, green: 0.058, blue: 0.055, alpha: 1),
            forest: UIColor(red: 0.045, green: 0.058, blue: 0.055, alpha: 1),
            midnight: UIColor(red: 0.038, green: 0.047, blue: 0.075, alpha: 1)
        )
    }

    static var panel: Color {
        adaptive(
            light: UIColor(red: 1.000, green: 1.000, blue: 1.000, alpha: 1),
            dark: UIColor(red: 0.095, green: 0.120, blue: 0.108, alpha: 1),
            forest: UIColor(red: 0.095, green: 0.120, blue: 0.108, alpha: 1),
            midnight: UIColor(red: 0.082, green: 0.102, blue: 0.160, alpha: 1)
        )
    }

    static var panelLight: Color {
        adaptive(
            light: UIColor(red: 0.914, green: 0.932, blue: 0.900, alpha: 1),
            dark: UIColor(red: 0.137, green: 0.168, blue: 0.148, alpha: 1),
            forest: UIColor(red: 0.137, green: 0.168, blue: 0.148, alpha: 1),
            midnight: UIColor(red: 0.145, green: 0.176, blue: 0.260, alpha: 1)
        )
    }

    static var stroke: Color {
        adaptive(
            light: UIColor(red: 0.790, green: 0.830, blue: 0.770, alpha: 1),
            dark: UIColor(red: 0.235, green: 0.290, blue: 0.248, alpha: 1),
            forest: UIColor(red: 0.235, green: 0.290, blue: 0.248, alpha: 1),
            midnight: UIColor(red: 0.255, green: 0.315, blue: 0.455, alpha: 1)
        )
    }

    static var accent: Color {
        adaptive(
            light: UIColor(red: 0.290, green: 0.430, blue: 0.100, alpha: 1),
            dark: UIColor(red: 0.780, green: 0.945, blue: 0.470, alpha: 1),
            forest: UIColor(red: 0.780, green: 0.945, blue: 0.470, alpha: 1),
            midnight: UIColor(red: 0.470, green: 0.760, blue: 0.980, alpha: 1)
        )
    }

    static var muted: Color {
        adaptive(
            light: UIColor(red: 0.330, green: 0.400, blue: 0.340, alpha: 1),
            dark: UIColor(red: 0.600, green: 0.670, blue: 0.605, alpha: 1),
            forest: UIColor(red: 0.600, green: 0.670, blue: 0.605, alpha: 1),
            midnight: UIColor(red: 0.630, green: 0.700, blue: 0.830, alpha: 1)
        )
    }

    static var mint: Color {
        adaptive(
            light: UIColor(red: 0.120, green: 0.470, blue: 0.280, alpha: 1),
            dark: UIColor(red: 0.390, green: 0.830, blue: 0.610, alpha: 1),
            forest: UIColor(red: 0.390, green: 0.830, blue: 0.610, alpha: 1),
            midnight: UIColor(red: 0.350, green: 0.820, blue: 0.740, alpha: 1)
        )
    }

    static var warning: Color {
        adaptive(
            light: UIColor(red: 0.650, green: 0.330, blue: 0.070, alpha: 1),
            dark: UIColor(red: 1.000, green: 0.660, blue: 0.300, alpha: 1),
            forest: UIColor(red: 1.000, green: 0.660, blue: 0.300, alpha: 1),
            midnight: UIColor(red: 1.000, green: 0.700, blue: 0.380, alpha: 1)
        )
    }

    static var blue: Color {
        adaptive(
            light: UIColor(red: 0.100, green: 0.320, blue: 0.700, alpha: 1),
            dark: UIColor(red: 0.500, green: 0.730, blue: 1.000, alpha: 1),
            forest: UIColor(red: 0.500, green: 0.730, blue: 1.000, alpha: 1),
            midnight: UIColor(red: 0.550, green: 0.760, blue: 1.000, alpha: 1)
        )
    }

    static var purple: Color {
        adaptive(
            light: UIColor(red: 0.390, green: 0.220, blue: 0.680, alpha: 1),
            dark: UIColor(red: 0.760, green: 0.630, blue: 1.000, alpha: 1),
            forest: UIColor(red: 0.760, green: 0.630, blue: 1.000, alpha: 1),
            midnight: UIColor(red: 0.720, green: 0.650, blue: 1.000, alpha: 1)
        )
    }

    static var cyan: Color {
        adaptive(
            light: UIColor(red: 0.020, green: 0.430, blue: 0.520, alpha: 1),
            dark: UIColor(red: 0.420, green: 0.830, blue: 0.950, alpha: 1),
            forest: UIColor(red: 0.420, green: 0.830, blue: 0.950, alpha: 1),
            midnight: UIColor(red: 0.460, green: 0.820, blue: 1.000, alpha: 1)
        )
    }

    static var primaryText: Color {
        adaptive(
            light: UIColor(red: 0.075, green: 0.100, blue: 0.080, alpha: 1),
            dark: UIColor.white,
            forest: UIColor.white,
            midnight: UIColor(red: 0.940, green: 0.958, blue: 1.000, alpha: 1)
        )
    }
}

struct WalletCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(WalletColors.panel, in: shape)
            .overlay(shape.stroke(
                LinearGradient(
                    colors: [WalletColors.primaryText.opacity(0.12), WalletColors.stroke.opacity(0.70)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1
            ))
    }
}

struct SectionHeading: View {
    let title: String
    var trailing: String? = nil

    var body: some View {
        HStack {
            HStack(spacing: 9) {
                Circle().fill(WalletColors.accent).frame(width: 7, height: 7)
                Text(title).font(.system(size: 18, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
            }
            Spacer()
            if let trailing {
                Text(trailing).font(.system(size: 13, weight: .medium)).foregroundStyle(WalletColors.accent)
            }
        }
    }
}
