import SwiftUI

struct CodexView: View {
    @Environment(\.openURL) private var openURL
    @EnvironmentObject private var store: WalletStore
    @Environment(\.dismiss) private var dismiss
    @State private var space = "personal"
    @State private var companion = false
    @State private var running = false
    @State private var challenge: CodexDevice.Challenge?
    @State private var issue: LoginIssue?
    @State private var message: String?
    @State private var removing: Subscription?

    private var profiles: [Subscription] { store.plans.filter { $0.onDevice == true } }

    var body: some View {
        NavigationStack {
            Form {
                if !profiles.isEmpty {
                    Section("On this iPhone or iPad") {
                        ForEach(profiles) { plan in
                            HStack {
                                Text(plan.displayName)
                                Spacer()
                                Button("Sign out", role: .destructive) { removing = plan }
                            }
                        }
                        Button("Sync now") { Task { await store.refreshDevice() } }
                    }.listRowBackground(WalletColors.panel).disabled(running || store.deviceBusy)
                }
                if let challenge {
                    Section("Device login") {
                        Text("Enter this code only on auth.openai.com. Never share it.")
                        Text(challenge.code).font(.title.monospaced()).textSelection(.enabled)
                        Button("Continue at OpenAI") {
                            issue = nil
                            openURL(URL(string: "https://auth.openai.com/codex/device")!) { accepted in
                                if !accepted { issue = LoginIssue(.browser) }
                            }
                        }
                        Text("After approval, switch back to QuotaNook. Keep this screen open.")
                            .font(.footnote).foregroundStyle(WalletColors.muted)
                        ProgressView("Waiting for authorization")
                        Button("Cancel", role: .cancel) { running = false }
                    }
                } else {
                    Section {
                        Picker("OpenAI workspace", selection: $space) {
                            Text("Personal").tag("personal")
                            Text("Work").tag("work")
                        }.pickerStyle(.segmented)
                        Button { running = true } label: {
                            Label("Sign in with ChatGPT", systemImage: "arrow.up.right.circle.fill")
                                .font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                                .foregroundStyle(.white).background(TideSurface()).clipShape(Capsule())
                        }.buttonStyle(.plain)
                    } header: { Text("Codex · Beta") } footer: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Choose the same workspace at OpenAI. Repeat for each workspace.")
                            Text("Uses the Codex device login. This grants a full Codex session stored in Keychain. Only plan and usage are queried.")
                            Text("Codex usage only. ChatGPT message limits are separate.")
                        }
                    }.listRowBackground(WalletColors.panel).disabled(running || store.deviceBusy)
                    if running || store.deviceBusy { ProgressView() }
                    Section {
                        Button("Optional computer companion") { companion = true }
                    }.listRowBackground(WalletColors.panel).disabled(running)
                }
                if let issue {
                    Section("Login incomplete") {
                        Text(issue.display).foregroundStyle(WalletColors.warning)
                        if issue.stage == .storage {
                            Text("Check the signing profile and Keychain access.")
                        } else if issue.stage == .workspace {
                            Text("Workspace mismatch or unsupported plan. Nothing imported.")
                        } else if issue.stage == .limits || issue.stage == .format {
                            Text("Authorization succeeded. No new usage was saved.")
                        }
                    }
                } else if let message {
                    Text(AppLocalization.string(message)).foregroundStyle(WalletColors.warning)
                } else if store.deviceFailed {
                    Text("Codex sync failed. Check your connection or sign in again.").foregroundStyle(WalletColors.warning)
                }
            }
            .scrollContentBackground(.hidden).background(WalletColors.background)
            .navigationTitle("Codex").navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(running)
            .toolbar { Button("Done") { dismiss() }.disabled(running) }
            .sheet(isPresented: $companion) { CompanionView() }
            .confirmationDialog("Sign out", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                                presenting: removing) { plan in
                Button("Sign out", role: .destructive) {
                    guard let id = plan.codexID else { return }
                    Task {
                        do {
                            let revoked = try await store.removeDevice(id)
                            message = revoked ? nil : "Removed locally. Remote revocation could not be confirmed."
                        } catch { message = "Sign out failed. Retry." }
                    }
                }
            } message: { Text($0.displayName) }
            .task(id: running) {
                if running { await login() }
            }
        }
    }

    private func login() async {
        store.authorizingDevice = true
        defer { store.authorizingDevice = false; challenge = nil; running = false }
        message = nil
        issue = nil
        let client = CodexDevice()
        do {
            let code = try await client.start()
            challenge = code
            let credentials = try await client.authorize(code, space: space)
            challenge = nil
            try Task.checkCancellation()
            try await store.addDevice(credentials)
        } catch let failure as LoginIssue {
            if !Task.isCancelled { issue = failure }
        } catch {
            if !Task.isCancelled { message = "Device login failed. Check device code access in ChatGPT security settings and retry." }
        }
    }
}
