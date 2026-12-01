import AuthenticationServices
import Combine
import Foundation
import Security
import UIKit

@MainActor
final class BetterAuthSession: ObservableObject {
    @Published private(set) var accessToken: String?
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?

    private let configuration: BetterAuthConfiguration?
    private let tokenStore: OAuthTokenStore
    private let urlSession: URLSession
    private var browserSession: ASWebAuthenticationSession?

    var isConfigured: Bool { configuration != nil }

    init(
        configuration: BetterAuthConfiguration? = BetterAuthConfiguration(bundle: .main),
        tokenStore: OAuthTokenStore = KeychainOAuthTokenStore(),
        urlSession: URLSession = .shared
    ) {
        self.configuration = configuration
        self.tokenStore = tokenStore
        self.urlSession = urlSession
    }

    func restoreSession() async {
        guard configuration != nil else { return }
        do {
            guard var tokens = try tokenStore.load() else { return }
            if tokens.expiresAt <= Date().addingTimeInterval(30) {
                tokens = try await refresh(tokens)
                try tokenStore.save(tokens)
            }
            accessToken = tokens.accessToken
        } catch {
            accessToken = nil
        }
    }

    func login() async {
        guard let configuration else {
            errorMessage = "Better Auth no está configurado en esta app."
            return
        }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let verifier = OAuthPKCE.generateVerifier()
            let state = OAuthPKCE.generateState()
            let callback = try await authorize(
                configuration: configuration,
                verifier: verifier,
                state: state
            )
            let code = try OAuthPKCE.authorizationCode(from: callback, expectedState: state)
            let tokens = try await exchange(
                configuration: configuration,
                grant: [
                    "grant_type": "authorization_code",
                    "client_id": configuration.clientId,
                    "code": code,
                    "redirect_uri": configuration.redirectURI.absoluteString,
                    "code_verifier": verifier,
                ]
            )
            try tokenStore.save(tokens)
            accessToken = tokens.accessToken
        } catch {
            accessToken = nil
            errorMessage = "No se pudo iniciar sesión. Inténtalo de nuevo."
        }
    }

    func logout() async {
        if let configuration, let tokens = try? tokenStore.load(),
           let refreshToken = tokens.refreshToken {
            var request = URLRequest(url: configuration.revocationEndpoint)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = [
                "client_id=\(configuration.clientId.formURLEncoded)",
                "token=\(refreshToken.formURLEncoded)",
                "token_type_hint=refresh_token",
            ].joined(separator: "&").data(using: .utf8)
            _ = try? await urlSession.data(for: request)
        }
        do {
            try tokenStore.clear()
            errorMessage = nil
        } catch {
            errorMessage = "No se pudieron borrar las credenciales guardadas."
        }
        accessToken = nil
    }

    private func authorize(
        configuration: BetterAuthConfiguration,
        verifier: String,
        state: String
    ) async throws -> URL {
        var components = URLComponents(url: configuration.authorizationEndpoint, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: configuration.clientId),
            URLQueryItem(name: "redirect_uri", value: configuration.redirectURI.absoluteString),
            URLQueryItem(name: "scope", value: "openid profile email offline_access"),
            URLQueryItem(name: "resource", value: configuration.audience),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: OAuthPKCE.challenge(for: verifier)),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
        ]
        guard let url = components?.url else { throw BetterAuthSessionError.invalidAuthorizationURL }

        return try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: url,
                callbackURLScheme: configuration.redirectURI.scheme
            ) { callbackURL, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let callbackURL {
                    continuation.resume(returning: callbackURL)
                } else {
                    continuation.resume(throwing: BetterAuthSessionError.missingCallback)
                }
            }
            session.presentationContextProvider = AuthenticationPresentationAnchor.shared
            session.prefersEphemeralWebBrowserSession = false
            browserSession = session
            guard session.start() else {
                browserSession = nil
                continuation.resume(throwing: BetterAuthSessionError.browserUnavailable)
                return
            }
        }
    }

    private func exchange(
        configuration: BetterAuthConfiguration,
        grant: [String: String]
    ) async throws -> StoredOAuthTokens {
        var request = URLRequest(url: configuration.tokenEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = grant
            .sorted { $0.key < $1.key }
            .map { key, value in
                "\(key.formURLEncoded)=\(value.formURLEncoded)"
            }
            .joined(separator: "&")
            .data(using: .utf8)

        let (data, response) = try await urlSession.data(for: request)
        guard let response = response as? HTTPURLResponse,
              (200..<300).contains(response.statusCode) else {
            throw BetterAuthSessionError.tokenExchangeFailed
        }
        let payload = try JSONDecoder().decode(OAuthTokenResponse.self, from: data)
        guard payload.tokenType.caseInsensitiveCompare("Bearer") == .orderedSame,
              !payload.accessToken.isEmpty,
              payload.expiresIn > 0 else {
            throw BetterAuthSessionError.invalidTokenResponse
        }
        return StoredOAuthTokens(
            accessToken: payload.accessToken,
            refreshToken: payload.refreshToken,
            expiresAt: Date().addingTimeInterval(TimeInterval(payload.expiresIn))
        )
    }

    private func refresh(_ tokens: StoredOAuthTokens) async throws -> StoredOAuthTokens {
        guard let configuration, let refreshToken = tokens.refreshToken else {
            throw BetterAuthSessionError.refreshUnavailable
        }
        let refreshed = try await exchange(configuration: configuration, grant: [
            "grant_type": "refresh_token",
            "client_id": configuration.clientId,
            "refresh_token": refreshToken,
            "resource": configuration.audience,
        ])
        return StoredOAuthTokens(
            accessToken: refreshed.accessToken,
            refreshToken: refreshed.refreshToken ?? refreshToken,
            expiresAt: refreshed.expiresAt
        )
    }
}

