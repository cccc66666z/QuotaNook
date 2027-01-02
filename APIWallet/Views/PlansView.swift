import SwiftUI

struct PlansView: View {
    @Environment(\.fx) private var fx
    @EnvironmentObject private var store: WalletStore
    @AppStorage("quota.planOrder") private var order = PlanOrder.saved.rawValue
    @State private var connecting = false
    @State private var scope: AccountSpace?
    private var spaces: [AccountSpace] {
        AccountSpace.allCases.filter { space in store.plans.contains { $0.group == space } }
    }

    private var filtered: [Subscription] {
        guard let scope, spaces.count > 1, spaces.contains(scope) else { return store.plans }
        return store.plans.filter { $0.group == scope }
    }

    @State private var editor: Subscription?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    PageTitle(title: "Plans") {
                        if store.plans.count > 1 { sortMenu }
                        if !store.plans.isEmpty { addButton }
                    }
                    if spaces.count > 1 {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 6) { filters }.fixedSize(horizontal: true, vertical: false)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 108), spacing: 6)], spacing: 6) {
                                filters
                            }
                        }
                    }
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
                            LazyVStack(spacing: 14) {
                                ForEach(Subscription.ordered(filtered, by: PlanOrder(rawValue: order) ?? .saved, now: context.date)) { plan in
                                    PlanQuotaCard(plan: plan, now: context.date) { editor = plan }
                                }
                            }
                        }
                        if filtered.contains(where: { $0.tracksBilling }) {
                            WalletCard {
                                DisclosureGroup("Monthly equivalent") {
                                    ForEach(AccountSpace.allCases, id: \.self) { group in
                                        let totals = Subscription.monthlyTotals(filtered.filter { $0.group == group })
                                        ForEach(fx.totals(totals), id: \.self) { amount in
                                            HStack {
                                                Text(AppLocalization.string(group.rawValue))
                                                Spacer()
                                                Text(amount)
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
            .toolbar(.hidden, for: .navigationBar)
            .onChange(of: spaces) { _, values in
                if let scope, values.count < 2 || !values.contains(scope) { self.scope = nil }
            }
            .sheet(isPresented: $connecting) { CodexView() }
            .refreshable { await store.refreshCodex() }
            .onAppear {
                let args = ProcessInfo.processInfo.arguments
                if args.contains("google") { editor = Subscription(name: "Google AI Pro", billingEnabled: false) }
                if args.contains("claude") { editor = Subscription(name: "Claude Max 5x", billingEnabled: false) }
            }
            .planEditor($editor)
        }
    }

    @ViewBuilder private var filters: some View {
        chip(nil)
        ForEach(spaces, id: \.self) { space in chip(space) }
    }

    private func chip(_ value: AccountSpace?) -> some View {
        let active = value == scope
        return Button { scope = value } label: {
            Text(AppLocalization.string(value?.rawValue ?? "All plans"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(active ? WalletColors.background : WalletColors.muted)
                .padding(.horizontal, 11).frame(minHeight: 44)
                .background(active ? WalletColors.primaryText : WalletColors.panel, in: Capsule())
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort plans", selection: $order) {
                ForEach(PlanOrder.allCases, id: \.rawValue) { option in
                    Text(AppLocalization.string(option.rawValue)).tag(option.rawValue)
                }
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down").frame(width: 44, height: 44)
                .background(WalletColors.panel, in: Circle())
        }.accessibilityLabel("Sort plans")
    }

    private var addButton: some View {
        Menu {
            Button(AppLocalization.string((store.codexConnected || store.plans.contains { $0.onDevice == true }) ? "Manage Codex" : "Connect ChatGPT")) { connecting = true }
            MembershipMenu { editor = Subscription(name: $0, billingEnabled: false) }
        } label: {
            if store.plans.isEmpty { Label("Add plan", systemImage: "plus") }
            else { AddGlyph().accessibilityLabel("Add plan") }
        }
    }
}

private struct PlanQuotaCard: View {
    @Environment(\.fx) private var fx
    let plan: Subscription
    let now: Date
    @EnvironmentObject private var store: WalletStore
    @Environment(\.dynamicTypeSize) private var typeSize
    let edit: () -> Void

    var body: some View {
        WalletCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 7) {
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
                        Image(systemName: plan.codexID == nil ? "pencil" : "person.crop.circle").font(.headline)
                            .frame(width: 44, height: 44)
                            .background(WalletColors.panelLight, in: Circle())
                    }.accessibilityLabel(Text(plan.codexID == nil ? AppLocalization.string("Edit") : "Codex"))
                }
                if plan.readings.isEmpty {
                    Text("No quota recorded").font(.subheadline).foregroundStyle(WalletColors.muted)
                }
                if !plan.readings.isEmpty {
                    let count = typeSize.isAccessibilitySize || plan.readings.count == 1 ? 1 : 2
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: count), spacing: 10) {
                        ForEach(plan.readings) { item in
                            QuotaRow(automatic: plan.codexID != nil, title: item.title,
                                     window: item.window, reading: item.reading, now: now)
                        }
                    }
                }
                if let updated = plan.codexUpdated {
                    Label(AppLocalization.format("Synced · %@", updated.formatted(.dateTime.month().day().hour().minute())),
                          systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption).foregroundStyle(now.timeIntervalSince(updated) > 900 ? WalletColors.warning : WalletColors.muted)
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
            Text(fx.money(plan.price, plan.currency))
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
        VStack(spacing: 8) {
            Text(title).font(.subheadline.bold())
            ZStack {
                Circle().stroke(tint.opacity(0.14), lineWidth: 7)
                Circle().trim(from: 0, to: CGFloat(percent ?? 0) / 100)
                    .stroke(tint, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 1) {
                    Text(percent.map { String($0) + "%" } ?? "—")
                        .font(.system(.title3, design: .rounded, weight: .bold)).monospacedDigit()
                    if percent != nil { Text("Remaining").font(.caption2) }
                }.lineLimit(1).minimumScaleFactor(0.55).padding(7)
            }.frame(width: 74, height: 74).foregroundStyle(tint).padding(.vertical, 5)
            if percent == nil {
                Text("Update reading").foregroundStyle(WalletColors.warning)
            } else if let countdown = reading.countdown(at: now) {
                Text(AppLocalization.format("Resets in %@", countdown)).monospacedDigit().bold()
            } else {
                Text("No reset time")
            }
            if let reset = reading.reset {
                Text(reset.formatted(.dateTime.month().day().hour().minute())).foregroundStyle(WalletColors.muted)
            }
            if !automatic {
                if let date = reading.updatedAt {
                    let stamp = Calendar.current.isDate(date, inSameDayAs: now)
                        ? date.formatted(.dateTime.hour().minute())
                        : date.formatted(.dateTime.month().day().hour().minute())
                    Text(AppLocalization.format("Manual · %@", stamp))
                        .accessibilityLabel(date.formatted()).foregroundStyle(WalletColors.muted)
                } else { Text("Manual").foregroundStyle(WalletColors.muted) }
            }
        }.font(.caption).multilineTextAlignment(.center).padding(.vertical, 12).padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .background(tint.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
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
                Image(systemName: plan.codexID == nil ? "pencil" : "person.crop.circle").foregroundStyle(WalletColors.muted)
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
