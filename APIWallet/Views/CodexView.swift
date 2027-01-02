import SwiftUI

struct CompanionView: View {
    @EnvironmentObject private var store: WalletStore
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var secret = ""
    @State private var bridge: CodexBridge?
    @State private var login: CodexBridge.Login?
    @State private var space = "personal"
    @State private var message: String?
    @State private var working = false
    @State private var removing: Subscription?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Codex usage only. ChatGPT message limits are separate.")
                    Link("Set up your companion", destination: URL(string: "https://github.com/cccc66666z/QuotaNook/tree/c062d6e8e0db4336ed84631bf68174c1e2d55331/companion")!)
                }
                if let bridge {
                    Section {
                        ForEach(store.plans.filter { $0.onDevice != true && $0.codexID != nil }) { plan in
                            HStack {
                                Text(plan.displayName)
                                Spacer()
                                Button("Sign out", role: .destructive) { removing = plan }
                            }
                        }
                        ForEach(store.unreadCodexIDs, id: \.self) { id in
                            Button(role: .destructive) {
                                var placeholder = Subscription(name: "Codex · " + String(id.uuidString.prefix(8)))
                                placeholder.codexID = id
                                removing = placeholder
                            } label: {
                                Text(AppLocalization.format("Sign out unread session %@", String(id.uuidString.prefix(8))))
                            }
                        }
                        Button("Sync now") { run { await store.refreshBridge() } }
                    } header: { Text(bridge.origin.host ?? "") }
                    if let login {
                        Section("Device login") {
                            Text("Only authorize your own companion. Never share the code.")
                            Text(login.code).font(.title2.monospaced()).textSelection(.enabled)
                            Link("Continue at OpenAI", destination: URL(string: "https://auth.openai.com/codex/device")!)
                            ProgressView("Waiting for authorization")
                        }
                    } else {
                        Section {
                            Picker("OpenAI workspace", selection: $space) {
                                Text("Personal").tag("personal")
                                Text("Work").tag("work")
                            }.pickerStyle(.segmented)
                            Button("Sign in with ChatGPT") {
                                run {
                                    login = try await bridge.call("login", ["space": space])
                                }
                            }
                        } footer: {
                            Text("Choose the same workspace at OpenAI. Repeat for each workspace.")
                        }
                        Section {
                            Button("Forget companion", role: .destructive) {
                                run {
                                    try KeychainStore.delete(for: CodexBridge.key)
                                    self.bridge = nil
                                    store.unreadCodexIDs = []
                                    store.codexConnected = false
                                    store.codexFailed = false
                                    store.plans.removeAll { $0.onDevice != true && $0.codexID != nil }
                                }
                            }
                        } footer: { Text("Forgetting removes local data. Sign out first to end sessions on the computer.") }
                    }
                } else {
                    Section("Pair your computer") {
                        TextField("HTTPS address", text: $address).keyboardType(.URL)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        SecureField("Pairing key", text: $secret)
                        Button("Connect") {
                            run {
                                let client = try CodexBridge(address: address.trimmingCharacters(in: .whitespacesAndNewlines),
                                                         key: secret.trimmingCharacters(in: .whitespacesAndNewlines))
                                let _: CodexBridge.Profiles = try await client.call("profiles")
                                try client.save()
                                secret = ""
                                bridge = client
                                await store.refreshBridge()
                            }
                        }
                    }
                }
                if working || store.codexBusy { ProgressView() }
                if let message { Text(AppLocalization.string(message)).foregroundStyle(WalletColors.warning) }
                if store.codexFailed { Text("Sync failed. Check the companion and sign-in status.").foregroundStyle(WalletColors.warning) }
            }
            .disabled(working || store.codexBusy)
            .navigationTitle("Codex").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() }.disabled(working) }
            .interactiveDismissDisabled(working)
            .confirmationDialog("Sign out", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                                presenting: removing) { plan in
                Button("Sign out", role: .destructive) {
                    guard let id = plan.codexID, let client = bridge else { return }
                    run {
                        let _: CodexBridge.Empty = try await client.call("logout", ["id": id.uuidString])
                        store.unreadCodexIDs.removeAll { $0 == id }
                        store.plans.removeAll { $0.onDevice != true && $0.codexID == id }
                    }
                }
            } message: { Text($0.displayName) }
            .onAppear { bridge = try? CodexBridge.saved() }
            .task(id: login?.id) {
                guard let login, let bridge else { return }
                await poll(login, bridge)
            }
        }
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        working = true
        message = nil
        Task { @MainActor in
            defer { working = false }
            do { try await action() }
            catch { message = "Connection failed. Check HTTPS, pairing key and Codex." }
        }
    }

    private func poll(_ item: CodexBridge.Login, _ client: CodexBridge) async {
        defer { login = nil }
        do {
            while !Task.isCancelled {
                try await Task.sleep(for: .seconds(3))
                let status: CodexBridge.Status = try await client.call("status", ["id": item.id.uuidString])
                switch status.state {
                case "pending": continue
                case "ready":
                    await store.refreshBridge()
                    return
                case "mismatch":
                    message = "Workspace mismatch or unsupported plan. Nothing imported."
                    return
                default: throw CodexError.invalid
                }
            }
        } catch { message = "Login interrupted. Sync again or retry." }
    }
}
