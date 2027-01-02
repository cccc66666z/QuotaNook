import SwiftUI
import UIKit

struct RootView: View {
    @EnvironmentObject private var store: WalletStore
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("apiwallet.themeMode") private var themeMode = "system"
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
        .preferredColorScheme(WalletThemeMode.resolve(themeMode, dark: false) == .night ? .dark : .light)
        .onAppear {
            if WalletThemeMode(rawValue: themeMode) == nil {
                themeMode = WalletThemeMode.resolve(themeMode, dark: UIScreen.main.traitCollection.userInterfaceStyle == .dark).rawValue
            }
        }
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
    case porcelain, night
    var id: String { rawValue }
    var title: String { AppLocalization.string(self == .night ? "Starlight" : "Porcelain") }

    static func resolve(_ value: String, dark: Bool) -> Self {
        switch value {
        case "night", "midnight", "forest": return .night
        case "daylight", "porcelain": return .porcelain
        default: return dark ? .night : .porcelain
        }
    }
}

extension Color {
    init(ink rgb: Int) {
        self.init(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}

enum WalletColors {
    private static func palette(_ light: Int, _ dark: Int) -> Color {
        Color(UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }

    static var background: Color { palette(0xF2F4FA, 0x0B0E1C) }
    static var panel: Color { palette(0xFFFFFF, 0x171B2D) }
    static var panelLight: Color { palette(0xE9EDFA, 0x262D47) }
    static var stroke: Color { palette(0xDFE4F1, 0x303750) }
    static var accent: Color { palette(0x394CD3, 0x9EAFFF) }
    static var muted: Color { palette(0x59647E, 0xABB6D2) }
    static var mint: Color { palette(0x007760, 0x52E5C5) }
    static var warning: Color { palette(0xB8401D, 0xFFA378) }
    static var blue: Color { palette(0x006D88, 0x64D9FB) }
    static var purple: Color { palette(0x7041C5, 0xC3A6FF) }
    static var cyan: Color { palette(0x016B91, 0x70D9F5) }
    static var primaryText: Color { palette(0x141E3B, 0xF3F5FF) }
    static var glassHighlight: Color { palette(0xFFFFFF, 0x354365) }
    static var heroStart: Color { palette(0x182A80, 0x222452) }
    static var heroEnd: Color { palette(0x4255D9, 0x473481) }
}

struct TideSurface: View {
    var body: some View {
        LinearGradient(colors: [WalletColors.heroStart, WalletColors.heroEnd],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                Canvas { context, size in
                    let w = size.width
                    let h = size.height
                    for n in 0..<26 {
                        let t = CGFloat(n) / 25
                        var curve = Path()
                        curve.move(to: CGPoint(x: w * 0.1, y: h * 1.14))
                        curve.addCurve(to: CGPoint(x: w * 1.12, y: h * (0.14 + t * 0.6)),
                                       control1: CGPoint(x: w * 0.67, y: h * (0.85 + t * 0.58)),
                                       control2: CGPoint(x: w * 0.78, y: h * (0.15 - t * 0.42)))
                        context.stroke(curve, with: .color(Color(ink: 0x98F9FF).opacity(0.19)), lineWidth: 0.8)
                    }
                }.accessibilityHidden(true)
            }
    }
}

struct PageTitle<Actions: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder var actions: Actions
    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.system(.largeTitle, design: .rounded, weight: .bold))
                .foregroundStyle(WalletColors.primaryText).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            actions
        }
    }
}

struct AddGlyph: View {
    var body: some View {
        Image(systemName: "plus").font(.headline).foregroundStyle(WalletColors.background)
            .frame(width: 44, height: 44).background(WalletColors.accent, in: Circle())
    }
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
                .shadow(color: Color.black.opacity(0.075 * tintOpacity), radius: 9, y: 4))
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
            .walletGlass(cornerRadius: 21, tintOpacity: 0.60)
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
