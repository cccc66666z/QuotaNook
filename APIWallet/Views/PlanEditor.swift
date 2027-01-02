import SwiftUI

struct QuotaDraft {
    var text: String
    var reset: Date?
    let original: QuotaReading?
    private(set) var enteringUsed = false

    mutating func showUsed(_ used: Bool) {
        guard enteringUsed != used else { return }
        if let reading {
            text = String(used ? 100 - reading.percent : reading.percent)
        }
        enteringUsed = used
    }

    init(_ reading: QuotaReading?) {
        original = reading
        text = reading.map { String($0.percent) } ?? ""
        reset = reading?.reset
    }

    var reading: QuotaReading? {
        guard let number = Int(text), (0...100).contains(number) else { return nil }
        return QuotaReading(percent: enteringUsed ? 100 - number : number, reset: reset)
    }

    func saved(at now: Date) -> QuotaReading? {
        guard var value = reading else { return nil }
        let unchanged = value.percent == original?.percent && value.reset == original?.reset
        value.updatedAt = unchanged ? original?.updatedAt : now
        return value
    }

    func valid(at now: Date) -> Bool {
        if text.isEmpty { return true }
        guard let reading else { return false }
        return (reading.percent == original?.percent && reading.reset == original?.reset) || reset.map { $0 > now } ?? true
    }
}

private struct NamedDraft: Identifiable {
    var id = UUID()
    var name = ""
    var quota = QuotaDraft(nil)
}

struct PlanEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var plan: Subscription
    @State private var price: String
    @State private var short: QuotaDraft
    @State private var weekly: QuotaDraft
    @State private var other: QuotaDraft
    @State private var extra: [NamedDraft]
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
        _extra = State(initialValue: (plan.additional ?? []).map {
            NamedDraft(id: $0.id, name: $0.name, quota: QuotaDraft($0.reading))
        })
        _other = State(initialValue: QuotaDraft(plan.remainingPercent.map { QuotaReading(percent: $0, reset: plan.reset, updatedAt: plan.legacyUpdatedAt) }))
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
            (existing || !extra.isEmpty || plan.tracksBilling || [short, weekly, other].contains { $0.reading != nil }) &&
            (!plan.tracksBilling || amount != nil) &&
            extra.allSatisfy { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                $0.quota.reading != nil && $0.quota.valid(at: now) } &&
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
                    Picker("Quota input", selection: Binding(
                        get: { short.enteringUsed },
                        set: { used in
                            short.showUsed(used)
                            weekly.showUsed(used)
                            other.showUsed(used)
                            for index in extra.indices { extra[index].quota.showUsed(used) }
                        }
                    )) {
                        Text("Remaining").tag(false)
                        Text("Used").tag(true)
                    }.pickerStyle(.segmented)
                    if let family = PlanFamily.match(plan.name), family.id == "Claude" || family.id == "Google" {
                        ImportUsageButton(claude: family.id == "Claude", apply: importUsage)
                    }
                    if let family = PlanFamily.match(plan.name), !family.limits.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(family.limits, id: \.self) { name in
                                    Button { addLimit(name) } label: {
                                        Label(name, systemImage: "plus").font(.caption.bold())
                                            .padding(10).background(WalletColors.panelLight, in: Capsule())
                                    }.buttonStyle(.borderless).disabled(extra.contains { $0.name == name })
                                }
                            }
                        }
                    }
                    if let family = PlanFamily.match(plan.name), !["Claude", "ChatGPT"].contains(family.id),
                       short.text.isEmpty, weekly.text.isEmpty {
                        DisclosureGroup("Time windows") { periods }
                    } else {
                        periods
                    }
                    if showOther {
                        QuotaField(window: .other, entry: $other)
                    }
                    ForEach($extra) { $item in
                        VStack {
                            HStack {
                                TextField("Model or limit name", text: $item.name)
                                Button(role: .destructive) {
                                    let id = item.id
                                    extra.removeAll { $0.id == id }
                                } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless).accessibilityLabel("Delete")
                            }
                            QuotaField(window: .other, entry: $item.quota)
                        }
                    }
                    Button { addLimit("") } label: { Label("Add model limit", systemImage: "plus.circle") }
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
            .scrollContentBackground(.hidden).background(WalletColors.background)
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

    @ViewBuilder private var periods: some View {
        QuotaField(window: .fiveHour, entry: $short)
        QuotaField(window: .weekly, entry: $weekly)
    }

    private func addLimit(_ name: String) {
        var draft = NamedDraft(name: name)
        draft.quota.showUsed(short.enteringUsed)
        extra.append(draft)
    }

    private func importUsage(_ values: UsageImport) {
        let used = short.enteringUsed
        func draft(_ reading: QuotaReading) -> QuotaDraft {
            var entry = QuotaDraft(reading)
            entry.showUsed(used)
            return entry
        }
        if let value = values.short { short = draft(value) }
        if let value = values.weekly { weekly = draft(value) }
        for model in values.models {
            if let i = extra.firstIndex(where: { $0.name == model.name }) {
                extra[i].quota = draft(model.reading)
            } else { extra.append(NamedDraft(name: model.name, quota: draft(model.reading))) }
        }
    }

    private func commit() {
        guard valid else { return }
        if plan.tracksBilling, let amount { plan.price = amount }
        plan.name = plan.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = Date()
        plan.fiveHour = short.saved(at: now)
        plan.weekly = weekly.saved(at: now)
        let legacy = other.saved(at: now)
        plan.remainingPercent = legacy?.percent
        plan.reset = legacy?.reset
        plan.legacyUpdatedAt = legacy?.updatedAt
        plan.additional = extra.compactMap { draft in
            guard let value = draft.quota.saved(at: now) else { return nil }
            return NamedQuota(id: draft.id, name: draft.name.trimmingCharacters(in: .whitespacesAndNewlines), reading: value)
        }
        save(plan)
        dismiss()
    }
}

