import CosmosAstronomy
import CosmosCore
import SwiftUI

/// Calculated positions of the Sun, Moon and planets for the current moment.
struct SkyNowPanel: View {
    let engine: AstronomyEngine
    let location: LocationModel
    let openSettings: () -> Void

    var body: some View {
        Panel(title: "Sun, Moon and planets now") {
            // The sky turns 0.04° in ten seconds, which is below the 0.1° shown.
            TimelineView(.periodic(from: .now, by: 10)) { context in
                switch Result(catching: { try engine.positions(at: engine.time(at: context.date), from: location.place) }) {
                case .success(let positions): table(positions, at: context.date)
                case .failure(let error): Text("Positions could not be calculated. \(String(describing: error))")
                }
            }
            if location.place == nil {
                HStack {
                    Text("Set a location to see what is above your horizon.").foregroundStyle(.secondary)
                    Button("Set Location…", action: openSettings)
                }
            }
        }
    }

    private func table(_ positions: [BodyPosition], at date: Date) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 7) {
                GridRow {
                    Text("Object")
                    Text("Altitude").gridColumnAlignment(.trailing)
                    Text("Azimuth")
                    Text("Right ascension")
                    Text("Declination")
                    Text("Distance").gridColumnAlignment(.trailing)
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                ForEach(positions, id: \.body) { position in
                    let isUp = (position.horizontal?.refractedAltitude ?? 0) > 0
                    GridRow {
                        Text(position.body.name).fontWeight(isUp ? .semibold : .regular)
                        Text(position.horizontal.map { PositionText.altitude($0.refractedAltitude) } ?? "–")
                        Text(position.horizontal.map { PositionText.azimuth($0.azimuth) } ?? "–")
                        Text(PositionText.rightAscension(position.apparent.rightAscension))
                        Text(PositionText.declination(position.apparent.declination))
                        Text(PositionText.distance(position))
                    }
                    .foregroundStyle(position.horizontal == nil || isUp ? .primary : .secondary)
                }
            }
            .monospacedDigit()
            Text("""
                Calculated position, \(PositionText.time(date, in: location.timeZone)), from JPL DE440s. \
                Coordinates are for the equator of date.\(location.place == nil ? " Seen from Earth’s centre." : " Altitude includes average refraction. Bold objects are above the horizon.")
                """)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}
