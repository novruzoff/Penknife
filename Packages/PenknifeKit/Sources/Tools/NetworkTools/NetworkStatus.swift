import CoreTelephony
import Darwin
import Foundation
import Network
import Synchronization

/// The iPhone's network state now, read only from the device itself:
///
/// - The path, from `NWPathMonitor` (Network): status, the available
///   interfaces (`NWPath.availableInterfaces`, each an `NWInterface` with
///   `name` and `type`), the routers (`NWPath.gateways`), and whether it
///   supports IPv4, IPv6 and DNS, is expensive, or is limited by Low Data
///   Mode (`isConstrained`).
/// - The local addresses of those interfaces, from `getifaddrs(_:)` with
///   `getnameinfo(_:_:_:_:_:_:_:)` (``LocalAddress``).
/// - The cellular radio technology,
///   `CTTelephonyNetworkInfo.serviceCurrentRadioAccessTechnology`
///   (CoreTelephony), per SIM.
/// - Low Power Mode, `ProcessInfo.isLowPowerModeEnabled`.
///
/// None of these sends anything on the network, contacts a server or
/// triggers the Local Network prompt. The Wi-Fi network name is not here:
/// it needs location permission and is read only on request, by the screen.
public struct NetworkStatusSnapshot: Sendable, Equatable {
    public enum Status: String, Sendable {
        case satisfied, unsatisfied, requiresConnection
    }

    /// What kind of interface a network interface is.
    public enum Interface: String, Sendable, CaseIterable {
        case wifi, cellular, wiredEthernet, loopback, other

        public var title: String {
            switch self {
            case .wifi: String(localized: "Wi-Fi", bundle: .module)
            case .cellular: String(localized: "Cellular", bundle: .module)
            case .wiredEthernet: String(localized: "Ethernet", bundle: .module)
            case .loopback: String(localized: "Loopback", bundle: .module)
            case .other: String(localized: "Other (such as VPN)", bundle: .module)
            }
        }
    }

    /// One interface the path can use, e.g. Wi-Fi on `en0`.
    public struct NetworkInterface: Sendable, Equatable {
        /// The BSD name, e.g. "en0" or "pdp_ip0".
        public let name: String
        public let type: Interface

        public init(name: String, type: Interface) {
            self.name = name
            self.type = type
        }

        /// E.g. "Wi-Fi (en0)".
        public var title: String {
            String(localized: "\(type.title) (\(name))", bundle: .module)
        }
    }

    public let status: Status
    /// Interfaces the path can use, in the system's order of preference.
    public let interfaces: [NetworkInterface]
    /// The routers' addresses, e.g. "192.168.1.1".
    public let gateways: [String]
    /// The addresses of the available interfaces, in their order, IPv4
    /// first; link-local IPv6 addresses (fe80::) are left out.
    public let addresses: [LocalAddress]
    /// Whether traffic goes through a VPN tunnel (see
    /// ``LocalAddress/isVPNActive(_:interfaces:)``).
    public let isVPNActive: Bool
    /// Each SIM's radio technology as CoreTelephony names it, e.g.
    /// `CTRadioAccessTechnologyLTE`; empty without cellular service.
    public let radioTechnologies: [String]
    public let supportsIPv4: Bool
    public let supportsIPv6: Bool
    public let supportsDNS: Bool
    /// Cellular or a personal hotspot: data may cost money.
    public let isExpensive: Bool
    /// Low Data Mode is on.
    public let isConstrained: Bool
    /// Low Power Mode is on.
    public let isLowPowerMode: Bool

