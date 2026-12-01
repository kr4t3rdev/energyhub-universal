import CryptoKit
import Foundation
import Security

enum OAuthPKCE {
    static func generateVerifier() -> String {
        base64URL(randomBytes(count: 32))
    }

    static func generateState() -> String {
        base64URL(randomBytes(count: 32))
    }

    static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    static func authorizationCode(from callback: URL, expectedState: String) throws -> String {
        guard let components = URLComponents(url: callback, resolvingAgainstBaseURL: false),
              components.scheme == "com.energyhub.universal",
              components.host == "oauth",
              components.path == "/callback" else {
            throw OAuthPKCEError.invalidCallback
        }

        let values = Dictionary(
            components.queryItems?.map { ($0.name, $0.value ?? "") } ?? [],
            uniquingKeysWith: { first, _ in first }
        )
        guard values["state"] == expectedState else {
            throw OAuthPKCEError.stateMismatch
        }
        guard values["error"] == nil, let code = values["code"], !code.isEmpty else {
            throw OAuthPKCEError.authorizationDenied
        }
        return code
    }

    private static func randomBytes(count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        let result = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        precondition(result == errSecSuccess, "Secure random generation failed")
        return Data(bytes)
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

enum OAuthPKCEError: Error {
    case invalidCallback
    case stateMismatch
    case authorizationDenied
}
