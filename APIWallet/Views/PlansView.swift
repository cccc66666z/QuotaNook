import SwiftUI

struct PlansView: View {
    @EnvironmentObject private var store: WalletStore
    @State private var editor: Subscription?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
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
                                ForEach(store.plans) { plan in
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
                }.padding(18)
            }
            .background(WalletColors.background.ignoresSafeArea())
            .navigationTitle("Plans")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !store.plans.isEmpty { addButton }
            }
            .sheet(item: $editor) { plan in
                PlanEditor(plan: plan, existing: store.plans.contains { $0.id == plan.id }) { updated in
                    if let index = store.plans.firstIndex(where: { $0.id == plan.id }) {
                        if let updated { store.plans[index] = updated }
                        else { store.plans.remove(at: index) }
                    } else if let updated { store.plans.append(updated) }
                }
            }
        }
    }

    private var addButton: some View {
        Button { editor = Subscription(billingEnabled: false) } label: {
            Label("Add plan", systemImage: "plus")
        }
    }
}

private struct PlanQuotaCard: View {
    let plan: Subscription
    let now: Date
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
                    Button(action: edit) {
                        Image(systemName: "pencil").font(.headline)
                            .frame(width: 40, height: 40)
                            .background(WalletColors.panelLight, in: Circle())
                    }.accessibilityLabel("Edit")
                }
                if plan.readings.isEmpty {
                    Text("No quota recorded").font(.subheadline).foregroundStyle(WalletColors.muted)
                }
                ForEach(plan.readings, id: \.window) { item in
                    QuotaRow(window: item.window, reading: item.reading, now: now)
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

struct QuotaRow: View {
    let window: QuotaWindow
    let reading: QuotaReading
    let now: Date

    var body: some View {
        let percent = reading.remaining(at: now)
        let tint = (percent ?? 100) <= 20 ? WalletColors.warning :
            (window == .weekly ? WalletColors.blue : WalletColors.accent)
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label(AppLocalization.string(window.rawValue),
                      systemImage: window == .weekly ? "calendar" : "clock")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if let percent {
                    Text(AppLocalization.format("Remaining: %@%%", String(percent)))
                        .font(.system(.headline, design: .rounded)).monospacedDigit().foregroundStyle(tint)
                } else {
                    Text("Update reading").font(.subheadline).foregroundStyle(WalletColors.warning)
                }
            }
            if let percent {
                ProgressView(value: Double(percent), total: 100).tint(tint)
                if let countdown = reading.countdown(at: now), let reset = reading.reset {
                    ViewThatFits {
                        HStack {
                            Text(AppLocalization.format("Resets in %@", countdown))
                            Spacer()
                            Text(reset.formatted(.dateTime.month().day().hour().minute()))
                        }
                        VStack(alignment: .leading) {
                            Text(AppLocalization.format("Resets in %@", countdown))
                            Text(reset.formatted(.dateTime.month().day().hour().minute()))
                        }
                    }.font(.caption.monospacedDigit()).foregroundStyle(WalletColors.muted)
                } else {
                    Text("No reset time").font(.caption).foregroundStyle(WalletColors.muted)
                }
            } else if let reset = reading.reset {
                Text(AppLocalization.format("Reset at %@", reset.formatted(.dateTime.month().day().hour().minute())))
                    .font(.caption).foregroundStyle(WalletColors.muted)
            }
        }.accessibilityElement(children: .combine)
    }
}
