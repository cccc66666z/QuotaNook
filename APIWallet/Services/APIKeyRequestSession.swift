import Foundation

enum APIKeyRequestSession {
    static let shared = make()

    static func make(configuration: URLSessionConfiguration = .ephemeral) -> URLSession {
        URLSession(configuration: configuration, delegate: APIKeyRequestRedirectGuard(), delegateQueue: nil)
    }
}

final class APIKeyRequestRedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        // API Key 只应发送给代码中固定的官方接口，不跟随任何服务端重定向。
        completionHandler(nil)
    }
}

enum OfficialHTTPSOrigin {
    static func matches(_ candidate: URL, expected: URL) -> Bool {
        guard expected.scheme?.lowercased() == "https",
              candidate.scheme?.lowercased() == "https",
              expected.user == nil, expected.password == nil,
              candidate.user == nil, candidate.password == nil,
              let expectedHost = expected.host?.lowercased(),
              let candidateHost = candidate.host?.lowercased() else { return false }
        return expectedHost == candidateHost && effectivePort(expected) == effectivePort(candidate)
    }

    private static func effectivePort(_ url: URL) -> Int {
        url.port ?? 443
    }
}
