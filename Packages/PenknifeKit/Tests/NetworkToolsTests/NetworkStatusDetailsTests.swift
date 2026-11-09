import CoreLocation
import Foundation
import Testing
@testable import NetworkTools
@testable import NetworkToolsUI

// Network Status formats what the device reports: built here from fake
// interfaces, addresses and radio values, never from the real network.

private let wifi = NetworkStatusSnapshot.NetworkInterface(name: "en0", type: .wifi)
private let cellular = NetworkStatusSnapshot.NetworkInterface(name: "pdp_ip0", type: .cellular)

private let deviceAddresses: [LocalAddress] = [
    LocalAddress(interface: "lo0", family: .ipv4, address: "127.0.0.1", isLoopback: true),
    LocalAddress(interface: "en0", family: .ipv6, address: "fe80::1c2b:3a4d%en0"),
    LocalAddress(interface: "en0", family: .ipv6, address: "2a02:1234::5"),
    LocalAddress(interface: "en0", family: .ipv4, address: "192.168.1.20"),
    LocalAddress(interface: "pdp_ip0", family: .ipv4, address: "10.64.3.7"),
    LocalAddress(interface: "awdl0", family: .ipv6, address: "fe80::aa%awdl0"),
    // iOS's own tunnels: link-local only, and Wi-Fi Calling's ipsec.
    LocalAddress(interface: "utun0", family: .ipv6, address: "fe80::ce81:b1c:bd2c:69e%utun0"),
    LocalAddress(interface: "ipsec0", family: .ipv6, address: "2607:fb90::1"),
    LocalAddress(interface: "en2", family: .ipv4, address: "169.254.4.4", isUp: false),
]

private func snapshot(interfaces: [NetworkStatusSnapshot.NetworkInterface] = [wifi, cellular], addresses: [LocalAddress] = deviceAddresses, radio: [String] = []) -> NetworkStatusSnapshot {
    NetworkStatusSnapshot(
        status: .satisfied,
        interfaces: interfaces,
        gateways: ["192.168.1.1"],
        allAddresses: addresses,
        radioTechnologies: radio,
        supportsIPv4: true,
        supportsIPv6: true,
        supportsDNS: true,
        isExpensive: false,
        isConstrained: false,
        isLowPowerMode: true
    )
}

@Test func addressesAreThoseOfTheAvailableInterfacesIPv4First() {
    let status = snapshot()
    #expect(status.addresses.map(\.address) == ["192.168.1.20", "2a02:1234::5", "10.64.3.7"])
    #expect(status.addressTitle(status.addresses[0]) == "Wi-Fi (en0), IPv4")
    #expect(status.addressTitle(status.addresses[1]) == "Wi-Fi (en0), IPv6")
    #expect(status.addressTitle(status.addresses[2]) == "Cellular (pdp_ip0), IPv4")
}

@Test func scopesAreDroppedFromAddresses() {
    #expect(LocalAddress(interface: "en0", family: .ipv6, address: "fe80::1%en0").address == "fe80::1")
    #expect(LocalAddress(interface: "en0", family: .ipv6, address: "fe80::1").isLinkLocal)
    #expect(!LocalAddress(interface: "en0", family: .ipv6, address: "2001:db8::1").isLinkLocal)
}

@Test func theInterfaceInUseIsTheFirstThePathPrefers() {
    #expect(snapshot().primaryInterface == wifi)
    #expect(snapshot(interfaces: [cellular, wifi]).primaryInterface?.type.title == "Cellular")
    #expect(snapshot(interfaces: []).primaryInterface == nil)
}

@Test func iOSsOwnTunnelsAreNotAVPN() {
    #expect(!snapshot().isVPNActive)
}

@Test func aTunnelWithAnAddressOrInThePathIsAVPN() {
    let tunnel = deviceAddresses + [LocalAddress(interface: "utun4", family: .ipv4, address: "10.8.0.2")]
    #expect(snapshot(addresses: tunnel).isVPNActive)
    let inPath = [NetworkStatusSnapshot.NetworkInterface(name: "utun4", type: .other), wifi]
    #expect(snapshot(interfaces: inPath).isVPNActive)
    #expect(snapshot(addresses: tunnel).report.contains("VPN: On"))
}

