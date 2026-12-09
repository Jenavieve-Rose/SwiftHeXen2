// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenCommands
import HexenFoundation
import HexenHost
import Testing

@Suite("Game profile")
struct GameProfileTests {
    /// A temporary folder removed when the test ends.
    private final class TemporaryFolder {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        deinit { try? FileManager.default.removeItem(at: url) }

        func write(_ text: String, to path: String) throws {
            let file = url.appending(path: path)
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
    }

    @Test("T1.6: hexen.rc runs default, config, autoexec, the main menu, then launch commands; saves go elsewhere")
    func startupOrderAndSettingsOverlay() throws {
        let folder = TemporaryFolder()
        try folder.write(GameProfile.startupScript, to: "data1/hexen.rc")
        try folder.write("echo default\nbind w +forward\n", to: "data1/default.cfg")
        try folder.write("echo config\nsensitivity 2\ndeveloper 1\n", to: "data1/config.cfg")
        try folder.write("echo autoexec\n", to: "data1/autoexec.cfg")
        let gameDirectory = folder.url.appending(path: "data1")
        let support = folder.url.appending(path: "support")
        let profile = GameProfile(gameDirectory: gameDirectory, supportDirectory: support)

        var host = GameHost()
        host.start(scripts: profile, launchArguments: ["-game", "data1", "+echo", "argument", "+sensitivity", "5"])
        let startupFrame = try host.requireFrame(after: 0.02)
        #expect(
            startupFrame.consoleOutput == """
                execing hexen.rc
                execing default.cfg
                default 
                execing config.cfg
                config 
                execing autoexec.cfg
                autoexec 
                argument 

                """)
        #expect(host.interpreter.variables[.sensitivity] == "5")
        #expect(host.interpreter.variables[.developer] == "1", "hexen.rc sets developer 0 before config.cfg runs")
        #expect(host.keyDestination == .menu, "menu_main opens the main menu before the launch commands")

        try profile.saveConfiguration(of: host)
        #expect(profile.script(named: "config.cfg")?.contains("sensitivity \"5\"") == true)
        let original = try String(contentsOf: gameDirectory.appending(path: "config.cfg"), encoding: .utf8)
        #expect(original == "echo config\nsensitivity 2\ndeveloper 1\n", "The game's own config.cfg is never rewritten")
    }

    @Test("T1.7: a saved config.cfg reloads to the same bindings, variables and held mouse look")
    func configurationRoundTrip() throws {
        let folder = TemporaryFolder()
        let profile = GameProfile(
            gameDirectory: folder.url.appending(path: "id1"), supportDirectory: folder.url.appending(path: "support"))
        var first = GameHost()
        first.start(scripts: profile)
        first.interpreter.enqueue("bind mouse1 +attack\nbind \";\" \"echo semi\"\nvolume 0.25\n+mlook\n")
        _ = try first.requireFrame(after: 0.02)
        try profile.saveConfiguration(of: first)
        #expect(
            first.configuration == first.interpreter.archivedConfiguration + "+mlook\n",
            "Host_WriteConfiguration ends with +mlook")

        var second = GameHost()
        second.start(scripts: profile)
        let reloaded = try second.requireFrame(after: 0.02)
        #expect(reloaded.consoleOutput.contains("execing config.cfg\n"))
        #expect(second.interpreter.archivedConfiguration == first.interpreter.archivedConfiguration)
        #expect(second.interpreter.bindings[.mouse1] == "+attack")
        #expect(second.interpreter.variables[.soundVolume] == "0.25")
        #expect(reloaded.heldActions.contains(.mouseLook))
        #expect(second.configuration == first.configuration)

        // config.cfg lists only bound keys, and default.cfg runs first, so in WinQuake an unbound default
        // key is bound again on the next start.
        second.interpreter.enqueue("unbind w\n")
        _ = try second.requireFrame(after: 0.02)
        try profile.saveConfiguration(of: second)
        var third = GameHost()
        third.start(scripts: profile)
        _ = try third.requireFrame(after: 0.02)
        #expect(third.interpreter.bindings[try #require(Key(name: "w"))] == "+forward")
    }

    @Test("saveconfig writes another file that exec finds, and refuses relative paths (Host_SaveConfig_f)")
    func saveConfigCommand() throws {
        let folder = TemporaryFolder()
        let profile = GameProfile(
            gameDirectory: folder.url.appending(path: "data1"), supportDirectory: folder.url.appending(path: "support"))
        var host = GameHost()
        host.interpreter.enqueue("volume 0.5\nsaveconfig mine.cfg\nsaveconfig\nsaveconfig ../up.cfg\nsaveconfig a b\n")
        let frame = try host.requireFrame(after: 0.02)
        #expect(
            frame.consoleOutput
                == "saveConfig <savename> : save a config file\nRelative pathnames are not allowed.\n"
                + "saveConfig <savename> : save a config file\n")
        let requests = host.takeConfigurationSaveRequests()
        #expect(requests == ["mine.cfg"] && host.takeConfigurationSaveRequests().isEmpty)
        for name in requests { try profile.saveConfiguration(of: host, named: name) }
        #expect(profile.script(named: "mine.cfg") == host.configuration)
        #expect(throws: GameProfile.UnsafeFileName(name: "../up.cfg")) {
            try profile.saveConfiguration(of: host, named: "../up.cfg")
        }
    }

    @Test("Each game directory gets its own settings folder")
    func separateSettingsPerGame() {
        let support = URL(filePath: "/tmp/support")
        let id1 = GameProfile(gameDirectory: URL(filePath: "/games/id1"), supportDirectory: support)
        let rogue = GameProfile(gameDirectory: URL(filePath: "/games/rogue"), supportDirectory: support)
        #expect(id1.settingsDirectory != rogue.settingsDirectory)
        #expect(id1.settingsDirectory.lastPathComponent.count == 24)
    }

    @Test("Paths that could leave the game folder are refused", arguments: ["../outside", "/etc/hosts", "a\\b", ""])
    func unsafePaths(path: String) {
        let profile = GameProfile(gameDirectory: URL(filePath: "/games/id1"), supportDirectory: URL(filePath: "/tmp"))
        #expect(profile.script(named: path) == nil)
    }

    @Test("Built-in scripts keep the host usable without game data")
    func builtInScripts() {
        let folder = TemporaryFolder()
        let profile = GameProfile(gameDirectory: folder.url, supportDirectory: folder.url.appending(path: "support"))
        #expect(profile.script(named: "hexen.rc") == GameProfile.startupScript)
        #expect(profile.script(named: "quake.rc") == nil)
        #expect(profile.script(named: "default.cfg")?.contains("bind w +forward") == true)
        #expect(profile.script(named: "autoexec.cfg") == "")
        #expect(profile.script(named: "missing.cfg") == nil)
    }

    @Test("Script text ends at the first NUL byte")
    func stopsAtNul() throws {
        let folder = TemporaryFolder()
        try folder.write("echo kept\n\0echo dropped\n", to: "game/test.cfg")
        let profile = GameProfile(gameDirectory: folder.url.appending(path: "game"), supportDirectory: folder.url)
        #expect(profile.script(named: "test.cfg") == "echo kept\n")
    }
}
