import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct AddAccountView: View {
    let accountToEdit: ProviderAccount?
    @EnvironmentObject private var store: WalletStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("apiwallet.defaultProviderID") private var defaultProviderID = "openrouter"

    @State private var initialized = false
    @State private var space: AccountSpace?
    @State private var selectedID: String
    @State private var name: String
    @State private var endpoint: String
    @State private var apiKey = ""
    @State private var fireworksAccountID: String
    @State private var monitoringEnabled: Bool
    @State private var removeExistingKey = false
    @State private var errorMessage: String?
    @State private var copyMessage: String?

    init(account: ProviderAccount? = nil) {
        accountToEdit = account
        _space = State(initialValue: account?.space)
        let providerID: String
        if let id = account?.providerID, ProviderTemplate.presets.contains(where: { $0.id == id }) {
            providerID = id
        } else if let account,
                  let host = URL(string: account.baseURL)?.host?.lowercased(),
                  let matching = ProviderTemplate.presets.first(where: { URL(string: $0.baseURL)?.host?.lowercased() == host }) {
            providerID = matching.id
        } else {
            providerID = "custom"
        }
        _selectedID = State(initialValue: providerID)
        _name = State(initialValue: account?.name ?? "OpenRouter")
        _endpoint = State(initialValue: account?.baseURL ?? "https://openrouter.ai/api/v1")
        _fireworksAccountID = State(initialValue: account?.fireworksAccountID ?? "")
        _monitoringEnabled = State(initialValue: account?.monitoringEnabled ?? true)
    }

    private var selectedTemplate: ProviderTemplate? {
        ProviderTemplate.presets.first { $0.id == selectedID }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                WalletColors.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        VStack(alignment: .leading, spacing: 7) {
                            HStack {
                                ProviderBadge(name: selectedTemplate?.name ?? name, providerID: selectedID, size: 36)
                                Text(selectedTemplate?.name ?? AppLocalization.string("Custom endpoint")).font(.title2.bold())
                            }
                            Text(AppLocalization.string(accountToEdit == nil
                                 ? "Your key stays on this device. When live data is enabled, only the provider’s official read-only endpoints will be requested."
                                 : "For the same provider, leaving API Key blank keeps the existing key; when switching providers, leaving it blank deletes the old key to prevent accidental cross-provider use."))
                                .font(.system(size: 12)).foregroundStyle(WalletColors.muted)
                        }
                        WalletCard {
                            VStack(alignment: .leading, spacing: 14) {
                                fieldLabel("Provider")
                                Picker("Provider", selection: $selectedID) {
                                    Section("Popular providers") {
                                        ForEach(ProviderTemplate.popular) { template in
                                            Text(template.name).tag(template.id)
                                        }
                                    }
                                    Section("Other supported providers") {
                                        ForEach(ProviderTemplate.otherSupported) { template in
                                            Text(template.name).tag(template.id)
                                        }
                                    }
                                    Text("Custom endpoint").tag("custom")
                                }
                                .tint(WalletColors.accent)
                                .onChange(of: selectedID) { _, newValue in
                                    apiKey = ""
                                    removeExistingKey = false
                                    fireworksAccountID = ""
                                    space = accountToEdit?.space
                                    errorMessage = nil
                                    applyTemplate(newValue)
                                }
                                Divider().overlay(WalletColors.stroke)
                                if selectedID == "openai" {
                                    if let original = accountToEdit?.space {
                                        LabeledContent("OpenAI workspace", value: AppLocalization.string(original.rawValue))
                                    } else {
                                        SpacePicker(space: $space)
                                    }
                                }
                                fieldLabel("Display name")
                                TextField("For example: My OpenAI", text: $name)
                                    .textInputAutocapitalization(.words)
                                    .textFieldStyle(WalletFieldStyle())
                                fieldLabel("API Base URL")
                                TextField("https://api.example.com/v1", text: $endpoint)
                                    .keyboardType(.URL)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .textFieldStyle(WalletFieldStyle())
                                if let template = selectedTemplate {
                                    HStack(spacing: 8) {
                                        smallAction("Copy current API URL", symbol: "doc.on.doc") { copy(endpoint, label: "Current API URL") }
                                        if template.supportsModelCatalog {
                                            smallAction("Copy model catalog API", symbol: "doc.on.doc") { copy(template.officialModelsURL, label: "Model catalog API URL") }
                                        }
                                    }
                                    if template.supportsModelCatalog {
                                        HStack(spacing: 8) {
                                            smallAction("Copy Key management URL", symbol: "link") { copy(template.apiKeyURL, label: "Key management URL") }
                                            Link(destination: URL(string: template.apiKeyURL)!) {
                                                Label("Open official page", systemImage: "arrow.up.right.square")
                                                    .font(.system(size: 10, weight: .medium))
                                                    .foregroundStyle(WalletColors.accent)
                                                    .padding(.horizontal, 9).padding(.vertical, 8)
                                                    .background(WalletColors.panelLight, in: Capsule())
                                            }
                                        }
                                    }
                                }
                                if selectedID == "fireworks" {
                                    fieldLabel("Fireworks Account ID (not secret)")
                                    TextField("Enter Fireworks Account ID", text: $fireworksAccountID)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .textFieldStyle(WalletFieldStyle())
                                }
                                fieldLabel(accountToEdit == nil ? "API Key" : "API Key (leave blank to keep it for the same provider)")
                                SecureField(AppLocalization.string(accountToEdit == nil ? "Paste API Key" : "Enter a new Key; leave blank to keep it for the same provider"), text: $apiKey)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .textFieldStyle(WalletFieldStyle())
                                if let accountToEdit, store.keyExists(for: accountToEdit) {
                                    Toggle(isOn: $removeExistingKey) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text("Delete the currently saved Key").font(.system(size: 13, weight: .medium)).foregroundStyle(WalletColors.warning)
                                            Text("Deleted when left blank; also deleted automatically when switching providers and leaving it blank.").font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                                        }
                                    }
                                    .tint(WalletColors.warning)
                                }
                                Toggle(isOn: $monitoringEnabled) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("Live data").font(.system(size: 14, weight: .medium)).foregroundStyle(WalletColors.primaryText)
                                        Text(monitoringDescription)
                                            .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                                    }
                                }
                                .tint(WalletColors.accent)
                                .disabled(selectedTemplate?.supportsLiveData != true)
                            }
                        }
                        if selectedID == "deepseek" {
                            Label("Balance requests are always sent to https://api.deepseek.com/user/balance; your key is never sent to a custom host.", systemImage: "lock.shield")
                                .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 3)
                        }
                        if selectedID == "openrouter" {
                            Label("Only this Key’s credits and usage are read, always through the official openrouter.ai endpoint; the Key is never sent to a custom host.", systemImage: "lock.shield")
                                .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 3)
                        }
                        if selectedID == "siliconflow" {
                            Label("Manual refresh reads only the official /v1/user/info endpoint; the currency/unit of its fields is not specified in the public Schema, so raw values are shown. Requests are always sent to api.siliconflow.com or api.siliconflow.cn.", systemImage: "lock.shield")
                                .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 3)
                        }
                        if selectedID == "together" {
                            Label("Together Billing Usage is a Beta, organization-enabled read-only endpoint. It returns the entire organization’s USD usage for the current month, not the usage of the current Key/project; a Key from any project in that organization may read the organization-wide total. Data may be delayed and is not included in the balance total. The Key is sent to the official api.together.ai host only when you enable “Live data” and manually refresh.", systemImage: "exclamationmark.shield")
                                .font(.system(size: 11)).foregroundStyle(WalletColors.warning)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 3)
                        }
                        if selectedID == "fireworks" {
                            Label("Only during a manual refresh, your API Key submits a SELF query to api.fireworks.ai’s official read-only endpoint, and costs for the currently authenticated principal are shown by UTC day; this is not the cost of a single API Key or the entire organization. Account ID is non-secret account information, while the API Key is still stored only in Keychain. Costs are shown in the currency returned by the endpoint and are not included in the balance total.", systemImage: "lock.shield")
                                .font(.system(size: 11)).foregroundStyle(WalletColors.warning)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 3)
                        }
                        if let errorMessage {
                            Text(errorMessage).font(.system(size: 12)).foregroundStyle(.red)
                        }
                        Button(action: saveAccount) {
                            Text(AppLocalization.string(accountToEdit == nil ? "Save to account" : "Save changes")).font(.system(size: 16, weight: .semibold)).foregroundStyle(WalletColors.background)
                                .frame(maxWidth: .infinity).padding(.vertical, 15)
                                .background(WalletColors.accent, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        Text("Saving does not test your key. Enabled accounts refresh on launch, foreground and manual refresh.")
                            .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(20)
                }
            }
            .navigationTitle(AppLocalization.string(accountToEdit == nil ? "Add API account" : "Edit API account"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }.foregroundStyle(WalletColors.muted)
                }
            }
            .onAppear {
                guard !initialized, accountToEdit == nil else { return }
                initialized = true
                selectedID = ProviderTemplate.presets.contains { $0.id == defaultProviderID } ? defaultProviderID : "openrouter"
                applyTemplate(selectedID)
            }
            .alert("Copied", isPresented: Binding(get: { copyMessage != nil }, set: { if !$0 { copyMessage = nil } })) {
                Button("OK", role: .cancel) { copyMessage = nil }
            } message: { Text(copyMessage ?? "") }
        }
    }

    private var monitoringDescription: String {
        if selectedID == "siliconflow" {
            return AppLocalization.string("Reads official account fields on manual refresh (without assuming currency or unit)")
        }
        if selectedID == "together" {
            return AppLocalization.string("Off by default; when enabled, manually reads the organization’s Beta monthly usage (USD)")
        }
        if selectedID == "fireworks" {
            return AppLocalization.string("Manually reads the current authenticated principal’s costs for the past 30 UTC days (currency as returned by the endpoint)")
        }
        if selectedTemplate?.supportsBalance == true {
            return AppLocalization.string("Checks the official balance and records a local snapshot on manual refresh")
        }
        if selectedTemplate?.supportsUsage == true {
            return AppLocalization.string("Reads the official Key’s remaining credits and daily/weekly/monthly usage on manual refresh")
        }
        return AppLocalization.string("This provider does not yet support official read-only queries; only the API Key is saved")
    }

    private func fieldLabel(_ value: String) -> some View {
        Text(AppLocalization.string(value)).font(.system(size: 12, weight: .semibold)).foregroundStyle(WalletColors.muted)
    }

    private func applyTemplate(_ id: String) {
        if id == "custom" {
            name = ""
            endpoint = "https://"
            monitoringEnabled = false
        } else if let template = ProviderTemplate.presets.first(where: { $0.id == id }) {
            name = template.name
            endpoint = template.baseURL
            monitoringEnabled = template.id == "together" ? false : template.supportsLiveData
        }
    }

    private func smallAction(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(AppLocalization.string(title), systemImage: symbol)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(WalletColors.accent)
                .padding(.horizontal, 9).padding(.vertical, 8)
                .background(WalletColors.panelLight, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func copy(_ value: String, label: String) {
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: value]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)]
        )
        copyMessage = AppLocalization.format("Copied %@.", AppLocalization.string(label))
    }

    private func saveAccount() {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanEndpoint = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { errorMessage = AppLocalization.string("Enter a provider name."); return }
        guard let url = URL(string: cleanEndpoint),
              url.scheme?.lowercased() == "https",
              url.host != nil else {
            errorMessage = AppLocalization.string("Enter a valid HTTPS API Base URL. HTTP URLs are not accepted to protect your key.")
            return
        }
        if selectedID == "openai", space == nil {
            errorMessage = AppLocalization.string("Choose workspace")
            return
        }
        if selectedID == "deepseek", url.host?.lowercased() != "api.deepseek.com" {
            errorMessage = AppLocalization.string("DeepSeek balance sync supports only the official host api.deepseek.com.")
            return
        }
        if selectedID == "openrouter", url.host?.lowercased() != "openrouter.ai" {
            errorMessage = AppLocalization.string("OpenRouter usage queries support only the official host openrouter.ai.")
            return
        }
        if selectedID == "siliconflow",
           !["api.siliconflow.com", "api.siliconflow.cn"].contains(url.host?.lowercased() ?? "") {
            errorMessage = AppLocalization.string("SiliconFlow user information queries support only the official hosts api.siliconflow.com or api.siliconflow.cn.")
            return
        }
        if selectedID == "together", url.host?.lowercased() != "api.together.ai" {
            errorMessage = AppLocalization.string("Together organization usage queries support only the official host api.together.ai.")
            return
        }
        if selectedID == "fireworks", url.host?.lowercased() != "api.fireworks.ai" {
            errorMessage = AppLocalization.string("Fireworks usage queries support only the official host api.fireworks.ai.")
            return
        }
        if selectedID == "fireworks", fireworksAccountID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errorMessage = AppLocalization.string("Enter the Fireworks Account ID; it is not an API Key.")
            return
        }
        do {
            let selectedProviderID = selectedID == "custom" ? nil : selectedID
            let cleanFireworksID = selectedID == "fireworks"
                ? fireworksAccountID.trimmingCharacters(in: .whitespacesAndNewlines)
                : nil
            if let accountToEdit {
                try store.updateAccount(
                    accountToEdit,
                    name: cleanName,
                    baseURL: cleanEndpoint,
                    apiKey: apiKey,
                    providerID: selectedProviderID,
                    space: selectedID == "openai" ? space : nil,
                    monitoringEnabled: monitoringEnabled,
                    fireworksAccountID: cleanFireworksID,
                    removeAPIKey: removeExistingKey
                )
            } else {
                try store.addAccount(
                    name: cleanName,
                    baseURL: cleanEndpoint,
                    apiKey: apiKey,
                    providerID: selectedProviderID,
                    space: selectedID == "openai" ? space : nil,
                    monitoringEnabled: monitoringEnabled,
                    fireworksAccountID: cleanFireworksID
                )
            }
            dismiss()
        } catch {
            errorMessage = AppLocalization.format("Save failed: %@", error.localizedDescription)
        }
    }
}

private struct WalletFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .font(.system(size: 14))
            .foregroundStyle(WalletColors.primaryText)
            .padding(13)
            .background(WalletColors.panelLight, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(WalletColors.stroke, lineWidth: 1))
    }
}
