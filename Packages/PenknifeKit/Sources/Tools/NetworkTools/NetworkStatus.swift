import Foundation
import Network
import Synchronization

/// The current network path, as `NWPathMonitor` (Network framework)
/// reports it.
///
/// No Wi-Fi network name is shown: reading it needs an entitlement and
/// location permission, which Penknife does not ask for.
public struct NetworkStatusSnapshot: Sendable, Equatable {
    public enum Status: String, Sendable {
        case satisfied, unsatisfied, requiresConnection
    }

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

    public let status: Status
    /// Interfaces the path can use, in the system's order of preference.
    public let interfaces: [Interface]
    public let supportsIPv4: Bool
    public let supportsIPv6: Bool
    public let supportsDNS: Bool
    /// Cellular or a personal hotspot: data may cost money.
    public let isExpensive: Bool
    /// Low Data Mode is on.
    public let isConstrained: Bool

    public init(status: Status, interfaces: [Interface], supportsIPv4: Bool, supportsIPv6: Bool, supportsDNS: Bool, isExpensive: Bool, isConstrained: Bool) {
        self.status = status
        self.interfaces = interfaces
        self.supportsIPv4 = supportsIPv4
        self.supportsIPv6 = supportsIPv6
        self.supportsDNS = supportsDNS
        self.isExpensive = isExpensive
        self.isConstrained = isConstrained
    }

    init(_ path: NWPath) {
        switch path.status {
        case .satisfied: status = .satisfied
        case .requiresConnection: status = .requiresConnection
        default: status = .unsatisfied
        }
        interfaces = path.availableInterfaces.map { interface in
            switch interface.type {
            case .wifi: .wifi
            case .cellular: .cellular
            case .wiredEthernet: .wiredEthernet
            case .loopback: .loopback
            default: .other
            }
        }
        supportsIPv4 = path.supportsIPv4
        supportsIPv6 = path.supportsIPv6
        supportsDNS = path.supportsDNS
        isExpensive = path.isExpensive
        isConstrained = path.isConstrained
    }

    /// The path now: starts a monitor, takes its first update, stops it.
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
        return NetworkStatusSnapshot(path)
    }

    public var statusTitle: String {
        switch status {
        case .satisfied: String(localized: "Connected", bundle: .module)
        case .unsatisfied: String(localized: "Not connected", bundle: .module)
        case .requiresConnection: String(localized: "Connects when needed", bundle: .module)
        }
    }

    public var report: String {
        func yes(_ value: Bool) -> String { value ? String(localized: "Yes", bundle: .module) : String(localized: "No", bundle: .module) }
        return [
            "\(String(localized: "Network")): \(statusTitle)",
            "\(String(localized: "Interfaces")): \(interfaces.isEmpty ? String(localized: "none") : interfaces.map(\.title).joined(separator: ", "))",
            "IPv4: \(yes(supportsIPv4)), IPv6: \(yes(supportsIPv6)), DNS: \(yes(supportsDNS))",
            "\(String(localized: "Expensive")): \(yes(isExpensive)), \(String(localized: "Low Data Mode")): \(yes(isConstrained))",
        ].joined(separator: "\n")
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
