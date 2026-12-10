// SPDX-License-Identifier: GPL-2.0-or-later
// The driver of Reference/capture_play.c (Ref_PlayCapture, walk_route, write_row, Ref_PlayTouch),
// run on the Swift session so the two engines can be compared row by row.
import Foundation
import HexenAssets
import HexenClient
import HexenFoundation
import HexenServer
import HexenVM

/// Plays retail HeXen II from a script of console steps, a server tick per host frame, and records
/// the player after every frame and the triggers, buttons and doors it touches.
public enum ScriptedPlay {
    /// One host frame of `play`: one server tick.
    public static let frameDuration: Float = 0.05
    /// The frames a route leg may take before the run is called stalled.
    static let legFrameLimit = 600

    public struct ScriptError: Error, Sendable, CustomStringConvertible {
        public let description: String
        init(_ description: String) { self.description = description }
    }

    /// `captures/play.tsv` and `captures/contacts.tsv`.
    public struct Record: Sendable, Equatable {
        public static let header =
            "frame\tmap\ttime\tx\ty\tz\tvx\tvy\tvz\tpitch\tyaw\troll\thealth\tbluemana\tgreenmana\texperience"
            + "\tlevel\tclass\tweapon\tflags\tvials\ttorch\tlight\n"
        public var table = header
        public var contacts = ""
    }

    /// A session with the retail start-up: `hexen.rc` runs from the packs only, so a player's own
    /// `config.cfg` cannot change the result, and no map is given.
    public static func retailSession(assets: GameAssets, launchArguments: [String] = []) throws -> GameSession {
        var session = try GameSession(assets: assets)
        session.start(scripts: PackScriptsOnly(files: assets.files), launchArguments: launchArguments)
        return session
    }

    public struct PackScriptsOnly: ScriptSource {
        let files: GameFileSystem

        public init(files: GameFileSystem) { self.files = files }

        public func script(named name: String) -> String? {
            guard let file = try? files.file(name), file.source.lowercased().hasSuffix(".pak") else { return nil }
            return PackedScripts(files: files).script(named: name)
        }
    }

    /// Ref_PlayCapture: closes the menu `hexen.rc` opened, then runs each step of `steps` (a frame
    /// count, a tab and console text; `#` lines are comments). A step `route <name>` walks the route
    /// table `routes` gives for that name instead. Saves go to `saves`, or to a temporary folder
    /// removed afterwards, stamped with `saveClock`.
    public static func play(
        steps: String, routes: (String) throws -> String, assets: GameAssets, saves: SaveDirectory? = nil,
        saveClock: (@Sendable () -> Date)? = nil
    ) throws -> Record {
        var run = PlayRun(session: try retailSession(assets: assets))
        run.session.recordsPlayerTouches = true
        let temporary = FileManager.default.temporaryDirectory.appending(path: "ScriptedPlay-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temporary) }
        run.session.saveDirectory = saves ?? SaveDirectory(directory: temporary)
        if let saveClock { run.session.saveClock = saveClock }
        // The C run's hexen.rc (linked from the player's folder) ends with `menu_main`; the packs hold no
        // hexen.rc, so the menu is opened here for `togglemenu` to close. A script that starts with
        // `map` never notices; one that starts with `load` would stay in the menu.
        run.session.openMainMenu()
        run.session.enqueue("togglemenu\n")
        for line in steps.split(separator: "\n", omittingEmptySubsequences: false) {
            guard !line.hasPrefix("#"), let tab = line.firstIndex(of: "\t") else { continue }
            let frames = Int(HexenNumber.leadingInteger(of: String(line[..<tab])))
            let command = String(line[line.index(after: tab)...])
            if command.hasPrefix("route ") {
                let name = String(command.dropFirst("route ".count))
                try run.walk(try Waypoint.parse(routes(name)), named: name, frameLimit: frames)
                continue
            }
            run.session.enqueue(command + "\n")
            for _ in 0..<frames { try run.frame() }
        }
        return run.record
    }
}

/// A play capture in progress.
struct PlayRun {
    var session: GameSession
    var record = ScriptedPlay.Record()
    var frameNumber = 0
    /// `touched[]`: entity numbers already recorded, kept across levels as the C array is.
    var touched: Set<Int> = []
    var touchesRead = 0
    var touchLevel = ""

    /// `signed_on`: the server is running, the client signed on and the first slot spawned.
    var isSignedOn: Bool { session.client.isSignedOn && session.server?.isClientSpawned(0) == true }

    /// `run_frame`: a host frame, then a row once signed on.
    mutating func frame() throws {
        session.advance(by: ScriptedPlay.frameDuration)
        if let error = session.lastError { throw ScriptedPlay.ScriptError(error) }
        noteContacts()
        frameNumber += 1
        if isSignedOn, let server = session.server { record.table += Self.row(frameNumber, server: server) }
    }

    /// Ref_PlayTouch, read after the frame: the first touch by the player of each trigger, button
    /// or door, stamped with the frames completed before it.
    private mutating func noteContacts() {
        guard let server = session.server else { return }
        if server.levelName != touchLevel || server.playerTouches.count < touchesRead {
            touchLevel = server.levelName
            touchesRead = 0
        }
        // Doors and buttons rename themselves when they spawn (`door`, `door_rotating`, `button`; DOORS.HC, BUTTONS.HC).
        let kinds = ["trigger_", "door", "button", "func_door", "func_button"]
        for entity in server.playerTouches.dropFirst(touchesRead) where !touched.contains(entity.index) {
            let name = server.className(of: entity)
            guard kinds.contains(where: name.hasPrefix) else { continue }
            touched.insert(entity.index)
            record.contacts += "\(frameNumber)\t\(server.levelName)\t\(entity.index)\t\(name)\n"
        }
        touchesRead = server.playerTouches.count
    }

    /// `write_row`: the player's state, `%.9g` for the floats and `%d` for the flags.
    static func row(_ frame: Int, server: GameServer) -> String {
        let player = EntityID(1)
        func value(_ name: String) -> SIMD3<Float> { server.entityValue(name, of: player) }
        let vectors = ["origin", "velocity", "v_angle"].flatMap { name in
            let vector = value(name)
            return [vector.x, vector.y, vector.z]
        }
        let numbers = ["health", "bluemana", "greenmana", "experience", "level", "playerclass", "weapon"].map {
            value($0).x
        }
        let flags = String(Int32(saturating: value("flags").x))
        let counts = ["cnt_h_boost", "cnt_torch", "light_level"].map { value($0).x }
        let text =
            [String(frame), server.levelName, String(format: "%.9g", server.time)]
            + (vectors + numbers).map(Self.formatted) + [flags] + counts.map(Self.formatted)
        return text.joined(separator: "\t") + "\n"
    }

    private static func formatted(_ value: Float) -> String { String(format: "%.9g", Double(value)) }
}
