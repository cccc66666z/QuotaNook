import Foundation

// Codex device protocol, see openai/codex, codex-rs/login/src/device_code_auth.rs.
// These are fixed origins. A companion cannot provide a URL, device grant or token here.
struct CodexDevice {
    static let client = "app_EMoamEEZ73f0CkXaXp7hrann"
    static let auth = URL(string: "https://auth.openai.com")!
    static let usage = URL(string: "https://chatgpt.com/backend-api/wham/usage")!
    let session: URLSession

    init(session: URLSession = APIKeyRequestSession.shared) { self.session = session }

    struct Challenge {
        let code: String
        let handle: String
        let interval: Int
        let deadline: Date
    }

    struct Credentials: Codable, Identifiable {
        var id: UUID
        let account: String
        let subject: String
        let space: String
        let access: String
        let refresh: String

        static let key = "quotanook.codex.device.v1"
        static func all() throws -> [Self] {
            guard let json = try KeychainStore.read(for: key) else { return [] }
            return try JSONDecoder().decode([Self].self, from: Data(json.utf8))
        }

        static func save(_ profiles: [Self]) throws {
            if profiles.isEmpty { try KeychainStore.delete(for: key); return }
            try KeychainStore.save(String(decoding: try JSONEncoder().encode(profiles), as: UTF8.self), for: key)
        }
    }

