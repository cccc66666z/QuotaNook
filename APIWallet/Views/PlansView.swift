import SwiftUI

struct PlansView: View {
    @EnvironmentObject private var store: WalletStore
    @State private var editor: Subscription?
    @State private var remove: Subscription?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if store.plans.isEmpty {
                        ContentUnavailableView {
                            Label("Track a subscription", systemImage: "calendar.badge.plus")
                        } description: {
                            Text("Add ChatGPT, Claude, Gemini or a custom membership.")
                        } actions: {
                            Button("Add plan") { editor = Subscription() }.buttonStyle(.borderedProminent)
                        }
                    } else {
                        let totals = Subscription.monthlyTotals(store.plans)
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Label("Monthly equivalent", systemImage: "calendar")
                                    .font(.subheadline.bold())
                                Spacer()
                                Text(AppLocalization.count(store.plans.count, singular: "%@ plan", plural: "%@ plans"))
                                    .font(.caption.bold()).padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(.thinMaterial, in: Capsule())
                            }
                            ForEach(totals.keys.sorted(), id: \.self) { code in
                                Text(totals[code, default: 0], format: .currency(code: code).presentation(.isoCode))
                                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                                    .monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
                            }
                            Text("Annual fees are divided by 12. Includes all saved plans.")
                                .font(.caption).foregroundStyle(WalletColors.muted)
                        }
                        .padding(20)
                        .background(LinearGradient(colors: [WalletColors.mint.opacity(0.22), WalletColors.blue.opacity(0.08)],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                                    in: RoundedRectangle(cornerRadius: 26))
                        .overlay(RoundedRectangle(cornerRadius: 26).stroke(WalletColors.stroke))
                        SectionHeading(title: "Renewal calendar")
                        ForEach(store.plans.sorted { $0.renewal < $1.renewal }) { plan in
                            planCard(plan)
                        }
                    }
                    Text("Manual records only. Editing a plan here does not change your subscription or API billing.")
                        .font(.footnote).foregroundStyle(WalletColors.muted)
                }.padding(18)
            }
            .background(WalletColors.background.ignoresSafeArea())
            .navigationTitle("Plans")
            .toolbar {
                Button { editor = Subscription() } label: { Label("Add plan", systemImage: "plus") }
            }
            .sheet(item: $editor) { plan in
                PlanEditor(plan: plan) { updated in
                    if let index = store.plans.firstIndex(where: { $0.id == updated.id }) {
                        store.plans[index] = updated
                    } else { store.plans.append(updated) }
                }
            }
            .confirmationDialog("Remove local record?", isPresented: Binding(
                get: { remove != nil }, set: { if !$0 { remove = nil } }
            ), presenting: remove) { plan in
                Button("Delete", role: .destructive) { store.plans.removeAll { $0.id == plan.id } }
            }
        }
    }

    private func planCard(_ plan: Subscription) -> some View {
        WalletCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    ProviderBadge(name: plan.name, size: 42)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(plan.name).font(.headline)
                        Text(AppLocalization.string(plan.annual ? "Annual" : "Monthly"))
                            .font(.caption).foregroundStyle(WalletColors.muted)
                    }
                    Spacer()
                    Menu {
                        Button("Edit") { editor = plan }
                        Button("Delete", role: .destructive) { remove = plan }
                    } label: {
                        Image(systemName: "ellipsis.circle").font(.title2).frame(width: 44, height: 44)
                    }.accessibilityLabel("Manage plan")
                }
                Text(plan.price, format: .currency(code: plan.currency).presentation(.isoCode))
                    .font(.system(.title2, design: .rounded, weight: .bold))
                Divider()
                TimelineView(.everyMinute) { context in
                    VStack(alignment: .leading, spacing: 8) {
                        let days = plan.daysUntilRenewal(from: context.date)
                        HStack {
                            Text(AppLocalization.string(days < 0 ? "Review renewal" : "Next renewal"))
                            Spacer()
                            Text(plan.renewal, style: .date)
                        }.foregroundStyle(days <= 7 ? WalletColors.warning : WalletColors.muted)
                        if days <= 0 {
                            Button("Mark renewed") {
                                if let i = store.plans.firstIndex(where: { $0.id == plan.id }) {
                                    store.plans[i].advance()
                                }
                            }.buttonStyle(.bordered)
                        }
                        if let percent = plan.remaining(at: context.date) {
                            ProgressView(value: Double(percent), total: 100) {
                                Text(AppLocalization.format("Remaining: %@%%", String(percent)))
                            }
                            .tint(percent <= 20 ? WalletColors.warning : WalletColors.mint)
                            if let reset = plan.reset {
                                Label(reset.formatted(), systemImage: "clock.arrow.circlepath").font(.caption)
                            }
                        } else if plan.remainingPercent != nil {
                            Text("Reset time passed. Update the reading.").foregroundStyle(WalletColors.warning)
                        }
                    }.font(.subheadline)
                }
            }
        }
    }
}

private struct PlanEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var plan: Subscription
    let save: (Subscription) -> Void
    @State private var price: String

    init(plan: Subscription, save: @escaping (Subscription) -> Void) {
        _plan = State(initialValue: plan)
        _price = State(initialValue: plan.price.formatted(.number.grouping(.never)))
        self.save = save
    }

    private var amount: Decimal? {
        guard let value = try? Decimal(price, format: .number, lenient: false),
              value >= 0, value < 1_000_000_000 else { return nil }
        return value
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Plan name") {
                    Menu("Choose a preset") {
                        ForEach(Subscription.presets, id: \.self) { name in
                            Button(name) { plan.name = name }
                        }
                    }
                    TextField("Plan name", text: $plan.name)
                }
                Section("Billing cycle") {
                    Picker("Billing cycle", selection: $plan.annual) {
                        Text("Monthly").tag(false)
                        Text("Annual").tag(true)
                    }.pickerStyle(.segmented)
                    HStack {
                        Text("Price")
                        TextField("Price", text: $price).keyboardType(.decimalPad).multilineTextAlignment(.trailing)

                        Picker("Currency", selection: $plan.currency) {
                            ForEach(Subscription.currencies, id: \.self) { Text($0) }
                        }
                    }
                    DatePicker("Next renewal", selection: $plan.renewal, displayedComponents: .date)
                        .onChange(of: plan.renewal) { _, _ in plan.anchorDay = nil }
                }
                Section("Manual quota") {
                    Toggle("Track remaining quota", isOn: Binding(
                        get: { plan.remainingPercent != nil },
                        set: { plan.remainingPercent = $0 ? 100 : nil; if !$0 { plan.reset = nil } }
                    ))
                    if let percent = plan.remainingPercent {
                        Stepper(AppLocalization.format("Remaining: %@%%", String(percent)), value: Binding(
                            get: { plan.remainingPercent ?? 0 }, set: { plan.remainingPercent = $0 }
                        ), in: 0...100)
                        Slider(value: Binding(get: { Double(plan.remainingPercent ?? 0) },
                                              set: { plan.remainingPercent = Int($0) }), in: 0...100, step: 1)
                        Toggle("Set reset time", isOn: Binding(get: { plan.reset != nil },
                            set: { plan.reset = $0 ? Date().addingTimeInterval(3600) : nil }))
                        if plan.reset != nil {
                            DatePicker("Quota reset", selection: Binding(get: { plan.reset ?? Date() }, set: { plan.reset = $0 }))
                        }
                    }
                }
            }
            .navigationTitle("Plan details").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let amount else { return }
                        plan.price = amount
                        plan.name = plan.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        save(plan)
                        dismiss()
                    }.disabled(amount == nil || plan.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
