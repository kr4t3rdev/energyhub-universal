import Combine
import Foundation

enum NativeAuthProvider: Equatable {
    case auth0
    case betterAuth
    case unsupported

    static func resolve(_ value: String?) -> NativeAuthProvider {
        switch value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case nil, "":
            return .auth0
        case "auth0":
            return .auth0
        case "better-auth":
            return .betterAuth
        default:
            return .unsupported
        }
    }
}

@MainActor
final class AuthSession: ObservableObject {
    @Published private(set) var accessToken: String?
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?

    private let auth0Session: Auth0Session?
    private let betterAuthSession: BetterAuthSession?

    var isConfigured: Bool {
        auth0Session?.isConfigured ?? betterAuthSession?.isConfigured ?? false
    }

    init(bundle: Bundle = .main) {
        switch NativeAuthProvider.resolve(bundle.infoDictionary?["AuthProvider"] as? String) {
        case .betterAuth:
            auth0Session = nil
            betterAuthSession = BetterAuthSession()
        case .auth0:
            auth0Session = Auth0Session()
            betterAuthSession = nil
        case .unsupported:
            auth0Session = nil
            betterAuthSession = nil
        }
    }

    func restoreSession() async {
        if let auth0Session {
            await auth0Session.restoreSession()
            accessToken = auth0Session.accessToken
        } else if let betterAuthSession {
            await betterAuthSession.restoreSession()
            accessToken = betterAuthSession.accessToken
        }
    }

    func login() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        if let auth0Session {
            await auth0Session.login()
            accessToken = auth0Session.accessToken
            errorMessage = auth0Session.errorMessage
        } else if let betterAuthSession {
            await betterAuthSession.login()
            accessToken = betterAuthSession.accessToken
            errorMessage = betterAuthSession.errorMessage
        } else {
            errorMessage = "El proveedor de autenticación no está configurado."
        }
    }

    func logout() async {
        if let auth0Session {
            await auth0Session.logout()
            errorMessage = auth0Session.errorMessage
        } else if let betterAuthSession {
            await betterAuthSession.logout()
            errorMessage = betterAuthSession.errorMessage
        }
        accessToken = nil
    }
}