    private func send(_ request: URLRequest) async throws -> (Int, Data) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, data.count <= 524288 else { throw CodexError.invalid }
        return (http.statusCode, data)
    }

    private func post(_ path: String, _ fields: [String: String], form: Bool = false) async throws -> (Int, Data) {
        var request = URLRequest(url: Self.auth.appendingPathComponent(path), timeoutInterval: 25)
        request.httpMethod = "POST"
        request.setValue("QuotaNook/1.5 (iOS)", forHTTPHeaderField: "User-Agent")
        if form {
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
            let body = fields.map { key, value in
                key + "=" + (value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
            }.joined(separator: "&")
            request.httpBody = Data(body.utf8)
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        } else {
            request.httpBody = try JSONEncoder().encode(fields)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return try await send(request)
    }

    func start() async throws -> Challenge {
        let (status, data) = try await post("api/accounts/deviceauth/usercode", ["client_id": Self.client])
        guard status == 200, let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let handle = json["device_auth_id"] as? String, !handle.isEmpty,
              let code = (json["user_code"] ?? json["usercode"]) as? String, !code.isEmpty else {
            throw CodexError.unavailable
        }
        let interval = json["interval"] as? Int ?? Int(json["interval"] as? String ?? "") ?? 5
        return Challenge(code: code, handle: handle, interval: max(3, min(900, interval)),
                         deadline: Date().addingTimeInterval(900))
    }

    func authorize(_ challenge: Challenge, space: String) async throws -> Credentials {
        while Date() < challenge.deadline {
            try await Task.sleep(for: .seconds(challenge.interval))
            guard Date() < challenge.deadline else { break }
            let (status, data) = try await post("api/accounts/deviceauth/token",
                                               ["device_auth_id": challenge.handle, "user_code": challenge.code])
            if [403, 404].contains(status) { continue }
            guard status == 200, let reply = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let code = reply["authorization_code"] as? String, let verifier = reply["code_verifier"] as? String
            else { throw CodexError.unavailable }
            try Task.checkCancellation()
            return try await tokens(["grant_type": "authorization_code", "code": code, "code_verifier": verifier,
                                     "redirect_uri": "https://auth.openai.com/deviceauth/callback"],
                                    space: space, previous: nil)
        }
        throw CodexError.unavailable
    }

    private func tokens(_ fields: [String: String], space: String, previous: Credentials?) async throws -> Credentials {
        var params = fields
        params["client_id"] = Self.client
        let (status, data) = try await post("oauth/token", params, form: previous == nil)
        guard status == 200, let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = json["access_token"] as? String, !access.isEmpty,
              let refresh = json["refresh_token"] as? String ?? previous?.refresh, !refresh.isEmpty
        else { throw CodexError.unavailable }
        // Routing hints only. The service authenticates the access token on every usage request.
        let claims = [json["id_token"] as? String, access].compactMap { token -> [String: Any]? in
            guard let parts = token?.split(separator: "."), parts.count == 3 else { return nil }
            var body = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            while body.count % 4 != 0 { body.append("=") }
            guard let decoded = Data(base64Encoded: body) else { return nil }
            return try? JSONSerialization.jsonObject(with: decoded) as? [String: Any]
        }
        let hints = claims.compactMap { $0["https://api.openai.com/auth"] as? [String: Any] } + claims
        let accounts = Set(hints.compactMap { $0["chatgpt_account_id"] as? String })
        let subjects = Set(hints.compactMap { $0["chatgpt_user_id"] as? String })
        guard accounts.count <= 1, subjects.count <= 1,
              let account = accounts.first ?? previous?.account, !account.isEmpty,
              account.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_".contains($0)) }),
              let subject = subjects.first ?? previous?.subject ?? claims.first?["sub"] as? String, !subject.isEmpty,
              previous == nil || (previous?.account == account && previous?.subject == subject)
        else { throw CodexError.invalid }
        return Credentials(id: previous?.id ?? UUID(), account: account, subject: subject,
                           space: space, access: access, refresh: refresh)
    }

    func revoke(_ credentials: Credentials) async throws {
        let (status, _) = try await post("oauth/revoke", ["client_id": Self.client, "token": credentials.refresh,
                                                        "token_type_hint": "refresh_token"])
        guard (200..<300).contains(status) else { throw CodexError.unavailable }
    }

    func read(_ credentials: Credentials, rotated: ((Credentials) throws -> Void)? = nil) async throws -> CodexSnapshot {
        var request = URLRequest(url: Self.usage, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.setValue("Bearer " + credentials.access, forHTTPHeaderField: "Authorization")
        request.setValue(credentials.account, forHTTPHeaderField: "ChatGPT-Account-Id")
        request.setValue("QuotaNook/1.5 (iOS)", forHTTPHeaderField: "User-Agent")
        request.setValue("quotanook", forHTTPHeaderField: "originator")
        let (status, data) = try await send(request)
        if status == 401, let rotated {
            let next = try await tokens(["grant_type": "refresh_token", "refresh_token": credentials.refresh],
                                        space: credentials.space, previous: credentials)
            try rotated(next)
            return try await read(next)
        }
        guard status == 200 else { throw CodexError.unavailable }
        return try Self.decodeUsage(data, credentials: credentials)
    }

    static func decodeUsage(_ data: Data, credentials: Credentials) throws -> CodexSnapshot {
        struct Limit: Decodable {
            struct Period: Decodable {
                let usedPercent: Int
                let limitWindowSeconds: Int?
                let resetAt: Double?
            }
            let primaryWindow: Period?
            let secondaryWindow: Period?
        }
        struct Usage: Decodable {
            struct Extra: Decodable {
                let limitName: String?
                let meteredFeature: String?
                let rateLimit: Limit?
            }
            let accountId: String?
            let planType: String
            let rateLimit: Limit?
            let additionalRateLimits: [Extra]?
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let usage = try decoder.decode(Usage.self, from: data)
        guard usage.accountId == nil || usage.accountId == credentials.account else { throw CodexError.invalid }
        var windows: [CodexSnapshot.Window] = []
        func append(_ limit: Limit?, bucket: String) {
            for (label, period) in [("primary", limit?.primaryWindow), ("secondary", limit?.secondaryWindow)] {
                guard let period else { continue }
                let mins = period.limitWindowSeconds.flatMap { $0.isMultiple(of: 60) ? $0 / 60 : nil }
                windows.append(.init(bucket: bucket, slot: label, minutes: mins, used: period.usedPercent, reset: period.resetAt))
            }
        }
        append(usage.rateLimit, bucket: "codex")
        for extra in usage.additionalRateLimits ?? [] {
            append(extra.rateLimit, bucket: extra.limitName ?? extra.meteredFeature ?? "Model")
        }
        guard usage.rateLimit != nil || !windows.isEmpty else { throw CodexError.unavailable }
        return CodexSnapshot(space: credentials.space, workspace: String(credentials.account.suffix(6)),
                             plan: usage.planType, timestamp: Date().timeIntervalSince1970, windows: windows)
    }
}

extension WalletStore {
    func refreshDevice() async {
        guard !deviceBusy else { return }
        deviceBusy = true
        defer { deviceBusy = false }
        do {
            var profiles = try CodexDevice.Credentials.all()
            let client = CodexDevice()
            var failed = false
            for index in profiles.indices {
                let credentials = profiles[index]
                do {
                    let snapshot = try await client.read(credentials) { next in
                        profiles[index] = next
                        try CodexDevice.Credentials.save(profiles)
                    }
                    let old = plans.first { $0.onDevice == true && $0.codexID == credentials.id }
                    var item = try snapshot.subscription(id: credentials.id, previous: old, now: Date())
                    item.onDevice = true
                    updateDevicePlan(item)
                } catch { failed = true }
            }
            deviceFailed = failed || plans.contains { plan in
                plan.onDevice == true && !profiles.contains { $0.id == plan.codexID }
            }
        } catch { deviceFailed = true }
    }

    func addDevice(_ credentials: CodexDevice.Credentials) async throws {
        guard !deviceBusy else { throw CodexError.unavailable }
        deviceBusy = true
        defer { deviceBusy = false }
        let client = CodexDevice()
        var profiles = try CodexDevice.Credentials.all()
        var incoming = credentials
        let match = profiles.firstIndex { $0.account == credentials.account && $0.subject == credentials.subject }
        if let match { incoming.id = profiles[match].id }
        do {
            let snapshot = try await client.read(incoming)
            let previous = plans.first { $0.onDevice == true && $0.codexID == incoming.id }
            var item = try snapshot.subscription(id: incoming.id, previous: previous, now: Date())
            item.onDevice = true
            if let match { profiles[match] = incoming } else { profiles.append(incoming) }
            try CodexDevice.Credentials.save(profiles)
            updateDevicePlan(item)
            deviceFailed = false
        } catch {
            try? await client.revoke(incoming)
            throw error
        }
    }

    private func updateDevicePlan(_ item: Subscription) {
        if let index = plans.firstIndex(where: { $0.onDevice == true && $0.codexID == item.codexID }) {
            var updated = item
            updated.pinned = plans[index].pinned
            plans[index] = updated
        } else { plans.append(item) }
    }

    func removeDevice(_ id: UUID) async throws -> Bool {
        guard !deviceBusy else { throw CodexError.unavailable }
        deviceBusy = true
        defer { deviceBusy = false }
        let profiles = try CodexDevice.Credentials.all()
        let old = profiles.first { $0.id == id }
        try CodexDevice.Credentials.save(profiles.filter { $0.id != id })
        plans.removeAll { $0.onDevice == true && $0.codexID == id }
        if !plans.contains(where: { $0.onDevice == true }) { deviceFailed = false }
        guard let old else { return false }
        do { try await CodexDevice().revoke(old); return true }
        catch { return false }
    }
}
