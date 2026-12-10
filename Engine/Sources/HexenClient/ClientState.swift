// SPDX-License-Identifier: GPL-2.0-or-later
// The client's view of the game, after Raven's client_state_t (CLIENT.H). Everything here is cleared when a
// new level starts, as `CL_ClearState` clears `cl`.

/// One player's scoreboard row.
public struct PlayerScore: Sendable, Equatable, Codable {
    public var name = ""
    public var frags = 0
    /// Shirt colour in the high four bits, pants in the low four.
    public var colors = 0
    /// The player's class number, 0 until `svc_updateclass` names one; it picks the colour translation.
    public var playerClass = 0

    public init() {}
}

/// A tint blended over the palette (`cshift_t`).
public struct ColorShift: Sendable, Equatable, Codable {
    public var color: SIMD3<Int>
    /// How strongly the colour replaces the palette, out of 256. Above 10,000 the palette turns grey.
    public var percent: Int

    public static let none = ColorShift(color: .zero, percent: 0)
}

/// The five palette tints in the order HeXen II blends them (`CSHIFT_*`).
public enum ColorShiftChannel: Int, Sendable, CaseIterable {
    case contents = 0
    case damage = 1
    case bonus = 2
    case powerup = 3
    /// Divine intervention; reserved, as the powerup code tints through `bonus`.
    case intervention = 4
}

/// A sound the client was told to start, move or stop this frame, for the mixer.
public enum SoundEvent: Sendable, Equatable {
    case start(SoundStart)
    /// A sound the client starts itself, such as a ricochet; named by path because it need not be precached.
    case local(path: String, origin: SIMD3<Float>)
    case move(entity: Int, channel: Int, origin: SIMD3<Float>)
    case stop(entity: Int, channel: Int)
}

/// An entity the server placed once and never updates, such as a torch, with the world leaves it touches.
public struct StaticEntity: Sendable, Equatable {
    public var pose: EntityPose
    /// The non-solid world leaves its bounding box reaches, found when it is spawned (`R_AddEfrags`).
    public var leaves: [Int]
}

/// A looping sound fixed in the world.
public struct StaticSound: Sendable, Equatable {
    public var origin: SIMD3<Float>
    public var sound: Int
    /// 0–255.
    public var volume: Int
    /// Sent as a whole number, as `S_StaticSound` receives it.
    public var attenuation: Int
}

/// The client's state for one level.
struct ClientState: Sendable {
    /// `MAX_STATIC_ENTITIES`.
    static let maximumStaticEntities = 256

    var world: ClientWorld?
    var maximumClients = 1
    var gameType = 0
    var scores: [PlayerScore] = [PlayerScore()]

    /// Server entities by number (`cl_entities`), all `MAX_EDICTS` of them.
    var entities = (0..<GameClient.maximumEntities).map(ClientEntity.init(id:))
    /// How many of them are in use (`cl.num_entities`): one past the highest number the server has named.
    var entityCount = 0
    var staticEntities: [StaticEntity] = []
    var viewEntity = 0
    var references = ReferenceFrames()

    var stats = ClientStats()
    /// `cl.items`. HeXen II's `CL_ParseClientdata` assigns it from an uninitialised counter, which holds 3
    /// after its axis loop; the status bar never reads it.
    var items: ItemFlags = []
    var itemPickupTimes = [Double](repeating: 0, count: ItemFlags.bitCount)
    var status = PlayerStatus()
    /// The inventory row's order and selection (`cl.inv_*`); SB_InvReset empties it with the rest of `cl`.
    var inventory = InventorySelection()
    var lightStyles = [String](repeating: "", count: ServerMessageParser.lightStyleCount)

    /// Server time of the newest message and of the one before (`cl.mtime`).
    var serverTime: Double = 0
    var previousServerTime: Double = 0
    /// Client time, interpolated between the two server times (`cl.time`, `cl.oldtime`).
    var time: Double = 0
    var oldTime: Double = 0

    var viewAngles = SIMD3<Float>.zero
    /// The view angles of the newest demo record and the one before (`cl.mviewangles`).
    var latestRecordedAngles = SIMD3<Float>.zero
    var previousRecordedAngles = SIMD3<Float>.zero
    /// The player's velocity from the newest message and the one before (`cl.mvelocity`).
    var latestVelocity = SIMD3<Float>.zero
    var previousVelocity = SIMD3<Float>.zero
    /// The velocity interpolated between them for this frame (`cl.velocity`).
    var velocity = SIMD3<Float>.zero
    var punchAngles = SIMD3<Float>.zero
    var viewHeight: Float = 0
    var idealPitch: Float = 0
    var idealRoll: Float = 0
    /// Pitch drift toward `idealPitch` (`cl.pitchvel`, `cl.driftmove`, `cl.nodrift`, `cl.laststop`).
    var pitchVelocity: Float = 0
    var rollVelocity: Float = 0
    var driftMove: Float = 0
    var isDriftStopped = false
    var lastDriftStop: Double = 0
    /// The forward speed of the last move sent (`cl.cmd.forwardmove`).
    var lastForwardMove: Float = 0
    /// Moves built this level; the first two are not sent (`cl.movemessages`).
    var moveMessageCount = 0
    var isOnGround = false
    var isInWater = false
    var isPaused = false

    /// The intermission screen, 0 when there is none (`cl.intermission`).
    var intermission = 0
    /// `cl.completed_time`: when the intermission started, in whole seconds (C keeps it in an int).
    var completedTime: Double = 0
    var centerText = ""
    var centerPrintTime: Double = 0
    var cdTrack = 0
    var loopTrack = 0
    var midiName = ""
    /// The plaque's string number from 1, or 0 (`plaquemessage`).
    var plaque = 0
    /// When the status bar face stops flinching (`cl.faceanimtime`, a float).
    var faceFlinchTime: Float = 0
    var colorShifts = [ColorShift](repeating: .none, count: ColorShiftChannel.allCases.count)
    var previousColorShifts = [ColorShift](repeating: .none, count: ColorShiftChannel.allCases.count)

    /// `cl.viewent`: the view weapon's draw flags and tint persist between frames, set by the server.
    var viewWeapon = EntityPose(id: -1)

    var sounds: [SoundEvent] = []
    var staticSounds: [StaticSound] = []
    /// Console output received this level, newest last.
    var printedText: [String] = []
    var printedCount = 0

    subscript(shift channel: ColorShiftChannel) -> ColorShift {
        get { colorShifts[channel.rawValue] }
        set { colorShifts[channel.rawValue] = newValue }
    }
}
