import Foundation

/**
 * Proveedor de organizaciones que llama a la API real.
 *
 * Cuando la URL base de la API no está configurada, devuelve un arreglo vacío
 * para que la UI pueda decidir quedarse en modo demo.
 */
final class OrganizationApiProvider {
    private let client: ApiClient?

    init(authToken: String? = nil) {
        self.client = ApiClient(fromBundle: .main, authToken: authToken)
    }

    func getOrganizations() async throws -> [Organization] {
        guard let client = client else {
            return []
        }
        let data = try await client.get(path: "/v1/organizations")
        let currentUser = try mapCurrentUser(data)
        return currentUser.organizations
    }
}

final class SiteApiProvider {
    private let client: ApiClient?

    init(authToken: String? = nil) {
        self.client = ApiClient(fromBundle: .main, authToken: authToken)
    }

    func getSites(organizationID: String) async throws -> [SiteSummary] {
        guard let client else { throw ApiClientError.baseUrlNotConfigured }
        let path = "/v1/organizations/\(pathSegment(organizationID))/sites"
        let data = try await client.get(path: path)
        return try JSONDecoder().decode(SiteListResponse.self, from: data).items
    }

    func getOverview(organizationID: String, siteID: String) async throws -> SiteOverviewResponse {
        guard let client else { throw ApiClientError.baseUrlNotConfigured }
        let path = "/v1/organizations/\(pathSegment(organizationID))/sites/\(pathSegment(siteID))/overview"
        let data = try await client.get(path: path)
        return try JSONDecoder().decode(SiteOverviewResponse.self, from: data)
    }

    private func pathSegment(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}

/**
 * Indica si la aplicación está configurada para hablar con la API real.
 */
func isApiConfigured() -> Bool {
    readApiBaseurl() != nil
}

private func readApiBaseurl() -> String? {
    Bundle.main.object(forInfoDictionaryKey: "APIBaseURL") as? String
}
