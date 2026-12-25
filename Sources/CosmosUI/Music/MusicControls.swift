import SwiftUI
import UniformTypeIdentifiers

/// Everything about the music in one place: in Settings, and beside the button over the sky.
struct MusicControls: View {
    let coordinator: AppCoordinator

    private var music: MusicPlayer { coordinator.music }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title = music.title {
                Label(title, systemImage: "music.note").lineLimit(2)
                Toggle("Play music in Live Universe", isOn: coordinator.setting(\.playsMusic))
                Slider(value: coordinator.setting(\.musicVolume), in: 0...1) { Text("Volume") } minimumValueLabel: {
                    Image(systemName: "speaker.fill")
                } maximumValueLabel: {
                    Image(systemName: "speaker.wave.3.fill")
                }
                .labelsHidden()
                .accessibilityLabel("Music volume")
                .disabled(!coordinator.settings.playsMusic)
                HStack {
                    choose("Choose Another…")
                    Button("Remove") { music.remove() }.help("Delete COSMOS’s copy. Your own file stays where it is.")
                }
            } else {
                Text("Play your own music while you explore the sky, from a file such as MP3, M4A or WAV.")
                choose("Choose Music…")
            }
            if let problem = music.problem { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            Text("COSMOS keeps a copy for itself on this Mac. It can read only the file you choose, and sends it nowhere.").font(.callout).foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 380, alignment: .leading)
    }

    @ViewBuilder private func choose(_ title: String) -> some View {
        Button(title) { music.isChoosing = true }.disabled(music.isAdding)
        if music.isAdding { ProgressView().controlSize(.small) }
    }
}

/// The button in the row over the sky.
struct MusicButton<Symbol: View>: View {
    let coordinator: AppCoordinator
    let symbol: (Bool) -> Symbol
    @State private var isOpen = false

    var body: some View {
        let isOn = coordinator.settings.playsMusic && coordinator.music.title != nil
        Button { isOpen.toggle() } label: { symbol(isOn) }
            .help("Music")
            .accessibilityLabel("Music")
            .accessibilityValue(isOn ? "On" : "Off")
            .popover(isPresented: $isOpen, arrowEdge: .top) { MusicControls(coordinator: coordinator).padding(16).frame(width: 300) }
            .onChange(of: coordinator.music.isChoosing) { if $1 { isOpen = false } }
    }
}

extension View {
    /// The window for choosing a music file. macOS shows it, and gives COSMOS access to the chosen file only.
    func musicChooser(_ music: MusicPlayer) -> some View {
        fileImporter(isPresented: Binding { music.isChoosing } set: { music.isChoosing = $0 }, allowedContentTypes: [.audio]) { result in
            switch result {
            case .success(let file): Task { await music.add(file) }
            case .failure(let error): music.failed(error)
            }
        }
        .fileDialogDefaultDirectory(.musicDirectory)
        .fileDialogMessage("Choose a music file for Live Universe")
        .fileDialogConfirmationLabel("Choose")
    }
}
