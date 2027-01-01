import Foundation

struct ProviderModelRecord: Identifiable, Equatable {
    let id: String
    let displayName: String
    let description: String?
    let isOfficiallyFree: Bool
    let pricingText: String?

    func matchesSearchTerm(_ term: String) -> Bool {
        let query = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return [displayName, id, description ?? "", pricingText ?? ""]
            .contains { $0.localizedCaseInsensitiveContains(query) }
    }
}

enum ModelCatalogService {
    private static let maximumPages = 100

    static func fetch(provider: ProviderTemplate, apiKey: String?) async throws -> [ProviderModelRecord] {
        if provider.catalogRequiresAPIKey, apiKey?.isEmpty != false {
            throw ModelCatalogError.missingAPIKey(provider.name)
        }
        guard let officialURL = URL(string: provider.officialModelsURL),
              let baseURL = URL(string: provider.baseURL),
              OfficialHTTPSOrigin.matches(officialURL, expected: baseURL),
              let officialHost = officialURL.host?.lowercased() else {
            throw ModelCatalogError.invalidConfiguration
        }

        var collected: [ProviderModelRecord] = []
        var seenIDs = Set<String>()
        var pageToken: String?
        var lastToken: String?
        var finished = false

        for _ in 0..<maximumPages {
            let url = try makeURL(provider: provider, pageToken: pageToken)
            guard OfficialHTTPSOrigin.matches(url, expected: officialURL),
                  url.host?.lowercased() == officialHost else { throw ModelCatalogError.invalidConfiguration }
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
            request.httpMethod = "GET"
            request.setValue("application/json", forHTTPHeaderField: "Accept")

            switch provider.id {
            case "deepseek", "openai", "groq", "mistral":
                request.setValue("Bearer \(apiKey ?? "")", forHTTPHeaderField: "Authorization")
            case "anthropic":
                request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
                request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            case "gemini":
                request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
            default:
                break
            }

            let redirectGuard = OfficialCatalogRedirectGuard(allowedOrigin: officialURL)
            let session = URLSession(configuration: .ephemeral, delegate: redirectGuard, delegateQueue: nil)
            defer { session.finishTasksAndInvalidate() }
            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await session.data(for: request)
            } catch {
                throw ModelCatalogError.network
            }
            guard let httpResponse = response as? HTTPURLResponse else { throw ModelCatalogError.invalidResponse }
            guard (200..<300).contains(httpResponse.statusCode) else {
                switch httpResponse.statusCode {
                case 401, 403: throw ModelCatalogError.unauthorized(provider.name)
                case 429: throw ModelCatalogError.rateLimited(provider.name)
                default: throw ModelCatalogError.httpStatus(provider.name, httpResponse.statusCode)
                }
            }

            let payload: [String: Any]
            do {
                guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    throw ModelCatalogError.invalidResponse
                }
                payload = object
            } catch let error as ModelCatalogError {
                throw error
            } catch {
                throw ModelCatalogError.invalidResponse
            }

            guard let rows = (provider.id == "gemini" ? payload["models"] : payload["data"]) as? [[String: Any]] else {
                throw ModelCatalogError.invalidResponse
            }
            for row in rows {
                guard let record = makeRecord(row, providerID: provider.id), seenIDs.insert(record.id).inserted else { continue }
                collected.append(record)
            }

            let next: String?
            if provider.id == "gemini" {
                next = payload["nextPageToken"] as? String
            } else if provider.id == "anthropic", (payload["has_more"] as? Bool) == true {
                guard let cursor = payload["last_id"] as? String, !cursor.isEmpty else {
                    throw ModelCatalogError.incompleteResults
                }
                next = cursor
            } else if provider.id == "openai", (payload["has_more"] as? Bool) == true {
                guard let cursor = payload["last_id"] as? String ?? payload["lastID"] as? String,
                      !cursor.isEmpty else {
                    throw ModelCatalogError.incompleteResults
                }
                next = cursor
            } else {
                next = nil
            }