    /// - Parameter allAddresses: Every address on the iPhone, as
    ///   ``LocalAddress/current()`` reads them; only those of `interfaces`
    ///   are kept.
    public init(
        status: Status,
        interfaces: [NetworkInterface],
        gateways: [String] = [],
        allAddresses: [LocalAddress] = [],
        radioTechnologies: [String] = [],
        supportsIPv4: Bool,
        supportsIPv6: Bool,
        supportsDNS: Bool,
        isExpensive: Bool,
        isConstrained: Bool,
        isLowPowerMode: Bool = false
    ) {
        self.status = status
        self.interfaces = interfaces
        self.gateways = gateways
        self.addresses = LocalAddress.shown(allAddresses, interfaces: interfaces)
        self.isVPNActive = LocalAddress.isVPNActive(allAddresses, interfaces: interfaces)
        self.radioTechnologies = radioTechnologies
        self.supportsIPv4 = supportsIPv4
        self.supportsIPv6 = supportsIPv6
        self.supportsDNS = supportsDNS
        self.isExpensive = isExpensive
        self.isConstrained = isConstrained
        self.isLowPowerMode = isLowPowerMode
    }

    /// The state now: starts a path monitor, takes its first update, stops
    /// it, and reads the rest from the device.
    public static func current() async -> NetworkStatusSnapshot {
        let monitor = NWPathMonitor()
        let queue = DispatchQueue(label: "penknife.path")
        let path: NWPath = await withCheckedContinuation { continuation in
            let resumed = AtomicFlag()
            monitor.pathUpdateHandler = { path in
                guard resumed.setIfFirst() else { return }
                continuation.resume(returning: path)
            }
            monitor.start(queue: queue)
        }
        monitor.cancel()

        let status: Status = switch path.status {
        case .satisfied: .satisfied
        case .requiresConnection: .requiresConnection
        default: .unsatisfied
        }
        let interfaces = path.availableInterfaces.map { interface in
            NetworkInterface(name: interface.name, type: Interface(interface.type))
        }
        // Sorted by service, so dual-SIM phones list them the same way each time.
        let radio = CTTelephonyNetworkInfo().serviceCurrentRadioAccessTechnology ?? [:]
        return NetworkStatusSnapshot(
            status: status,
            interfaces: interfaces,
            gateways: path.gateways.compactMap(Self.address(of:)),
            allAddresses: LocalAddress.current(),
            radioTechnologies: radio.keys.sorted().compactMap { radio[$0] },
            supportsIPv4: path.supportsIPv4,
            supportsIPv6: path.supportsIPv6,
            supportsDNS: path.supportsDNS,
            isExpensive: path.isExpensive,
            isConstrained: path.isConstrained,
            isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled
        )
    }

    /// A gateway endpoint's address without its port or scope.
    static func address(of endpoint: NWEndpoint) -> String? {
        guard case .hostPort(let host, _) = endpoint else { return nil }
        let text: String = switch host {
        case .ipv4(let address): "\(address)"
        case .ipv6(let address): "\(address)"
        case .name(let name, _): name
        @unknown default: "\(host)"
        }
        return LocalAddress.withoutScope(text)
    }

    public var statusTitle: String {
        switch status {
        case .satisfied: String(localized: "Connected", bundle: .module)
        case .unsatisfied: String(localized: "Not connected", bundle: .module)
        case .requiresConnection: String(localized: "Connects when needed", bundle: .module)
        }
    }

    /// The interface in use: the first the path prefers.
    public var primaryInterface: NetworkInterface? { interfaces.first }

    /// The cellular technologies in use, e.g. ["5G"], or ["5G", "LTE"]
    /// with two SIMs; each once.
    public var radioTechnologyTitles: [String] {
        var seen = Set<String>()
        return radioTechnologies.map(Self.radioTechnologyTitle).filter { seen.insert($0).inserted }
    }

