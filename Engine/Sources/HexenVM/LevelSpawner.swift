// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's SV_MAIN.C (SV_SpawnServer, up to the first physics frame) and PR_EDICT.C
// (PR_LoadProgs, ED_LoadFromFile).
import Foundation
import HexenAssets
import HexenFoundation

/// Turns a map's entity lump into edicts and runs each one's HexenC spawn function.
public struct LevelSpawner: Sendable {
    /// The server settings that decide which entities a level keeps.
    public struct Settings: Sendable {
        public var skill: Float = 1
        public var deathmatch: Float = 0
        public var coop: Float = 0
        /// The single player's class (`cl_playerclass`): 1 paladin, 2 crusader, 3 necromancer,
        /// 4 assassin, 5 demoness. Entities flagged against it are left out.
        public var playerClass: Float = 0
        /// `randomclass`: deathmatch players respawn as a random class.
        public var randomClass: Float = 0
        /// Cross-level flags such as the collected sigils.
        public var serverFlags: Float = 0
        /// Where the player arrives when a `changelevel` names a spot (QUAKE2RJ's `startspot`).
        public var startSpot = ""
        public var clientSlots = 1
        /// `max_temp_edicts`: the edicts kept for `spawn_temp` after the client slots.
        public var temporarySlots = 30
        /// Further console variables HexenC may read with `cvar`.
        public var consoleVariables: [String: String] = [:]

        public init() {}

        /// SV_SpawnServer's `current_skill`: `skill` plus 0.1, truncated and clamped to 0...4.
        var effectiveSkill: Int { min(4, max(0, Int((Double(skill) + 0.1).truncatedToInt32))) }
    }

    /// Spawn flags that keep an entity out of a mode, a class or a skill level (SERVER.H).
    private struct Inhibit: OptionSet {
        let rawValue: Int
        static let notPaladin = Inhibit(rawValue: 0x100)
        static let notCleric = Inhibit(rawValue: 0x200)
        static let notNecromancer = Inhibit(rawValue: 0x400)
        static let notAssassin = Inhibit(rawValue: 0x800)
        static let notEasy = Inhibit(rawValue: 0x1000)
        static let notMedium = Inhibit(rawValue: 0x2000)
        static let notHard = Inhibit(rawValue: 0x4000)
        static let notDeathmatch = Inhibit(rawValue: 0x8000)
        static let notCoop = Inhibit(rawValue: 0x1_0000)
        static let notSingle = Inhibit(rawValue: 0x2_0000)
    }

    /// `sv.time` while a level spawns.
    static let spawnTime: Float = 1

    public let program: HexenProgram
    public let resources: (any LevelResourceProvider)?
    public var settings: Settings
    /// Record builtin calls and pointer stores, for the reference trace.
    public var recordsTrace = false
    /// The random number generator the level's HexenC starts with. Raven's engine has one `rand()`
    /// for the whole program, so a host that also runs a client passes the shared one in.
    public var random = HexenRandomGenerator()

    public init(program: HexenProgram, resources: (any LevelResourceProvider)?, settings: Settings = Settings()) {
        self.program = program
        self.resources = resources
        self.settings = settings
    }

    /// Spawns `maps/<name>.bsp` and returns the level as it stands before its first frame.
    public func spawn(_ map: BSPMap, named name: String) throws(VirtualMachineError) -> SpawnedLevel {
        try spawn(entities: map.entities, submodelBounds: map.submodels.map(\.cullingBounds), named: name)
    }

    /// Spawns a level from its entity blocks and the bounds of its brush submodels, the world
    /// first. `spawn(_:named:)` passes a map's; tests pass synthetic ones.
    public func spawn(
        entities mapEntities: [BSPMap.Entity], submodelBounds: [BSPBounds], named name: String
    ) throws(VirtualMachineError) -> SpawnedLevel {
        try spawn(entities: mapEntities, submodelBounds: submodelBounds, named: name) { $0 }.level
    }

    /// Spawns a level with spawn functions running through a host that wraps the level builtins,
    /// as a server does so that every `setorigin` and `setmodel` also links the entity into its
    /// world in Raven's order. `makeHost` receives the builtins before the first entity spawns.
    public func spawn<Host: LevelBuiltinHost>(
        entities mapEntities: [BSPMap.Entity], submodelBounds: [BSPBounds], named name: String,
        makeHost: (LevelBuiltins) throws(VirtualMachineError) -> Host
    ) throws(VirtualMachineError) -> (level: SpawnedLevel, host: Host) {
        var machine = VirtualMachine(
            program: program, clientSlots: settings.clientSlots, temporarySlots: settings.temporarySlots)
        machine.random = random
        try Self.lift { () throws(VirtualMachineError.Fault) in try loadLocalizedStrings(into: &machine) }
        let mapPath = "maps/\(name).bsp"
        var host = try makeHost(
            LevelBuiltins(
                mapPath: mapPath, submodelBounds: submodelBounds, program: program, resources: resources,
                consoleVariables: consoleVariables(), recordsTrace: recordsTrace))
        let fields = LevelFields(program)
        var spawned: [SpawnedLevel.Entity] = []
        var music = LevelMusic()
        try Self.lift { () throws(VirtualMachineError.Fault) in
            try prepareWorld(&machine, mapPath: mapPath, levelName: name, fields: fields)
        }
        for (index, entity) in mapEntities.enumerated() {
            let spawn = try Self.lift { () throws(VirtualMachineError.Fault) in
                let id = index == 0 ? EntityID.world : try machine.entities.allocate(at: Double(Self.spawnTime))
                return try parse(entity, into: id, of: &machine, fields: fields, music: &music).map { (id, $0) }
            }
            guard let (id, function) = spawn else { continue }
            spawned.append(SpawnedLevel.Entity(id: id, className: function.className))
            host.levelBuiltins.recordSpawn(id, className: function.className)
            try Self.lift { () throws(VirtualMachineError.Fault) in
                machine.globals[try require(machine.systemGlobals.selfEntity, "self")] = id
            }
            try machine.execute(function.function, builtins: &host)
        }
        machine.isLevelActive = true
        return (SpawnedLevel(machine: machine, entities: spawned, music: music, builtins: host.levelBuiltins), host)
    }

