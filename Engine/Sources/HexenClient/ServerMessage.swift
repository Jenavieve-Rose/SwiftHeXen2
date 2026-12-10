// SPDX-License-Identifier: GPL-2.0-or-later
// Message payloads from Raven's Cl_parse.c (CL_ParseServerMessage and its helpers), protocol 19.
import HexenFoundation

/// The fields an entity can carry: a baseline, a static entity, or a reference state (`entity_state2_t`).
public struct EntityState: Sendable, Equatable {
    /// Index into the model precache list; 0 is no model.
    public var model = 0
    public var frame = 0
    /// 0 for the normal colours, else a translation: a player slot's for players, the global tint otherwise.
    public var colormap = 0
    public var skin = 0
    public var effects: EntityEffects = []
    /// The model's scale in hundredths, as sent: 0 and 100 both draw it at its own size.
    public var scale = 0
    public var drawFlags = DrawFlags(rawValue: 0)
    /// The light level for `DrawFlags.LightStyle.absoluteLight`, 0–255.
    public var absoluteLight = 0
    public var origin = SIMD3<Float>.zero
    public var angles = SIMD3<Float>.zero

    public init() {}
}

/// A compact entity update: only the flagged fields are present; the rest come from the entity's reference
/// state or baseline.
public struct EntityUpdate: Sendable, Equatable {
    public var entity = 0
    public var flags: UpdateFlags = []
    public var model: Int?
    public var frame: Int?
    public var colormap: Int?
    public var skin: Int?
    public var drawFlags: DrawFlags?
    public var effects: EntityEffects?
    public var scale: Int?
    public var absoluteLight: Int?
    /// Each axis is present only when its origin flag is set.
    public var origin: [Float?] = [nil, nil, nil]
    /// Pitch, yaw, roll; each present only when its angle flag is set.
    public var angles: [Float?] = [nil, nil, nil]

    public init() {}

    /// The entity's state after this update, with absent fields taken from `reference`.
    public func applied(to reference: EntityState) -> EntityState {
        var state = reference
        state.model = model ?? reference.model
        state.frame = frame ?? reference.frame
        state.colormap = colormap ?? reference.colormap
        state.skin = skin ?? reference.skin
        state.drawFlags = drawFlags ?? reference.drawFlags
        state.effects = effects ?? reference.effects
        state.scale = scale ?? reference.scale
        state.absoluteLight = absoluteLight ?? reference.absoluteLight
        for axis in 0..<3 {
            state.origin[axis] = origin[axis] ?? reference.origin[axis]
            state.angles[axis] = angles[axis] ?? reference.angles[axis]
        }
        return state
    }
}

/// `svc_serverinfo`: the start of a level.
public struct ServerInfo: Sendable, Equatable {
    public var maximumClients = 1
    public var gameType = 0
    /// Deathmatch only: the entity number of the king of the hill, plus one.
    public var kingOfHill: Int?
    public var levelName = ""
    /// Model paths; slot 0 is empty, slot 1 is the world `.bsp`.
    public var modelNames: [String] = [""]
    /// Sound paths relative to `sound/`; slot 0 is empty.
    public var soundNames: [String] = [""]
}

/// `svc_clientdata`: the view entity's movement state, sent every frame. Its status travels separately, in
/// `svc_update_inv`.
public struct ClientData: Sendable, Equatable {
    public var flags: ClientDataFlags = []
    public var viewHeight: Float?
    public var idealPitch: Float?
    public var idealRoll: Float?
    /// Each axis is present only when its punch flag is set.
    public var punchAngles: [Float?] = [nil, nil, nil]
    /// Each axis is present only when its velocity flag is set.
    public var velocity: [Float?] = [nil, nil, nil]
    public var weaponFrame: Int?
    public var armor: Int?
    /// The weapon's model precache index.
    public var weaponModel: Int?

    public var isOnGround: Bool { flags.contains(.onGround) }
    public var isInWater: Bool { flags.contains(.inWater) }
}

