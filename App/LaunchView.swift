// SPDX-License-Identifier: GPL-2.0-or-later
import HexenFoundation
import HexenMetalRenderer
import SwiftUI
import UniformTypeIdentifiers

/// The launcher: the data folder, the game (HeXen II or its mission pack), the class, the renderer, and Play.
struct LaunchView: View {
    let library: GameDataLibrary
    @Bindable var settings: LaunchSettings
    let play: (LaunchChoice) -> Void
    @State private var isChoosingFolder = false

    var body: some View {
        Form {
            if library.folder == nil {
                Section {
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Choose your HeXen II folder to play").font(.headline)
                            Text(
                                "SwiftHeXen2 comes without the game's data. Choose the folder of your own copy of "
                                    + "HeXen II: the one that holds the data1 folder with pak0.pak and pak1.pak, and "
                                    + "the portals folder for the mission pack. Copies from Steam, GOG or the CD work."
                            )
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    } icon: {
                        Image(systemName: "folder.badge.questionmark").font(.title2).foregroundStyle(.tint)
                    }
                }
            }
            Section {
                LabeledContent("Game data") {
                    HStack {
                        folderStatus
                        Spacer()
                        Button("Choose…") { isChoosingFolder = true }
                    }
                }
            } footer: {
                Text("The folder that contains data1. It is only read, never changed.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Picker("Game", selection: $settings.game) {
                    ForEach(library.games, id: \.self) { game in
                        Text(GameDataLibrary.title(of: game)).tag(game)
                    }
                }
                .pickerStyle(.radioGroup)
                .disabled(library.games.isEmpty)
                .onChange(of: settings.game) { settings.settle(games: library.games) }
                Picker("Class", selection: $settings.playerClass) {
                    ForEach(LaunchSettings.classes(for: settings.game), id: \.self) { playerClass in
                        Text(Self.title(of: playerClass)).tag(playerClass)
                    }
                }
                Picker("Renderer", selection: $settings.renderer) {
                    Text("Software").tag(GameDisplay.Backend.software)
                    Text("Metal").tag(GameDisplay.Backend.metal)
                }
                .pickerStyle(.segmented)
                Toggle("Start in full screen", isOn: $settings.startsFullScreen)
            } footer: {
                Text(rendererNote).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .safeAreaInset(edge: .bottom) {
            HStack {
                Spacer()
                Button("Play", action: start)
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
                    .disabled(choice == nil)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { result in
            guard case .success(let folder) = result else { return }
            library.choose(folder)
            settings.folder = library.folder
            settings.settle(games: library.games)
        }
        .onAppear { settings.settle(games: library.games) }
    }

    @ViewBuilder private var folderStatus: some View {
        switch library.status {
        case .notChosen:
            Text("Not chosen").foregroundStyle(.secondary)
        case .found(let folder, _):
            Text(folder.deletingLastPathComponent().lastPathComponent)
                .help(folder.path)
        case .unusable(_, let reason):
            Text("Can't be used: \(reason)")
                .foregroundStyle(.red)
                .lineLimit(2)
        }
    }

    private var rendererNote: String {
        switch settings.renderer {
        case .software: "The original 320×200 picture, scaled by whole numbers with square pixels."
        case .metal: "Drawn by the GPU at the window's full resolution."
        }
    }

    private var choice: LaunchChoice? {
        guard let folder = library.folder, library.games.contains(settings.game) else { return nil }
        return settings.choice(folder: folder)
    }

    /// Menu.c's `ClassNames`.
    static func title(of playerClass: PlayerClass) -> String {
        switch playerClass {
        case .paladin: "Paladin"
        case .crusader: "Crusader"
        case .necromancer: "Necromancer"
        case .assassin: "Assassin"
        case .demoness: "Demoness"
        }
    }

    private func start() {
        if let choice { play(choice) }
    }
}
