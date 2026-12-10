// SPDX-License-Identifier: GPL-2.0-or-later
// Names follow Raven's PROGDEFS.H (entvars_t).
import HexenVM

/// The entity fields the server reads and writes, resolved by name when a level starts.
///
/// A program that lacks one cannot run a level: HeXen II checks the same thing with the CRC of
/// `progdefs.h`. Both retail layouts (CRC 38488 and 26905) declare every field here.
struct ServerFields: Sendable {
    typealias Number = EntityField<Float>
    typealias Vector = EntityField<SIMD3<Float>>
    typealias Entity = EntityField<EntityID>
    typealias Text = EntityField<StringReference>
    typealias Function = EntityField<FunctionReference>

    let modelIndex: Number, absoluteMinimum: Vector, absoluteMaximum: Vector, localTime: Number
    let moveType: Number, solid: Number, origin: Vector, oldOrigin: Vector, velocity: Vector
    let angles: Vector, angularVelocity: Vector, punchAngle: Vector, className: Text, model: Text
    let frame: Number, skin: Number, effects: Number, minimum: Vector, maximum: Vector, size: Vector
    let touch: Function, think: Function, blocked: Function, nextThink: Number
    let groundEntity: Entity, health: Number, frags: Number, weapon: Number, weaponModel: Text
    let weaponFrame: Number, takeDamage: Number, chain: Entity, viewOffset: Vector
    let attackButton: Number, jumpButton: Number, impulse: Number, fixAngle: Number, viewAngle: Vector
    let idealPitch: Number, netName: Text, enemy: Entity, flags: Number, colormap: Number, team: Number
    let teleportTime: Number, waterLevel: Number, waterType: Number
    let idealYaw: Number, goalEntity: Entity, damageTaken: Number, damageSaved: Number
    let damageInflictor: Entity, owner: Entity, moveDirection: Vector, message: Number, sounds: Number
    // HeXen II's additions.
    let scale: Number, drawFlags: Number, absoluteLight: Number, hull: Number, use: Function
    let playerClass: Number, idealRoll: Number, hoverHeight: Number, moreFlags: Number, lightLevel: Number
    let friction: Number, spawnFlags: Number, inventory: Number, cameraMode: Entity, moveChain: Entity
    let chainMoved: Function, crouchButton: Number, level: Number, hasted: Number, armorValue: Number
    let statsRestored: Number, items: Number
    /// `gravity` is HexenC's own field (ENTITY.HC); the engine finds it by name (`GetEdictFieldValue`).
    let gravity: Number?

    init(_ program: HexenProgram) throws(VirtualMachineError.Fault) {
        modelIndex = try program.field("modelindex")
        absoluteMinimum = try program.field("absmin")
        absoluteMaximum = try program.field("absmax")
        localTime = try program.field("ltime")
        moveType = try program.field("movetype")
        solid = try program.field("solid")
        origin = try program.field("origin")
        oldOrigin = try program.field("oldorigin")
        velocity = try program.field("velocity")
        angles = try program.field("angles")
        angularVelocity = try program.field("avelocity")
        punchAngle = try program.field("punchangle")
        className = try program.field("classname")
        model = try program.field("model")
        frame = try program.field("frame")
        skin = try program.field("skin")
        effects = try program.field("effects")
        minimum = try program.field("mins")
        maximum = try program.field("maxs")
        size = try program.field("size")
        touch = try program.field("touch")
        think = try program.field("think")
        blocked = try program.field("blocked")
        nextThink = try program.field("nextthink")
        groundEntity = try program.field("groundentity")
        health = try program.field("health")
        frags = try program.field("frags")
        weapon = try program.field("weapon")
        weaponModel = try program.field("weaponmodel")
        weaponFrame = try program.field("weaponframe")
        takeDamage = try program.field("takedamage")
        chain = try program.field("chain")
        viewOffset = try program.field("view_ofs")
        attackButton = try program.field("button0")
        crouchButton = try program.field("button1")
        jumpButton = try program.field("button2")
        impulse = try program.field("impulse")
        fixAngle = try program.field("fixangle")
        viewAngle = try program.field("v_angle")
        idealPitch = try program.field("idealpitch")
        netName = try program.field("netname")
        enemy = try program.field("enemy")
        flags = try program.field("flags")
        colormap = try program.field("colormap")
        team = try program.field("team")
        teleportTime = try program.field("teleport_time")
        waterLevel = try program.field("waterlevel")
        waterType = try program.field("watertype")
        idealYaw = try program.field("ideal_yaw")
        goalEntity = try program.field("goalentity")
        damageTaken = try program.field("dmg_take")
        damageSaved = try program.field("dmg_save")
        damageInflictor = try program.field("dmg_inflictor")
        owner = try program.field("owner")
        moveDirection = try program.field("movedir")
        message = try program.field("message")
        sounds = try program.field("soundtype")
        scale = try program.field("scale")
        drawFlags = try program.field("drawflags")
        absoluteLight = try program.field("abslight")
        hull = try program.field("hull")
        items = try program.field("items")
        use = try program.field("use")
        playerClass = try program.field("playerclass")
        idealRoll = try program.field("idealroll")
        hoverHeight = try program.field("hoverz")
        moreFlags = try program.field("flags2")
        lightLevel = try program.field("light_level")
        friction = try program.field("friction")
        spawnFlags = try program.field("spawnflags")
        inventory = try program.field("inventory")
        cameraMode = try program.field("cameramode")
        moveChain = try program.field("movechain")
        chainMoved = try program.field("chainmoved")
        level = try program.field("level")
        hasted = try program.field("hasted")
        armorValue = try program.field("armorvalue")
        statsRestored = try program.field("stats_restored")
        gravity = try? program.field("gravity")
    }
}