private struct QuotaField: View {
    let window: QuotaWindow
    @Binding var entry: QuotaDraft
    @State private var duration = false
    @State private var hours = 2
    @State private var minutes = 30

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(AppLocalization.string(window == .other ? (entry.enteringUsed ? "Used" : "Remaining") : window.rawValue)).font(.headline)
                Spacer()
                if let reading = entry.reading {
                    ProgressView(value: Double(entry.enteringUsed ? 100 - reading.percent : reading.percent), total: 100)
                        .tint(reading.percent <= 20 ? WalletColors.warning : WalletColors.accent)
                        .frame(maxWidth: 96)
                        .accessibilityHidden(true)
                }
                TextField("—", text: $entry.text)
                    .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    .frame(width: 56).textFieldStyle(.roundedBorder)
                    .accessibilityLabel(AppLocalization.string(window.rawValue) + " " + AppLocalization.string(entry.enteringUsed ? "Used" : "Remaining"))

                Text("%")
            }
            if !entry.text.isEmpty {
                if entry.reading == nil {
                    Text("Enter 0–100").foregroundStyle(WalletColors.warning)
                } else if entry.reset != nil {
                    HStack(spacing: 4) {
                        Image(systemName: "clock.arrow.circlepath")
                            .foregroundStyle(WalletColors.muted)
                            .accessibilityHidden(true)
                        DatePicker("Quota reset", selection: Binding(get: { entry.reset ?? Date() }, set: { entry.reset = $0 }))
                            .labelsHidden()
                        Spacer(minLength: 0)
                        Button { entry.reset = nil } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                                .frame(width: 44, height: 44)
                        }.buttonStyle(.borderless).accessibilityLabel("Clear reset time")
                    }
                    if let reset = entry.reset, reset <= Date() {
                        Text("Reset time passed").font(.caption).foregroundStyle(WalletColors.warning)
                    }
                } else {
                    HStack {
                        Button("Set reset time") {
                            entry.reset = Calendar.current.date(byAdding: .hour, value: 1, to: Date())
                        }
                        Spacer()
                        Button("In…") { duration = true }
                    }.buttonStyle(.borderless)
                }
            }
        }.padding(.vertical, 4)
        .sheet(isPresented: $duration) {
            NavigationStack {
                HStack {
                    Picker("Hours", selection: $hours) {
                        ForEach(0...168, id: \.self) { Text(AppLocalization.format("%@ hr", String($0))) }
                    }
                    Picker("Minutes", selection: $minutes) {
                        ForEach(0..<60, id: \.self) { Text(AppLocalization.format("%@ min", String($0))) }
                    }
                }.pickerStyle(.wheel)
                .navigationTitle("Resets in").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { duration = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            entry.reset = Date().addingTimeInterval(Double(hours * 60 + minutes) * 60)
                            duration = false
                        }.disabled(hours + minutes == 0)
                    }
                }
            }.presentationDetents([.medium, .large])
        }
    }
}

extension View {
    func planEditor(_ selection: Binding<Subscription?>) -> some View {
        sheet(item: selection) { plan in
            if plan.codexID != nil { CodexView() }
            else { PlanEditorSheet(plan: plan) }
        }
    }
}

private struct PlanEditorSheet: View {
    @EnvironmentObject private var store: WalletStore
    let plan: Subscription

    var body: some View {
        PlanEditor(plan: plan, existing: store.plans.contains { $0.id == plan.id }) { updated in
            if let index = store.plans.firstIndex(where: { $0.id == plan.id }) {
                if let updated { store.plans[index] = updated }
                else { store.plans.remove(at: index) }
            } else if let updated { store.plans.append(updated) }
        }
    }
}
