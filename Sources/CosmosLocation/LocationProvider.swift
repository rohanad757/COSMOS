import CoreLocation
import CosmosCore

public enum LocationAccess: Equatable, Sendable { case notAsked, allowed, denied, restricted }

public struct LocationFix: Equatable, Sendable {
    public let location: GeographicLocation
    /// Radius in metres within which the Mac probably is, as reported by macOS.
    public let accuracy: Double
    public let date: Date

    public init(location: GeographicLocation, accuracy: Double, date: Date) {
        self.location = location
        self.accuracy = accuracy
        self.date = date
    }
}

public enum LocationEvent: Equatable, Sendable {
    case access(LocationAccess)
    case fix(LocationFix)
    case failed(String)
}

/// Supplies the Mac's location. Nothing happens, and macOS asks nothing, until `start` is called.
@MainActor public protocol LocationProvider: AnyObject {
    var onEvent: ((LocationEvent) -> Void)? { get set }
    func start()
    func stop()
}

@MainActor public final class CoreLocationProvider: NSObject, LocationProvider, @preconcurrency CLLocationManagerDelegate {
    public var onEvent: ((LocationEvent) -> Void)?
    private var manager: CLLocationManager?

    public func start() {
        guard manager == nil else { return }
        let manager = CLLocationManager()
        // A kilometre shifts the sky by about half an arcminute: enough precision, less battery, more privacy.
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        manager.distanceFilter = 500
        self.manager = manager
        manager.delegate = self // macOS reports the current permission straight after this
    }

    public func stop() {
        manager?.stopUpdatingLocation()
        manager?.delegate = nil
        manager = nil
    }

    public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .notDetermined:
            onEvent?(.access(.notAsked))
            manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            onEvent?(.access(.allowed))
            manager.startUpdatingLocation()
        case .restricted: onEvent?(.access(.restricted))
        case .denied: onEvent?(.access(.denied))
        @unknown default: onEvent?(.access(.denied))
        }
    }

    public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last, latest.horizontalAccuracy >= 0,
              let location = GeographicLocation(latitude: latest.coordinate.latitude, longitude: latest.coordinate.longitude,
                                                elevation: latest.verticalAccuracy > 0 ? latest.ellipsoidalAltitude : 0) else { return }
        onEvent?(.fix(LocationFix(location: location, accuracy: latest.horizontalAccuracy, date: latest.timestamp)))
    }

    public func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        // "Location unknown" is temporary: macOS keeps trying.
        if (error as? CLError)?.code == .denied { return } // the authorization callback reports this
        onEvent?(.failed(error.localizedDescription))
    }
}
