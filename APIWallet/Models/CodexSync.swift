import Foundation

struct CodexSnapshot: Decodable {
    struct Window: Decodable {
        let bucket: String
        let slot: String
        let minutes: Int?
        let used: Int
        let reset: Double?
    }

    let space: String
    let workspace: String?
    let plan: String
    let timestamp: Double
    let windows: [Window]

    func subscription(id: UUID, previous: Subscription?, now: Date) throws -> Subscription {
        let personal = ["free", "go", "plus", "pro", "prolite", "promax"]
        let work = ["team", "business", "ent26", "enterprise", "edu", "edu_plus", "edu_pro",
                    "sci", "sci_plus", "enterprise_cbp_automation", "enterprise_cbp_usage_based",
                    "self_serve_business_prolite", "self_serve_business_usage_based"]
        let group: AccountSpace
        if space == "personal", personal.contains(plan) { group = .personal }
        else if space == "work", work.contains(plan) { group = .work }
        else { throw CodexError.invalid }

        let date = Date(timeIntervalSince1970: timestamp)
        guard abs(date.timeIntervalSince(now)) <= 300, windows.count <= 100,
              previous == nil || (previous?.codexID == id && previous?.space == group),
              date >= (previous?.codexUpdated ?? .distantPast) else { throw CodexError.invalid }
        let tier = plan.replacingOccurrences(of: "_", with: " ").capitalized
        let label = workspace.flatMap { $0.isEmpty ? nil : " · " + String($0.prefix(64)) } ?? ""
        var value = Subscription(name: "Codex " + tier + label, space: group, billingEnabled: false)
        value.id = previous?.id ?? id
        value.pinned = previous?.pinned
        value.codexID = id
        value.codexUpdated = date
        var extras: [NamedQuota] = []
        for window in windows {
            guard (0...100).contains(window.used), (window.minutes ?? 1) > 0,
                  (window.reset ?? 1) > 0, (window.reset ?? 1) < 253402300800 else { throw CodexError.invalid }
            let reading = QuotaReading(percent: 100 - window.used,
                                       reset: window.reset.map { Date(timeIntervalSince1970: $0) }, updatedAt: date)
            if window.bucket == "codex", window.minutes == 300, value.fiveHour == nil {
                value.fiveHour = reading
            } else if window.bucket == "codex", window.minutes == 10080, value.weekly == nil {
                value.weekly = reading
            } else {
                let duration = window.minutes.map { AppLocalization.format("%@ min", String($0)) } ?? window.slot
                extras.append(NamedQuota(name: window.bucket + " · " + duration, reading: reading))
            }
        }
        value.additional = extras
        return value
    }
}

enum CodexError: Error { case invalid, unavailable }

struct CodexBridge: Codable, Equatable {
    struct Profiles: Decodable { let ids: [UUID] }
    struct Login: Decodable { let id: UUID; let code: String }
    struct Status: Decodable { let state: String }
    struct Empty: Decodable {}

    static let key = "quotanook.codex.bridge.v1"
    let origin: URL
    private let secret: String

    init(address: String, key: String) throws {
        guard let url = URL(string: address), url.scheme == "https", url.host?.isEmpty == false,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.path.isEmpty || url.path == "/", key.count >= 40,
              key.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
        else { throw CodexError.invalid }
        origin = url
        secret = key
    }

    static func saved() throws -> Self? {
        guard let json = try KeychainStore.read(for: key) else { return nil }
        return try JSONDecoder().decode(Self.self, from: Data(json.utf8))
    }

    func save() throws {
        try KeychainStore.save(String(decoding: try JSONEncoder().encode(self), as: UTF8.self), for: Self.key)
    }

    func call<T: Decodable>(_ path: String, _ body: [String: String] = [:]) async throws -> T {
        var request = URLRequest(url: origin.appendingPathComponent(path), timeoutInterval: 85)
        request.httpMethod = "POST"
        request.setValue("Bearer " + secret, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await APIKeyRequestSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 262144 else {
            throw CodexError.unavailable
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

extension WalletStore {
    func refreshCodex() async {
        async let local: Void = refreshDevice()
        await refreshBridge()
        await local
    }

    func refreshBridge() async {
        guard !codexBusy else { return }
        codexBusy = true
        defer { codexBusy = false }
        do {
            guard let bridge = try CodexBridge.saved() else { return }
            codexConnected = true
            let list: CodexBridge.Profiles = try await bridge.call("profiles")
            var failed = false
            for id in list.ids {
                do {
                    let snapshot: CodexSnapshot = try await bridge.call("read", ["id": id.uuidString])
                    guard try CodexBridge.saved() == bridge else { return }
                    guard !plans.contains(where: { $0.onDevice == true && $0.codexID == id }) else { throw CodexError.invalid }
                    let index = plans.firstIndex { $0.codexID == id }
                    let item = try snapshot.subscription(id: id, previous: index.map { plans[$0] }, now: Date())
                    if let index { plans[index] = item } else { plans.append(item) }
                } catch { failed = true }
            }
            guard try CodexBridge.saved() == bridge else { return }
            plans.removeAll { $0.onDevice != true && ($0.codexID.map { !list.ids.contains($0) } ?? false) }
            unreadCodexIDs = list.ids.filter { id in !plans.contains { $0.codexID == id } }
            codexFailed = failed
        } catch { codexFailed = true }
    }
}
