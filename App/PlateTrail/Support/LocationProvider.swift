import CoreLocation
import Observation
import PlateStore

/// Keeps the phone's latest position while a trip runs. Recognition works without it.
@Observable
final class LocationProvider: NSObject, CLLocationManagerDelegate {
    enum Status { case unknown, denied, searching, weak, good }

    private(set) var status: Status = .unknown
    private(set) var latest: CLLocation?
    @ObservationIgnored private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.activityType = .automotiveNavigation
    }

    func start() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .denied, .restricted: status = .denied
        default:
            status = .searching
            manager.startUpdatingLocation()
        }
    }

    func stop() {
        manager.stopUpdatingLocation()
    }

    /// The position to store with a plate, or nil when there is no recent fix.
    var coordinate: Coordinate? {
        guard let latest, latest.horizontalAccuracy >= 0, abs(latest.timestamp.timeIntervalSinceNow) < 15 else { return nil }
        return Coordinate(latitude: latest.coordinate.latitude, longitude: latest.coordinate.longitude, horizontalAccuracy: latest.horizontalAccuracy)
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let determined = manager.authorizationStatus != .notDetermined
        Task { @MainActor in
            if self.status != .unknown || determined { self.start() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        Task { @MainActor in
            self.latest = last
            self.status = last.horizontalAccuracy <= 30 ? .good : .weak
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            if (error as? CLError)?.code == .denied { self.status = .denied }
        }
    }
}