            guard let next, !next.isEmpty else {
                finished = true
                break
            }
            guard next != pageToken, next != lastToken else { throw ModelCatalogError.incompleteResults }
            lastToken = pageToken
            pageToken = next
        }

        guard finished else { throw ModelCatalogError.incompleteResults }
        return collected
    }

    private static func makeURL(provider: ProviderTemplate, pageToken: String?) throws -> URL {
        guard var components = URLComponents(string: provider.officialModelsURL) else {
            throw ModelCatalogError.invalidConfiguration
        }
        var queryItems: [URLQueryItem] = []
        switch provider.id {
        case "openai":
            if let pageToken { queryItems.append(URLQueryItem(name: "after", value: pageToken)) }
        case "anthropic":
            queryItems.append(URLQueryItem(name: "limit", value: "1000"))
            if let pageToken { queryItems.append(URLQueryItem(name: "after_id", value: pageToken)) }
        case "gemini":
            queryItems.append(URLQueryItem(name: "pageSize", value: "1000"))
            if let pageToken { queryItems.append(URLQueryItem(name: "pageToken", value: pageToken)) }
        default:
            break
        }
        components.queryItems = queryItems.isEmpty ? nil : queryItems
        guard let url = components.url else { throw ModelCatalogError.invalidConfiguration }
        return url
    }

    private static func makeRecord(_ row: [String: Any], providerID: String) -> ProviderModelRecord? {
        let rawID = row["id"] as? String
        let baseModelID = row["baseModelId"] as? String
        let resourceName = row["name"] as? String
        let id: String
        if providerID == "gemini", let baseModelID, !baseModelID.isEmpty {
            id = baseModelID
        } else if let rawID, !rawID.isEmpty {
            id = rawID
        } else if let resourceName, !resourceName.isEmpty {
            id = resourceName.hasPrefix("models/") ? String(resourceName.dropFirst("models/".count)) : resourceName
        } else {
            return nil
        }

        let name = (row["display_name"] as? String)
            ?? (row["displayName"] as? String)
            ?? (row["name"] as? String)
            ?? id
        let detail = row["description"] as? String
        let pricing = row["pricing"] as? [String: Any]
        let promptPrice = numeric(pricing?["prompt"])
        let completionPrice = numeric(pricing?["completion"])
        let isOpenRouterFree = providerID == "openrouter" && (
            id.hasSuffix(":free") || (promptPrice == 0 && completionPrice == 0)
        )
        let priceText: String?
        if providerID == "openrouter", let promptPrice, let completionPrice {
            priceText = AppLocalization.format(
                "Input %@ · Output %@ USD/token",
                promptPrice.formatted(.number.precision(.fractionLength(0...10))),
                completionPrice.formatted(.number.precision(.fractionLength(0...10)))
            )
        } else {
            priceText = nil
        }
        return ProviderModelRecord(id: id, displayName: name, description: detail, isOfficiallyFree: isOpenRouterFree, pricingText: priceText)
    }

    private static func numeric(_ value: Any?) -> Double? {
        if let text = value as? String { return Double(text) }
        if let number = value as? NSNumber { return number.doubleValue }
        return nil
    }
}

private final class OfficialCatalogRedirectGuard: NSObject, URLSessionTaskDelegate {
    private let allowedOrigin: URL

    init(allowedOrigin: URL) {
        self.allowedOrigin = allowedOrigin
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let redirectURL = request.url,
              OfficialHTTPSOrigin.matches(redirectURL, expected: allowedOrigin) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}

private enum ModelCatalogError: LocalizedError {
    case missingAPIKey(String)
    case unauthorized(String)
    case rateLimited(String)
    case httpStatus(String, Int)
    case network
    case invalidResponse
    case invalidConfiguration
    case incompleteResults

    var errorDescription: String? {
        switch self {
        case .missingAPIKey(let provider): return AppLocalization.format("Add and save the %@ API Key before manually refreshing the official model catalog.", provider)
        case .unauthorized(let provider): return AppLocalization.format("The official %@ model catalog rejected this Key (401/403); check the Key or API permissions.", provider)
        case .rateLimited(let provider): return AppLocalization.format("The official %@ model catalog is temporarily rate-limited (429); try again later.", provider)
        case .httpStatus(let provider, let code): return AppLocalization.format("The official %@ model catalog request failed (HTTP %@).", provider, String(code))
        case .network: return AppLocalization.string("The network connection failed; the key was not sent to a custom host.")
        case .invalidResponse: return AppLocalization.string("The official model catalog returned an unrecognized data format; the last successful result was preserved.")
        case .invalidConfiguration: return AppLocalization.string("This provider's official catalog URL configuration is invalid; no request was made to protect the key.")
        case .incompleteResults: return AppLocalization.string("The official model catalog pagination was incomplete; nothing was updated to avoid showing a partial list.")
        }
    }
}
