import CosmosCore
import CosmosScience
import SwiftUI

/// The list of topics, or the page of the open one.
struct CosmicScienceView: View {
    @Bindable var coordinator: AppCoordinator

    var body: some View {
        if let topic = coordinator.scienceTopic, let content = topic.content {
            TopicPage(topic: topic, content: content, coordinator: coordinator).id(topic)
        } else {
            Page(section: .cosmicScience) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 14)], spacing: 14) {
                    ForEach(ScienceTopic.allCases) { topic in TopicCard(topic: topic) { coordinator.scienceTopic = topic } }
                }
            }
        }
    }
}

private struct TopicCard: View {
    let topic: ScienceTopic
    let open: () -> Void

    var body: some View {
        let isWritten = topic.content != nil
        Button(action: open) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: topic.symbolName).font(.title2).foregroundStyle(isWritten ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.secondary))
                    Spacer()
                    if !isWritten { Text("Planned").font(.callout).foregroundStyle(.secondary) }
                }
                Text(topic.title).font(.headline)
                Text(topic.summary).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
            .background(Theme.panel, in: .rect(cornerRadius: 10))
            .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .disabled(!isWritten)
    }
}

/// Explanation, observations, simulation, measurements and sources of one topic.
struct TopicPage: View {
    let topic: ScienceTopic
    let content: TopicContent
    let coordinator: AppCoordinator

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Button("All Topics", systemImage: "chevron.left") { coordinator.scienceTopic = nil }.buttonStyle(.link).keyboardShortcut("[")
                    Text(topic.title).font(.largeTitle.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    Text(topic.summary).foregroundStyle(.secondary)
                }
                Panel(title: "Try it") {
                    simulation
                    Text(DataClassification.educationalSimulation.label).font(.callout).foregroundStyle(Theme.accent)
                    Text(content.simulationLimits).font(.callout).foregroundStyle(.secondary)
                }
                if !content.pictures.isEmpty {
                    Panel(title: content.pictures.count == 1 ? "A real picture" : "Real pictures") {
                        SciencePictures(pictures: content.pictures, file: coordinator.environment.sciencePicture)
                    }
                }
                TopicText(content: content)
            }
            .padding(28)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    @ViewBuilder private var simulation: some View {
        switch topic {
        case .blackHoles: BlackHoleExperiment(stars: coordinator.stars, shaderSource: coordinator.environment.scienceShaderSource)
        case .gravitationalLensing: LensExperiment(shaderSource: coordinator.environment.scienceShaderSource)
        case .neutronStars: NeutronStarExperiment(shaderSource: coordinator.environment.scienceShaderSource)
        case .pulsars: PulsarExperiment(shaderSource: coordinator.environment.scienceShaderSource)
        default: EmptyView()
        }
    }
}

struct TopicText: View {
    let content: TopicContent

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Panel(title: "The science") { passages(content.explanation) }
            Panel(title: "What has been observed") {
                Text("Real observations, described from the published papers.").font(.callout).foregroundStyle(.secondary)
                passages(content.observations)
            }
            Panel(title: "Measurements") {
                ForEach(content.measurements) { measurement in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(measurement.name)
                            Spacer(minLength: 16)
                            Text(measurement.value).fontWeight(.medium).multilineTextAlignment(.trailing).textSelection(.enabled)
                        }
                        Text(([measurement.kind.rawValue] + measurement.references.map(\.short)).joined(separator: " · ")).font(.callout).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Panel(title: "Sources") {
                ForEach(content.references) { reference in
                    VStack(alignment: .leading, spacing: 2) {
                        Link(destination: reference.link) { Text(reference.title).multilineTextAlignment(.leading) }.help(reference.link.absoluteString)
                        Text(reference.short).font(.callout).foregroundStyle(.secondary)
                    }
                }
                Text("Links open in your browser.").font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func passages(_ passages: [TopicContent.Passage]) -> some View {
        ForEach(passages) { passage in
            VStack(alignment: .leading, spacing: 4) {
                Text(passage.title).fontWeight(.semibold)
                Text(passage.text).lineSpacing(3).textSelection(.enabled)
                if !passage.references.isEmpty {
                    Text(passage.references.map(\.short).joined(separator: " · ")).font(.callout).foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}
