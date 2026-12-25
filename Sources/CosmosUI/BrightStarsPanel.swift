import CosmosAstronomy
import CosmosCore
import SwiftUI

/// The brightest stars above the horizon at the current moment.
struct BrightStarsPanel: View {
    let engine: AstronomyEngine
    let catalogue: StarCatalogue
    let place: GeographicLocation

    var body: some View {
        Panel(title: "Brightest stars above your horizon") {
            TimelineView(.periodic(from: .now, by: 10)) { context in
                switch Result(catching: { try Self.visible(engine, catalogue, at: context.date, from: place) }) {
                case .success(let positions): table(positions)
                case .failure(let error): Text("Star positions could not be calculated. \(String(describing: error))")
                }
            }
            Text("Calculated from Hipparcos measurements, including each star’s own motion since 1991. Smaller magnitudes are brighter. For some double stars the catalogue’s type is the companion’s. Daylight and clouds are not considered.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    /// About 90 stars are brighter than magnitude 2.5, so some are up at any time, anywhere.
    nonisolated static func visible(_ engine: AstronomyEngine, _ catalogue: StarCatalogue, at date: Date, from place: GeographicLocation) throws -> [StarPosition] {
        let positions = try engine.positions(of: catalogue.stars(brighterThan: 2.5), at: engine.time(at: date), from: place)
        return Array(positions.filter { ($0.horizontal?.refractedAltitude ?? -90) > 0 }.prefix(10))
    }

    private func table(_ positions: [StarPosition]) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 7) {
            GridRow {
                Text("Star")
                Text("Altitude").gridColumnAlignment(.trailing)
                Text("Azimuth")
                Text("Magnitude").gridColumnAlignment(.trailing)
                Text("Type")
                Text("Distance").gridColumnAlignment(.trailing)
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            ForEach(positions, id: \.star.id) { position in
                GridRow {
                    Text(position.star.displayName)
                    Text(position.horizontal.map { PositionText.altitude($0.refractedAltitude) } ?? "–")
                    Text(position.horizontal.map { PositionText.azimuth($0.azimuth) } ?? "–")
                    Text(position.star.magnitude.formatted(.number.precision(.fractionLength(2))))
                    Text(PositionText.spectralType(position.star))
                    Text(PositionText.distance(position.star))
                }
            }
        }
        .monospacedDigit()
    }
}
