import SwiftUI

struct PlansView: View {
    @EnvironmentObject private var store: WalletStore
    @AppStorage("quota.planOrder") private var order = PlanOrder.saved.rawValue
    @State private var connecting = false
    @State private var editor: Subscription?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if store.deviceFailed {
                        Text("Codex sync failed. Check your connection or sign in again.").foregroundStyle(WalletColors.warning)
                    }
                    if store.codexFailed {
                        Text("Sync failed. Check the companion and sign-in status.").foregroundStyle(WalletColors.warning)
                    }
                    if store.plans.isEmpty {
                        ContentUnavailableView {
                            Label("Track a subscription", systemImage: "gauge.with.dots.needle.50percent")
                        } description: {
                            Text("ChatGPT · Claude · Gemini")
                        } actions: {
                            addButton.buttonStyle(.borderedProminent)
                        }
                    } else {
                        TimelineView(.everyMinute) { context in
                            VStack(spacing: 14) {
                                ForEach(Subscription.ordered(store.plans, by: PlanOrder(rawValue: order) ?? .saved, now: context.date)) { plan in
                                    PlanQuotaCard(plan: plan, now: context.date) { editor = plan }
                                }
                            }
                        }
                        if store.plans.contains(where: { $0.tracksBilling }) {
                            WalletCard {
                                DisclosureGroup("Monthly equivalent") {
                                    ForEach(AccountSpace.allCases, id: \.self) { group in
                                        let totals = Subscription.monthlyTotals(store.plans.filter { $0.group == group })
                                        ForEach(totals.keys.sorted(), id: \.self) { code in
                                            HStack {
                                                Text(AppLocalization.string(group.rawValue))
                                                Spacer()
                                                Text(totals[code, default: 0], format: .currency(code: code).presentation(.isoCode))
                                                    .monospacedDigit()
                                            }.padding(.top, 8)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }.padding(18).padding(.bottom, 36)
            }
            .background(WalletColors.background.ignoresSafeArea())
            .navigationTitle("Plans")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if store.plans.count > 1 {
                    Menu {
                        Picker("Sort plans", selection: $order) {
                            ForEach(PlanOrder.allCases, id: \.rawValue) { option in
                                Text(AppLocalization.string(option.rawValue)).tag(option.rawValue)
                            }
                        }
                    } label: { Label("Sort plans", systemImage: "arrow.up.arrow.down") }
                }
                if !store.plans.isEmpty { addButton }
            }
            .sheet(isPresented: $connecting) { CodexView() }
            .refreshable { await store.refreshCodex() }
            .planEditor($editor)
        }
    }

    private var addButton: some View {
        Menu {
            Button(AppLocalization.string((store.codexConnected || store.plans.contains { $0.onDevice == true }) ? "Manage Codex" : "Connect ChatGPT")) { connecting = true }
            Button("Manual quota") { editor = Subscription(billingEnabled: false) }
        } label: {
            Label("Add plan", systemImage: "plus")
        }
    }
}

private struct PlanQuotaCard: View {
    let plan: Subscription
    let now: Date
    @EnvironmentObject private var store: WalletStore
    let edit: () -> Void

    var body: some View {
        WalletCard {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    ProviderBadge(name: plan.name, size: 40)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(plan.name).font(.headline)
                        if plan.group != .other {
                            Label(AppLocalization.string(plan.group.rawValue),
                                  systemImage: plan.group == .work ? "briefcase.fill" : "person.fill")
                                .font(.caption.bold()).foregroundStyle(plan.group == .work ? WalletColors.blue : WalletColors.accent)
                        }
                    }
                    Spacer()
                    Button {
                        guard let index = store.plans.firstIndex(where: { $0.id == plan.id }) else { return }
                        store.plans[index].pinned = plan.pinned != true
                    } label: {
                        Image(systemName: plan.pinned == true ? "pin.fill" : "pin")
                            .frame(width: 44, height: 44)
                    }.accessibilityLabel(Text(AppLocalization.string(plan.pinned == true ? "Unpin" : "Pin")))
                    Button(action: edit) {
                        Image(systemName: plan.codexID == nil ? "pencil" : "arrow.triangle.2.circlepath").font(.headline)
                            .frame(width: 44, height: 44)
                            .background(WalletColors.panelLight, in: Circle())
                    }.accessibilityLabel(Text(plan.codexID == nil ? AppLocalization.string("Edit") : "Codex"))
                }
                if plan.readings.isEmpty {
                    Text("No quota recorded").font(.subheadline).foregroundStyle(WalletColors.muted)
                }
                ForEach(plan.readings) { item in
                    QuotaRow(automatic: plan.codexID != nil, title: item.title, window: item.window, reading: item.reading, now: now)
                }
                if plan.tracksBilling {
                    Divider()
                    ViewThatFits {
                        HStack { cost; Spacer(); renewal }
                        VStack(alignment: .leading) { cost; renewal }
                    }.font(.caption).foregroundStyle(WalletColors.muted)
                }
            }
        }
    }

    private var cost: some View {
        HStack(spacing: 4) {
            Text(plan.price, format: .currency(code: plan.currency).presentation(.isoCode))
            Text(AppLocalization.string(plan.annual ? "Annual" : "Monthly"))
        }
    }

    private var renewal: some View {
        HStack(spacing: 4) {
            Text(AppLocalization.string(plan.daysUntilRenewal(from: now) < 0 ? "Review renewal" : "Next renewal"))
            Text(plan.renewal, style: .date)
        }
    }
}

