import Foundation
import XCTest
@testable import EnergyHub

final class BetterAuthSessionTests: XCTestCase {
    func testKeychainStorePersistsAndDeletesTokens() throws {
        let store = KeychainOAuthTokenStore()
        try store.clear()
        let tokens = StoredOAuthTokens(
            accessToken: "keychain-access",
            refreshToken: "keychain-refresh",
            expiresAt: Date().addingTimeInterval(300)
        )
        try store.save(tokens)
        XCTAssertEqual(try store.load()?.accessToken, tokens.accessToken)
        XCTAssertEqual(try store.load()?.refreshToken, tokens.refreshToken)
        try store.clear()
        XCTAssertNil(try store.load())
    }

    @MainActor
    func testRestoreRefreshesExpiredAccessTokenAndPreservesRefreshTokenIfNotRotated() async throws {
        let config = try configuration()
        let store = MemoryOAuthTokenStore(tokens: StoredOAuthTokens(
            accessToken: "expired",
            refreshToken: "refresh-secret",
            expiresAt: Date().addingTimeInterval(-10)
        ))
        MockOAuthURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/better-auth/oauth2/token")
            XCTAssertEqual(request.httpMethod, "POST")
            let body = String(data: self.requestBody(request), encoding: .utf8) ?? ""
            XCTAssertTrue(body.contains("grant_type=refresh_token"))
            XCTAssertTrue(body.contains("refresh_token=refresh-secret"))
            return (200, Data(#"{"access_token":"fresh","token_type":"Bearer","expires_in":300}"#.utf8))
        }
        defer { MockOAuthURLProtocol.handler = nil }

        let session = BetterAuthSession(
            configuration: config,
            tokenStore: store,
            urlSession: makeMockURLSession()
        )
        await session.restoreSession()

        XCTAssertEqual(session.accessToken, "fresh")
        XCTAssertEqual(store.tokens?.refreshToken, "refresh-secret")
        XCTAssertGreaterThan(store.tokens?.expiresAt ?? .distantPast, Date())
    }

    @MainActor
    func testFailedRefreshKeepsStoredCredentialForRetryButDoesNotExposeExpiredAccessToken() async throws {
        let config = try configuration()
        let oldTokens = StoredOAuthTokens(
            accessToken: "expired",
            refreshToken: "refresh-secret",
            expiresAt: Date().addingTimeInterval(-10)
        )
        let store = MemoryOAuthTokenStore(tokens: oldTokens)
        MockOAuthURLProtocol.handler = { _ in
            (503, Data(#"{"error":"temporarily_unavailable"}"#.utf8))
        }
        defer { MockOAuthURLProtocol.handler = nil }

        let session = BetterAuthSession(
            configuration: config,
            tokenStore: store,
            urlSession: makeMockURLSession()
        )
        await session.restoreSession()

        XCTAssertNil(session.accessToken)
        XCTAssertEqual(store.tokens?.refreshToken, oldTokens.refreshToken)
    }

    @MainActor
    func testLogoutClearsLocalTokens() async throws {
        let config = try configuration()
        let store = MemoryOAuthTokenStore(tokens: StoredOAuthTokens(
            accessToken: "access",
            refreshToken: "refresh",
            expiresAt: Date().addingTimeInterval(300)
        ))
        var revoked = false
        MockOAuthURLProtocol.handler = { request in
            XCTAssertEqual(request.url, config.revocationEndpoint)
            let body = String(data: self.requestBody(request), encoding: .utf8) ?? ""
            XCTAssertTrue(body.contains("token=refresh"))
            XCTAssertTrue(body.contains("token_type_hint=refresh_token"))
            revoked = true
            return (200, Data())
        }
        defer { MockOAuthURLProtocol.handler = nil }
        let session = BetterAuthSession(
            configuration: config,
            tokenStore: store,
            urlSession: makeMockURLSession()
        )
        await session.logout()

        XCTAssertNil(session.accessToken)
        XCTAssertNil(store.tokens)
        XCTAssertTrue(store.didClear)
        XCTAssertTrue(revoked)
    }

    private func configuration() throws -> BetterAuthConfiguration {
        try BetterAuthConfiguration(values: [
            "BetterAuthIssuer": "https://auth.energyhub.local",
            "BetterAuthClientId": "ios-client",
            "BetterAuthAudience": "https://api.energyhub.local",
            "BetterAuthRedirectURI": "com.energyhub.universal://oauth/callback",
        ])
    }

    private func makeMockURLSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockOAuthURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    private func requestBody(_ request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

private final class MemoryOAuthTokenStore: OAuthTokenStore {
    var tokens: StoredOAuthTokens?
    var didClear = false

    init(tokens: StoredOAuthTokens?) {
        self.tokens = tokens
    }

    func load() throws -> StoredOAuthTokens? { tokens }
    func save(_ tokens: StoredOAuthTokens) throws { self.tokens = tokens }
    func clear() throws {
        didClear = true
        tokens = nil
    }
}

private final class MockOAuthURLProtocol: URLProtocol {
    static var handler: ((URLRequest) -> (Int, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let (status, data) = handler(request)
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