    /// A readable name for a `CTRadioAccessTechnology` value.
    public static func radioTechnologyTitle(_ technology: String) -> String {
        switch technology {
        case CTRadioAccessTechnologyNR: "5G"
        case CTRadioAccessTechnologyNRNSA: "5G NSA"
        case CTRadioAccessTechnologyLTE: "LTE"
        case CTRadioAccessTechnologyeHRPD: "eHRPD"
        case CTRadioAccessTechnologyCDMAEVDORev0, CTRadioAccessTechnologyCDMAEVDORevA, CTRadioAccessTechnologyCDMAEVDORevB: "CDMA EV-DO"
        case CTRadioAccessTechnologyCDMA1x: "CDMA 1x"
        case CTRadioAccessTechnologyHSUPA: "3G (HSUPA)"
        case CTRadioAccessTechnologyHSDPA: "3G (HSDPA)"
        case CTRadioAccessTechnologyWCDMA: "3G (WCDMA)"
        case CTRadioAccessTechnologyEdge: "EDGE"
        case CTRadioAccessTechnologyGPRS: "GPRS"
        default:
            technology.hasPrefix("CTRadioAccessTechnology")
                ? String(technology.dropFirst("CTRadioAccessTechnology".count))
                : technology
        }
    }

    /// The label for one address row, e.g. "Wi-Fi (en0), IPv4".
    public func addressTitle(_ address: LocalAddress) -> String {
        let interface = interfaces.first { $0.name == address.interface }?.title ?? address.interface
        return String(localized: "\(interface), \(address.family.title)", bundle: .module)
    }

    public var report: String {
        func yes(_ value: Bool) -> String { value ? String(localized: "Yes", bundle: .module) : String(localized: "No", bundle: .module) }
        func on(_ value: Bool) -> String { value ? String(localized: "On", bundle: .module) : String(localized: "Off", bundle: .module) }
        let none = String(localized: "none", bundle: .module)
        var lines = [
            "\(String(localized: "Network", bundle: .module)): \(statusTitle)",
            "\(String(localized: "Interface", bundle: .module)): \(primaryInterface?.type.title ?? none)",
            "\(String(localized: "Interfaces", bundle: .module)): \(interfaces.isEmpty ? none : interfaces.map(\.title).joined(separator: ", "))",
            "\(String(localized: "Router", bundle: .module)): \(gateways.isEmpty ? none : gateways.joined(separator: ", "))",
            "VPN: \(on(isVPNActive))",
        ]
        if !radioTechnologyTitles.isEmpty {
            lines.append("\(String(localized: "Cellular", bundle: .module)): \(radioTechnologyTitles.joined(separator: ", "))")
        }
        lines += addresses.map { "\(addressTitle($0)): \($0.address)" }
        lines += [
            "IPv4: \(yes(supportsIPv4)), IPv6: \(yes(supportsIPv6)), DNS: \(yes(supportsDNS))",
            "\(String(localized: "Expensive", bundle: .module)): \(yes(isExpensive)), \(String(localized: "Low Data Mode", bundle: .module)): \(yes(isConstrained))",
            "\(String(localized: "Low Power Mode", bundle: .module)): \(on(isLowPowerMode))",
        ]
        return lines.joined(separator: "\n")
    }
}

extension NetworkStatusSnapshot.Interface {
    init(_ type: NWInterface.InterfaceType) {
        switch type {
        case .wifi: self = .wifi
        case .cellular: self = .cellular
        case .wiredEthernet: self = .wiredEthernet
        case .loopback: self = .loopback
        default: self = .other
        }
    }
}

/// One address on one of the iPhone's own network interfaces.
public struct LocalAddress: Sendable, Equatable {
    public enum Family: Sendable, Equatable {
        case ipv4, ipv6

        public var title: String {
            switch self {
            case .ipv4: "IPv4"
            case .ipv6: "IPv6"
            }
        }
    }

    /// The interface's BSD name, e.g. "en0".
    public let interface: String
    public let family: Family
    /// The numeric address, without a "%en0" scope.
    public let address: String
    /// The interface is up and running.
    public let isUp: Bool
    public let isLoopback: Bool

