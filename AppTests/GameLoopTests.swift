// SPDX-License-Identifier: GPL-2.0-or-later
// T8.7 (with T8.5 and the mission pack): the app's own frame loop on HeXen II's data, started from the launcher's
// model. Levels start with the console commands the difficulty menu ends in (`map demo1`), so the loop does not
// depend on the menus' layout. Ledger row L-22.
import Foundation
import HexenAssets
import HexenClient
import HexenCommands
import HexenFoundation
import HexenHost
import HexenMetalRenderer
import HexenServer
import HexenSoftwareRenderer
import HexenTestSupport
import QuartzCore
import Testing

@testable import SwiftHeXen2

@Suite("Game loop", .tags(.retailData), .enabled(if: RetailData.isAvailable), .serialized)
@MainActor
struct GameLoopTests {
    /// A controller drawing into a window-sized layer, ticking at 60 frames a second, silent.
    @MainActor
    final class Harness: CustomStringConvertible {
        let controller: GameController
        let target: LayerPresentationTarget
        private var time: CFTimeInterval = 1000
        var didQuit = false

        /// Launches as Play does: the launcher's settings make the choice.
        init(settings: LaunchSettings, support: URL) throws {
            let folder = try #require(RetailData.directory)
            controller = try GameController(choice: settings.choice(folder: folder), supportDirectory: support)
            let layer = CAMetalLayer()
            layer.device = controller.display.metal.device
            layer.bounds = CGRect(x: 0, y: 0, width: 960, height: 600)
            layer.contentsScale = 1
            target = LayerPresentationTarget(layer: layer)
            controller.onQuit = { [unowned self] in self.didQuit = true }
            run(frames: 2)
            enter("volume 0; bgmvolume 0")
        }

        func run(frames: Int) {
            for _ in 0..<frames {
                time += 1.0 / 60
                controller.tick(timestamp: time, target: target, isFullScreen: false)
            }
        }

        /// Runs until `condition` holds, at most `limit` frames.
        func run(until condition: () -> Bool, limit: Int = 1200) -> Bool {
            for _ in 0..<limit {
                if condition() { return true }
                run(frames: 1)
            }
            return condition()
        }

        /// Console text, as typed at the console.
        func enter(_ text: String) {
            controller.session.enqueue(text + "\n")
            run(frames: 2)
        }

        func hold(_ key: Key, isPressed: Bool) {
            controller.enqueue(.key(KeyEvent(key: key, isPressed: isPressed)))
            run(frames: 2)
        }

        /// The key `default.cfg` (or the controller's starting bindings) bound to `command`.
        func key(boundTo command: String) throws -> Key {
            let bindings = controller.session.host.interpreter.bindings
            return try #require((0...255).map { Key(number: UInt8($0)) }.first { bindings[$0] == command })
        }

        var level: String? { controller.session.server?.levelName }
        var isPlaying: Bool { controller.session.client.isSignedOn && controller.session.displayFrame != nil }
        var origin: SIMD3<Float>? { controller.session.latestRenderFrame?.camera.origin }
        var playerClass: Int? { controller.session.latestRenderFrame?.hud.scores.first?.playerClass }
        func isHeld(_ action: ButtonAction) -> Bool { controller.session.host.buttons[action].isHeld }
        /// Kept short: a failed expectation describes the harness, and the whole game is a lot of text.
        nonisolated var description: String { "Harness" }
    }

    private static func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "SwiftHeXen2Tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static func settings(game: String = "data1", playerClass: PlayerClass, renderer: GameDisplay.Backend)
        throws -> (LaunchSettings, () -> Void)
    {
        let suite = "SwiftHeXen2Tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let settings = LaunchSettings(defaults: defaults)
        settings.folder = RetailData.directory
        settings.game = game
        settings.playerClass = playerClass
        settings.renderer = renderer
        return (settings, { defaults.removePersistentDomain(forName: suite) })
    }

