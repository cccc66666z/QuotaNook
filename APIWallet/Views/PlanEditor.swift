import SwiftUI

struct QuotaDraft {
    var text: String
    var reset: Date?
    let original: QuotaReading?

    init(_ reading: QuotaReading?) {
        original = reading
        text = reading.map { String($0.percent) } ?? ""
        reset = reading?.reset
    }

    var reading: QuotaReading? {
        guard let number = Int(text), (0...100).contains(number) else { return nil }
        return QuotaReading(percent: number, reset: reset)
    }

    func valid(at now: Date) -> Bool {
        if text.isEmpty { return true }
        guard let reading else { return false }
        return reading == original || reset.map { $0 > now } ?? true
    }
}

struct PlanEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var plan: Subscription
    @State private var price: String
    @State private var short: QuotaDraft
    @State private var weekly: QuotaDraft
    @State private var other: QuotaDraft
    @State private var confirmDelete = false
    @State private var showOther: Bool
    let existing: Bool
    let originalSpace: AccountSpace?
    let save: (Subscription?) -> Void

    init(plan: Subscription, existing: Bool, save: @escaping (Subscription?) -> Void) {
        self.existing = existing
        originalSpace = plan.space
        self.save = save
        _plan = State(initialValue: plan)
        _price = State(initialValue: plan.price.formatted(.number.grouping(.never)))
        _short = State(initialValue: QuotaDraft(plan.fiveHour))
        _weekly = State(initialValue: QuotaDraft(plan.weekly))
        _other = State(initialValue: QuotaDraft(plan.remainingPercent.map { QuotaReading(percent: $0, reset: plan.reset) }))
        _showOther = State(initialValue: plan.remainingPercent != nil)
    }

    private var amount: Decimal? {
        guard let value = try? Decimal(price, format: .number, lenient: false),
              value >= 0, value < 1_000_000_000 else { return nil }
        return value
    }

    private var valid: Bool {
        let now = Date()
        return !plan.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            (!plan.isOpenAI || plan.space != nil) &&
            (existing || plan.tracksBilling || [short, weekly, other].contains { $0.reading != nil }) &&
            (!plan.tracksBilling || amount != nil) &&
            [short, weekly, other].allSatisfy { $0.valid(at: now) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("Plan name", text: $plan.name)
                        Menu {
                            ForEach(Subscription.presets.filter { originalSpace == nil || $0.hasPrefix("ChatGPT") }, id: \.self) { name in
                                Button(name) {
                                    plan.name = name
                                    if originalSpace == nil { plan.space = nil }
                                }
                            }
                        } label: {
                            Image(systemName: "chevron.up.chevron.down").frame(width: 36, height: 36)
                        }.accessibilityLabel("Choose a preset")
                    }
                    if let originalSpace {
                        LabeledContent("OpenAI workspace", value: AppLocalization.string(originalSpace.rawValue))
                    } else if plan.isOpenAI || plan.space != nil {
                        SpacePicker(space: $plan.space)
                    }
                }
                Section("Manual quota") {
                    QuotaField(window: .fiveHour, entry: $short)
                    QuotaField(window: .weekly, entry: $weekly)
                    if showOther {
                        QuotaField(window: .other, entry: $other)
                    } else {
                        Button("Add other quota") { showOther = true }
                    }
                }
                Section {
                    Toggle("Track billing", isOn: Binding(get: { plan.tracksBilling }, set: { plan.billingEnabled = $0 }))
                    if plan.tracksBilling { billing }
                }
                if existing {
                    Button("Delete", role: .destructive) { confirmDelete = true }
                        .confirmationDialog("Remove local record?", isPresented: $confirmDelete) {
                            Button("Delete", role: .destructive) { save(nil); dismiss() }
                        }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Plan details").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { commit() }.disabled(!valid)
                }
            }
        }
    }

    @ViewBuilder private var billing: some View {
        Picker("Billing cycle", selection: $plan.annual) {
            Text("Monthly").tag(false)
            Text("Annual").tag(true)
        }.pickerStyle(.segmented)
        HStack {
            Text("Price")
            TextField("Price", text: $price).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
            Picker("Currency", selection: $plan.currency) {
                ForEach(Subscription.currencies, id: \.self) { Text($0) }
            }.labelsHidden()
        }
        DatePicker("Next renewal", selection: Binding(get: { plan.renewal }, set: {
            plan.renewal = $0
            plan.anchorDay = nil
        }), displayedComponents: .date)
        if existing && plan.daysUntilRenewal(from: Date()) <= 0 {
            Button("Mark renewed") { plan.advance() }
        }
    }

    private func commit() {
        guard valid else { return }
        if plan.tracksBilling, let amount { plan.price = amount }
        plan.name = plan.name.trimmingCharacters(in: .whitespacesAndNewlines)
        plan.fiveHour = short.reading
        plan.weekly = weekly.reading
        plan.remainingPercent = other.reading?.percent
        plan.reset = other.reading?.reset
        save(plan)
        dismiss()
    }
}

private struct QuotaField: View {
    let window: QuotaWindow
    @Binding var entry: QuotaDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(AppLocalization.string(window.rawValue)).font(.headline)
                Spacer()
                Text("Remaining").foregroundStyle(.secondary)
                TextField("—", text: $entry.text)
                    .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    .frame(width: 56).textFieldStyle(.roundedBorder)
                    .accessibilityLabel(AppLocalization.string(window.rawValue) + " " + AppLocalization.string("Remaining"))

                Text("%")
            }
            if !entry.text.isEmpty {
                if entry.reading == nil {
                    Text("Enter 0–100").foregroundStyle(WalletColors.warning)
                } else if entry.reset != nil {
                    DatePicker("Quota reset", selection: Binding(get: { entry.reset ?? Date() }, set: { entry.reset = $0 }))
                        .font(.subheadline)
                    HStack {
                        if let reset = entry.reset, reset <= Date() {
                            Text("Reset time passed").foregroundStyle(WalletColors.warning)
                        }
                        Spacer()
                        Button("Clear reset time") { entry.reset = nil }.buttonStyle(.borderless)
                    }.font(.caption)
                } else {
                    Button("Set reset time") {
                        entry.reset = Calendar.current.date(byAdding: .hour, value: 1, to: Date())
                    }.buttonStyle(.borderless)
                }
            }
        }.padding(.vertical, 4)
    }
}
