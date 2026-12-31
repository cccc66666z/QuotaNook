import Foundation
import Security
import SwiftUI
import XCTest
@testable import APIWallet

final class KeychainStoreRegressionTests: XCTestCase {
    func testSavePropagatesUpdateFailureWithoutTryingToAdd() {
        var addWasCalled = false
        let operations = KeychainStore.Operations(
            add: { _ in addWasCalled = true; return errSecSuccess },
            update: { _, _ in errSecInteractionNotAllowed },
            delete: { _ in errSecSuccess },
            read: { _, _ in errSecItemNotFound }
        )

        XCTAssertThrowsError(try KeychainStore.save("test-key", for: "fixture", using: operations)) { error in
            guard case KeychainStore.KeychainError.unexpectedStatus(let status) = error else {
                return XCTFail("Expected an unexpected Keychain status, got \(error)")
            }
            XCTAssertEqual(status, errSecInteractionNotAllowed)
        }
        XCTAssertFalse(addWasCalled)
    }

    func testSaveAddsWhenUpdateReportsItemMissing() throws {
        var addedAttributes: [String: Any]?
        let operations = KeychainStore.Operations(
            add: { attributes in addedAttributes = attributes; return errSecSuccess },
            update: { _, _ in errSecItemNotFound },
            delete: { _ in errSecSuccess },
            read: { _, _ in errSecItemNotFound }
        )

        try KeychainStore.save("test-key", for: "fixture", using: operations)

        XCTAssertEqual(addedAttributes?[kSecValueData as String] as? Data, Data("test-key".utf8))
        XCTAssertNotNil(addedAttributes?[kSecAttrAccessible as String])
    }

    func testDeletePropagatesKeychainFailure() {
        let operations = KeychainStore.Operations(
            add: { _ in errSecSuccess },
            update: { _, _ in errSecSuccess },
            delete: { _ in errSecInteractionNotAllowed },
            read: { _, _ in errSecItemNotFound }
        )

        XCTAssertThrowsError(try KeychainStore.delete(for: "fixture", using: operations)) { error in
            guard case KeychainStore.KeychainError.unexpectedStatus(let status) = error else {
                return XCTFail("Expected an unexpected Keychain status, got \(error)")
            }
            XCTAssertEqual(status, errSecInteractionNotAllowed)
        }
    }

    func testDeleteTreatsMissingItemAsAlreadyDeleted() {
        let operations = KeychainStore.Operations(
            add: { _ in errSecSuccess },
            update: { _, _ in errSecSuccess },
            delete: { _ in errSecItemNotFound },
            read: { _, _ in errSecItemNotFound }
        )

        XCTAssertNoThrow(try KeychainStore.delete(for: "fixture", using: operations))
    }

    func testWalletStoreKeepsAccountWhenKeychainDeleteFails() async throws {
        let suiteName = "QuotaNookRegressionTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let operations = KeychainStore.Operations(
            add: { _ in errSecSuccess },
            update: { _, _ in errSecSuccess },
            delete: { _ in errSecInteractionNotAllowed },
            read: { _, _ in errSecItemNotFound }
        )

        try await MainActor.run {
            let store = WalletStore(keychainOperations: operations, defaults: defaults)
            try store.addAccount(
                name: "Test provider",
                baseURL: "https://example.com",
                apiKey: "fixture-key",
                providerID: nil,
                monitoringEnabled: false
            )
            let account = try XCTUnwrap(store.accounts.first)

            XCTAssertThrowsError(try store.deleteAccount(account))
            XCTAssertEqual(store.accounts.map(\.id), [account.id])
        }
    }
}

final class APIKeyRedirectRegressionTests: XCTestCase {
    func testAPIKeySessionDoesNotFollowRedirect() async throws {
        RedirectingURLProtocol.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RedirectingURLProtocol.self]
        let session = APIKeyRequestSession.make(configuration: configuration)
        defer { session.invalidateAndCancel() }

        var request = URLRequest(url: URL(string: "https://api.example.test/read-only")!)
        request.setValue("Bearer fixture-key", forHTTPHeaderField: "Authorization")
        let (_, response) = try await session.data(for: request)

        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 302)
        let requests = RedirectingURLProtocol.recordedRequests
        XCTAssertEqual(requests.count, 1, "The redirected destination must never receive a request.")
        XCTAssertEqual(requests.first?.value(forHTTPHeaderField: "Authorization"), "Bearer fixture-key")
    }
}

final class OfficialHTTPSOriginRegressionTests: XCTestCase {
    func testRedirectOriginMustMatchHTTPSHostAndPort() throws {
        let official = try XCTUnwrap(URL(string: "https://api.example.test/v1/models"))

        XCTAssertTrue(OfficialHTTPSOrigin.matches(try XCTUnwrap(URL(string: "https://api.example.test:443/redirected")), expected: official))
        XCTAssertFalse(OfficialHTTPSOrigin.matches(try XCTUnwrap(URL(string: "https://api.example.test:8443/redirected")), expected: official))
        XCTAssertFalse(OfficialHTTPSOrigin.matches(try XCTUnwrap(URL(string: "http://api.example.test/v1/models")), expected: official))
        XCTAssertFalse(OfficialHTTPSOrigin.matches(try XCTUnwrap(URL(string: "https://attacker.example/v1/models")), expected: official))
    }
}

private final class RedirectingURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var requests: [URLRequest] = []

    static var recordedRequests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }

    static func reset() {
        lock.lock()
        defer { lock.unlock() }
        requests = []
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.requests.append(request)
        Self.lock.unlock()

        guard let url = request.url,
              let response = HTTPURLResponse(
                url: url,
                statusCode: 302,
                httpVersion: "HTTP/1.1",
                headerFields: ["Location": "https://attacker.example/collect"]
              ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data())
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
