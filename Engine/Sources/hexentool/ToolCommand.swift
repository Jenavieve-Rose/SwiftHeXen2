// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation
import HexenAssets
import HexenClient
import HexenHost
import HexenMetalRenderer
import HexenServer
import HexenSoftwareRenderer
import HexenVM

/// One parsed `hexentool` invocation.
enum ToolCommand {
    /// `program --data <data1>`: the facts of the game's `progs.dat`.
    case program(data: URL)
    /// `spawn --data <data1> [--game <folder>] --map <name> [--class 1] [--skill 1] [--fields]`: the C reference's
    /// spawn trace for a map, run by the program `maplist.txt` names for it, with `--game` naming a mission pack
    /// folder beside `data1`.
    case spawn(data: URL, game: String?, map: String, settings: LevelSpawner.Settings, includesFields: Bool)
    /// `replay --data <data1> --demo <name> --frames 32,128,256 --out <dir> [--timedemo]`: plays a demo and writes
    /// its opcode trace and client checkpoints for `Reference/verify_replay.py`.
    case replay(data: URL, options: ReplayCapture.Options)
    /// `render` with the same options: plays a demo through the software renderer and writes the view's stages
    /// and the finished screen at each checkpoint for `Reference/verify_software.py`.
    case render(data: URL, options: ReplayCapture.Options)
    /// `campaign --data <data1> [--game <folder>] --map <name> [--class 1] [--frames 200]`: the C reference's
    /// campaign checkpoint of a level, for `Reference/verify_campaign.py`.
    case campaign(data: URL, game: String?, map: String, playerClass: Int, frames: Int)
    /// `benchmark --data <data1> [--demo demo1] [--repeats 3] [--sizes 320x200,...]`: timedemo frame times in
    /// both renderers (10.3), or in the software renderer alone at the sizes given.
    case benchmark(data: URL, demos: [String], repeats: Int, sizes: [(Int, Int)]?)
    /// `play --data <data1> [--game <folder>] --steps <file> --out <folder>`: the C reference's `play` capture:
    /// plays the steps (route tables are read beside them) and writes `play.tsv` and `contacts.tsv` for
    /// `Reference/verify_play.py`; `--game portals` plays the mission pack.
    case play(data: URL, game: String?, steps: URL, output: URL)
    /// `mix --data <data1> --script <scene> --output <file>`: mixes a sound scene on `demo1` into raw 16-bit
    /// stereo for `Reference/verify_mix.py`.
    case mix(data: URL, script: URL, output: URL)
    /// `save --data <data1> --steps <file> --saves <folder> --out <folder> [--clock <seconds>]`: the C
    /// reference's `save` capture: plays the steps with saves written to and loaded from `--saves`,
    /// stamped with the pinned clock, and writes `play.tsv` and `contacts.tsv` for
    /// `Reference/verify_save.py`.
    case save(data: URL, steps: URL, saves: URL, output: URL, clock: Date)
    /// `menus --data <data1> [--game <folder>] --steps <menu steps> --out <folder>`: drives HeXen II's menus by
    /// key presses and writes the finished screens for `Reference/verify_menus.py`.
    case menus(data: URL, game: String?, steps: URL, output: URL)
    /// `hud --data <data1> --demo <name> --script <hud script> --out <folder>`: the C reference's `hud` capture,
    /// for `Reference/verify_hud.py`.
    case hud(data: URL, capture: HUDCapture)

    static let usage = """
        usage: hexentool program --data <data1 folder>
               hexentool spawn --data <data1 folder> [--game <folder>] --map <name> [--class 1] [--skill 1] [--fields]
               hexentool replay --data <data1 folder> --demo <name> --frames 32,128,256 --out <folder> [--timedemo]
               hexentool render --data <data1 folder> --demo <name> --frames 32,128,256 --out <folder> [--timedemo]
               hexentool campaign --data <data1 folder> [--game <folder>] --map <name> [--class 1] [--frames 200]
               hexentool benchmark --data <data1 folder> [--demo demo1,demo2,demo3] [--repeats 3] [--sizes 640x480,...]
               hexentool play --data <data1 folder> [--game <folder>] --steps <play steps> --out <folder>
               hexentool mix --data <data1 folder> --script <scene> --output <file>
               hexentool save --data <data1 folder> --steps <play steps> --saves <folder> --out <folder> [--clock <seconds>]
               hexentool menus --data <data1 folder> [--game <folder>] --steps <menu steps> --out <folder>
               hexentool hud --data <data1 folder> --demo <name> --script <hud script> --out <folder>

        """

