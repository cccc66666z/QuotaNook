import SwiftUI
import UniformTypeIdentifiers

struct PlanFamily: Identifiable {
    let id: String
    let tiers: [String]
    let limits: [String]

    static let catalog: [Self] = [
        .init(id: "ChatGPT", tiers: ["ChatGPT Plus", "ChatGPT Pro", "ChatGPT Business", "ChatGPT Enterprise"], limits: []),
        .init(id: "Claude", tiers: ["Claude Pro", "Claude Max 5x", "Claude Max 20x", "Claude Team", "Claude Enterprise"], limits: ["Sonnet", "Opus"]),
        .init(id: "Google", tiers: ["Google AI Plus", "Google AI Pro", "Google AI Ultra", "Gemini CLI"], limits: ["Gemini Pro", "Gemini Flash", "Deep Research", "Veo"]),
        .init(id: "Cursor", tiers: ["Cursor Pro", "Cursor Pro+", "Cursor Ultra", "Cursor Teams"], limits: ["Auto", "Composer", "API"]),
        .init(id: "GitHub Copilot", tiers: ["GitHub Copilot Pro", "GitHub Copilot Pro+", "GitHub Copilot Business"], limits: ["Premium requests", "AI credits"]),
        .init(id: "Perplexity", tiers: ["Perplexity Pro", "Perplexity Max"], limits: ["Pro Search", "Research"]),
        .init(id: "Grok", tiers: ["SuperGrok", "SuperGrok Heavy", "X Premium+"], limits: ["Grok", "DeepSearch", "Imagine"])
    ]

    static func match(_ name: String) -> Self? {
        catalog.first { family in
            family.tiers.contains(name) || name.localizedCaseInsensitiveContains(family.id) ||
                (family.id == "Google" && name.localizedCaseInsensitiveContains("gemini"))
        }
    }
}

struct MembershipMenu: View {
    let select: (String) -> Void
    var body: some View {
        Menu {
            ForEach(PlanFamily.catalog) { family in
                Menu(family.id) {
                    ForEach(family.tiers, id: \.self) { tier in
                        Button(tier) { select(tier) }
                    }
                }
            }
            Button("Custom plan") { select("") }
        } label: { Label("Add subscription", systemImage: "square.grid.2x2") }
    }
}

struct UsageImport {
    struct Claude: Decodable {
        struct Limit: Decodable {
            let used_percentage: Double
            let resets_at: Double?
        }
        let five_hour: Limit?
        let seven_day: Limit?
        let spend_limit: Limit?
    }
    struct Google: Decodable {
        struct Bucket: Decodable {
            let modelId: String?
            let remainingFraction: Double?
            let resetTime: String?
        }
        let buckets: [Bucket]
    }
    enum Failure: Error { case invalid }
    var short: QuotaReading?
    var weekly: QuotaReading?
    var models: [NamedQuota] = []

    init(data: Data, claude: Bool, now: Date) throws {
        let decoder = JSONDecoder()
        if claude {
            struct Envelope: Decodable { let rate_limits: Claude }
            let value: Claude
            if let wrapper = try? decoder.decode(Envelope.self, from: data) { value = wrapper.rate_limits }
            else { value = try decoder.decode(Claude.self, from: data) }
            func convert(_ period: Claude.Limit) throws -> QuotaReading {
                guard (0...100).contains(period.used_percentage) else { throw Failure.invalid }
                let reset = period.resets_at.map { Date(timeIntervalSince1970: $0) }
                if let reset, reset <= now || reset.timeIntervalSince1970 >= 253402300800 { throw Failure.invalid }
                return QuotaReading(percent: Int((100 - period.used_percentage).rounded()), reset: reset, updatedAt: now)
            }
            short = try value.five_hour.map(convert)
            weekly = try value.seven_day.map(convert)
            if let limit = value.spend_limit {
                models.append(NamedQuota(name: "Claude · Spend", reading: try convert(limit)))
            }
        } else {
            let result = try decoder.decode(Google.self, from: data)
            let standard = ISO8601DateFormatter()
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            for bucket in result.buckets {
                guard let name = bucket.modelId?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
                      let fraction = bucket.remainingFraction else { continue }
                guard (0...1).contains(fraction), !models.contains(where: { $0.name == name }) else { throw Failure.invalid }
                var reset: Date?
                if let raw = bucket.resetTime {
                    guard let date = standard.date(from: raw) ?? fractional.date(from: raw), date > now else { throw Failure.invalid }
                    reset = date
                }
                models.append(NamedQuota(name: name, reading: QuotaReading(percent: Int((fraction * 100).rounded()),
                                                                           reset: reset, updatedAt: now)))
            }
        }
        guard short != nil || weekly != nil || !models.isEmpty else { throw Failure.invalid }
    }
}

struct ImportUsageButton: View {
    let claude: Bool
    let apply: (UsageImport) -> Void
    @State private var choosing = false
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { choosing = true } label: {
                Label(AppLocalization.string(claude ? "Claude Code · rate_limits" : "Gemini CLI · buckets"), systemImage: "square.and.arrow.down")
            }.buttonStyle(.borderless)
            Text("Import a local usage JSON file. Review changes before saving. Never select credential files.")
                .font(.caption).foregroundStyle(WalletColors.muted)
        }.fileImporter(isPresented: $choosing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let granted = url.startAccessingSecurityScopedResource()
                defer { if granted { url.stopAccessingSecurityScopedResource() } }
                let data = try Data(contentsOf: url)
                apply(try UsageImport(data: data, claude: claude, now: Date()))
            } catch { failed = true }
        }.alert("Cannot import quota", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: { Text("Check the JSON format, percentages, duplicate models and expired reset times.") }
    }
}
