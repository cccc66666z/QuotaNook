import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ModelDirectoryView: View {
    @EnvironmentObject private var store: WalletStore
    @AppStorage("apiwallet.defaultProviderID") private var defaultProviderID = "openrouter"
    @State private var selectedAccountID: UUID?
    @State private var selectedProviderID = "openrouter"
    @State private var models: [ProviderModelRecord] = []
    @State private var searchText = ""
    @State private var isLoading = false
    @State private var showFreeOnly = false
    @State private var errorMessage: String?
    @State private var copyMessage: String?
    @State private var isShowingCopyAlert = false
    @State private var fetchedAt: Date?

    private var selectedProvider: ProviderTemplate {
        ProviderTemplate.popular.first(where: { $0.id == selectedProviderID }) ?? ProviderTemplate.popular[0]
    }

    private var visibleModels: [ProviderModelRecord] {
        let candidates = selectedProviderID == "openrouter" && showFreeOnly
            ? models.filter(\.isOfficiallyFree)
            : models
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return candidates }
        return candidates.filter { $0.matchesSearchTerm(query) }
    }

    var body: some View {
        ZStack {
            WalletColors.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .firstTextBaseline) {
                        pageTitle("Models")
                        Spacer()
                        if !models.isEmpty {
                            Text(AppLocalization.format("Models loaded: %@", String(models.count)))
                                .font(.system(size: 11, weight: .medium)).foregroundStyle(WalletColors.muted)
                        }
                    }
                    Text("Browse official model catalogs, including Groq and Mistral AI.")
                        .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(ProviderTemplate.popular) { provider in
                                Button { selectedProviderID = provider.id } label: {
                                    HStack(spacing: 7) {
                                        ProviderBadge(name: provider.name, size: 23)
                                        Text(provider.name)
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(selectedProviderID == provider.id ? WalletColors.background : WalletColors.muted)
                                    }
                                    .padding(.horizontal, 10).padding(.vertical, 8)
                                    .background(selectedProviderID == provider.id ? WalletColors.accent : WalletColors.panelLight, in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .disabled(isLoading)
                            }
                        }
                    }

                    if selectedProviderID == "openai" && !store.openAICatalogAccounts.isEmpty {
                        Picker("API account", selection: $selectedAccountID) {
                            Text("Choose account").tag(nil as UUID?)
                            ForEach(store.openAICatalogAccounts) { account in
                                Text(account.displayName).tag(account.id as UUID?)
                            }
                        }.pickerStyle(.menu).disabled(isLoading)
                    }
                    HStack(spacing: 9) {
                        Image(systemName: "magnifyingglass").foregroundStyle(WalletColors.muted)
                        TextField("Search model names, IDs, or descriptions", text: $searchText)
                            .font(.system(size: 13))
                            .foregroundStyle(WalletColors.primaryText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if !searchText.isEmpty {
                            Button { searchText = "" } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(WalletColors.muted)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear search")
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .walletGlass(cornerRadius: 15, tintOpacity: 0.64)

                    WalletCard {
                        VStack(alignment: .leading, spacing: 13) {
                            HStack(spacing: 11) {
                                ProviderBadge(name: selectedProvider.name, size: 42)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(selectedProvider.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                                    Text(AppLocalization.string(selectedProvider.catalogRequiresAPIKey ? "Official read-only catalog · This provider’s saved Key required" : "Official public catalog · No API Key required"))
                                        .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                                }
                                Spacer()
                            }
                            Divider().overlay(WalletColors.stroke)
                            copyRow("API Base URL", value: selectedProvider.baseURL)
                            copyRow("Model Catalog API", value: selectedProvider.officialModelsURL)
                            HStack(spacing: 10) {
                                Link(destination: URL(string: selectedProvider.officialDocsURL)!) {
                                    Label("Official documentation", systemImage: "book.closed")
                                }
                                Link(destination: URL(string: selectedProvider.apiKeyURL)!) {
                                    Label("Register / Manage Key", systemImage: "arrow.up.right.square")
                                }
                            }
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(WalletColors.accent)
                        }
                    }

                    if selectedProviderID == "openrouter" {
                        Toggle(isOn: $showFreeOnly) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Show free models only").font(.system(size: 13, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                                Text("Filter by the official :free tag or zero input and output prices")
                                    .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                            }
                        }
                        .tint(WalletColors.accent)
                        .padding(.horizontal, 4)
                    }

                    Button {
                        Task { await refreshDirectory() }
                    } label: {
                        HStack(spacing: 8) {
                            if isLoading { ProgressView().tint(WalletColors.background) }
                            else { Image(systemName: "arrow.clockwise") }
                            Text(AppLocalization.string(isLoading ? "Loading official catalog…" : models.isEmpty ? "Load official model catalog" : "Refresh official model catalog"))
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WalletColors.background)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(WalletColors.accent, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(isLoading)

                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .font(.system(size: 11)).foregroundStyle(WalletColors.warning)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 3)
                    }

                    if models.isEmpty {
                        WalletCard {
                            VStack(alignment: .leading, spacing: 9) {
                                Image(systemName: selectedProvider.catalogRequiresAPIKey ? "key.horizontal" : "square.stack.3d.up")
                                    .font(.system(size: 25)).foregroundStyle(WalletColors.accent)
                                Text(AppLocalization.string(fetchedAt == nil ? "Model list not loaded yet" : "The official catalog is temporarily empty"))
                                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                                Text(AppLocalization.string(fetchedAt != nil
                                     ? "The official API responded successfully, but there are currently no models to display. Try refreshing manually later."
                                     : selectedProvider.catalogRequiresAPIKey
                                        ? "Save this provider’s API Key, then tap the button above to load its official read-only model catalog. No model inference is performed, and the key is not tested automatically."
                                        : "The OpenRouter model catalog does not require a Key. Tap the button above to load official model names, IDs, and pricing information."))
                                    .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        SectionHeading(title: "Models", trailing: AppLocalization.format("Showing %@ of %@", String(visibleModels.count), String(models.count)))
                        if visibleModels.isEmpty {
                            WalletCard {
                                Text(AppLocalization.string(searchText.isEmpty
                                     ? "No models in the current catalog match the free filter; turn off the filter to see the full list."
                                     : "No matching models. Try a shorter name or model ID."))
                                    .font(.system(size: 11)).foregroundStyle(WalletColors.muted)
                            }
                        }
                        ForEach(visibleModels) { model in
                            modelCard(model)
                        }
                        if let fetchedAt {
                            Text(AppLocalization.format("Catalog updated: %@ · Source: %@", WalletDateFormat.localDateTime(fetchedAt), selectedProvider.officialModelsURL))
                                .font(.system(size: 9)).foregroundStyle(WalletColors.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Text("The model list is loaded only when you tap Refresh; API Keys are retrieved only from this device’s Keychain and sent only to the corresponding provider’s official HTTPS host. Free status is determined for OpenRouter using its official catalog fields; other providers have no uniform free field that can be applied directly.")
                        .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 3)
                }
                .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 24)
            }
        }
        .toolbar(.visible, for: .navigationBar)
        .onAppear {
            if ProviderTemplate.popular.contains(where: { $0.id == defaultProviderID }) {
                selectedProviderID = defaultProviderID
                showFreeOnly = false
            }
        }
        .onChange(of: selectedAccountID) { _, _ in
            models = []
            errorMessage = nil
            fetchedAt = nil
        }
        .onChange(of: selectedProviderID) { _, newValue in
            models = []
            searchText = ""
            errorMessage = nil
            fetchedAt = nil
            showFreeOnly = false
        }
        .alert("Clipboard", isPresented: $isShowingCopyAlert) {
            Button("OK", role: .cancel) { copyMessage = nil }
        } message: { Text(copyMessage ?? "") }
    }

    private func copyRow(_ title: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(AppLocalization.string(title)).font(.system(size: 10, weight: .medium)).foregroundStyle(WalletColors.muted)
                Text(value).font(.system(size: 10, design: .monospaced)).foregroundStyle(WalletColors.primaryText)
                    .textSelection(.enabled).lineLimit(2).minimumScaleFactor(0.78)
            }
            Spacer(minLength: 0)
            Button { copy(value, label: title) } label: {
                Image(systemName: "doc.on.doc").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(WalletColors.accent).padding(8)
                    .background(WalletColors.panelLight, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(AppLocalization.format("Copy %@", AppLocalization.string(title)))
        }
    }

    private func modelCard(_ model: ProviderModelRecord) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        Text(model.displayName).font(.system(size: 13, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                            .lineLimit(2)
                        if model.isOfficiallyFree {
                            Text("Free").font(.system(size: 9, weight: .bold)).foregroundStyle(WalletColors.background)
                                .padding(.horizontal, 7).padding(.vertical, 4).background(WalletColors.accent, in: Capsule())
                        }
                    }
                    Text(model.id).font(.system(size: 10, design: .monospaced)).foregroundStyle(WalletColors.accent)
                        .textSelection(.enabled).lineLimit(2).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                Button { copy(model.id, label: "Model ID") } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(WalletColors.accent)
                        .padding(.horizontal, 9).padding(.vertical, 7)
                        .background(WalletColors.panelLight, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Copy model ID")
                .accessibilityHint(AppLocalization.format("Copy %@ to the clipboard", model.id))
            }
            if let pricingText = model.pricingText {
                Text(pricingText).font(.system(size: 9)).foregroundStyle(WalletColors.muted)
            }
            if let description = model.description, !description.isEmpty {
                Text(description).font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                    .lineLimit(3).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(13)
        .walletGlass(cornerRadius: 17, tintOpacity: 0.60)
    }

    @MainActor
    private func refreshDirectory() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            if selectedProviderID == "openai", !store.openAICatalogAccounts.isEmpty, selectedAccountID == nil {
                errorMessage = AppLocalization.string("Choose account")
                return
            }
            let apiKey = store.catalogAPIKey(for: selectedProvider, accountID: selectedProviderID == "openai" ? selectedAccountID : nil)
            let freshModels = try await ModelCatalogService.fetch(provider: selectedProvider, apiKey: apiKey)
            models = freshModels
            fetchedAt = Date()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func copy(_ value: String, label: String) {
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: value]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)]
        )
        copyMessage = AppLocalization.format("Copied %@.", AppLocalization.string(label))
        isShowingCopyAlert = true
    }
}
