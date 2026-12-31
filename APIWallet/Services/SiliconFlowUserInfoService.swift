import Foundation

enum SiliconFlowUserInfoService {
    static func fetch(apiKey: String, apiHost: String) async throws -> SiliconFlowMetrics {
        // Only use the two official hosts; never send a saved key to a user-entered arbitrary endpoint.
        guard apiHost == "api.siliconflow.com" || apiHost == "api.siliconflow.cn",
              let url = URL(string: "https://\(apiHost)/v1/user/info") else {
            throw SiliconFlowUserInfoError.invalidResponse
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.httpMethod = "GET"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await APIKeyRequestSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw SiliconFlowUserInfoError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            switch httpResponse.statusCode {
            case 401: throw SiliconFlowUserInfoError.unauthorized
            case 403: throw SiliconFlowUserInfoError.forbidden
            case 429: throw SiliconFlowUserInfoError.rateLimited
            default: throw SiliconFlowUserInfoError.httpStatus(httpResponse.statusCode)
            }
        }

        do {
            let payload = try JSONDecoder().decode(SiliconFlowUserInfoResponse.self, from: data).data
            guard payload.balance != nil || payload.chargeBalance != nil || payload.totalBalance != nil else {
                throw SiliconFlowUserInfoError.invalidResponse
            }
            return SiliconFlowMetrics(
                balance: payload.balance,
                chargeBalance: payload.chargeBalance,
                totalBalance: payload.totalBalance
            )
        } catch let error as SiliconFlowUserInfoError {
            throw error
        } catch {
            throw SiliconFlowUserInfoError.invalidResponse
        }
    }
}

private struct SiliconFlowUserInfoResponse: Decodable {
    let data: SiliconFlowUserInfoPayload
}

private struct SiliconFlowUserInfoPayload: Decodable {
    let balance: Double?
    let chargeBalance: Double?
    let totalBalance: Double?

    enum CodingKeys: String, CodingKey {
        case balance, chargeBalance, totalBalance
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        balance = try Self.decodeNumber(from: container, key: .balance)
        chargeBalance = try Self.decodeNumber(from: container, key: .chargeBalance)
        totalBalance = try Self.decodeNumber(from: container, key: .totalBalance)
    }

    private static func decodeNumber(from container: KeyedDecodingContainer<CodingKeys>, key: CodingKeys) throws -> Double? {
        guard container.contains(key) else { return nil }
        if try container.decodeNil(forKey: key) { return nil }
        if let value = try? container.decode(String.self, forKey: key), let parsed = Double(value), parsed.isFinite {
            return parsed
        }
        if let value = try? container.decode(Double.self, forKey: key), value.isFinite {
            return value
        }
        throw DecodingError.dataCorruptedError(forKey: key, in: container, debugDescription: "Invalid SiliconFlow numeric field")
    }
}

private enum SiliconFlowUserInfoError: LocalizedError {
    case unauthorized
    case forbidden
    case rateLimited
    case httpStatus(Int)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .unauthorized: return AppLocalization.string("SiliconFlow rejected this API Key (401). Check that the key is valid.")
        case .forbidden: return AppLocalization.string("SiliconFlow does not allow this API Key to query user information (403).")
        case .rateLimited: return AppLocalization.string("SiliconFlow has temporarily rate-limited requests (429); try again later.")
        case .httpStatus(let status): return AppLocalization.format("The SiliconFlow user information query failed (HTTP %@).", String(status))
        case .invalidResponse: return AppLocalization.string("The data format returned by SiliconFlow could not be recognized.")
        }
    }
}
