import SwiftUI

struct SettingsView: View {
    @AppStorage("apiwallet.forecastDays") private var warningDays = 3
    @AppStorage(WalletStore.defaultProviderIDKey) private var defaultProviderID = "openrouter"
    @AppStorage("apiwallet.themeMode") private var themeMode = WalletThemeMode.system.rawValue
    @AppStorage(WalletStore.notificationsEnabledKey) private var notificationsEnabled = false
    @AppStorage(WalletStore.lowBalanceThresholdKey) private var lowBalanceThresholdCNY = 10.0
    @State private var alertMessage: String?
    @State private var isShowingAlert = false

    private var notificationsBinding: Binding<Bool> {
        Binding(
            get: { notificationsEnabled },
            set: { newValue in
                guard newValue != notificationsEnabled else { return }
                if newValue {
                    Task {
                        let granted = await LocalBalanceNotifications.requestAuthorization()
                        if granted {
                            notificationsEnabled = true
                        } else {
                            notificationsEnabled = false
                            alertMessage = AppLocalization.string("System notification permission was not granted. Allow QuotaNook notifications in iPhone Settings > Notifications, then enable this option.")
                            isShowingAlert = true
                        }
                    }
                } else {
                    notificationsEnabled = false
                }
            }
        )
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 22) {
                pageTitle("Settings")
                SectionHeading(title: "Default Provider and Appearance")
                WalletCard {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Default Provider for New Accounts").font(.system(size: 14, weight: .medium)).foregroundStyle(WalletColors.primaryText)
                            Text("The popular list includes only OpenRouter, DeepSeek, OpenAI, Anthropic, and Google.")
                                .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            Picker("Default Provider", selection: $defaultProviderID) {
                                ForEach(ProviderTemplate.popular) { provider in
                                    Text(provider.name).tag(provider.id)
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(WalletColors.accent)
                        }
                        Divider().overlay(WalletColors.stroke)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Appearance").font(.system(size: 14, weight: .medium)).foregroundStyle(WalletColors.primaryText)
                            Text("Follow the iOS light/dark mode, or use one of the dark themes below.")
                                .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            ForEach(WalletThemeMode.allCases) { mode in
                                Button {
                                    themeMode = mode.rawValue
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: mode == .system ? "circle.lefthalf.filled" : mode == .forest ? "leaf.fill" : "moon.stars.fill")
                                            .foregroundStyle(mode == .forest ? WalletColors.mint : WalletColors.blue)
                                            .frame(width: 30)
                                        Text(mode.title).foregroundStyle(WalletColors.primaryText)
                                        Spacer()
                                        if themeMode == mode.rawValue {
                                            Image(systemName: "checkmark.circle.fill")
                                        }
                                    }
                                    .padding(.horizontal, 10).frame(minHeight: 46)
                                    .background(themeMode == mode.rawValue ? WalletColors.accent.opacity(0.12) : Color.clear,
                                                in: RoundedRectangle(cornerRadius: 12))
                                }
                                .accessibilityAddTraits(themeMode == mode.rawValue ? .isSelected : [])
                            }
                        }
                    }
                }
                SectionHeading(title: "Balance outlook")
                WalletCard {
                    VStack(alignment: .leading, spacing: 14) {
                        Label("In-app warning window", systemImage: "calendar.badge.clock").font(.headline)
                        Picker("In-app warning window", selection: $warningDays) {
                            Text("Off").tag(0)
                            ForEach([1, 3, 7], id: \.self) { days in
                                Text(AppLocalization.format("%@ d", String(days))).tag(days)
                            }
                        }.pickerStyle(.segmented)
                        Text("Highlights DeepSeek balances projected to run out within this window. No notifications are sent.")
                            .font(.footnote).foregroundStyle(WalletColors.muted)
                    }
                }
                SectionHeading(title: "Low Balance Alert")
                WalletCard {
                    VStack(alignment: .leading, spacing: 14) {
                        ToggleRow(
                            title: "Balance Alert",
                            subtitle: "Check the CNY balance after manually refreshing DeepSeek",
                            isOn: notificationsBinding
                        )
                        Divider().overlay(WalletColors.stroke)
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Alert Threshold").font(.system(size: 14, weight: .medium)).foregroundStyle(WalletColors.primaryText)
                                Text("Alert when the RMB balance falls below this amount").font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            }
                            Spacer()
                            HStack(spacing: 4) {
                                Text("¥").foregroundStyle(WalletColors.muted)
                                TextField("10.00", value: $lowBalanceThresholdCNY, format: .number.precision(.fractionLength(0...2)))
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 76)
                                    .foregroundStyle(WalletColors.primaryText)
                            }
                            .font(.system(size: 14, weight: .semibold))
                        }
                        .padding(.vertical, 5)
                    }
                }
                Text("The app does not connect on a background schedule; a local notification is sent only when you manually refresh and the balance first falls below the threshold. No repeated alerts are sent while the balance remains below it.")
                    .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 3).padding(.top, -12)
                SectionHeading(title: "Data and Privacy")
                WalletCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("API Keys Stored in This Device's Keychain", systemImage: "lock.shield")
                            .font(.system(size: 14, weight: .medium)).foregroundStyle(WalletColors.primaryText)
                        Text("API keys are stored only in this device's Keychain. The model catalog accesses the five providers' official HTTPS APIs only when you manually refresh: the OpenRouter catalog is public; DeepSeek, OpenAI, Anthropic, and Google keys are retrieved only from their corresponding official hosts for the matching account. Keys are not forwarded to custom hosts, and cross-host redirects are blocked. Existing official balance/usage sync for DeepSeek, OpenRouter, SiliconFlow, Together, and Fireworks remains; Together is organization-level data that must be explicitly enabled. The app has no server of its own.")
                            .font(.system(size: 12)).foregroundStyle(WalletColors.muted).fixedSize(horizontal: false, vertical: true)
                    }
                }
                SectionHeading(title: "About")
                WalletCard {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("QuotaNook").font(.system(size: 14, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                            Spacer()
                        Text("0.9.0 · Preview").font(.system(size: 12)).foregroundStyle(WalletColors.muted)
                        }
                        Text("Balance APIs do not provide exact billing-spend data; balance differences are estimation clues only. SiliconFlow's unit is unspecified; Together is Beta organization-level usage and does not represent per-key usage or a payable bill.")
                            .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                    }
                }
                Spacer(minLength: 20)
            }
            .padding(.horizontal, 22).padding(.top, 22).padding(.bottom, 22)
        }
        .alert("QuotaNook", isPresented: $isShowingAlert) {
            Button("OK", role: .cancel) { alertMessage = nil }
        } message: { Text(alertMessage ?? "") }
    }
}

private struct ToggleRow: View {
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(AppLocalization.string(title)).font(.system(size: 14, weight: .medium)).foregroundStyle(WalletColors.primaryText)
                Text(AppLocalization.string(subtitle)).font(.system(size: 11)).foregroundStyle(WalletColors.muted)
            }
            Spacer()
            Toggle(AppLocalization.string(title), isOn: $isOn).labelsHidden().tint(WalletColors.accent)
        }
        .padding(.vertical, 6)
    }
}
