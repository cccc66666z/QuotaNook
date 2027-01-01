import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct AccountsView: View {
    @EnvironmentObject private var store: WalletStore
    @State private var showingAdd = false
    @State private var accountBeingEdited: ProviderAccount?
    @State private var accountPendingDelete: ProviderAccount?
    @State private var isShowingDeleteConfirmation = false
    @State private var alertMessage: String?
    @State private var isShowingAlert = false

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 17) {
                    pageHeader
                    if store.accounts.isEmpty {
                        emptyState
                    } else {
                        VStack(spacing: 10) {
                            ForEach(store.accounts) { account in
                                AccountListCard(
                                    account: account,
                                    hasKey: store.keyExists(for: account),
                                    onCopy: { copyKey(for: account) },
                                    onCopyBaseURL: { copyBaseURL(for: account) },
                                    onEdit: { accountBeingEdited = account },
                                    onDelete: {
                                        accountPendingDelete = account
                                        isShowingDeleteConfirmation = true
                                    }
                                )
                            }
                        }
                    }
                    modelCatalogEntry
                    if !store.accounts.isEmpty {
                        Text("Account balances, key limits, authenticated-subject costs, and organization-level usage remain separate; currencies or units not returned officially are not assumed to be 0.")
                            .font(.system(size: 10)).foregroundStyle(WalletColors.muted)
                            .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 3)
                    }
                    Spacer(minLength: 14)
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 24)
            }
            .navigationDestination(for: UUID.self) { accountID in
                AccountDetailView(accountID: accountID)
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .sheet(isPresented: $showingAdd) {
            AddAccountView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $accountBeingEdited) { account in
            AddAccountView(account: account)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            "Account Management",
            isPresented: $isShowingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete account and key", role: .destructive) {
                if let account = accountPendingDelete {
                    do { try store.deleteAccount(account) }
                    catch {
                        alertMessage = AppLocalization.format("Failed to delete the key; the account was retained. %@", error.localizedDescription)
                        isShowingAlert = true
                    }
                }
                accountPendingDelete = nil
            }
            Button("Cancel", role: .cancel) { accountPendingDelete = nil }
        } message: {
            Text(accountPendingDelete?.name ?? "")
        }
        .alert("QuotaNook", isPresented: $isShowingAlert) {
            Button("OK", role: .cancel) { alertMessage = nil }
        } message: { Text(alertMessage ?? "") }
    }

    private var pageHeader: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Accounts").font(.system(size: 27, weight: .bold, design: .rounded)).foregroundStyle(WalletColors.primaryText)
                Text("Manage API keys; tap an account to view data and trends").font(.system(size: 11)).foregroundStyle(WalletColors.muted)
            }
            Spacer()
            Button { showingAdd = true } label: {
                Label("Add", systemImage: "plus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WalletColors.background)
                    .padding(.horizontal, 13).padding(.vertical, 10)
                    .background(WalletColors.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add API account")
        }
        .padding(.vertical, 5)
    }

    private var emptyState: some View {
        WalletCard {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: "key.horizontal").font(.system(size: 27)).foregroundStyle(WalletColors.accent)
                Text("No API accounts yet").font(.system(size: 17, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                Text("Add a provider account first. API keys are stored only in the local Keychain.")
                    .font(.system(size: 12)).foregroundStyle(WalletColors.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Button { showingAdd = true } label: {
                    Label("Add account", systemImage: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WalletColors.background)
                        .padding(.horizontal, 13).padding(.vertical, 10)
                        .background(WalletColors.accent, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var modelCatalogEntry: some View {
        NavigationLink {
            ModelDirectoryView()
        } label: {
            WalletCard {
                HStack(spacing: 12) {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 16, weight: .semibold)).foregroundStyle(WalletColors.accent)
                        .frame(width: 38, height: 38)
                        .background(WalletColors.panelLight, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Model Directory").font(.system(size: 14, weight: .semibold)).foregroundStyle(WalletColors.primaryText)
                        Text("Browse official model catalogs, including Groq and Mistral AI.")
                            .font(.system(size: 10)).foregroundStyle(WalletColors.muted).lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(WalletColors.muted)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func copyKey(for account: ProviderAccount) {
        do {
            guard let key = try KeychainStore.read(for: account.keychainKey), !key.isEmpty else {
                alertMessage = AppLocalization.string("This account has no saved API key. You can save a key locally when adding the account.")
                isShowingAlert = true
                return
            }
            UIPasteboard.general.setItems(
                [[UTType.utf8PlainText.identifier: key]],
                options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)]
            )
            alertMessage = AppLocalization.string("API key copied to the clipboard.")
            isShowingAlert = true
        } catch {
            alertMessage = error.localizedDescription
            isShowingAlert = true
        }
    }

    private func copyBaseURL(for account: ProviderAccount) {
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: account.baseURL]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)]
        )
        alertMessage = AppLocalization.string("API Base URL copied to the clipboard.")
        isShowingAlert = true
    }
}

private struct AccountListCard: View {
    let account: ProviderAccount
    let hasKey: Bool
    let onCopy: () -> Void
    let onCopyBaseURL: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    private var providerName: String {
        if let providerID = account.providerID?.lowercased(),
           let provider = ProviderTemplate.presets.first(where: { $0.id == providerID }) {
            return provider.name
        }
        if let host = URL(string: account.baseURL)?.host?.lowercased(),
           let provider = ProviderTemplate.presets.first(where: { URL(string: $0.baseURL)?.host?.lowercased() == host }) {
            return provider.name
        }
        return URL(string: account.baseURL)?.host ?? AppLocalization.string("Provider")
    }

    private var statusText: String {
        if !hasKey { return "No key" }
        if !account.monitoringEnabled { return "Stored only" }
        if account.lastSyncError != nil { return "Read failed" }
        return account.lastUpdated == nil ? "Awaiting refresh" : "Synced"
    }

    private var statusColor: Color {
        if !hasKey { return WalletColors.muted }
        if account.lastSyncError != nil { return WalletColors.warning }
        return account.lastUpdated == nil || !account.monitoringEnabled ? WalletColors.accent : WalletColors.mint
    }

    var body: some View {
        WalletCard {
            HStack(spacing: 10) {
                NavigationLink(value: account.id) {
                    HStack(spacing: 11) {
                        ProviderBadge(name: account.name, providerID: account.providerIconID, size: 38)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(account.name)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(WalletColors.primaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)
                            Text(providerName)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(WalletColors.muted)
                                .lineLimit(1)
                            HStack(spacing: 6) {
                                Circle().fill(statusColor).frame(width: 6, height: 6)
                                Text(AppLocalization.string(statusText))
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(statusColor)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(WalletColors.muted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Menu {
                    Button(action: onCopy) { Label("Copy API key", systemImage: "doc.on.doc") }
                    Button(action: onCopyBaseURL) { Label("Copy API Base URL", systemImage: "doc.on.doc") }
                    Button(action: onEdit) { Label("Edit account", systemImage: "pencil") }
                    Button(role: .destructive, action: onDelete) { Label("Delete account and key", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(WalletColors.muted)
                        .frame(width: 32, height: 32)
                        .background(WalletColors.panelLight, in: Circle())
                }
                .accessibilityLabel("Manage account")
            }
        }
    }
}