    @Test(
        "T8.7: launch with a class, play, travel the hub, save, quit, relaunch, load and play on",
        arguments: GameDisplay.Backend.allCases)
    func saveAndResume(renderer: GameDisplay.Backend) throws {
        let support = try Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: support) }
        let (settings, forget) = try Self.settings(playerClass: .necromancer, renderer: renderer)
        defer { forget() }

        let first = try Harness(settings: settings, support: support)
        #expect(first.controller.keyDestination == .menu, "The game opens on the main menu")
        first.enter("skill 1; map demo1")
        #expect(first.run { first.isPlaying && first.level == "demo1" })
        #expect(first.controller.keyDestination == .game)
        #expect(first.run { first.playerClass == PlayerClass.necromancer.rawValue })
        // The level names its song, so music is cued whatever `bgmtype` the configuration chose (but `none`).
        #expect(!first.controller.session.client.midiName.isEmpty)

        // Walk forward with default.cfg's key.
        let start = try #require(first.origin)
        let forward = try first.key(boundTo: "+forward")
        first.hold(forward, isPressed: true)
        first.run(frames: 60)
        first.hold(forward, isPressed: false)
        #expect(try #require(first.origin) != start)

        // Hub travel, then save to the first slot as the save menu does.
        first.enter("changelevel2 demo2")
        #expect(first.run { first.isPlaying && first.level == "demo2" })
        first.run(frames: 30)
        first.enter("save s0")
        #expect(Self.file(named: "info.dat", inFolder: "s0", under: support) != nil, "A save is a folder (8.7)")
        // `quit` from the game asks first, as Host_Quit_f does; y answers.
        first.enter("quit")
        first.hold(Key(number: UInt8(ascii: "y")), isPressed: true)
        first.hold(Key(number: UInt8(ascii: "y")), isPressed: false)
        #expect(first.run { first.didQuit })
        #expect(Self.file(named: "config.cfg", inFolder: nil, under: support) != nil)

        // Relaunch from the same settings and load.
        let second = try Harness(settings: settings, support: support)
        second.enter("load s0")
        #expect(second.run { second.isPlaying && second.level == "demo2" })
        #expect(second.run { second.playerClass == PlayerClass.necromancer.rawValue })
        second.run(frames: 300)
        #expect(second.controller.session.lastError == nil)
        #expect(second.isPlaying)
        if renderer == .metal {
            // Metal draws at the window's resolution: the 4:3 image in a 960 by 600 layer is 800 by 600.
            let drawn = try second.controller.display.metal.readTargets()
            #expect(drawn.width == 800 && drawn.height == 600)
        }
    }

    @Test(
        "Metal full screen keeps 4:3 at the display's own pixels",
        arguments: [(2560.0, 1440.0, 1.0, 1920, 1440), (1512.0, 982.0, 2.0, 2619, 1964)])
    func metalFullScreen(points: (Double, Double, Double, Int, Int)) throws {
        let (width, height, scale, imageWidth, imageHeight) = points
        let support = try Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: support) }
        let (settings, forget) = try Self.settings(playerClass: .paladin, renderer: .metal)
        defer { forget() }
        let harness = try Harness(settings: settings, support: support)
        harness.enter("map demo1")
        #expect(harness.run { harness.isPlaying })
        // A full-screen window covers the display; the layer's pixels are its points times the backing scale.
        harness.target.layer.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        harness.target.layer.contentsScale = scale
        harness.run(frames: 5)
        let layout = harness.target.layout
        #expect(layout.drawableWidth == Int(width * scale) && layout.drawableHeight == Int(height * scale))
        #expect(layout.imageRect.width == imageWidth && layout.imageRect.height == imageHeight)
        let drawn = try harness.controller.display.metal.readTargets()
        #expect(drawn.width == imageWidth && drawn.height == imageHeight)
    }

    @Test("T8.5: keys held as focus is lost, crouch included, are released and stay released on return")
    func refocusReleasesKeys() throws {
        let support = try Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: support) }
        let (settings, forget) = try Self.settings(playerClass: .assassin, renderer: .software)
        defer { forget() }
        let harness = try Harness(settings: settings, support: support)
        harness.enter("map demo1")
        #expect(harness.run { harness.isPlaying })
        let forward = try harness.key(boundTo: "+forward")
        let crouch = try harness.key(boundTo: "+crouch")
        harness.hold(forward, isPressed: true)
        harness.hold(crouch, isPressed: true)
        #expect(harness.isHeld(.forward) && harness.isHeld(.crouch))
        harness.controller.loseFocus()
        harness.run(frames: 2)
        #expect(!harness.isHeld(.forward) && !harness.isHeld(.crouch))
        harness.controller.regainFocus()
        harness.run(frames: 10)
        #expect(!harness.isHeld(.forward) && !harness.isHeld(.crouch))
        // The keys work again once pressed anew.
        harness.hold(crouch, isPressed: true)
        #expect(harness.isHeld(.crouch))
        harness.hold(crouch, isPressed: false)
        #expect(!harness.isHeld(.crouch))
    }

    @Test(
        "The mission pack starts with the Demoness", .tags(.missionPackData), .enabled(if: RetailData.hasMissionPack))
    func missionPack() throws {
        let support = try Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: support) }
        let (settings, forget) = try Self.settings(game: "portals", playerClass: .demoness, renderer: .software)
        defer { forget() }
        let harness = try Harness(settings: settings, support: support)
        harness.enter("map keep1")
        #expect(harness.run { harness.isPlaying && harness.level == "keep1" })
        #expect(harness.run { harness.playerClass == PlayerClass.demoness.rawValue })
        harness.run(frames: 300)
        #expect(harness.controller.session.lastError == nil)
        #expect(harness.isPlaying)
    }

    /// The first file called `name` under `support`, inside a folder called `folder` when one is given.
    private static func file(named name: String, inFolder folder: String?, under support: URL) -> URL? {
        FileManager.default.enumerator(at: support, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }
            .first { url in
                url.lastPathComponent == name
                    && (folder.map { url.deletingLastPathComponent().lastPathComponent == $0 } ?? true)
            }
    }
}
