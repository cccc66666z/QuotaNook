import Foundation

enum FireworksUsageCostsService {
    private static let officialHost = "api.fireworks.ai"
    private static let maximumPages = 101

    static func fetch(apiKey: String, accountID: String) async throws -> FireworksUsageMetrics {
        guard !accountID.isEmpty,
              let encodedAccountID = accountID.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")),
              let url = URL(string: "https://\(officialHost)/v1/accounts/\(encodedAccountID)/usageCosts:query") else {
            throw FireworksUsageCostsError.invalidResponse
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let endTime = Date()
        let today = calendar.startOfDay(for: endTime)
        guard let startTime = calendar.date(byAdding: .day, value: -29, to: today) else {
            throw FireworksUsageCostsError.invalidResponse
        }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var pageToken: String?
        var seenPageTokens = Set<String>()
        var allCosts: [FireworksDailyCost] = []
        var attributionCompleteness: String?
        var pageCount = 0

        repeat {
            pageCount += 1
            guard pageCount <= maximumPages else { throw FireworksUsageCostsError.incompleteReport }
            var body: [String: Any] = [
                "startTime": formatter.string(from: startTime),
                "endTime": formatter.string(from: endTime),
                "scope": "SELF",
                "groupBy": ["DAY"],
                "pageSize": 1000
            ]
            if let pageToken { body["pageToken"] = pageToken }

            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
            request.httpMethod = "POST"
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)

            let (data, response) = try await APIKeyRequestSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw FireworksUsageCostsError.invalidResponse
            }
            guard (200..<300).contains(httpResponse.statusCode) else {
                switch httpResponse.statusCode {
                case 401: throw FireworksUsageCostsError.unauthorized
                case 403: throw FireworksUsageCostsError.forbidden
                case 404: throw FireworksUsageCostsError.accountNotFound
                case 429: throw FireworksUsageCostsError.rateLimited
                default: throw FireworksUsageCostsError.httpStatus(httpResponse.statusCode)
                }
            }

            let page: FireworksUsageCostsPage
            do {
                page = try JSONDecoder().decode(FireworksUsageCostsPage.self, from: data)
            } catch {
                throw FireworksUsageCostsError.invalidResponse
            }
            for row in page.rows {
                guard let day = parseDate(row.dimensions.startTime) else {
                    throw FireworksUsageCostsError.invalidResponse
                }
                allCosts.append(FireworksDailyCost(
                    day: day,
                    currencyCode: row.subtotal.currencyCode,
                    units: row.subtotal.units,
                    nanos: row.subtotal.nanos
                ))
            }
            if let value = page.attributionCompleteness, !value.isEmpty {
                attributionCompleteness = value
            }
            pageToken = page.nextPageToken?.isEmpty == false ? page.nextPageToken : nil
            if let pageToken, !seenPageTokens.insert(pageToken).inserted {
                throw FireworksUsageCostsError.incompleteReport
            }
        } while pageToken != nil

        return FireworksUsageMetrics(
            startTime: startTime,
            endTime: endTime,
            dailyCosts: allCosts.sorted { $0.day < $1.day },
            attributionCompleteness: attributionCompleteness
        )
    }

    private static func parseDate(_ value: String?) -> Date? {
        guard let value else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: value) ?? {
            formatter.formatOptions = [.withInternetDateTime]
            return formatter.date(from: value)
        }()
    }
}

private struct FireworksUsageCostsPage: Decodable {
    var rows: [FireworksUsageCostRow]
    var nextPageToken: String?
    var attributionCompleteness: String?

    enum CodingKeys: String, CodingKey {
        case rows, nextPageToken, attributionCompleteness
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        rows = try container.decodeIfPresent([FireworksUsageCostRow].self, forKey: .rows) ?? []
        nextPageToken = try container.decodeIfPresent(String.self, forKey: .nextPageToken)
        attributionCompleteness = try container.decodeIfPresent(String.self, forKey: .attributionCompleteness)
    }
}

private struct FireworksUsageCostRow: Decodable {
    var dimensions: FireworksUsageCostDimensions
    var subtotal: FireworksMoneyPayload
}

private struct FireworksUsageCostDimensions: Decodable {
    var startTime: String?
}

private struct FireworksMoneyPayload: Decodable {
    var currencyCode: String
    var units: Int64
    var nanos: Int32

    enum CodingKeys: String, CodingKey {
        case currencyCode, units, nanos
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        currencyCode = try container.decode(String.self, forKey: .currencyCode)
        if let value = try? container.decode(Int64.self, forKey: .units) {
            units = value
        } else if let text = try? container.decode(String.self, forKey: .units), let value = Int64(text) {
            units = value
        } else {
            throw DecodingError.dataCorruptedError(forKey: .units, in: container, debugDescription: "Invalid Fireworks money units")
        }
        if let value = try? container.decode(Int32.self, forKey: .nanos) {
            nanos = value
        } else if let text = try? container.decode(String.self, forKey: .nanos), let value = Int32(text) {
            nanos = value
        } else {
            throw DecodingError.dataCorruptedError(forKey: .nanos, in: container, debugDescription: "Invalid Fireworks money nanos")
        }
        guard (-999_999_999...999_999_999).contains(nanos) else {
            throw DecodingError.dataCorruptedError(forKey: .nanos, in: container, debugDescription: "Fireworks money nanos out of range")
        }
    }
}

private enum FireworksUsageCostsError: LocalizedError {
    case unauthorized
    case forbidden
    case accountNotFound
    case rateLimited
    case httpStatus(Int)
    case incompleteReport
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .unauthorized: return AppLocalization.string("Fireworks rejected this API Key (401). Check that the key is valid.")
        case .forbidden: return AppLocalization.string("Fireworks does not allow this API Key to read SELF costs for the current authenticated principal (403).")
        case .accountNotFound: return AppLocalization.string("Fireworks could not recognize the Account ID (404); check the account ID.")
        case .rateLimited: return AppLocalization.string("Fireworks has temporarily rate-limited requests (429); try again later.")
        case .httpStatus(let status): return AppLocalization.format("The Fireworks SELF cost query failed (HTTP %@).", String(status))
        case .incompleteReport: return AppLocalization.string("Fireworks returned incomplete paginated results; nothing was updated to avoid showing partial costs.")
        case .invalidResponse: return AppLocalization.string("The data format returned by Fireworks could not be recognized.")
        }
    }
}
