import Foundation

enum LoginStage: String, Error {
    case code = "Request device code"
    case browser = "Open browser"
    case poll = "Confirm authorization"
    case expired = "Device code expired. Start again."
    case exchange = "Exchange authorization"
    case identity = "Verify account identity"
    case limits = "Read Codex limits"
    case format = "Decode quota response"
    case workspace = "Verify workspace and plan"
    case storage = "Access iOS Keychain"
}

struct LoginIssue: Error {
    let stage: LoginStage
    let status: Int?
    let network: Int?

    init(_ stage: LoginStage, status: Int? = nil, network: Int? = nil) {
        self.stage = stage
        self.status = status
        self.network = network
    }

    var display: String {
        let title = AppLocalization.string(stage.rawValue)
        if let status { return title + " · HTTP " + String(status) }
        if let network { return title + " · URL " + String(network) }
        return title
    }

    static func retryPolling(_ code: URLError.Code) -> Bool {
        [.networkConnectionLost, .notConnectedToInternet, .timedOut, .cannotFindHost,
         .cannotConnectToHost, .dnsLookupFailed].contains(code)
    }
}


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
        let stage: LoginStage
        switch request.url?.lastPathComponent {
        case "usercode": stage = .code
        case "usage": stage = .limits
        default: stage = request.url?.path.contains("deviceauth") == true ? .poll : .exchange
        }
        let data: Data
        let response: URLResponse
        do { (data, response) = try await session.data(for: request) }
        catch let error as URLError {
            if stage == .poll && LoginIssue.retryPolling(error.code) { throw error }
            throw LoginIssue(stage, network: error.errorCode)
        }
        guard let http = response as? HTTPURLResponse, data.count <= 524288 else { throw LoginIssue(stage) }
        return (http.statusCode, data)
    }

    private func post(_ path: String, _ fields: [String: String], form: Bool = false) async throws -> (Int, Data) {
        var request = URLRequest(url: Self.auth.appendingPathComponent(path), timeoutInterval: 25)
        request.httpMethod = "POST"
        request.setValue("QuotaNook/2.0.0 (iOS)", forHTTPHeaderField: "User-Agent")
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
        guard status == 200 else { throw LoginIssue(.code, status: status) }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let handle = json["device_auth_id"] as? String, !handle.isEmpty,
              let code = (json["user_code"] ?? json["usercode"]) as? String, !code.isEmpty else {
            throw LoginIssue(.code)
        }
        let interval = json["interval"] as? Int ?? Int(json["interval"] as? String ?? "") ?? 5
        return Challenge(code: code, handle: handle, interval: max(3, min(900, interval)),
                         deadline: Date().addingTimeInterval(900))
    }

    func authorize(_ challenge: Challenge, space: String) async throws -> Credentials {
        while Date() < challenge.deadline {
            try await Task.sleep(for: .seconds(challenge.interval))
            guard Date() < challenge.deadline else { break }
            let status: Int
            let data: Data
            do {
                (status, data) = try await post("api/accounts/deviceauth/token",
                    ["device_auth_id": challenge.handle, "user_code": challenge.code])
            } catch let error as URLError where LoginIssue.retryPolling(error.code) {
                try Task.checkCancellation()
                continue
            }
            if [403, 404].contains(status) { continue }
            guard status == 200 else { throw LoginIssue(.poll, status: status) }
            guard let reply = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let code = reply["authorization_code"] as? String, let verifier = reply["code_verifier"] as? String
            else { throw LoginIssue(.poll) }
            try Task.checkCancellation()
            return try await tokens(["grant_type": "authorization_code", "code": code, "code_verifier": verifier,
                                     "redirect_uri": "https://auth.openai.com/deviceauth/callback"],
                                    space: space, previous: nil)
        }
        throw LoginIssue(.expired)
    }

    private func tokens(_ fields: [String: String], space: String, previous: Credentials?) async throws -> Credentials {
        var params = fields
        params["client_id"] = Self.client
        let (status, data) = try await post("oauth/token", params, form: previous == nil)
        guard status == 200 else { throw LoginIssue(.exchange, status: status) }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = json["access_token"] as? String, !access.isEmpty,
              let refresh = json["refresh_token"] as? String ?? previous?.refresh, !refresh.isEmpty
        else { throw LoginIssue(.exchange) }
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
        else { throw LoginIssue(.identity) }
        return Credentials(id: previous?.id ?? UUID(), account: account, subject: subject,
                           space: space, access: access, refresh: refresh)
    }

    func revoke(_ credentials: Credentials) async throws {
        let (status, _) = try await post("oauth/revoke", ["client_id": Self.client, "token": credentials.refresh,
                                                        "token_type_hint": "refresh_token"])
        guard (200..<300).contains(status) else { throw CodexError.unavailable }
    }

    @MainActor func read(_ credentials: Credentials, rotated: ((Credentials) throws -> Void)? = nil) async throws -> CodexSnapshot {
        var request = URLRequest(url: Self.usage, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.setValue("Bearer " + credentials.access, forHTTPHeaderField: "Authorization")
        request.setValue(credentials.account, forHTTPHeaderField: "ChatGPT-Account-Id")
        request.setValue("QuotaNook/2.0.0 (iOS)", forHTTPHeaderField: "User-Agent")
        request.setValue("quotanook", forHTTPHeaderField: "originator")
        let (status, data) = try await send(request)
        if status == 401, let rotated {
            let next = try await tokens(["grant_type": "refresh_token", "refresh_token": credentials.refresh],
                                        space: credentials.space, previous: credentials)
            try rotated(next)
            return try await read(next)
        }
        guard status == 200 else { throw LoginIssue(.limits, status: status) }
        do { return try Self.decodeUsage(data, credentials: credentials) }
        catch CodexError.invalid { throw LoginIssue(.identity) }
        catch { throw LoginIssue(.format) }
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

extension CodexDevice {
    @MainActor
    func readProfiles(_ profiles: [Credentials], persist: @escaping @MainActor ([Credentials]) throws -> Void)
        async -> [UUID: CodexSnapshot] {
        var current = profiles
        return await withTaskGroup(of: (UUID, CodexSnapshot?).self) { group in
            for (index, profile) in profiles.enumerated() {
                group.addTask { @MainActor in
                    let snapshot = try? await read(profile) { next in
                        // Rotations may finish in any order. Merge on the main actor before persisting.
                        current[index] = next
                        try persist(current)
                    }
                    return (profile.id, snapshot)
                }
            }
            var output: [UUID: CodexSnapshot] = [:]
            for await (id, result) in group { output[id] = result }
            return output
        }
    }
}

extension WalletStore {
    func refreshDevice() async {
        guard !deviceBusy, !authorizingDevice else { return }
        deviceBusy = true
        defer { deviceBusy = false }
        do {
            let profiles = try CodexDevice.Credentials.all()
            let results = await CodexDevice().readProfiles(profiles, persist: CodexDevice.Credentials.save)
            var failed = false
            var merged = plans
            var indices: [UUID: Int] = [:]
            for (index, plan) in merged.enumerated() where plan.onDevice == true {
                if let id = plan.codexID { indices[id] = index }
            }
            for profile in profiles {
                guard let snapshot = results[profile.id] else { failed = true; continue }
                do {
                    let index = indices[profile.id]
                    var item = try snapshot.subscription(id: profile.id, previous: index.map { merged[$0] }, now: Date())
                    item.onDevice = true
                    if let index { merged[index] = item } else { merged.append(item) }
                } catch { failed = true }
            }
            if merged != plans { plans = merged }
            deviceFailed = failed || indices.keys.contains { results[$0] == nil }
        } catch { deviceFailed = true }
    }

    func addDevice(_ credentials: CodexDevice.Credentials) async throws {
        guard !deviceBusy else { throw CodexError.unavailable }
        deviceBusy = true
        defer { deviceBusy = false }
        let client = CodexDevice()
        var incoming = credentials
        var stage = LoginStage.storage
        do {
            var profiles = try CodexDevice.Credentials.all()
            let match = profiles.firstIndex { $0.account == credentials.account && $0.subject == credentials.subject }
            if let match { incoming.id = profiles[match].id }
            stage = .limits
            let snapshot = try await client.read(incoming)
            stage = .workspace
            let previous = plans.first { $0.onDevice == true && $0.codexID == incoming.id }
            var item = try snapshot.subscription(id: incoming.id, previous: previous, now: Date())
            item.onDevice = true
            if let match { profiles[match] = incoming } else { profiles.append(incoming) }
            stage = .storage
            try CodexDevice.Credentials.save(profiles)
            updateDevicePlan(item)
            deviceFailed = false
        } catch {
            try? await client.revoke(incoming)
            throw (error as? LoginIssue) ?? LoginIssue(stage)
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
