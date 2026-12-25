import CosmosCore
import SwiftUI

/// The window's only search field, shared by the sections that can search.
///
/// Do not give a section a `searchable` of its own: when one such section follows another, the toolbar gets a second search item before the first
/// one is gone, and AppKit ends the app ("already contains an item with the identifier com.apple.SwiftUI.search"). WindowTests watches over this.
///
/// This holds the section's content instead of being a modifier. As a modifier it built the new section twice when the field came or went: once
/// before and once after the change.
struct SectionSearch<Content: View>: View {
    let coordinator: AppCoordinator
    @ViewBuilder let content: Content
    @State private var query = ""

    private enum Target { case sky(SkyMapModel), satellites(TrackerModel) }

    private var target: Target? {
        guard coordinator.isReady else { return nil }
        switch coordinator.section {
        case .liveUniverse: return coordinator.skyMap.map(Target.sky)
        case .spaceMissions: return coordinator.missions.flatMap { $0.page == .satellites ? .satellites($0.tracker) : nil }
        default: return nil
        }
    }

    var body: some View {
        if let target {
            content
                .searchable(text: $query, placement: .toolbar, prompt: prompt(target))
                .searchSuggestions { suggestions(target) }
                .onSubmit(of: .search) { submit(target) }
                .onChange(of: coordinator.section) { query = "" }
        } else {
            content
        }
    }

    private func prompt(_ target: Target) -> String {
        switch target {
        case .sky: "Planet, star, constellation, galaxy or number"
        case .satellites: "Satellite name or number"
        }
    }

    @ViewBuilder private func suggestions(_ target: Target) -> some View {
        switch target {
        case .sky(let model):
            ForEach(model.search(query).prefix(12), id: \.self) { SkySearchResult(model: model, object: $0).searchCompletion(model.name(of: $0)) }
        case .satellites(let tracker):
            ForEach(tracker.search(query).prefix(12)) { Text($0.title).searchCompletion($0.title) }
        }
    }

    private func submit(_ target: Target) {
        switch target {
        case .sky(let model):
            if let object = model.search(query).first { model.find(object) }
        case .satellites(let tracker):
            if let found = tracker.search(query).first { tracker.select(found.catalogueNumber); tracker.setViewpoint(.follow) }
        }
    }
}
