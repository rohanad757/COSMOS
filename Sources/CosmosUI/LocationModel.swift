import CosmosCore
import CosmosLocation
import Foundation
import Observation

/// Turns the user's location preference into the place the sky is calculated for.
@MainActor @Observable
public final class LocationModel {
    public private(set) var preference = LocationPreference.unset
    public private(set) var access = LocationAccess.notAsked
    public private(set) var fix: LocationFix?
    public private(set) var problem: String?

    @ObservationIgnored private let provider: any LocationProvider

    init(provider: any LocationProvider) {
        self.provider = provider
        provider.onEvent = { [weak self] in self?.handle($0) }
    }

    /// Nil when the location is off, still unknown or refused.
    var place: GeographicLocation? {
        switch preference {
        case .unset: nil
        case .manual(let location, _): location
        case .current: fix?.location
        }
    }

    /// The zone local times are shown in: the chosen one for an entered location, otherwise the Mac's.
    var timeZone: TimeZone {
        if case .manual(_, let zone?) = preference { zone } else { .autoupdatingCurrent }
    }

    func apply(_ preference: LocationPreference) {
        guard preference != self.preference else { return }
        self.preference = preference
        if preference == .current {
            provider.start()
        } else {
            provider.stop()
            fix = nil
            problem = nil
        }
    }

    private func handle(_ event: LocationEvent) {
        guard preference == .current else { return }
        switch event {
        case .access(let access):
            self.access = access
            problem = nil
            if access != .allowed { fix = nil }
        case .fix(let fix):
            self.fix = fix
            problem = nil
        case .failed(let message):
            problem = message
        }
    }

    var statusText: String {
        switch preference {
        case .unset: "No location set. COSMOS can still show where objects are among the stars."
        case .manual(let location, _): "Using \(PositionText.coordinates(location)). Times are shown for \(PositionText.zone(timeZone, at: .now))."
        case .current:
            switch access {
            case .notAsked: "Waiting for your answer to the macOS location request."
            case .denied:
                "Location access is off for COSMOS. Allow it in System Settings > Privacy & Security > Location Services, or enter a location."
            case .restricted: "This Mac does not allow location access. Enter a location instead."
            case .allowed:
                if let fix {
                    "\(PositionText.coordinates(fix.location)), accurate to about \(PositionText.accuracy(fix.accuracy)). Updated \(fix.date.formatted(date: .omitted, time: .shortened))."
                } else if let problem {
                    "macOS has not found a location yet. \(problem)"
                } else {
                    "Finding your location."
                }
            }
        }
    }
}