    struct UsageError: Error, CustomStringConvertible {
        let description: String
    }

    init(arguments: [String]) throws {
        guard let name = arguments.first else { throw UsageError(description: "no command given") }
        var options: [String: String] = [:]
        var flags: Set<String> = []
        var remaining = arguments.dropFirst()[...]
        while let option = remaining.popFirst() {
            if option == "--fields" || option == "--timedemo" {
                flags.insert(option)
            } else if let value = remaining.popFirst(), option.hasPrefix("--") {
                options[option] = value
            } else {
                throw UsageError(description: "unexpected argument \(option)")
            }
        }
        guard let data = options["--data"] else { throw UsageError(description: "--data is required") }
        self = try Self.command(
            named: name, data: URL(filePath: data, directoryHint: .isDirectory), options: options, flags: flags)
    }

    private static func command(
        named name: String, data directory: URL, options: [String: String], flags: Set<String>
    ) throws -> ToolCommand {
        switch name {
        case "program":
            return .program(data: directory)
        case "spawn":
            return try spawnCommand(data: directory, options: options, flags: flags)
        case "replay":
            return .replay(data: directory, options: try replayOptions(options, flags: flags))
        case "render":
            return .render(data: directory, options: try replayOptions(options, flags: flags))
        case "benchmark":
            let demos = (options["--demo"] ?? "demo1,demo2,demo3").split(separator: ",").map(String.init)
            let sizes = options["--sizes"].map { list in
                list.split(separator: ",").compactMap { size -> (Int, Int)? in
                    let parts = size.split(separator: "x").compactMap { Int($0) }
                    return parts.count == 2 ? (parts[0], parts[1]) : nil
                }
            }
            return .benchmark(
                data: directory, demos: demos, repeats: max(1, Int(options["--repeats"] ?? "3") ?? 3), sizes: sizes)
        case "campaign":
            return try campaignCommand(data: directory, options: options)
        case "play":
            return try playCommand(data: directory, options: options)
        case "mix":
            guard let script = options["--script"], let output = options["--output"] else {
                throw UsageError(description: "--script and --output are required")
            }
            return .mix(data: directory, script: URL(filePath: script), output: URL(filePath: output))
        case "save":
            guard let steps = options["--steps"], let saves = options["--saves"], let output = options["--out"] else {
                throw UsageError(description: "--steps, --saves and --out are required")
            }
            let clock = options["--clock"].flatMap(Double.init).map(Date.init(timeIntervalSince1970:))
            return .save(
                data: directory, steps: URL(filePath: steps), saves: URL(filePath: saves, directoryHint: .isDirectory),
                output: URL(filePath: output), clock: clock ?? ScriptedSave.referenceClock)
        case "menus":
            guard let steps = options["--steps"], let output = options["--out"] else {
                throw UsageError(description: "--steps and --out are required")
            }
            return .menus(
                data: directory, game: options["--game"], steps: URL(filePath: steps),
                output: URL(filePath: output, directoryHint: .isDirectory))
        case "hud":
            guard let demo = options["--demo"], let script = options["--script"], let output = options["--out"] else {
                throw UsageError(description: "--demo, --script and --out are required")
            }
            return .hud(
                data: directory,
                capture: HUDCapture(
                    demo: demo, script: URL(filePath: script),
                    output: URL(filePath: output, directoryHint: .isDirectory)))
        default:
            throw UsageError(description: "unknown command \(name)")
        }
    }

