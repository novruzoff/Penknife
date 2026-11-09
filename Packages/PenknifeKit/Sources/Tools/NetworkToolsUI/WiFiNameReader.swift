import CoreLocation
import Foundation
import NetworkExtension
import Observation

/// What the Wi-Fi Name row shows.
enum WiFiNameState: Equatable {
    /// Nothing asked yet: the Show Wi-Fi Name button.
    case idle
    /// Waiting for the location answer or the system.
    case asking
    /// The network's name. Kept only in the screen's memory: never saved,
    /// logged or put in the report.
    case shown(String)
    /// The iPhone isn't on Wi-Fi, so location was not asked for.
    case notOnWiFi
    /// Location is allowed, but Precise Location is off.
    case approximate
    /// Location is denied or restricted.
    case denied
    /// Everything was allowed, but the system gave no name.
    case unavailable

    /// The short message for a state without a name; `nil` otherwise.
    var message: String? {
        switch self {
        case .idle, .asking, .shown: nil
        case .notOnWiFi: String(localized: "Not connected to Wi-Fi.", bundle: .module)
        case .approximate: String(localized: "Turn on Precise Location for Penknife in Settings to see the network name.", bundle: .module)
        case .denied: String(localized: "Allow location access for Penknife in Settings to see the network name.", bundle: .module)
        case .unavailable: String(localized: "The network name isn't available.", bundle: .module)
        }
    }

    /// Whether the fix is in Settings, so the row offers Open Settings.
    var offersSettings: Bool { self == .approximate || self == .denied }

    /// What asking found.
    ///
    /// `NEHotspotNetwork.fetchCurrent(completionHandler:)` gives a network
    /// only to an app with the `com.apple.developer.networking.wifi-info`
    /// entitlement that "has user's authorization to access precise
    /// location" (Apple's documentation), so approximate location is
    /// reported as such and the name is not fetched.
    static func result(authorization: CLAuthorizationStatus, accuracy: CLAccuracyAuthorization, ssid: String?) -> WiFiNameState {
        switch authorization {
        case .authorizedWhenInUse, .authorizedAlways:
            guard accuracy == .fullAccuracy else { return .approximate }
            guard let ssid, !ssid.isEmpty else { return .unavailable }
            return .shown(ssid)
        case .denied, .restricted:
            return .denied
        default:
            return .unavailable
        }
    }
}

/// Reads the Wi-Fi network's name, only when the user taps Show Wi-Fi Name.
///
/// That tap is the only place Penknife asks for location: When In Use
/// (`CLLocationManager.requestWhenInUseAuthorization()`), and only if it
/// was never asked. No location is ever requested or read; the permission
/// only unlocks `NEHotspotNetwork.fetchCurrent(completionHandler:)`. The
/// name lives in ``state`` while the screen is open and is never stored or
/// logged.
@MainActor
@Observable
final class WiFiNameReader: NSObject, CLLocationManagerDelegate {
    private(set) var state = WiFiNameState.idle

    /// Created on the first tap, so opening the screen asks nothing.
    @ObservationIgnored private var manager: CLLocationManager?
    @ObservationIgnored private var authorizationWaiter: CheckedContinuation<Void, Never>?

    /// Forgets the name, e.g. when the status is checked again.
    func reset() {
        state = .idle
    }

    /// Asks for When In Use location if it was never asked, then reads the
    /// name. Without Wi-Fi it says so and asks nothing.
    func show(isOnWiFi: Bool) async {
        guard isOnWiFi else {
            state = .notOnWiFi
            return
        }
        state = .asking
        let manager = self.manager ?? CLLocationManager()
        if self.manager == nil {
            manager.delegate = self
            self.manager = manager
        }
        if manager.authorizationStatus == .notDetermined {
            await withCheckedContinuation { continuation in
                authorizationWaiter = continuation
                manager.requestWhenInUseAuthorization()
            }
        }
        let authorization = manager.authorizationStatus
        let accuracy = manager.accuracyAuthorization
        var ssid: String?
        if authorization == .authorizedWhenInUse || authorization == .authorizedAlways, accuracy == .fullAccuracy {
            ssid = await withCheckedContinuation { continuation in
                NEHotspotNetwork.fetchCurrent { network in
                    continuation.resume(returning: network?.ssid)
                }
            }
        }
        state = WiFiNameState.result(authorization: authorization, accuracy: accuracy, ssid: ssid)
    }

    // Called on the main thread, where the manager was created; also once
    // when the delegate is set.
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        MainActor.assumeIsolated {
            guard status != .notDetermined, let waiter = authorizationWaiter else { return }
            authorizationWaiter = nil
            waiter.resume()
        }
    }
}
