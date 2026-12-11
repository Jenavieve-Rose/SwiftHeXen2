// SPDX-License-Identifier: GPL-2.0-or-later
// State follows Raven's Server.h (server_t, server_static_t); calls into HexenC follow WORLD.C
// (SV_TouchLinks) and SV_PHYS.C (SV_RunThink, SV_Impact).
import HexenAssets
import HexenFoundation
import HexenVM

/// Everything a running level has besides its HexenC machine: the collision world, the clients,
/// the messages being built and the clock. It runs the builtins HexenC calls.
///
/// Methods that may run HexenC take the machine as an `inout` parameter and pass the runtime back
/// to it, so touch and think functions can call builtins in turn.
struct ServerRuntime: LevelBuiltinHost, Sendable {
    /// `MAX_SCOREBOARD`: the most players a server can take.
    static let maximumClientLimit = 16
    /// `svs.maxclients`: the player slots, and the edicts after the world reserved for them.
    let maxClients: Int

    var levelBuiltins: LevelBuiltins
    var world: CollisionWorld
    let fields: ServerFields
    let globals: ServerGlobals
    /// The level's name, such as `e1m1` (`sv.name`).
    let levelName: String
    /// The CRC in the program's header, shown in the version banner.
    let programCRC: Int
    /// `svs.serverflags`: episode runes kept across levels; HexenC sees them as `serverflags`.
    var serverFlags: Float = 0
    var settings: ServerSettings {
        didSet { world.rotatesBrushModels = settings[.quake2Features] != 0 }
    }

    /// `sv.time`, in seconds; a level starts at 1.
    var time: Double = 1
    /// `host_frametime`: the length of the frame being run.
    var frameTime: Double = 0.1
    var isActive = false
    var isPaused = false
    /// `current_skill`: the skill the level spawned with.
    var skill = 0
    /// `sv.loadgame`: the edicts came from a save, so the player spawns as saved.
    var isLoadedGame = false

    var clients: [ClientSlot]
    /// `sv.datagram`: unreliable messages for every client this frame.
    var datagram = NetworkMessageWriter()
    /// `sv.reliable_datagram`: reliable messages for every client.
    var reliableDatagram = NetworkMessageWriter()
    /// `ent->baseline` of each entity, made when the level starts.
    var baselines: [EntityID: NetworkEntityState] = [:]
    /// `ent->baseline.ClearCount`.
    var clearCounts = ClearCounts()
    /// Each edict's `EntityStore.clearings(of:)` when its baseline and `ClearCount` were last brought up to date.
    var baselineClearings: [Int: UInt32] = [:]
    /// `info_mask` and `info_mask2` (Host_cmd.c): the objectives HexenC has shown.
    var objectiveMasks: [UInt32] = [0, 0]
    /// The two `static` counters of SV_WriteClientdataToMessage, shared by every client: every third
    /// call forces one more client-data field, in turn, so a lost datagram is repaired.
    var clientDataRefresh = (count: 0, field: 0)
    let statusFields: PlayerStatusFields
    /// `sv.cd_track` and `sv.midi_name`, from the worldspawn keys `CD` and `MIDI`.
    var music = LevelMusic()
    /// `sv_kingofhill`: the player holding the hill in that deathmatch mode, sent in the server info.
    var kingOfTheHill = 0
    /// `sv.startspot`: where a level change asked the player to start.
    var startSpot = ""
    /// `sv.lastcheck`, `sv.lastchecktime` and `checkpvs` for `checkclient`.
    var lastCheckedClient = 0
    var lastCheckTime: Double = 0
    var checkVisibility: PotentiallyVisibleSet?
    /// `svs.changelevel_issued`.
    var isChangeLevelIssued = false
    /// Console text HexenC queued for the host with `localcmd` and `changelevel`.
    var hostCommands = ""
    /// Console text printed by the server.
    var consoleOutput = ""
    /// The player whose command is being run (`sv_player`).
    var currentPlayer = EntityID(1)
    /// Entities the first player touched this level, in order, when `recordsPlayerTouches` is set.
    var recordsPlayerTouches = false
    var playerTouches: [EntityID] = []

    init(levelBuiltins: LevelBuiltins, map: BSPMap, levelName: String, program: HexenProgram, maxClients: Int)
        throws(VirtualMachineError.Fault)
    {
        self.maxClients = maxClients
        clients = Array(repeating: ClientSlot(), count: maxClients)
        self.levelBuiltins = levelBuiltins
        fields = try ServerFields(program)
        globals = try ServerGlobals(program)
        statusFields = try PlayerStatusFields(program)
        world = CollisionWorld(map: map, fields: try CollisionFields(program))
        self.levelName = levelName
        programCRC = program.crc
        self.levelBuiltins.consoleVariables = ServerSettings.defaults(merging: levelBuiltins.consoleVariables)
        settings = ServerSettings(self.levelBuiltins.consoleVariables)
        world.rotatesBrushModels = settings[.quake2Features] != 0
    }

    /// `pr_global_struct->time = sv.time`.
    func setTime(_ machine: inout VirtualMachine) {
        machine.globals[globals.time] = Float(time)
    }

    /// `PR_ExecuteProgram`, with faults reported against the function that raised them.
    mutating func run(_ function: FunctionReference, machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        machine.serverTime = time  // ED_Alloc and ED_Free read `sv.time`, not the `time` global.
        do {
            try machine.execute(function, builtins: &self)
        } catch {
            guard error.function != nil else { throw error.fault }
            throw .programError(error.description)
        }
    }

    /// Runs `function` with `self` and `other` set, restoring both afterwards, as touches do.
    mutating func run(
        _ function: FunctionReference, self entity: EntityID, other: EntityID, machine: inout VirtualMachine
    ) throws(VirtualMachineError.Fault) {
        let savedSelf = machine.globals[globals.selfEntity]
        let savedOther = machine.globals[globals.other]
        machine.globals[globals.selfEntity] = entity
        machine.globals[globals.other] = other
        try run(function, machine: &machine)
        machine.globals[globals.selfEntity] = savedSelf
        machine.globals[globals.other] = savedOther
    }

    /// Records a touch by the first player, for the scripted route's contact list.
    mutating func noteTouch(of entity: EntityID, by other: EntityID) {
        guard recordsPlayerTouches, other == EntityID(1), !playerTouches.contains(entity) else { return }
        playerTouches.append(entity)
    }

    /// Prints to the server console (`Con_Printf`).
    mutating func print(_ text: String) {
        consoleOutput += text
    }

    /// `SV_ModelIndex`: the precache slot of a model; the empty name is slot 0. HeXen II prints a
    /// model that is not precached and uses slot 0, where WinQuake stops the game.
    mutating func modelIndex(of name: String) -> Int {
        guard !name.isEmpty else { return 0 }
        guard let index = levelBuiltins.modelPrecache.firstIndex(of: name) else {
            print("SV_ModelIndex: model \(name) not precached\n")
            return 0
        }
        return index
    }
}