@Test func radioTechnologiesReadPlainlyOnceEach() {
    let status = snapshot(radio: ["CTRadioAccessTechnologyNR", "CTRadioAccessTechnologyLTE", "CTRadioAccessTechnologyNR"])
    #expect(status.radioTechnologyTitles == ["5G", "LTE"])
    #expect(NetworkStatusSnapshot.radioTechnologyTitle("CTRadioAccessTechnologyNRNSA") == "5G NSA")
    #expect(NetworkStatusSnapshot.radioTechnologyTitle("CTRadioAccessTechnologyWCDMA") == "3G (WCDMA)")
    // A value added in a later iOS keeps its own name.
    #expect(NetworkStatusSnapshot.radioTechnologyTitle("CTRadioAccessTechnology6G") == "6G")
    #expect(snapshot().radioTechnologyTitles.isEmpty)
}

@Test func theReportHasTheNewDetailsButNoWiFiName() {
    let report = snapshot(radio: ["CTRadioAccessTechnologyLTE"]).report
    #expect(report.contains("Router: 192.168.1.1"))
    #expect(report.contains("VPN: Off"))
    #expect(report.contains("Cellular: LTE"))
    #expect(report.contains("Wi-Fi (en0), IPv4: 192.168.1.20"))
    #expect(report.contains("Low Power Mode: On"))
    #expect(!report.contains("127.0.0.1"))
    #expect(!report.contains("fe80"))
}

// MARK: - Wi-Fi name

@Test func theWiFiNameNeedsPreciseLocation() {
    #expect(WiFiNameState.result(authorization: .authorizedWhenInUse, accuracy: .fullAccuracy, ssid: "Home") == .shown("Home"))
    #expect(WiFiNameState.result(authorization: .authorizedWhenInUse, accuracy: .reducedAccuracy, ssid: nil) == .approximate)
    #expect(WiFiNameState.result(authorization: .denied, accuracy: .fullAccuracy, ssid: nil) == .denied)
    #expect(WiFiNameState.result(authorization: .restricted, accuracy: .fullAccuracy, ssid: nil) == .denied)
    #expect(WiFiNameState.result(authorization: .authorizedWhenInUse, accuracy: .fullAccuracy, ssid: nil) == .unavailable)
    #expect(WiFiNameState.result(authorization: .authorizedWhenInUse, accuracy: .fullAccuracy, ssid: "") == .unavailable)
}

@Test func onlySettingsProblemsOfferOpenSettings() {
    #expect(WiFiNameState.approximate.offersSettings)
    #expect(WiFiNameState.denied.offersSettings)
    #expect(!WiFiNameState.notOnWiFi.offersSettings)
    #expect(!WiFiNameState.unavailable.offersSettings)
    #expect(WiFiNameState.idle.message == nil)
    #expect(WiFiNameState.shown("Home").message == nil)
    #expect(WiFiNameState.notOnWiFi.message == "Not connected to Wi-Fi.")
}

@MainActor
@Test func withoutWiFiNoLocationIsAskedFor() async {
    let reader = WiFiNameReader()
    await reader.show(isOnWiFi: false)
    #expect(reader.state == .notOnWiFi)
    reader.reset()
    #expect(reader.state == .idle)
}

// MARK: - Validation on submit (R4-10)

@MainActor
@Test func aHostIsCheckedOnlyWhenRunIsTapped() {
    let draft = DNSLookupDraft()
    #expect(!draft.canRun)

    draft.host = "hello"
    // Typing: Look Up is enabled and nothing is flagged.
    #expect(draft.canRun)
    #expect(draft.validation.problem == nil)

    // Tapping: the problem shows, and nothing runs.
    #expect(!draft.submit())
    #expect(draft.validation.problem?.errorDescription == "Enter a full address, like apple.com.")

    // Editing clears it at once.
    draft.host = "hello.com"
    #expect(draft.validation.problem == nil)
    #expect(draft.submit())
}

@MainActor
@Test func everyHostFieldWaitsForTheTap() {
    let https = HTTPInspectorDraft(address: "http://example.com")
    #expect(https.canRun)
    #expect(https.validation.problem == nil)
    #expect(!https.submit())
    #expect(https.validation.problem != nil)
    https.address = "https://example.com"
    #expect(https.validation.problem == nil)
    #expect(https.submit())

    let tcp = TCPLatencyDraft()
    tcp.host = "localhost"
    #expect(tcp.canRun)
    #expect(tcp.validation.problem == nil)
    #expect(!tcp.submit())
    #expect(tcp.validation.problem != nil)
    tcp.host = "localhost2"
    #expect(tcp.validation.problem == nil)

    // Typing the same text again isn't an edit.
    #expect(!tcp.submit())
    tcp.host = tcp.host
    #expect(tcp.validation.problem != nil)
}
