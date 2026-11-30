import XCTest
@testable import EnergyHub

final class SitePresentationTests: XCTestCase {
    func testFormatReadingWithValueAndUnit() {
        XCTAssertEqual(formatReading(1.24, unit: "kW"), "1,24 kW")
    }

    func testFormatReadingWithValuePercent() {
        XCTAssertEqual(formatReading(72, unit: "%"), "72 %")
    }

    func testFormatReadingNilValueShowsDash() {
        XCTAssertEqual(formatReading(nil, unit: "kW"), "—")
    }

    func testFormatReadingNilValueNoUnitShowsDash() {
        XCTAssertEqual(formatReading(nil, unit: ""), "—")
    }

    func testDeviceStatusLabelWithStatus() {
        let device = DeviceSummary(id: "dev-inversor-1", name: "Inversor solar", kind: "inversor", status: "En línea", note: "Valor de ejemplo")
        XCTAssertEqual(deviceStatusLabel(device), "En línea")
    }

    func testDeviceStatusLabelNilStatusShowsNoData() {
        let device = DeviceSummary(id: "dev-bateria-1", name: "Batería doméstica", kind: "batería", status: nil, note: "Valor de ejemplo")
        XCTAssertEqual(deviceStatusLabel(device), "Sin datos disponibles")
    }

    func testDeviceStatusLabelBlankStatusShowsNoData() {
        let device = DeviceSummary(id: "dev-x", name: "Equipo", kind: "otro", status: "   ", note: "Valor de ejemplo")
        XCTAssertEqual(deviceStatusLabel(device), "Sin datos disponibles")
    }

    func testHasDevicesEmptyIsFalse() {
        XCTAssertFalse(hasDevices([]))
    }

    func testHasDevicesNonEmptyIsTrue() {
        XCTAssertTrue(hasDevices(exampleSite.devices))
    }

    func testExampleSiteHasExpectedContent() {
        XCTAssertEqual(exampleSite.name, "Casa de ejemplo")
        XCTAssertEqual(exampleSite.readings.count, 4)
        XCTAssertEqual(exampleSite.devices.count, 2)
    }

    func testDecodesOrganizationSites() throws {
        let data = Data(#"{"items":[{"id":"11111111-1111-4111-8111-111111111111","name":"Casa de prueba","timezone":"America/New_York"}]}"#.utf8)

        let response = try JSONDecoder().decode(SiteListResponse.self, from: data)

        XCTAssertEqual(response.items.count, 1)
        XCTAssertEqual(response.items[0].id, "11111111-1111-4111-8111-111111111111")
        XCTAssertEqual(response.items[0].name, "Casa de prueba")
        XCTAssertEqual(response.items[0].timezone, "America/New_York")
    }

    func testDecodesEmptySiteList() throws {
        let response = try JSONDecoder().decode(SiteListResponse.self, from: Data(#"{"items":[]}"#.utf8))

        XCTAssertTrue(response.items.isEmpty)
    }

    func testDecodesSiteOverviewWithoutRealReadings() throws {
        let data = Data(#"{"site":{"id":"11111111-1111-4111-8111-111111111111","name":"Casa de prueba","timezone":"America/New_York"},"readings":[],"devices":[],"updatedAt":null}"#.utf8)

        let response = try JSONDecoder().decode(SiteOverviewResponse.self, from: data)

        XCTAssertEqual(response.site.name, "Casa de prueba")
        XCTAssertTrue(response.readings.isEmpty)
        XCTAssertTrue(response.devices.isEmpty)
        XCTAssertNil(response.updatedAt)
    }
}