private struct OAuthTokenResponse: Decodable {
    let accessToken: String
    let tokenType: String
    let expiresIn: Int
    let refreshToken: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case tokenType = "token_type"
        case expiresIn = "expires_in"
        case refreshToken = "refresh_token"
    }
}

struct StoredOAuthTokens: Codable {
    let accessToken: String
    let refreshToken: String?
    let expiresAt: Date
}

protocol OAuthTokenStore {
    func load() throws -> StoredOAuthTokens?
    func save(_ tokens: StoredOAuthTokens) throws
    func clear() throws
}

struct KeychainOAuthTokenStore: OAuthTokenStore {
    private let service = "com.energyhub.universal.oauth"
    private let account = "better-auth"

    func load() throws -> StoredOAuthTokens? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw KeychainOAuthTokenStoreError.operationFailed(status)
        }
        return try JSONDecoder().decode(StoredOAuthTokens.self, from: data)
    }

    func save(_ tokens: StoredOAuthTokens) throws {
        let data = try JSONEncoder().encode(tokens)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var query = baseQuery
            attributes.forEach { query[$0.key] = $0.value }
            let addStatus = SecItemAdd(query as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw KeychainOAuthTokenStoreError.operationFailed(addStatus)
            }
        } else if status != errSecSuccess {
            throw KeychainOAuthTokenStoreError.operationFailed(status)
        }
    }

    func clear() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainOAuthTokenStoreError.operationFailed(status)
        }
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}

private enum KeychainOAuthTokenStoreError: Error {
    case operationFailed(OSStatus)
}

private enum BetterAuthSessionError: Error {
    case invalidAuthorizationURL
    case missingCallback
    case browserUnavailable
    case tokenExchangeFailed
    case invalidTokenResponse
    case refreshUnavailable
}

private final class AuthenticationPresentationAnchor: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = AuthenticationPresentationAnchor()

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow) ?? UIWindow()
    }
}

private extension String {
    var formURLEncoded: String {
        let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._*")
        return addingPercentEncoding(withAllowedCharacters: unreserved) ?? self
    }
}