    /// Runs the command and returns what it prints, as raw 8-bit text.
    func run() throws -> [UInt8] {
        switch self {
        case .program(let data):
            let program = try Self.loadProgram(GameAssets(directory: data))
            return Array(ProgramFacts(program).description.utf8)
        case .spawn(let data, let game, let map, let settings, let includesFields):
            return try Self.spawnTrace(
                data: data, game: game, map: map, settings: settings, includesFields: includesFields)
        case .replay(let data, let options):
            return Array(try ReplayCapture(options: options).run(assets: GameAssets(directory: data)).utf8)
        case .render(let data, let options):
            return Array(try RenderCapture(options: options).run(assets: GameAssets(directory: data)).utf8)
        case .benchmark(let data, let demos, let repeats, let sizes):
            return Array(try Self.benchmarkTable(data: data, demos: demos, repeats: repeats, sizes: sizes).utf8)
        case .campaign(let data, let game, let map, let playerClass, let frames):
            let assets = try GameAssets(files: GameFileSystem(directory: data, game: game))
            let row = try ScriptedPlay.campaign(assets: assets, map: map, playerClass: playerClass, frames: frames)
            return Array(row.utf8)
        case .play(let data, let game, let steps, let output):
            try Self.capturePlay(data: data, game: game, steps: steps, output: output)
            return []
        case .mix(let data, let script, let output):
            let text = try String(contentsOf: script, encoding: .utf8)
            try Data(try ScriptedMix.mix(script: text, assets: GameAssets(directory: data))).write(to: output)
            return []
        case .save(let data, let steps, let saves, let output, let clock):
            let folder = steps.deletingLastPathComponent()
            let record = try ScriptedSave.capture(
                steps: String(contentsOf: steps, encoding: .utf8),
                routes: { try String(contentsOf: folder.appending(path: $0), encoding: .utf8) },
                assets: GameAssets(directory: data), folder: saves, clock: clock)
            try Self.write(record, to: output)
            return []
        case .menus(let data, let game, let steps, let output):
            let assets = try GameAssets(files: GameFileSystem(directory: data, game: game))
            let capture = try MenuCapture(steps: String(contentsOf: steps, encoding: .utf8), output: output)
            return Array(try capture.run(assets: assets).utf8)
        case .hud(let data, let capture):
            return Array(try capture.run(assets: GameAssets(directory: data)).utf8)
        }
    }

    /// Every demo's timedemo frame times in each benchmark configuration, as one table.
    private static func benchmarkTable(
        data: URL, demos: [String], repeats: Int, sizes: [(Int, Int)]?
    ) throws -> String {
        let assets = try GameAssets(directory: data)
        return try MainActor.assumeIsolated {
            var table = Benchmark.header
            for demo in demos {
                for configuration in Self.benchmarkConfigurations(demo: demo, repeats: repeats, softwareSizes: sizes) {
                    table += try Benchmark(configuration: configuration).run(assets: assets)
                }
            }
            return table
        }
    }

    /// Plays the steps, with route tables read beside them, and writes `play.tsv` and `contacts.tsv`.
    private static func capturePlay(data: URL, game: String?, steps: URL, output: URL) throws {
        let folder = steps.deletingLastPathComponent()
        let record = try ScriptedPlay.play(
            steps: String(contentsOf: steps, encoding: .utf8),
            routes: { try String(contentsOf: folder.appending(path: $0), encoding: .utf8) },
            assets: GameAssets(files: GameFileSystem(directory: data, game: game)))
        try write(record, to: output)
    }

    private static func write(_ record: ScriptedPlay.Record, to output: URL) throws {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try Data(record.table.utf8).write(to: output.appending(path: "play.tsv"))
        try Data(record.contacts.utf8).write(to: output.appending(path: "contacts.tsv"))
    }

