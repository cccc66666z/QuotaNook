import SwiftUI

struct BudgetView: View {
    @EnvironmentObject private var store: WalletStore
    let account: ProviderAccount
    @State private var editing = false

    var body: some View {
        VStack(alignment: .leading) {
            Button { editing = true } label: {
                Label(account.budget == nil ? "Set monthly budget" : "Edit monthly budget", systemImage: "gauge.with.dots.needle.50percent")
            }.buttonStyle(.bordered)
            if let budget = account.budget {
                WalletCard {
                    BudgetMeter(account: account, budget: budget)
                }
            }
        }
        .sheet(isPresented: $editing) {
            BudgetEditor(account: account) { value in
                guard let index = store.accounts.firstIndex(where: { $0.id == account.id }) else { return }
                store.accounts[index].budget = value
            }
        }
    }
}

struct BudgetMeter: View {
    let account: ProviderAccount
    let budget: APIBudget

    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 8) {
                let scope = budget.useProvider ? (account.isTogetherAIAccount ? "Organization usage" : "Key usage") : "Manual spend"
                HStack {
                    Text(AppLocalization.string(scope))
                    Spacer()
                    Text(APIBudget.month(context.date) + " UTC")
                }.font(.caption).foregroundStyle(WalletColors.muted)
                if let used = budget.spent(for: account, now: context.date) {
                    let ratio = budget.fraction(used)
                    HStack {
                        Text(used, format: .currency(code: budget.currency).presentation(.isoCode))
                        Text("/")
                        Text(budget.limit, format: .currency(code: budget.currency))
                    }.font(.subheadline.bold()).monospacedDigit()
                    ProgressView(value: ratio).tint(ratio >= 0.8 ? WalletColors.warning : WalletColors.mint)
                    if used >= budget.limit {
                        Text("Budget reached").foregroundStyle(WalletColors.warning)
                    } else if ratio >= 0.8 {
                        Text(AppLocalization.format("Budget used: %@", budget.usageLabel(used)))
                            .foregroundStyle(WalletColors.warning)
                    }
                } else {
                    Text(budget.limit, format: .currency(code: budget.currency).presentation(.isoCode))
                    Text("Current month unavailable").font(.caption)
                }
            }
        }
    }
}

private struct BudgetEditor: View {
    @Environment(\.dismiss) private var dismiss
    let account: ProviderAccount
    let save: (APIBudget?) -> Void
    @State private var limit: String
    @State private var entered: String
    @State private var currency: String
    @State private var automatic: Bool
    @State private var confirm = false

    init(account: ProviderAccount, save: @escaping (APIBudget?) -> Void) {
        self.account = account
        self.save = save
        let prior = account.budget
        _limit = State(initialValue: prior?.limit.formatted(.number.grouping(.never)) ?? "")
        let thisMonth = prior?.period == APIBudget.month(Date())
        _entered = State(initialValue: thisMonth ? prior?.entered.formatted(.number.grouping(.never)) ?? "" : "")
        _currency = State(initialValue: prior?.currency ?? "USD")
        _automatic = State(initialValue: prior?.useProvider ?? (account.canRefreshLiveData && (account.isOpenRouterAccount || account.isTogetherAIAccount)))
    }

    private var value: APIBudget? {
        guard let cap = try? Decimal(limit, format: .number, lenient: false), cap > 0, cap < 1_000_000_000,
              let used = try? Decimal(automatic ? "0" : entered, format: .number, lenient: false),
              used >= 0, used < 1_000_000_000 else { return nil }
        return APIBudget(limit: cap, currency: automatic ? "USD" : currency,
                         useProvider: automatic, entered: used, period: APIBudget.month(Date()))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if account.isOpenRouterAccount || account.isTogetherAIAccount {
                        Toggle("Use provider readings (USD)", isOn: $automatic)
                        if automatic {
                            Text(account.isTogetherAIAccount ? "Organization usage" : "Key usage")
                        }
                    }
                    if !automatic {
                        Picker("Currency", selection: $currency) {
                            ForEach(Subscription.currencies, id: \.self) { Text($0) }
                        }
                    }
                    LabeledContent("Monthly budget") {
                        TextField("0", text: $limit).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                    if !automatic {
                        LabeledContent("Spend this month") {
                            TextField("0", text: $entered).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        }
                    }
                } header: { Text(account.displayName) } footer: {
                    Text("Local warning only. Uses UTC months and does not limit API calls.")
                }
                if account.budget != nil {
                    Button("Remove budget", role: .destructive) { confirm = true }
                        .confirmationDialog("Remove budget?", isPresented: $confirm) {
                            Button("Delete", role: .destructive) { save(nil); dismiss() }
                        }
                }
            }
            .navigationTitle("Monthly budget").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { if let value { save(value); dismiss() } }.disabled(value == nil)
                }
            }
        }
    }
}
