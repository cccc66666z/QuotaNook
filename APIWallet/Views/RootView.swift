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
            .id(themeMode)
            .tint(WalletColors.accent)
        }
        .preferredColorScheme(themeMode == WalletThemeMode.system.rawValue ? nil : (themeMode == "daylight" ? .light : .dark))
        .task { await store.refreshCodex() }
        .task {
            _ = await store.refreshBalances()
            if refreshPolicy.finishInitialRefresh() {
                Task { await store.refreshBalances() }
            }
        }
        .onChange(of: scenePhase, initial: true) { _, newPhase in
            if newPhase == .active { Task { await store.refreshCodex() } }
            guard refreshPolicy.shouldRefresh(on: newPhase) else { return }
            Task { await store.refreshBalances() }
        }
    }
}
enum WalletThemeMode: String, CaseIterable, Identifiable {
    case system
    case daylight
    case forest
    case midnight

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return AppLocalization.string("System")
        case .daylight: return AppLocalization.string("Daylight")
        case .forest: return AppLocalization.string("Dark · Forest")
        case .midnight: return AppLocalization.string("Dark · Midnight Blue")
        }
    }
}

enum WalletColors {
    private static var mode: WalletThemeMode {
        WalletThemeMode(rawValue: UserDefaults.standard.string(forKey: "apiwallet.themeMode") ?? WalletThemeMode.system.rawValue) ?? .system
    }

    private static func palette(_ light: Int, _ dark: Int, _ forest: Int, _ midnight: Int) -> Color {
        let selected = mode
        return Color(UIColor { traits in
            let rgb: Int
            switch selected {
            case .system: rgb = traits.userInterfaceStyle == .dark ? dark : light
            case .forest: rgb = forest
            case .midnight: rgb = midnight
            case .daylight: rgb = light
            }
            return UIColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }

    static var background: Color { palette(0xEFF5FA, 0x091321, 0x091C19, 0x070F28) }
    static var panel: Color { palette(0xFFFFFF, 0x121F32, 0x102D28, 0x121F40) }
    static var panelLight: Color { palette(0xE3EEF7, 0x1C3049, 0x1B4037, 0x20325C) }
    static var stroke: Color { palette(0xDAE6EF, 0x243952, 0x265047, 0x2C406F) }
    static var accent: Color { palette(0x00766C, 0x40EBCE, 0x67EBAD, 0x55EADC) }
    static var muted: Color { palette(0x51657A, 0xA3BAD1, 0xA3C7BD, 0xA9BEE1) }
    static var mint: Color { palette(0x008064, 0x63EBBA, 0x84ECC1, 0x68EBE2) }
    static var warning: Color { palette(0xB34A14, 0xFFB36E, 0xFFC179, 0xFFB484) }
    static var blue: Color { palette(0x285BD0, 0x80AFFF, 0x84CCFF, 0x95AFFF) }
    static var purple: Color { palette(0x7540BB, 0xC8A0FF, 0xCCA5FF, 0xC5ADFF) }
    static var cyan: Color { palette(0x046E90, 0x65DCFF, 0x63E8EE, 0x78DCFF) }
    static var primaryText: Color { palette(0x102441, 0xEFF8FF, 0xEAFFF8, 0xF3F6FF) }
    static var glassHighlight: Color { palette(0xFFFFFF, 0x273B53, 0x285047, 0x2A426E) }
}

struct BrandMark: View {
    var body: some View {
        Image("BrandMark").resizable().frame(width: 42, height: 42)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .accessibilityHidden(true)
    }
}

private struct WalletGlassSurfaceStyle: ViewModifier {
    let cornerRadius: CGFloat
    var tintOpacity: Double = 0.58

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(shape.fill(WalletColors.panel)
                .shadow(color: Color.black.opacity(0.045 * tintOpacity), radius: 9, y: 4))
            .overlay(shape.strokeBorder(WalletColors.stroke, lineWidth: 0.7))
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