    /// Runs engine-side work whose faults happen outside any HexenC function.
    private static func lift<Result>(
        _ body: () throws(VirtualMachineError.Fault) -> Result
    ) throws(VirtualMachineError) -> Result {
        do {
            return try body()
        } catch {
            throw VirtualMachineError(error)
        }
    }

    /// The parts of SV_SpawnServer before ED_LoadFromFile: the world entity and the globals.
    private func prepareWorld(
        _ machine: inout VirtualMachine, mapPath: String, levelName: String, fields: LevelFields
    ) throws(VirtualMachineError.Fault) {
        let world = EntityID.world
        machine.entities[world, try require(fields.model, "model")] = machine.strings.allocate(mapPath)
        machine.entities[world, try require(fields.modelIndex, "modelindex")] = 1
        machine.entities[world, try require(fields.solid, "solid")] = LevelFields.solidBSP
        machine.entities[world, try require(fields.moveType, "movetype")] = LevelFields.moveTypePush
        if settings.coop != 0 {
            machine.globals[try program.global("coop", as: Float.self)] = settings.coop
        } else {
            machine.globals[try program.global("deathmatch", as: Float.self)] = settings.deathmatch
        }
        if let randomClass = try? program.global("randomclass", as: Float.self) {
            machine.globals[randomClass] = settings.randomClass
        }
        machine.globals[try program.global("mapname", as: StringReference.self)] = machine.strings.allocate(levelName)
        if let startSpot = try? program.global("startspot", as: StringReference.self) {
            machine.globals[startSpot] = machine.strings.allocate(settings.startSpot)
        }
        machine.globals[try program.global("serverflags", as: Float.self)] = settings.serverFlags
        machine.globals[try require(machine.systemGlobals.time, "time")] = Self.spawnTime
        // PR_LoadProgs copies the class into the mission pack's `cl_playerclass` global; the original
        // game's programs have none.
        if let playerClass = machine.systemGlobals.playerClass {
            machine.globals[playerClass] = settings.playerClass
        }
    }

    /// Parses one entity block, then applies ED_LoadFromFile's filters. Returns the spawn
    /// function to run, or `nil` when the entity was freed instead.
    private func parse(
        _ entity: BSPMap.Entity, into id: EntityID, of machine: inout VirtualMachine, fields: LevelFields,
        music: inout LevelMusic
    ) throws(VirtualMachineError.Fault) -> (className: String, function: FunctionReference)? {
        try EntityFieldParser(program: program).apply(entity, to: id, of: &machine, music: &music)
        let flags = Inhibit(
            rawValue: Int(machine.entities[id, try require(fields.spawnFlags, "spawnflags")].truncatedToInt32))
        let className = machine.entities[id, try require(fields.className, "classname")]
        guard flags.isDisjoint(with: excludedFlags), className != .empty,
            let function = program.function(named: try machine.strings.string(className))
        else {
            machine.freeEntity(id)
            return nil
        }
        return (try machine.strings.string(className), function)
    }

    /// The spawn flags that leave an entity out: the mode's, in single player the class's, and the
    /// skill's. `coop` turns `deathmatch` off before the level starts.
    private var excludedFlags: Inhibit {
        var excluded: Inhibit
        if settings.coop != 0 {
            excluded = .notCoop
        } else if settings.deathmatch != 0 {
            excluded = .notDeathmatch
        } else {
            excluded = .notSingle
            switch Int(settings.playerClass.truncatedToInt32) {
            case 1: excluded.insert(.notPaladin)
            case 2: excluded.insert(.notCleric)
            case 3, 5: excluded.insert(.notNecromancer)
            case 4: excluded.insert(.notAssassin)
            default: break
            }
        }
        switch settings.effectiveSkill {
        case 0: excluded.insert(.notEasy)
        case 1: excluded.insert(.notMedium)
        default: excluded.insert(.notHard)
        }
        return excluded
    }

    /// The console variables spawn functions may read, as a fresh server has them. SV_SpawnServer
    /// writes the clamped skill back with `Cvar_SetValue`, which prints `%f`.
    private func consoleVariables() -> [String: String] {
        let deathmatch = settings.coop != 0 ? 0 : settings.deathmatch
        var variables = [
            "skill": String(format: "%f", Double(settings.effectiveSkill)),
            "deathmatch": String(format: "%g", Double(deathmatch)),
            "coop": String(format: "%g", Double(settings.coop)),
            "teamplay": "0", "fraglimit": "0", "timelimit": "0", "noexit": "0", "samelevel": "0",
            "temp1": "0", "registered": "1", "oem": "0", "sv_gravity": "800", "sv_aim": "0.93",
            "randomclass": String(format: "%g", Double(settings.randomClass)),
            "_cl_playerclass": String(format: "%g", Double(settings.playerClass)),
        ]
        variables.merge(settings.consoleVariables) { _, configured in configured }
        return variables
    }

    /// `PR_LoadStrings`: the level's machine gets `strings.txt` before anything spawns.
    private func loadLocalizedStrings(into machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        guard let resources else { return }
        do {
            machine.loadLocalizedStrings(try resources.localizedStrings())
        } catch {
            throw .programError("PR_LoadStrings: couldn't load strings.txt: \(error)")
        }
    }
}
