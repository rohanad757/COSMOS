import CosmosCore
import CosmosLocation
import SwiftUI

struct LocationPanel: View {
    private enum Mode: String, CaseIterable, Identifiable {
        case off = "Off", current = "Current location", manual = "Enter a location"
        var id: Self { self }
    }

    let coordinator: AppCoordinator
    @State private var mode = Mode.off
    @State private var entry = LocationEntry()
    /// Without the list, entered locations use the Mac's time zone.
    private static let finder = try? TimeZoneFinder()
    private var finder: TimeZoneFinder? { Self.finder }

    var body: some View {
        Panel(title: "Location") {
            Picker("Location", selection: $mode) {
                ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .labelsHidden()
            .onChange(of: mode) { _, mode in
                switch mode {
                case .off: coordinator.setLocation(.unset)
                case .current: coordinator.setLocation(.current)
                case .manual: break // applied by the button, once the numbers are valid
                }
            }
            if mode == .manual { manualEntry }
            Text(coordinator.location.statusText).font(.callout).foregroundStyle(.secondary)
            Text("Your location stays on this Mac. COSMOS uses it only to calculate the sky, and saves it only if you enter it yourself.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .onAppear(perform: showSavedPreference)
    }

    @ViewBuilder private var manualEntry: some View {
        HStack(alignment: .bottom, spacing: 12) {
            field("Latitude (north +)", $entry.latitude, prompt: "51.478")
            field("Longitude (east +)", $entry.longitude, prompt: "-0.001")
            field("Elevation (m)", $entry.elevation, prompt: "0")
            Button("Use This Location") {
                if let preference = entry.preference(suggesting: finder) { coordinator.setLocation(preference) }
            }
            .disabled(entry.location == nil || coordinator.location.preference == entry.preference(suggesting: finder))
        }
        if let finder, let location = entry.location {
            let selected = entry.timeZone ?? finder.suggestion(for: location)
            // The Mac may use an older name that the list leaves out, such as Asia/Calcutta.
            let zones = finder.zones, extra = selected.flatMap { zones.contains($0) ? nil : $0 }
            Picker("Time zone", selection: Binding { selected } set: { entry.timeZone = $0 }) {
                ForEach([extra].compactMap(\.self) + zones, id: \.identifier) { Text($0.identifier.replacing("_", with: " ")).tag(Optional($0)) }
            }
            .fixedSize()
            if entry.timeZone == nil {
                Text("Suggested from the nearest reference city, which can be wrong, especially near borders. Please check it.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        if let problem = entry.problem { Text(problem).font(.callout).foregroundStyle(.orange) }
    }

    private func field(_ label: String, _ text: Binding<String>, prompt: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.callout)
            TextField(label, text: text, prompt: Text(prompt))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .frame(width: 130)
        }
    }

    private func showSavedPreference() {
        switch coordinator.location.preference {
        case .unset: mode = .off
        case .current: mode = .current
        case .manual(let location, let zone):
            mode = .manual
            entry = LocationEntry(location, timeZone: zone)
        }
    }
}

/// Coordinates as typed. Checked on every keystroke, using the Mac's own decimal separator.
struct LocationEntry: Equatable {
    var latitude = "" { didSet { if latitude != oldValue { timeZone = nil } } }
    var longitude = "" { didSet { if longitude != oldValue { timeZone = nil } } }
    var elevation = ""
    /// Chosen by the user. Moving to other coordinates clears it, so an old choice never sticks to a new place.
    var timeZone: TimeZone?
    var locale = Locale.current

    init(locale: Locale = .current) { self.locale = locale }

    init(_ location: GeographicLocation, timeZone: TimeZone? = nil, locale: Locale = .current) {
        self.timeZone = timeZone
        self.locale = locale
        let format = FloatingPointFormatStyle<Double>(locale: locale).precision(.fractionLength(0...6)).grouping(.never)
        latitude = location.latitude.formatted(format)
        longitude = location.longitude.formatted(format)
        elevation = location.elevation.formatted(format)
    }

    var location: GeographicLocation? {
        guard let latitude = number(latitude), let longitude = number(longitude) else { return nil }
        let height = isBlank(elevation) ? 0 : number(elevation)
        return height.flatMap { GeographicLocation(latitude: latitude, longitude: longitude, elevation: $0) }
    }

    func preference(suggesting finder: TimeZoneFinder?) -> LocationPreference? {
        location.map { .manual($0, timeZone ?? finder?.suggestion(for: $0)) }
    }

    /// Nil while fields are still empty, so nothing complains before the user has typed.
    var problem: String? {
        func isBad(_ text: String, _ range: ClosedRange<Double>) -> Bool {
            !isBlank(text) && text != "-" && !(number(text).map(range.contains) ?? false)
        }
        if isBad(latitude, -90...90) { return "Latitude must be a number from -90 to 90." }
        if isBad(longitude, -180...180) { return "Longitude must be a number from -180 to 180." }
        if isBad(elevation, -500...9_000) { return "Elevation must be a number from -500 to 9000 metres." }
        return nil
    }

    private func isBlank(_ text: String) -> Bool { text.allSatisfy(\.isWhitespace) }

    private func number(_ text: String) -> Double? {
        let text = text.trimmingCharacters(in: .whitespaces).replacing("−", with: "-")
        let separator = locale.decimalSeparator ?? "."
        // Only digits, a sign and one separator: "12,5" in an English locale must not silently become 125.
        guard text.allSatisfy({ $0.isASCII && $0.isNumber || $0 == "-" || String($0) == separator }) else { return nil }
        return Double(text.replacing(separator, with: "."))
    }
}
