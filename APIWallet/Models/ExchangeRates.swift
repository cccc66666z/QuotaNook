import SwiftUI

struct ExchangeRates: Equatable {
    struct Rate: Decodable {
        let base: String
        let quote: String
        let rate: Decimal
        let date: String
    }
    static let endpoint = URL(string: "https://api.frankfurter.dev/v2/rates?base=USD")!
    static let native = ExchangeRates()
    private(set) var target = ""
    private(set) var rates: [String: Decimal] = [:]
    private(set) var date = ""

    init() {}

    init(data: Data, target: String) throws {
        let quotes = try JSONDecoder().decode([Rate].self, from: data)
        var dates = [String: String]()
        rates["USD"] = 1
        for row in quotes where row.base == "USD" && row.quote != "USD" && row.rate > 0 {
            guard row.date > dates[row.quote, default: ""] else { continue }
            rates[row.quote] = row.rate
            dates[row.quote] = row.date
        }
        guard rates.count > 1, rates[target] != nil else { throw URLError(.cannotParseResponse) }
        self.target = target
        date = dates[target] ?? dates["CNY"] ?? ""
    }

    func converted(_ amount: Decimal, from code: String) -> Decimal? {
        guard let source = rates[code.uppercased()], let destination = rates[target] else { return nil }
        if code.uppercased() == target { return amount }
        let value = amount * destination / source
        return value.isNaN ? nil : value
    }

    func money(_ amount: Decimal, _ code: String) -> String {
        if code.uppercased() != target, let value = converted(amount, from: code) {
            return "≈ " + value.formatted(.currency(code: target).presentation(.isoCode))
        }
        return amount.formatted(.currency(code: code.uppercased()).presentation(.isoCode))
    }

    func totals(_ amounts: [String: Decimal]) -> [String] {
        guard !amounts.isEmpty else { return [] }
        let values = amounts.compactMap { converted($0.value, from: $0.key) }
        if values.count == amounts.count {
            let prefix = amounts.keys.contains { $0 != target } ? "≈ " : ""
            return [prefix + values.reduce(Decimal.zero, +).formatted(.currency(code: target).presentation(.isoCode))]
        }
        return amounts.keys.sorted().map { code in
            amounts[code, default: 0].formatted(.currency(code: code).presentation(.isoCode))
        }
    }

    func balance(_ account: ProviderAccount) -> String {
        guard let primary = account.primaryBalance else { return AppLocalization.string("Not synced") }
        let active = account.balanceInfos.filter { $0.totalBalance != 0 }
        guard active.count > 1 else { return money(Decimal(primary.totalBalance), primary.currency) }
        var amounts = [String: Decimal]()
        for item in active { amounts[item.currency.uppercased(), default: 0] += Decimal(item.totalBalance) }
        let lines = totals(amounts)
        return lines.count == 1 ? lines[0] : primary.formattedTotal
    }

    func fireworks(_ metrics: FireworksUsageMetrics) -> String {
        guard !target.isEmpty else { return metrics.formattedTotalsByCurrency }
        var amounts = [String: Decimal]()
        for day in metrics.dailyCosts { amounts[day.currencyCode, default: 0] += day.amount }
        return totals(amounts).joined(separator: " · ")
    }
}

private struct RateKey: EnvironmentKey {
    static let defaultValue = ExchangeRates.native
}

extension EnvironmentValues {
    var fx: ExchangeRates {
        get { self[RateKey.self] }
        set { self[RateKey.self] = newValue }
    }
}

struct ExchangeHost: ViewModifier {
    @Environment(\.scenePhase) private var phase
    @AppStorage("currency.target") private var target = ""
    @AppStorage("currency.reload") private var reload = 0
    @State private var fx = ExchangeRates.native

    func body(content: Content) -> some View {
        content.environment(\.fx, fx.target == target ? fx : .native)
            .task(id: target + String(reload) + (phase == .active ? "+" : "-")) {
                guard !target.isEmpty else { fx = .native; return }
                guard phase == .active else { return }
                let selected = target
                do {
                    let (data, response) = try await APIKeyRequestSession.shared.data(from: ExchangeRates.endpoint)
                    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                    let result = try ExchangeRates(data: data, target: selected)
                    if !Task.isCancelled && selected == target { fx = result }
                } catch {
                    if !Task.isCancelled && selected == target { fx = .native }
                }
            }
    }
}

struct CurrencySettings: View {
    @Environment(\.fx) private var fx
    @AppStorage("currency.target") private var target = ""
    @AppStorage("currency.reload") private var reload = 0
    @State private var search = ""
    private let codes = Locale.commonISOCurrencyCodes.sorted()

    var body: some View {
        Section {
            NavigationLink {
                List {
                    Button { target = "" } label: { row("", AppLocalization.string("Provider currency")) }
                    ForEach(codes.filter { code in
                        search.isEmpty || code.localizedStandardContains(search) || name(code).localizedStandardContains(search)
                    }, id: \.self) { code in
                        Button { target = code } label: { row(code, code + " · " + name(code)) }
                    }
                }
                .navigationTitle("Display currency")
                .searchable(text: $search, prompt: "Currency name or code")
            } label: {
                LabeledContent("Display currency", value: target.isEmpty ? AppLocalization.string("Provider currency") : target)
            }
            if !target.isEmpty {
                Button { reload += 1 } label: {
                    HStack {
                        Image(systemName: "arrow.clockwise")
                        Text("Frankfurter")
                        Spacer()
                        Text(fx.target == target ? fx.date : AppLocalization.string("Using original amounts"))
                            .font(.caption).foregroundStyle(WalletColors.muted)
                    }
                }
            }
        } footer: {
            Text("Optional daily rates. Only rates are downloaded. Estimates use ≈. History and alerts keep original units.")
        }.listRowBackground(WalletColors.panel)
    }

    private func name(_ code: String) -> String { Locale.current.localizedString(forCurrencyCode: code) ?? code }

    private func row(_ code: String, _ title: String) -> some View {
        HStack {
            Text(title).foregroundStyle(WalletColors.primaryText)
            Spacer()
            if target == code { Image(systemName: "checkmark") }
        }
    }
}