    public init(interface: String, family: Family, address: String, isUp: Bool = true, isLoopback: Bool = false) {
        self.interface = interface
        self.family = family
        self.address = Self.withoutScope(address)
        self.isUp = isUp
        self.isLoopback = isLoopback
    }

    /// An IPv6 address only valid on its own link (fe80::/10).
    public var isLinkLocal: Bool {
        guard family == .ipv6 else { return false }
        let lower = address.lowercased()
        return ["fe8", "fe9", "fea", "feb"].contains { lower.hasPrefix($0) }
    }

    /// Names that tunnel interfaces have: `utun` (Network Extension VPNs),
    /// `ipsec` (IKEv2 and IPsec), `ppp`, `tun` and `tap`.
    static let tunnelPrefixes = ["utun", "ipsec", "ppp", "tun", "tap"]

    var isTunnel: Bool { Self.tunnelPrefixes.contains { interface.hasPrefix($0) } }

    /// Every address on the iPhone, from `getifaddrs(_:)`. Reads the
    /// device's own configuration only; nothing is sent.
    public static func current() -> [LocalAddress] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [] }
        defer { freeifaddrs(list) }
        var result: [LocalAddress] = []
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }).map(\.pointee) {
            guard let socketAddress = entry.ifa_addr else { continue }
            let family: Family
            switch Int32(socketAddress.pointee.sa_family) {
            case AF_INET: family = .ipv4
            case AF_INET6: family = .ipv6
            default: continue
            }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(socketAddress, socklen_t(socketAddress.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let flags = Int32(entry.ifa_flags)
            result.append(LocalAddress(
                interface: String(cString: entry.ifa_name),
                family: family,
                address: host.withUnsafeBufferPointer { String(cString: $0.baseAddress!) },
                isUp: flags & IFF_UP != 0 && flags & IFF_RUNNING != 0,
                isLoopback: flags & IFF_LOOPBACK != 0
            ))
        }
        return result
    }

    /// The addresses worth showing: those of `interfaces`, in their order,
    /// IPv4 before IPv6, without loopback, down or link-local ones.
    static func shown(_ addresses: [LocalAddress], interfaces: [NetworkStatusSnapshot.NetworkInterface]) -> [LocalAddress] {
        interfaces.flatMap { interface in
            let own = addresses.filter { $0.interface == interface.name && $0.isUp && !$0.isLoopback && !$0.isLinkLocal }
            return own.filter { $0.family == .ipv4 } + own.filter { $0.family == .ipv6 }
        }
    }

    /// Whether a VPN is on: the path can use a tunnel interface, or a
    /// `utun`, `ppp`, `tun` or `tap` interface is up with an IPv4 or a
    /// routable IPv6 address. iOS keeps a few `utun` interfaces of its own
    /// with link-local addresses only, and `ipsec` interfaces with routable
    /// addresses for Wi-Fi Calling, so those count only in the path.
    public static func isVPNActive(_ addresses: [LocalAddress], interfaces: [NetworkStatusSnapshot.NetworkInterface]) -> Bool {
        let tunnelInPath = interfaces.contains { interface in
            interface.type == .other && tunnelPrefixes.contains { interface.name.hasPrefix($0) }
        }
        let tunnelWithAddress = addresses.contains {
            $0.isTunnel && !$0.interface.hasPrefix("ipsec") && $0.isUp && !$0.isLinkLocal
        }
        return tunnelInPath || tunnelWithAddress
    }

    /// `text` without a "%en0" zone, as IPv6 addresses carry.
    static func withoutScope(_ text: String) -> String {
        text.split(separator: "%", maxSplits: 1).first.map(String.init) ?? text
    }
}

/// A flag that can be set once from any thread.
private final class AtomicFlag: Sendable {
    private let value = Mutex(false)

    /// Sets the flag; returns whether this call was the first.
    func setIfFirst() -> Bool {
        value.withLock { set in
            defer { set = true }
            return !set
        }
    }
}
