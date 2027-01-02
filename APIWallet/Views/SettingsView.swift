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
        NavigationStack {
            Form {
                Section("Appearance") {
                    ForEach(WalletThemeMode.allCases) { mode in
                        Button {
                            themeMode = mode.rawValue
                        } label: {
                            HStack {
                                Image(systemName: symbol(mode)).frame(width: 28)
                                Text(mode.title).foregroundStyle(WalletColors.primaryText)
                                Spacer()
                                if themeMode == mode.rawValue { Image(systemName: "checkmark") }
                            }.frame(minHeight: 32)
                        }.accessibilityAddTraits(themeMode == mode.rawValue ? .isSelected : [])
                    }
                }.listRowBackground(WalletColors.panel)
                Section {
                    Picker("Default Provider", selection: $defaultProviderID) {
                        ForEach(ProviderTemplate.popular) { provider in
                            Text(provider.name).tag(provider.id)
                        }
                    }
                }.listRowBackground(WalletColors.panel)
                Section {
                    Picker("In-app warning window", selection: $warningDays) {
                        Text("Off").tag(0)
                        ForEach([1, 3, 7], id: \.self) { days in
                            Text(AppLocalization.format("%@ d", String(days))).tag(days)
                        }
                    }.pickerStyle(.segmented)
                } header: { Text("Balance outlook") } footer: {
                    Text("Highlights DeepSeek balances projected to run out within this window. No notifications are sent.")
                }.listRowBackground(WalletColors.panel)
                Section {
                    Toggle("Low Balance Alert", isOn: notificationsBinding)
                    if notificationsEnabled {
                        HStack {
                            Text("Alert Threshold")
                            Spacer()
                            Text("¥")
                            TextField("10.00", value: $lowBalanceThresholdCNY, format: .number.precision(.fractionLength(0...2)))
                                .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 90)
                        }
                    }
                } footer: {
                    Text("DeepSeek CNY alerts are checked on refresh. No scheduled background checks.")
                }.listRowBackground(WalletColors.panel)
                Section("About") {
                    HStack {
                        BrandMark()
                        Text("QuotaNook").font(.headline)
                        Spacer()
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                            .foregroundStyle(WalletColors.muted)
                    }
                    Link("GitHub", destination: URL(string: "https://github.com/cccc66666z/QuotaNook")!)
                    DisclosureGroup("Data and Privacy") {
                        Text("Keys stay in Keychain. Catalog reads are manual and use matching official HTTPS hosts. Together usage is organization-wide and requires opt-in.")
                        Text("Balance APIs do not provide exact billing-spend data; balance differences are estimation clues only. SiliconFlow's unit is unspecified; Together is Beta organization-level usage and does not represent per-key usage or a payable bill.")
                    }
                }.listRowBackground(WalletColors.panel)
            }
            .scrollContentBackground(.hidden)
            .background(WalletColors.background)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
        }
        .alert("QuotaNook", isPresented: $isShowingAlert) {
            Button("OK", role: .cancel) { alertMessage = nil }
        } message: { Text(alertMessage ?? "") }
    }

    private func symbol(_ mode: WalletThemeMode) -> String {
        switch mode {
        case .daylight: return "sun.max.fill"
        case .system: return "circle.lefthalf.filled"
        case .forest: return "leaf.fill"
        case .midnight: return "moon.stars.fill"
        }
    }
}