/// A sound started at a point and attached to an entity's channel.
public struct SoundStart: Sendable, Equatable {
    public var entity = 0
    public var channel = 0
    public var sound = 0
    public var origin = SIMD3<Float>.zero
    /// 0–255.
    public var volume = 255
    public var attenuation: Float = 1
}

/// `svc_raineffect`: a box of falling particles.
public struct RainEffect: Sendable, Equatable {
    public var origin = SIMD3<Float>.zero
    public var size = SIMD3<Float>.zero
    /// The drift of the drops: read as angles, truncated to whole numbers into `int`s, used as distances
    /// (`CL_ParseRainEffect`, `R_RainEffect`).
    public var horizontalDirection = SIMD2<Int>.zero
    public var color = 0
    public var count = 0
}

/// One of the particle messages: where, how many and how the particles move.
public enum ParticleBurst: Sendable, Equatable {
    /// `svc_particle`: a puff along `direction`; a count of 255 means 1,024 particles.
    case puff(origin: SIMD3<Float>, direction: SIMD3<Float>, count: Int, color: Int)
    /// `svc_particle2`: particles with velocities between two vectors.
    case velocityRange(
        origin: SIMD3<Float>, minimum: SIMD3<Float>, maximum: SIMD3<Float>, color: Int, kind: Int, count: Int)
    /// `svc_particle3`: particles placed in a box.
    case box(origin: SIMD3<Float>, size: SIMD3<Float>, color: Int, kind: Int, count: Int)
    /// `svc_particle4`: particles placed in a sphere.
    case sphere(origin: SIMD3<Float>, radius: Float, color: Int, kind: Int, count: Int)
    /// `svc_particle_explosion`: a coloured explosion.
    case explosion(origin: SIMD3<Float>, color: Int, radius: Int, counter: Int)
}

/// One decoded server-to-client message.
public enum ServerMessage: Sendable, Equatable {
    case nop
    case disconnect
    case updateStat(index: Int, value: Int)
    case version(Int)
    case setView(entity: Int)
    case sound(SoundStart)
    case soundUpdatePosition(entity: Int, channel: Int, origin: SIMD3<Float>)
    case stopSound(entity: Int, channel: Int)
    case time(Float)
    case print(String)
    case centerPrint(String)
    case stuffText(String)
    case setAngle(SIMD3<Float>)
    /// Turn an eighth of the way toward these angles.
    case setAngleInterpolate(SIMD3<Float>)
    case serverInfo(ServerInfo)
    case lightStyle(index: Int, pattern: String)
    case updateName(player: Int, name: String)
    case updateFrags(player: Int, frags: Int)
    case updateColors(player: Int, colors: Int)
    case updateClass(player: Int, playerClass: Int)
    /// The new king of the hill's entity number, or -1.
    case updateKingOfHill(Int)
    case clientData(ClientData)
    case particles(ParticleBurst)
    case rain(RainEffect)
    case damage(armor: Int, blood: Int, from: SIMD3<Float>)
    case spawnStatic(EntityState)
    case spawnBaseline(entity: Int, EntityState)
    case temporaryEntity(TemporaryEntity)
    case setPause(Bool)
    case signOnNumber(Int)
    case killedMonster
    case foundSecret
    case spawnStaticSound(origin: SIMD3<Float>, sound: Int, volume: Int, attenuation: Int)
    /// The intermission screen to show: 1 to 12 are hub and ending screens.
    case intermission(Int)
    case cdTrack(track: Int, loop: Int)
    case midiName(String)
    case toggleStatusBar
    case setViewFlags(DrawFlags)
    case clearViewFlags(DrawFlags)
    case setViewTint(Int)
    case startEffect(EffectStart)
    case endEffect(slot: Int)
    /// A string from the program's string table, by number from 1; 0 clears the plaque.
    case plaque(Int)
    /// The server's frame and sequence numbers for delta compression (`svc_reference`).
    case reference(frame: Int, sequence: Int)
    /// Entities that have left the view this frame.
    case clearEdicts([Int])
    case updateInventory(StatusUpdate)
    case entityUpdate(EntityUpdate)
}
