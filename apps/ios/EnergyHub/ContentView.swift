import SwiftUI

struct ContentView: View {
    let site: SiteOverview

    @StateObject private var authSession = Auth0Session()
    @State private var organizations: [Organization] = []
    @State private var isLoadingOrganizations = true
    @State private var organizationsError: String? = nil

    init(site: SiteOverview = exampleSite) {
        self.site = site
    }

    var body: some View {
        NavigationStack {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("EnergyHub Universal")
                        .font(.title)
                        .fontWeight(.bold)
                    Text("MODO DEMO")
                        .font(.caption)
                        .fontWeight(.semibold)
                    Text("Una mirada más clara a tu energía.")
                        .font(.headline)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("DATOS DE EJEMPLO")
                        .font(.caption)
                        .fontWeight(.bold)
                    Text("Estás explorando una demostración")
                        .fontWeight(.semibold)
                    Text("Todos los valores de esta pantalla son datos de ejemplo. No hay equipos conectados.")
                }
                .padding()
                .background(Color.secondary.opacity(0.15))
                .cornerRadius(12)

                VStack(alignment: .leading, spacing: 12) {
                    Text(site.name)
                        .font(.title2)
                        .fontWeight(.bold)
                    Text("Una vista general de cómo se organizará tu información energética.")
                    ForEach(site.readings, id: \.label) { reading in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(reading.label)
                                Spacer()
                                Text(reading.icon)
                            }
                            Text(formatReading(reading.value, unit: reading.unit))
                                .font(.title3)
                                .fontWeight(.semibold)
                            Text(reading.note)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding()
                        .background(Color.secondary.opacity(0.1))
                        .cornerRadius(12)
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Dispositivos")
                        .font(.title2)
                        .fontWeight(.bold)
                    if hasDevices(site.devices) {
                        ForEach(site.devices, id: \.id) { device in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(device.name)
                                    .fontWeight(.semibold)
                                Text(device.kind)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(deviceStatusLabel(device))
                                Text(device.note)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding()
                            .background(Color.secondary.opacity(0.1))
                            .cornerRadius(12)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Aún no hay dispositivos")
                                .fontWeight(.semibold)
                            Text("Cuando la conexión esté disponible, aquí podrás consultar los equipos de tu instalación.")
                        }
                        .padding()
                        .background(Color.secondary.opacity(0.1))
                        .cornerRadius(12)
                    }
                    Text("La incorporación de equipos desde el móvil llegará en una fase posterior.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                // Tu conexión a la API real
                VStack(alignment: .leading, spacing: 12) {
                    Text("Tus organizaciones")
                        .font(.title2)
                        .fontWeight(.bold)

                    if !authSession.isConfigured {
                        Text("Auth0 no está configurado para esta app.")
                            .font(.caption)
                            .foregroundStyle(.red)
                    } else if authSession.accessToken == nil {
                        Button("Iniciar sesión") {
                            Task {
                                await authSession.login()
                                if authSession.accessToken != nil {
                                    await loadOrganizations()
                                }
                            }
                        }
                        .disabled(authSession.isLoading)
                        if authSession.isLoading {
                            ProgressView("Conectando con Auth0…")
                        }
                        if let error = authSession.errorMessage {
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    } else if isLoadingOrganizations {
                        ProgressView("Cargando...")
                    } else if let error = organizationsError {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                    } else if organizations.isEmpty {
                        Text("No tienes organizaciones asignadas.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(organizations, id: \.id) { org in
                            NavigationLink(destination: OrganizationSitesView(organization: org, authToken: authSession.accessToken ?? "")) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(org.name)
                                        .fontWeight(.semibold)
                                    Text(org.role)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding()
                                .background(Color.secondary.opacity(0.1))
                                .cornerRadius(12)
                            }
                        }
                    }

                    if authSession.accessToken != nil {
                        Button("Cerrar sesión") {
                            Task {
                                await authSession.logout()
                                organizations = []
                            }
                        }
                        .disabled(authSession.isLoading)
                    }
                }

                Text("© EnergyHub Universal — PROYECTO EN DESARROLLO")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
        }
        .task {
            await authSession.restoreSession()
            if authSession.accessToken != nil {
                await loadOrganizations()
            } else {
                isLoadingOrganizations = false
            }
        }
    }

    private func loadOrganizations() async {
        isLoadingOrganizations = true
        organizationsError = nil

        do {
            guard let token = authSession.accessToken else {
                organizations = []
                return
            }
            let provider = OrganizationApiProvider(authToken: token)
            let orgs = try await provider.getOrganizations()
            self.organizations = orgs
        } catch {
            if let apiError = error as? ApiClientError {
                self.organizationsError = "\(apiError)"
            } else {
                self.organizationsError = error.localizedDescription
            }
        }

        isLoadingOrganizations = false
    }
}

private struct OrganizationSitesView: View {
    let organization: Organization
    let authToken: String

    @State private var sites: [SiteSummary] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section(organization.name) {
                if isLoading {
                    ProgressView("Cargando sitios…")
                } else if let errorMessage {
                    Text(errorMessage).foregroundStyle(.red)
                } else if sites.isEmpty {
                    ContentUnavailableView("Sin sitios", systemImage: "building.2", description: Text("Esta organización aún no tiene sitios registrados."))
                } else {
                    ForEach(sites) { site in
                        NavigationLink(destination: SiteDetailsView(organization: organization, site: site, authToken: authToken)) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(site.name).fontWeight(.semibold)
                                Text(site.timezone).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Sitios")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadSites() }
        .refreshable { await loadSites() }
    }

    private func loadSites() async {
        isLoading = true
        errorMessage = nil
        do {
            sites = try await SiteApiProvider(authToken: authToken).getSites(organizationID: organization.id)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

private struct SiteDetailsView: View {
    let organization: Organization
    let site: SiteSummary
    let authToken: String

    @State private var overview: SiteOverviewResponse?
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        List {
            if isLoading {
                ProgressView("Cargando resumen…")
            } else if let errorMessage {
                Text(errorMessage).foregroundStyle(.red)
            } else if let overview {
                Section("Lecturas") {
                    if overview.readings.isEmpty {
                        Text("Sin lecturas disponibles").foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(overview.readings.enumerated()), id: \.offset) { _, reading in
                            HStack {
                                Text(reading.label)
                                Spacer()
                                Text(formatReading(reading.value, unit: reading.unit))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section("Dispositivos") {
                    if overview.devices.isEmpty {
                        Text("Sin dispositivos registrados").foregroundStyle(.secondary)
                    } else {
                        ForEach(overview.devices) { device in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(device.name).fontWeight(.semibold)
                                Text(device.kind).font(.caption).foregroundStyle(.secondary)
                                Text(deviceStatusLabel(DeviceSummary(id: device.id, name: device.name, kind: device.kind, status: device.status, note: "")))
                            }
                        }
                    }
                }
                Section("Actualización") {
                    Text(overview.updatedAt ?? "Sin lecturas registradas")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(site.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadOverview() }
        .refreshable { await loadOverview() }
    }

    private func loadOverview() async {
        isLoading = true
        errorMessage = nil
        do {
            overview = try await SiteApiProvider(authToken: authToken).getOverview(organizationID: organization.id, siteID: site.id)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