private struct QuotaRow: View {
    let automatic: Bool
    let title: String
    let window: QuotaWindow
    let reading: QuotaReading
    let now: Date

    var body: some View {
        let percent = reading.remaining(at: now)
        let tint = window.tint(remaining: percent)
        HStack(spacing: 16) {
            ZStack {
                Circle().stroke(tint.opacity(0.14), lineWidth: 6)
                Circle().trim(from: 0, to: CGFloat(percent ?? 0) / 100)
                    .stroke(tint, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(percent.map { String($0) + "%" } ?? "—")
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).padding(5)
            }.frame(width: 60, height: 60).foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(title).font(.headline)
                    Spacer(minLength: 0)
                    if percent != nil { Text("Remaining").font(.caption).foregroundStyle(tint) }
                }
                if percent == nil {
                    Text("Update reading").foregroundStyle(WalletColors.warning)
                } else if let countdown = reading.countdown(at: now) {
                    Text(AppLocalization.format("Resets in %@", countdown)).monospacedDigit()
                } else {
                    Text("No reset time")
                }
                if let reset = reading.reset {
                    Text(AppLocalization.format("Reset at %@", reset.formatted(.dateTime.month().day().hour().minute())))
                        .font(.caption).foregroundStyle(WalletColors.muted)
                }
                if let date = reading.updatedAt {
                    Text(AppLocalization.format(automatic ? "Synced · %@" : "Manual · %@", date.formatted(.dateTime.month().day().hour().minute())))
                        .font(.caption).foregroundStyle(WalletColors.muted)
                } else {
                    Text("Manual").font(.caption).foregroundStyle(WalletColors.muted)
                }
            }.font(.subheadline)
        }.accessibilityElement(children: .combine)
    }
}

private extension QuotaWindow {
    func tint(remaining: Int?) -> Color {
        guard let remaining else { return WalletColors.muted }
        if remaining <= 20 { return WalletColors.warning }
        return self == .weekly ? WalletColors.blue : WalletColors.accent
    }
}

struct HomePlanRow: View {
    let plan: Subscription
    let now: Date
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ProviderBadge(name: plan.name, size: 30)
                Text(plan.name).font(.headline)
                if plan.group != .other {
                    Text(AppLocalization.string(plan.group.rawValue))
                        .font(.caption.bold())
                        .foregroundStyle(plan.group == .work ? WalletColors.blue : WalletColors.accent)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(WalletColors.panelLight, in: Capsule())
                }
                Spacer(minLength: 0)
                if plan.pinned == true { Image(systemName: "pin.fill").foregroundStyle(WalletColors.accent) }
                Image(systemName: plan.codexID == nil ? "pencil" : "arrow.triangle.2.circlepath").foregroundStyle(WalletColors.muted)
            }
            if let updated = plan.codexUpdated {
                Text(AppLocalization.format("Synced · %@", updated.formatted(.dateTime.month().day().hour().minute())))
                    .font(.caption).foregroundStyle(now.timeIntervalSince(updated) > 900 ? WalletColors.warning : WalletColors.muted)
            }
            if plan.readings.isEmpty {
                if plan.tracksBilling {
                    LabeledContent("Next renewal") { Text(plan.renewal, style: .date) }
                } else { Text("No quota recorded").foregroundStyle(WalletColors.muted) }
            } else {
                let stack = typeSize.isAccessibilitySize || plan.readings.count > 2
                    ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 20))
                stack {
                    ForEach(plan.readings) { item in
                        meter(item.title, item.window, item.reading)
                    }
                }
            }
        }
    }

    private func meter(_ title: String, _ window: QuotaWindow, _ reading: QuotaReading) -> some View {
        let percent = reading.remaining(at: now)
        let tint = window.tint(remaining: percent)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Text(title).font(.caption.bold())
                Spacer(minLength: 0)
                if let percent {
                    Text(AppLocalization.format("%@%% left", String(percent)))
                        .lineLimit(1).minimumScaleFactor(0.84)
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(tint).monospacedDigit()
                }
            }
            if let percent {
                ProgressView(value: Double(percent), total: 100).tint(tint).accessibilityHidden(true)
                if let countdown = reading.countdown(at: now) {
                    Text(AppLocalization.format("Resets in %@", countdown))
                        .font(.caption.monospacedDigit()).foregroundStyle(WalletColors.muted)
                } else {
                    Text("No reset time").font(.caption).foregroundStyle(WalletColors.muted)
                }
            } else {
                Text("Update reading").font(.caption.bold()).foregroundStyle(WalletColors.warning)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
