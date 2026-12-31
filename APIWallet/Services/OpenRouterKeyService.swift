import Foundation

enum OpenRouterKeyService {
    static func fetch(apiKey: String) async throws -> OpenRouterMetrics {
        // 固定官方主机，绝不向用户填写的 Base URL 转发 OpenRouter Key。
        let url = URL(string: "https://openrouter.ai/api/v1/key")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.httpMethod = "GET"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await APIKeyRequestSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw OpenRouterKeyError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            switch httpResponse.statusCode {
            case 401: throw OpenRouterKeyError.unauthorized
            case 403: throw OpenRouterKeyError.forbidden
            case 429: throw OpenRouterKeyError.rateLimited
            default: throw OpenRouterKeyError.httpStatus(httpResponse.statusCode)
            }
        }

        do {
            let payload = try JSONDecoder().decode(OpenRouterKeyResponse.self, from: data).data
            let now = Date()
            return OpenRouterMetrics(
                limit: payload.limit,
                limitRemaining: payload.limitRemaining,
                limitReset: payload.limitReset,
                effectiveBudgetScope: payload.effectiveBudget?.scope,
                effectiveBudgetLimit: payload.effectiveBudget?.limitUSD,
                effectiveBudgetRemaining: payload.effectiveBudget?.remainingUSD,
                effectiveBudgetResetInterval: payload.effectiveBudget?.resetInterval,
                usage: payload.usage,
                usageDaily: payload.usageDaily,
                usageWeekly: payload.usageWeekly,
                usageMonthly: payload.usageMonthly,
                freeModelDailyUsed: payload.freeModelDailyRequests?.used,
                freeModelDailyLimit: payload.freeModelDailyRequests?.limit,
                fetchedAt: now
            )
        } catch {
            throw OpenRouterKeyError.invalidResponse
        }
    }
}

private struct OpenRouterKeyResponse: Decodable {
    let data: OpenRouterKeyPayload
}

private struct OpenRouterKeyPayload: Decodable {
    let limit: Double?
    let limitRemaining: Double?
    let limitReset: String?
    let effectiveBudget: OpenRouterEffectiveBudgetPayload?
    let usage: Double?
    let usageDaily: Double?
    let usageWeekly: Double?
    let usageMonthly: Double?
    let freeModelDailyRequests: OpenRouterFreeModelRequests?

    enum CodingKeys: String, CodingKey {
        case limit, usage
        case limitRemaining = "limit_remaining"
        case limitReset = "limit_reset"
        case effectiveBudget = "effective_budget"
        case usageDaily = "usage_daily"
        case usageWeekly = "usage_weekly"
        case usageMonthly = "usage_monthly"
        case freeModelDailyRequests = "free_model_daily_requests"
    }
}

private struct OpenRouterEffectiveBudgetPayload: Decodable {
    let scope: String?
    let limitUSD: Double?
    let remainingUSD: Double?
    let resetInterval: String?

    enum CodingKeys: String, CodingKey {
        case scope
        case limitUSD = "limit_usd"
        case remainingUSD = "remaining_usd"
        case resetInterval = "reset_interval"
    }
}

private struct OpenRouterFreeModelRequests: Decodable {
    let used: Int?
    let limit: Int?
}

private enum OpenRouterKeyError: LocalizedError {
    case unauthorized
    case forbidden
    case rateLimited
    case httpStatus(Int)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .unauthorized: return AppLocalization.string("OpenRouter rejected this API Key (401). Check that the key is valid.")
        case .forbidden: return AppLocalization.string("OpenRouter does not allow this API Key to query Key usage (403).")
        case .rateLimited: return AppLocalization.string("OpenRouter has temporarily rate-limited requests (429); try again later.")
        case .httpStatus(let status): return AppLocalization.format("The OpenRouter Key usage query failed (HTTP %@).", String(status))
        case .invalidResponse: return AppLocalization.string("The data format returned by OpenRouter could not be recognized.")
        }
    }
}
