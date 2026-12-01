import Foundation

struct BetterAuthConfiguration {
    let issuer: URL
    let clientId: String
    let audience: String
    let redirectURI: URL
    let authorizationEndpoint: URL
    let tokenEndpoint: URL
    let revocationEndpoint: URL

    init(values: [String: Any]) throws {
        guard let issuerText = Self.nonEmptyString(values["BetterAuthIssuer"]),
              let issuerComponents = URLComponents(string: issuerText),
              issuerComponents.scheme == "https",
              let issuerHost = issuerComponents.host,
              !issuerHost.isEmpty,
              issuerComponents.user == nil,
              issuerComponents.password == nil,
              issuerComponents.query == nil,
              issuerComponents.fragment == nil,
              issuerComponents.path.isEmpty || issuerComponents.path == "/",
              let issuer = issuerComponents.url,
              let clientId = Self.nonEmptyString(values["BetterAuthClientId"]),
              let audience = Self.nonEmptyString(values["BetterAuthAudience"]),
              Self.isHTTPSURL(audience),
              let callbackText = Self.nonEmptyString(values["BetterAuthRedirectURI"]),
              let redirectURI = URL(string: callbackText),
              Self.isExpectedRedirectURI(redirectURI) else {
            throw BetterAuthConfigurationError.invalidConfiguration
        }

        self.issuer = issuer
        self.clientId = clientId
        self.audience = audience
        self.redirectURI = redirectURI
        self.authorizationEndpoint = issuer.appending(path: "api/better-auth/oauth2/authorize")
        self.tokenEndpoint = issuer.appending(path: "api/better-auth/oauth2/token")
        self.revocationEndpoint = issuer.appending(path: "api/better-auth/oauth2/revoke")
    }

    init?(bundle: Bundle = .main) {
        do {
            try self.init(values: bundle.infoDictionary ?? [:])
        } catch {
            return nil
        }
    }

    private static func nonEmptyString(_ value: Any?) -> String? {
        guard let value = value as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func isHTTPSURL(_ value: String) -> Bool {
        guard let components = URLComponents(string: value) else { return false }
        return components.scheme == "https" && components.host != nil &&
            components.user == nil && components.password == nil &&
            components.query == nil && components.fragment == nil
    }

    private static func isExpectedRedirectURI(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return false
        }
        return components.scheme == "com.energyhub.universal" &&
            components.host == "oauth" &&
            components.path == "/callback" &&
            components.user == nil &&
            components.password == nil &&
            components.query == nil &&
            components.fragment == nil
    }
}

enum BetterAuthConfigurationError: Error {
    case invalidConfiguration
}