    private static func campaignCommand(data directory: URL, options: [String: String]) throws -> ToolCommand {
        guard let map = options["--map"] else { throw UsageError(description: "--map is required") }
        guard let playerClass = Int(options["--class"] ?? "1"),
            let frames = Int(options["--frames"] ?? String(ScriptedPlay.campaignFrames))
        else { throw UsageError(description: "--class and --frames need whole numbers") }
        return .campaign(data: directory, game: options["--game"], map: map, playerClass: playerClass, frames: frames)
    }

    private static func playCommand(data directory: URL, options: [String: String]) throws -> ToolCommand {
        guard let steps = options["--steps"], let output = options["--out"] else {
            throw UsageError(description: "--steps and --out are required")
        }
        return .play(
            data: directory, game: options["--game"], steps: URL(filePath: steps),
            output: URL(filePath: output, directoryHint: .isDirectory))
    }

    private static func replayOptions(_ options: [String: String], flags: Set<String>) throws -> ReplayCapture.Options {
        guard let demo = options["--demo"], let output = options["--out"] else {
            throw UsageError(description: "--demo and --out are required")
        }
        let frames = try (options["--frames"] ?? "32,128,256").split(separator: ",").map { text in
            guard let frame = Int(text), frame > 0 else { throw UsageError(description: "bad frame number \(text)") }
            return frame
        }
        return ReplayCapture.Options(
            demo: demo, isTimedemo: flags.contains("--timedemo"), checkpoints: Set(frames),
            output: URL(filePath: output, directoryHint: .isDirectory))
    }

    private static func spawnCommand(
        data directory: URL, options: [String: String], flags: Set<String>
    ) throws -> ToolCommand {
        guard let map = options["--map"] else { throw UsageError(description: "--map is required") }
        var settings = LevelSpawner.Settings()
        settings.playerClass = try number(options["--class"] ?? "1", named: "--class")
        settings.skill = try number(options["--skill"] ?? "1", named: "--skill")
        return .spawn(
            data: directory, game: options["--game"], map: map, settings: settings,
            includesFields: flags.contains("--fields"))
    }

    /// Spawns a map with the program `maplist.txt` gives it, through the server's spawn host.
    private static func spawnTrace(
        data: URL, game: String?, map: String, settings: LevelSpawner.Settings, includesFields: Bool
    ) throws -> [UInt8] {
        let assets = try GameAssets(files: GameFileSystem(directory: data, game: game))
        var programs = ProgramLibrary(files: assets.files)
        let level = try GameServer.spawnLevel(
            named: map, map: try assets.map(named: map), program: try programs.program(forMap: map),
            resources: assets, settings: settings, recordsTrace: includesFields)
        return SpawnTrace(level, includesFields: includesFields).bytes
    }

    private static func number(_ text: String, named name: String) throws -> Float {
        guard let value = Float(text) else { throw UsageError(description: "\(name) needs a number") }
        return value
    }

    private static func loadProgram(_ assets: GameAssets) throws -> HexenProgram {
        let file = try assets.files.file("progs.dat")
        return try HexenProgram(data: file.contents, file: file.path)
    }

    /// The software renderer at WinQuake's 320 by 200 and its largest modes, and Metal in a 1080p window and a
    /// 14-inch Retina window, at classic and native resolution.
    /// With `softwareSizes`, the software renderer at those sizes only.
    static func benchmarkConfigurations(
        demo: String, repeats: Int, softwareSizes: [(Int, Int)]? = nil
    ) -> [Benchmark.Configuration] {
        let software = (softwareSizes ?? [(320, 200), (640, 480), (1280, 1024)]).map { width, height in
            Benchmark.Configuration(
                demo: demo, backend: .software, screen: ScreenGeometry(width: width, height: height),
                targetWidth: width * 2, targetHeight: height * 2, resolution: .classic, repeats: repeats)
        }
        let metal = [(1920, 1080, RenderResolution.classic), (1920, 1080, .native), (3024, 1964, .native)].map {
            width, height, resolution in
            Benchmark.Configuration(
                demo: demo, backend: .metal, screen: .classic, targetWidth: width, targetHeight: height,
                resolution: resolution, repeats: repeats)
        }
        return softwareSizes == nil ? software + metal : software
    }
}
