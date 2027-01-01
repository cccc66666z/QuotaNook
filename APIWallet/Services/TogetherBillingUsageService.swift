import Foundation

enum TogetherBillingUsageService {
    static func fetch(apiKey: String, organizationID: String?) async throws -> TogetherUsageMetrics {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let dateParts = calendar.dateComponents([.year, .month], from: Date())
        guard let year = dateParts.year, let month = dateParts.month else {
            throw TogetherBillingUsageError.invalidResponse
        }
        let billingPeriod = String(format: "%04d-%02d", year, month)

        // 固定发送至 Together 官方主机。按 UTC 日粒度读取本月，最多 31 个窗口。
        var components = URLComponents(string: "https://api.together.ai/v1/billing/usage")!
        var queryItems = [
            URLQueryItem(name: "month", value: billingPeriod),
            URLQueryItem(name: "granularity", value: "day"),
            URLQueryItem(name: "limit", value: "1000")
        ]
        if let organizationID, !organizationID.isEmpty {
            queryItems.append(URLQueryItem(name: "organization_id", value: organizationID))
        }
        components.queryItems = queryItems
        guard let url = components.url else { throw TogetherBillingUsageError.invalidResponse }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.httpMethod = "GET"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await APIKeyRequestSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw TogetherBillingUsageError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            switch httpResponse.statusCode {
            case 401: throw TogetherBillingUsageError.unauthorized
            case 403: throw TogetherBillingUsageError.forbidden
            case 404: throw TogetherBillingUsageError.notEnabled
            case 429: throw TogetherBillingUsageError.rateLimited
            default: throw TogetherBillingUsageError.httpStatus(httpResponse.statusCode)
            }
        }

        do {
            let report = try JSONDecoder().decode(TogetherBillingUsageReport.self, from: data)
            guard report.currency == "USD", report.billingPeriod == billingPeriod else {
                throw TogetherBillingUsageError.invalidResponse
            }
            guard !report.organizationID.isEmpty,
                  organizationID == nil || organizationID == report.organizationID else {
                throw TogetherBillingUsageError.invalidResponse
            }
            // 不显示可能被分页截断的汇总；每日窗口在 limit=1000 时应完整返回。
            guard report.nextCursor == nil else { throw TogetherBillingUsageError.incompleteReport }
            let lineItems = report.data.flatMap(\.lineItems)
            let total = lineItems.reduce(0.0) { $0 + $1.costUSD }
            guard total.isFinite else { throw TogetherBillingUsageError.invalidResponse }
            return TogetherUsageMetrics(
                billingPeriod: report.billingPeriod,
                totalCostUSD: total,
                lineItemCount: lineItems.count,
                organizationID: report.organizationID
            )
        } catch let error as TogetherBillingUsageError {
            throw error
        } catch {
            throw TogetherBillingUsageError.invalidResponse
        }
    }
}

private struct TogetherBillingUsageReport: Decodable {
    let billingPeriod: String
    let organizationID: String
    let currency: String
    let data: [TogetherBillingUsageWindow]
    let nextCursor: String?

    enum CodingKeys: String, CodingKey {
        case currency, data
        case billingPeriod = "billing_period"
        case organizationID = "organization_id"
        case nextCursor = "next_cursor"
    }
}

private struct TogetherBillingUsageWindow: Decodable {
    let lineItems: [TogetherBillingUsageLineItem]

    enum CodingKeys: String, CodingKey {
        case lineItems = "line_items"
    }
}

private struct TogetherBillingUsageLineItem: Decodable {
    let costUSD: Double

    enum CodingKeys: String, CodingKey {
        case cost
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let text = try? container.decode(String.self, forKey: .cost),
           let value = Double(text), value.isFinite {
            costUSD = value
            return
        }
        if let value = try? container.decode(Double.self, forKey: .cost), value.isFinite {
            costUSD = value
            return
        }
        throw DecodingError.dataCorruptedError(forKey: .cost, in: container, debugDescription: "Invalid Together cost")
    }
}

private enum TogetherBillingUsageError: LocalizedError {
    case unauthorized
    case forbidden
    case notEnabled
    case rateLimited
    case httpStatus(Int)
    case incompleteReport
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .unauthorized: return AppLocalization.string("Together rejected this API Key (401). Check that the key is valid.")
        case .forbidden: return AppLocalization.string("Together does not allow this API Key to read organization-level usage (403).")
        case .notEnabled: return AppLocalization.string("Together organization-level billing usage Beta is not enabled for this organization (404).")
        case .rateLimited: return AppLocalization.string("Together has temporarily rate-limited requests (429); try again later.")
        case .httpStatus(let status): return AppLocalization.format("The Together organization-level usage query failed (HTTP %@).", String(status))
        case .incompleteReport: return AppLocalization.string("Together returned only part of the paginated report; nothing was updated to avoid showing an incomplete total.")
        case .invalidResponse: return AppLocalization.string("The data format or billing period returned by the Together Beta endpoint could not be recognized.")
        }
    }
}
