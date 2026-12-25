import CosmosAstronomy
import CosmosCore
import Foundation
import simd

extension Landmark {
    /// "the Sun", "Mars", "the Milky Way".
    var nameInText: String {
        switch self {
        case .sun, .moon, .milkyWay, .andromeda: "the \(name)"
        default: name
        }
    }
}

extension SolarSystemModel {
    /// Everything about a place outside the solar system. Numbers are those of the sources named in the panel.
    func facts(about place: DistantPlace, in state: SolarSystemState) -> Facts {
        func number(_ value: Double, _ digits: Int) -> String { value.formatted(.number.precision(.fractionLength(digits))) }
        let distance = simd_length(state.position(of: .distant(place)))
        var rows: [ObjectInfo.Row] = [
            .init(label: place == .milkyWay ? "Its centre from Sun" : "Distance from Sun", value: PositionText.length(distance)),
            .init(label: "Its light travels", value: PositionText.travelTime(distance / 299_792.458)),
        ]
        let note: String
        switch place {
        case .proximaCentauri:
            rows += [.init(label: "Radius", value: "About \(PositionText.length((place.radius! / 1_000).rounded() * 1_000)), a seventh of the Sun’s")]
            note = "The ball and its colour are a reconstruction: no telescope shows its surface. Its known planets are not drawn. Too faint to be seen from Earth without a telescope."
        case .sagittariusA:
            rows += [.init(label: "Mass", value: "4.30 million Suns"),
                     .init(label: "Horizon radius", value: "\(number(DistantPlace.horizonRadius / 1e6, 1)) million km"),
                     .init(label: "Dark disc", value: "\(number(DistantPlace.shadowRadius * 2 / 1e6, 0)) million km across, without spin")]
            note = "The dark disc has its calculated size. The glowing ring is a simplified drawing, coloured like the picture from the Event Horizon Telescope. How the black hole bends the light of stars behind it is not shown, and neither are the stars that circle it."
        case .milkyWay:
            rows += [.init(label: "Central bar", value: "About 33,000 light-years long"),
                     .init(label: "Sun’s speed around the centre", value: "About 247 km/s")]
            note = "Nobody has seen the Milky Way from outside. This is a reconstruction: the arms are measured on the Sun’s side and continued with the same pitch on the far side. Colours and brightness are approximate, and it is far brighter than your eyes would see it."
        case .andromeda:
            rows += [.init(label: "Tilt of its disc", value: "78° from face-on, seen from Earth")]
            note = "A reconstruction with the measured disc, bulge and rings at 33,000 and 46,000 light-years. It is not a photograph. The spiral arms are left out, because our slanted view does not show their shape well enough. Far brighter than your eyes would see it."
        }
        return Facts(name: place.name, kind: place.kind, rows: rows, note: note)
    }
}
