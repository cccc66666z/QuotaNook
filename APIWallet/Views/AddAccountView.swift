import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct AddAccountView: View {
    let accountToEdit: ProviderAccount?
    @EnvironmentObject private var store: WalletStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("apiwallet.defaultProviderID") private var defaultProviderID = "openrouter"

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
                            Text(accountToEdit == nil ? "把常用 API 收进 QuotaNook" : "编辑账户连接信息")
                                .font(.system(size: 21, weight: .bold)).foregroundStyle(WalletColors.primaryText)
                            Text(accountToEdit == nil
                                 ? "密钥留在这台设备。开启实时数据后，只会请求对应服务商的官方只读接口。"
                                 : "同一服务商下 API Key 留空会保留原密钥；切换服务商时留空会删除旧密钥，避免跨服务商误用。")
                                .font(.system(size: 12)).foregroundStyle(WalletColors.muted)
                        }
                        WalletCard {
                            VStack(alignment: .leading, spacing: 14) {
                                fieldLabel("服务商")
                                Picker("服务商", selection: $selectedID) {
                                    Section("热门服务商") {
                                        ForEach(ProviderTemplate.popular) { template in
                                            Text(template.name).tag(template.id)
                                        }
                                    }
                                    Section("其他已支持") {
                                        ForEach(ProviderTemplate.otherSupported) { template in
                                            Text(template.name).tag(template.id)
                                        }
                                    }
                                    Text("自定义端点").tag("custom")
                                }
                                .tint(WalletColors.accent)
                                .onChange(of: selectedID) { _, newValue in
                                    applyTemplate(newValue)
                                }
                                Divider().overlay(WalletColors.stroke)
                                fieldLabel("显示名称")
                                TextField("例如：我的 OpenAI", text: $name)
                                    .textInputAutocapitalization(.words)
                                    .textFieldStyle(WalletFieldStyle())
                                fieldLabel("API 基础地址")
                                TextField("https://api.example.com/v1", text: $endpoint)
                                    .keyboardType(.URL)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .textFieldStyle(WalletFieldStyle())
                                if let template = selectedTemplate {
                                    HStack(spacing: 8) {
                                        smallAction("复制当前 API 地址", symbol: "doc.on.doc") { copy(endpoint, label: "当前 API 地址") }
                                        if template.supportsModelCatalog {
                                            smallAction("复制模型目录 API", symbol: "doc.on.doc") { copy(template.officialModelsURL, label: "模型目录 API 地址") }
                                        }
                                    }
                                    if template.supportsModelCatalog {
                                        HStack(spacing: 8) {
                                            smallAction("复制 Key 管理网址", symbol: "link") { copy(template.apiKeyURL, label: "Key 管理网址") }
                                            Link(destination: URL(string: template.apiKeyURL)!) {
                                                Label("打开官方页面", systemImage: "arrow.up.right.square")
                                                    .font(.system(size: 10, weight: .medium))
                                                    .foregroundStyle(WalletColors.accent)
                                                    .padding(.horizontal, 9).padding(.vertical, 8)
                                                    .background(WalletColors.panelLight, in: Capsule())
                                            }
                                        }
                                    }
                                }
                                if selectedID == "fireworks" {
                                    fieldLabel("Fireworks Account ID（非秘密）")
                                    TextField("输入 Fireworks Account ID", text: $fireworksAccountID)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .textFieldStyle(WalletFieldStyle())
                                }
                                fieldLabel(accountToEdit == nil ? "API Key" : "API Key（同服务商留空保留）")
                                SecureField(accountToEdit == nil ? "粘贴 API Key" : "输入新 Key；同服务商留空保留", text: $apiKey)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .textFieldStyle(WalletFieldStyle())
                                if let accountToEdit, store.keyExists(for: accountToEdit) {
                                    Toggle(isOn: $removeExistingKey) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text("删除当前已保存的 Key").font(.system(size: 13, weight: .medium)).foregroundStyle(WalletColors.warning)
                                            Text("留空时删除；切换服务商且留空也会自动删除。").font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                                        }
                                    }
                                    .tint(WalletColors.warning)
                                }
                                Toggle(isOn: $monitoringEnabled) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("实时数据").font(.system(size: 14, weight: .medium)).foregroundStyle(WalletColors.primaryText)
                                        Text(monitoringDescription)
                                            .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                                    }
                                }
                                .tint(WalletColors.accent)
                                .disabled(selectedTemplate?.supportsLiveData != true)
                            }
                        }
                        if selectedID == "deepseek" {
                            Label("余额请求固定发送至 https://api.deepseek.com/user/balance，不会把密钥发往自定义主机。", systemImage: "lock.shield")
                                .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 3)
                        }
                        if selectedID == "openrouter" {
                            Label("仅读取此 Key 的额度与用量，固定请求 openrouter.ai 官方接口；不会将 Key 发送到自定义主机。", systemImage: "lock.shield")
                                .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 3)
                        }
                        if selectedID == "siliconflow" {
                            Label("手动刷新时仅读取官方 /v1/user/info；字段的币种／单位未在公开 Schema 中注明，因此只显示原始值。请求固定发往 api.siliconflow.com 或 api.siliconflow.cn。", systemImage: "lock.shield")
                                .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 3)
                        }
                        if selectedID == "together" {
                            Label("Together Billing Usage 是 Beta、按组织开通的只读接口。它返回整个组织的当月 USD 用量，不是当前 Key／项目的用量；该组织任何项目的 Key 都可能读取组织汇总。数据可能延迟，且不会计入余额合计。仅在你开启“实时数据”并手动刷新时，才向 api.together.ai 官方主机发送 Key。", systemImage: "exclamationmark.shield")
                                .font(.system(size: 11)).foregroundStyle(WalletColors.warning)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 3)
                        }
                        if selectedID == "fireworks" {
                            Label("仅在手动刷新时，使用 API Key 向 api.fireworks.ai 的官方只读接口提交 SELF 查询，并按 UTC 日显示当前认证主体成本；这不是单 API Key 或整个组织成本。Account ID 是非秘密账户信息，API Key 仍只存入 Keychain。费用按接口返回的币种展示，不纳入余额合计。", systemImage: "lock.shield")
                                .font(.system(size: 11)).foregroundStyle(WalletColors.warning)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 3)
                        }
                        if let errorMessage {
                            Text(errorMessage).font(.system(size: 12)).foregroundStyle(.red)
                        }
                        Button(action: saveAccount) {
                            Text(accountToEdit == nil ? "保存到账户" : "保存修改").font(.system(size: 16, weight: .semibold)).foregroundStyle(WalletColors.background)
                                .frame(maxWidth: .infinity).padding(.vertical, 15)
                                .background(WalletColors.accent, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        Text("保存时不会测试密钥。实时数据只在你手动刷新时查询，并保存在本机。")
                            .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(20)
                }
            }
            .navigationTitle(accountToEdit == nil ? "添加 API 账户" : "编辑 API 账户")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }.foregroundStyle(WalletColors.muted)
                }
            }
            .onAppear {
                if accountToEdit == nil { applyTemplate(defaultProviderID) }
            }
            .alert("复制完成", isPresented: Binding(get: { copyMessage != nil }, set: { if !$0 { copyMessage = nil } })) {
                Button("好", role: .cancel) { copyMessage = nil }
            } message: { Text(copyMessage ?? "") }
        }
    }

    private var monitoringDescription: String {
        if selectedID == "siliconflow" {
            return "手动刷新时读取官方账户字段（不假定币种或单位）"
        }
        if selectedID == "together" {
            return "默认关闭；开启后手动读取整个组织的 Beta 月用量（USD）"
        }
        if selectedID == "fireworks" {
            return "手动读取 SELF 当前认证主体近 30 个 UTC 日费用（币种按接口返回）"
        }
        if selectedTemplate?.supportsBalance == true {
            return "手动刷新时查询官方余额并记录本地快照"
        }
        if selectedTemplate?.supportsUsage == true {
            return "手动刷新时读取官方 Key 剩余额度与日／周／月用量"
        }
        return "该服务商暂未接入官方只读查询，只保存 API Key"
    }

    private func fieldLabel(_ value: String) -> some View {
        Text(value).font(.system(size: 12, weight: .semibold)).foregroundStyle(WalletColors.muted)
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
            Label(title, systemImage: symbol)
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
        copyMessage = "已复制\(label)。"
    }

    private func saveAccount() {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanEndpoint = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { errorMessage = "请填写服务商名称。"; return }
        guard let url = URL(string: cleanEndpoint),
              url.scheme?.lowercased() == "https",
              url.host != nil else {
            errorMessage = "请输入有效的 HTTPS API Base URL。为保护密钥，不接受 HTTP 地址。"
            return
        }
        if selectedID == "deepseek", url.host?.lowercased() != "api.deepseek.com" {
            errorMessage = "DeepSeek 余额同步只支持官方主机 api.deepseek.com。"
            return
        }
        if selectedID == "openrouter", url.host?.lowercased() != "openrouter.ai" {
            errorMessage = "OpenRouter 用量查询只支持官方主机 openrouter.ai。"
            return
        }
        if selectedID == "siliconflow",
           !["api.siliconflow.com", "api.siliconflow.cn"].contains(url.host?.lowercased() ?? "") {
            errorMessage = "SiliconFlow 用户信息查询只支持官方主机 api.siliconflow.com 或 api.siliconflow.cn。"
            return
        }
        if selectedID == "together", url.host?.lowercased() != "api.together.ai" {
            errorMessage = "Together 组织用量查询只支持官方主机 api.together.ai。"
            return
        }
        if selectedID == "fireworks", url.host?.lowercased() != "api.fireworks.ai" {
            errorMessage = "Fireworks 用量查询只支持官方主机 api.fireworks.ai。"
            return
        }
        if selectedID == "fireworks", fireworksAccountID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errorMessage = "请填写 Fireworks Account ID；它不是 API Key。"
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
                    monitoringEnabled: monitoringEnabled,
                    fireworksAccountID: cleanFireworksID
                )
            }
            dismiss()
        } catch {
            errorMessage = "保存失败：\(error.localizedDescription)"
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
