import XCTest
@testable import EnergyHub

final class BetterAuthConfigurationTests: XCTestCase {
    func testAuthProviderDefaultsToAuth0ForRollbackAndRejectsUnknownValues() {
        XCTAssertEqual(NativeAuthProvider.resolve(nil), .auth0)
        XCTAssertEqual(NativeAuthProvider.resolve(" "), .auth0)
        XCTAssertEqual(NativeAuthProvider.resolve("Auth0"), .auth0)
        XCTAssertEqual(NativeAuthProvider.resolve("better-auth"), .betterAuth)
        XCTAssertEqual(NativeAuthProvider.resolve("typo"), .unsupported)
    }

    func testLoadsBetterAuthOAuthSettings() throws {
        let configuration = try BetterAuthConfiguration(values: [
            "BetterAuthIssuer": "https://auth.energyhub.local",
            "BetterAuthClientId": "ios-client",
            "BetterAuthAudience": "https://api.energyhub.local",
            "BetterAuthRedirectURI": "com.energyhub.universal://oauth/callback",
        ])

        XCTAssertEqual(configuration.issuer.absoluteString, "https://auth.energyhub.local")
        XCTAssertEqual(configuration.clientId, "ios-client")
        XCTAssertEqual(configuration.audience, "https://api.energyhub.local")
        XCTAssertEqual(configuration.redirectURI.absoluteString, "com.energyhub.universal://oauth/callback")
        XCTAssertEqual(configuration.authorizationEndpoint.absoluteString, "https://auth.energyhub.local/api/better-auth/oauth2/authorize")
        XCTAssertEqual(configuration.tokenEndpoint.absoluteString, "https://auth.energyhub.local/api/better-auth/oauth2/token")
        XCTAssertEqual(configuration.revocationEndpoint.absoluteString, "https://auth.energyhub.local/api/better-auth/oauth2/revoke")
    }

    func testRejectsMissingOrInsecureSettings() {
        XCTAssertThrowsError(try BetterAuthConfiguration(values: [:]))
        XCTAssertThrowsError(try BetterAuthConfiguration(values: [
            "BetterAuthIssuer": "http://auth.energyhub.local",
            "BetterAuthClientId": "ios-client",
            "BetterAuthAudience": "https://api.energyhub.local",
            "BetterAuthRedirectURI": "com.energyhub.universal://oauth/callback",
        ]))
        XCTAssertThrowsError(try BetterAuthConfiguration(values: [
            "BetterAuthIssuer": "https://auth.energyhub.local",
            "BetterAuthClientId": "ios-client",
            "BetterAuthAudience": "https://api.energyhub.local?target=other",
            "BetterAuthRedirectURI": "com.energyhub.universal://oauth/callback",
        ]))
    }

    func testRejectsCallbackWithWrongSchemeOrPath() {
        for callback in [
            "com.attacker.app://oauth/callback",
            "com.energyhub.universal://oauth/other",
            "https://energyhub.local/oauth/callback",
            "com.energyhub.universal://oauth/callback?next=https://attacker.local",
        ] {
            XCTAssertThrowsError(try BetterAuthConfiguration(values: [
                "BetterAuthIssuer": "https://auth.energyhub.local",
                "BetterAuthClientId": "ios-client",
                "BetterAuthAudience": "https://api.energyhub.local",
                "BetterAuthRedirectURI": callback,
            ]), "Expected callback to be rejected: \(callback)")
        }
    }

    func testPKCEChallengeUsesBase64URLSHA256AndStateIsURLSafe() throws {
        let verifier = OAuthPKCE.generateVerifier()
        let challenge = OAuthPKCE.challenge(for: verifier)

        XCTAssertEqual(verifier.count, 43)
        XCTAssertFalse(verifier.contains("+"))
        XCTAssertFalse(verifier.contains("/"))
        XCTAssertFalse(verifier.contains("="))
        let state = OAuthPKCE.generateState()
        XCTAssertEqual(state.count, 43)
        XCTAssertFalse(state.contains("+"))
        XCTAssertFalse(state.contains("/"))
        XCTAssertFalse(state.contains("="))
        XCTAssertEqual(
            OAuthPKCE.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"),
            "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"
        )
        XCTAssertEqual(challenge.count, 43)
    }

    func testCallbackRequiresMatchingStateAndAuthorizationCode() throws {
        let callback = URL(string: "com.energyhub.universal://oauth/callback?code=auth-code&state=expected")!
        XCTAssertEqual(try OAuthPKCE.authorizationCode(from: callback, expectedState: "expected"), "auth-code")
        XCTAssertThrowsError(try OAuthPKCE.authorizationCode(from: callback, expectedState: "wrong"))
        XCTAssertThrowsError(try OAuthPKCE.authorizationCode(
            from: URL(string: "com.energyhub.universal://oauth/callback?error=access_denied&state=expected")!,
            expectedState: "expected"
        ))
    }
}
