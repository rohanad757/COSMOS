import CosmosAstronomy
import CosmosCore
import CosmosRendering
import CosmosSecurity
import SwiftUI

struct SettingsView: View {
    let coordinator: AppCoordinator
    @State private var checks: [SystemCheck] = []

    var body: some View {
        Page(section: .settings) {
            Panel(title: "General") {
                Picker("Appearance", selection: binding(\.appearance)) {
                    ForEach(AppSettings.Appearance.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
                Toggle("Reopen the last section at launch", isOn: binding(\.reopensLastSection))
            }
            LocationPanel(coordinator: coordinator)
            Panel(title: "Music") { MusicControls(coordinator: coordinator) }
            InternetPanel(coordinator: coordinator)
            FlightControlsPanel(coordinator: coordinator)
            Panel(title: "System check") {
                if checks.isEmpty { ProgressView().controlSize(.small) }
                ForEach(checks) { check in
                    HStack(alignment: .firstTextBaseline) {
                        Image(systemName: check.passed ? "checkmark.circle.fill" : "xmark.octagon.fill")
                            .foregroundStyle(check.passed ? .green : .red)
                            .accessibilityLabel(check.passed ? "Passed" : "Failed")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(check.title)
                            Text(check.detail).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .task { checks = await SystemCheck.runAll(in: coordinator.environment) }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding { coordinator.settings[keyPath: keyPath] } set: { value in
            coordinator.update { $0[keyPath: keyPath] = value }
        }
    }
}

/// A live check of something the app depends on. Results are measured, never assumed.
struct SystemCheck: Identifiable, Equatable, Sendable {
    let title: String
    let passed: Bool
    let detail: String
    var id: String { title }

    @concurrent static func runAll(in environment: AppEnvironment) async -> [SystemCheck] {
        [permissions(), storage(environment.storage), graphics(environment.shaderSource), planets(environment.ephemeris),
         earthRotation(environment.ephemeris, on: .now), stars(environment.starCatalogue), constellations(environment.constellations),
         deepSky(environment.deepSky)]
    }

    static func permissions() -> SystemCheck {
        do {
            let report = try EntitlementAudit.currentProcess()
            let detail = if !report.unexpected.isEmpty {
                "Unapproved permissions: \(report.unexpected.joined(separator: ", "))"
            } else if report.isSandboxed {
                "Sandboxed. Granted: \(report.granted.joined(separator: ", "))"
            } else {
                "This build is not sandboxed. Build it with Scripts/build-app.sh."
            }
            return SystemCheck(title: "Security permissions", passed: report.passes, detail: detail)
        } catch {
            return SystemCheck(title: "Security permissions", passed: false, detail: "Could not be read: \(error)")
        }
    }

    static func storage(_ status: StorageStatus) -> SystemCheck {
        switch status {
        case .persistent(let url):
            SystemCheck(title: "Database", passed: true, detail: url.path(percentEncoded: false))
        case .temporary(let reason):
            SystemCheck(title: "Database", passed: false, detail: "Using temporary storage. \(reason)")
        }
    }

    /// Recalculates one position and compares it with the value published by JPL Horizons.
    static func planets(_ ephemeris: () throws -> AstronomyEngine) -> SystemCheck {
        let title = "Planet positions"
        do {
            let greenwich = GeographicLocation(latitude: 51.4779, longitude: 0, elevation: 46)
            let engine = try ephemeris()
            let noon2000 = engine.time(at: Date(timeIntervalSince1970: 946_728_000))
            let clock = ContinuousClock(), start = clock.now
            let mars = try engine.positions(at: noon2000, from: greenwich).first { $0.body == .mars }?.astrometric
            let time = (clock.now - start).formatted(.units(allowed: [.milliseconds], fractionalPart: .show(length: 1)))
            guard let mars else { return SystemCheck(title: title, passed: false, detail: "Mars is missing") }
            let error = hypot((mars.rightAscension - 330.525250030) * cos(mars.declination * .pi / 180), mars.declination - -13.181621364) * 3_600
            return SystemCheck(title: title, passed: error < 1, detail: """
                Mars on 1 January 2000 is within \(error.formatted(.number.precision(.fractionLength(3))))″ of JPL Horizons. \
                All bodies calculated in \(time).
                """)
        } catch {
            return SystemCheck(title: title, passed: false, detail: "\(error)")
        }
    }

    /// Fails once the bundled data no longer covers the given date.
    static func earthRotation(_ ephemeris: () throws -> AstronomyEngine, on date: Date) -> SystemCheck {
        let title = "Earth rotation data"
        do {
            let table = try ephemeris().earthOrientation
            func text(_ date: Date) -> String {
                date.formatted(Date.FormatStyle(date: .long, time: .omitted, timeZone: .gmt))
            }
            let covered = table.orientation(at: date).basis != .assumed
            return SystemCheck(title: title, passed: covered, detail: covered
                ? "Measured up to \(text(table.measuredThrough)), predicted up to \(text(table.predictedThrough))."
                : "The data ended on \(text(table.predictedThrough)). Altitude and azimuth can be about 14″ off.")
        } catch {
            return SystemCheck(title: title, passed: false, detail: "\(error)")
        }
    }

    static func stars(_ load: () throws -> StarCatalogue) -> SystemCheck {
        let title = "Star catalogue"
        do {
            let clock = ContinuousClock(), start = clock.now
            let count = try load().stars.count
            let time = (clock.now - start).formatted(.units(allowed: [.milliseconds], fractionalPart: .show(length: 0)))
            return SystemCheck(title: title, passed: count == 118_217, detail: "\(count.formatted()) Hipparcos stars loaded in \(time).")
        } catch {
            return SystemCheck(title: title, passed: false, detail: "\(error)")
        }
    }

    static func constellations(_ load: () throws -> ConstellationCatalogue) -> SystemCheck {
        let title = "Constellations"
        do {
            let catalogue = try load()
            let sirius = catalogue.constellation(at: EquatorialCoordinates(rightAscension: 101.287, declination: -16.716))
            let area = catalogue.constellations.map(\.area).reduce(0, +)
            return SystemCheck(title: title, passed: sirius.id == "CMa" && abs(area - 41_252.961) < 0.01, detail: """
                \(catalogue.constellations.count) constellations cover the whole sky. Sirius is in \(sirius.name). \
                \(catalogue.starNames.count) star names.
                """)
        } catch {
            return SystemCheck(title: title, passed: false, detail: "\(error)")
        }
    }

    static func deepSky(_ load: () throws -> DeepSkyCatalogue) -> SystemCheck {
        let title = "Galaxies, nebulae and star clusters"
        do {
            let catalogue = try load()
            let andromeda = catalogue.index(ofNumber: "M 31").map { catalogue.objects[$0] }
            return SystemCheck(title: title, passed: andromeda?.id == "NGC 224" && andromeda?.kind == .galaxy, detail: """
                \(catalogue.objects.count.formatted()) objects. \(catalogue.objects.count { $0.distance != nil }.formatted()) have a distance.
                """)
        } catch {
            return SystemCheck(title: title, passed: false, detail: "\(error)")
        }
    }

    static func graphics(_ shaderSource: () throws -> String) -> SystemCheck {
        do {
            let result = try MetalContext(shaderSource: shaderSource()).runSelfTest()
            let time = result.shaderCompileTime.formatted(.units(allowed: [.milliseconds], fractionalPart: .show(length: 1)))
            return SystemCheck(title: "Metal graphics", passed: true,
                               detail: "\(result.deviceName). Test image drawn correctly. Shaders compiled in \(time).")
        } catch {
            return SystemCheck(title: "Metal graphics", passed: false, detail: "\(error)")
        }
    }
}
