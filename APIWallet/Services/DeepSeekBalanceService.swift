import Foundation

enum DeepSeekBalanceService {
    static func fetch(apiKey: String, session: URLSession) async throws -> DeepSeekBalanceResponse {
        // 固定使用官方主机，避免把保存的 API Key 发往用户填写的任意地址。
        let url = URL(string: "https://api.deepseek.com/user/balance")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.httpMethod = "GET"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw DeepSeekBalanceError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            switch httpResponse.statusCode {
            case 401: throw DeepSeekBalanceError.unauthorized
            case 403: throw DeepSeekBalanceError.forbidden
            default: throw DeepSeekBalanceError.httpStatus(httpResponse.statusCode)
            }
        }
        do {
            return try JSONDecoder().decode(DeepSeekBalanceResponse.self, from: data)
        } catch {
            throw DeepSeekBalanceError.invalidResponse
        }
    }
}

struct DeepSeekBalanceResponse: Decodable {
    let isAvailable: Bool
    let balanceInfos: [DeepSeekBalanceInfoPayload]

    enum CodingKeys: String, CodingKey {
        case isAvailable = "is_available"
        case balanceInfos = "balance_infos"
    }
}

struct DeepSeekBalanceInfoPayload: Decodable {
    let currency: String
    let totalBalance: Double
    let grantedBalance: Double
    let toppedUpBalance: Double

    enum CodingKeys: String, CodingKey {
        case currency
        case totalBalance = "total_balance"
        case grantedBalance = "granted_balance"
        case toppedUpBalance = "topped_up_balance"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        currency = try container.decode(String.self, forKey: .currency)
        totalBalance = try Self.decodeAmount(from: container, key: .totalBalance)
        grantedBalance = try Self.decodeAmount(from: container, key: .grantedBalance)
        toppedUpBalance = try Self.decodeAmount(from: container, key: .toppedUpBalance)
    }

    private static func decodeAmount(from container: KeyedDecodingContainer<CodingKeys>, key: CodingKeys) throws -> Double {
        if let text = try? container.decode(String.self, forKey: key), let value = Double(text), value.isFinite {
            return value
        }
        if let value = try? container.decode(Double.self, forKey: key), value.isFinite {
            return value
        }
        throw DecodingError.dataCorruptedError(forKey: key, in: container, debugDescription: "Invalid balance amount")
    }
}

private enum DeepSeekBalanceError: LocalizedError {
    case unauthorized
    case forbidden
    case httpStatus(Int)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .unauthorized: return AppLocalization.string("DeepSeek rejected this API Key (401). Check that the key is valid.")
        case .forbidden: return AppLocalization.string("DeepSeek does not allow this API Key to query the balance (403).")
        case .httpStatus(let status): return AppLocalization.format("The DeepSeek balance query failed (HTTP %@).", String(status))
        case .invalidResponse: return AppLocalization.string("The data format returned by DeepSeek could not be recognized.")
        }
    }
}
