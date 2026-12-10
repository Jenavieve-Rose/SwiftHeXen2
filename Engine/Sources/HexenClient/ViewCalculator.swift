// SPDX-License-Identifier: GPL-2.0-or-later
// Camera placement follows Raven's VIEW.C (V_CalcRefdef, V_CalcBob, V_CalcViewRoll, V_CalcIntermissionRefdef,
// CalcGunAngle, V_BoundOffsets, V_AddIdle) at the stock cvar values.
import Foundation
import HexenFoundation

/// Places the camera and the view weapon each frame, and blends the palette tints.
///
/// It keeps the state VIEW.C holds in globals and statics: the camera (`r_refdef`), the smoothed step height
/// (`oldz`), the damage kick (`v_dmg_*`) and the gun's lag (`oldyaw`, `oldpitch`). None of it is reset when a
/// level starts.
struct ViewCalculator: Sendable {
    /// What the frame needs from the client to place the view.
    struct Input {
        var time: Double
        var oldTime: Double
        /// `host_frametime`.
        var frameTime: Double
        var viewAngles: SIMD3<Float>
        var velocity: SIMD3<Float>
        var punchAngles: SIMD3<Float>
        var viewHeight: Float
        var isOnGround: Bool
        /// `cl.v.health`: at or below zero the view lies on its side.
        var health: Float
        /// `cl.v.movetype`: flying turns the bob off.
        var moveType: Float
        /// `cl.stats[STAT_WEAPON]` and `[STAT_WEAPONFRAME]`.
        var weaponModel: Int
        var weaponFrame: Int
        /// `scr_viewsize`.
        var viewSize: Float = 100
    }

    // Stock cvar values: cl_bob, cl_bobcycle, cl_bobup, cl_rollangle, cl_rollspeed, v_kicktime.
    static let bobScale: Float = 0.02
    static let bobCycle: Float = 0.6
    static let bobUp: Float = 0.5
    static let rollAngle: Float = 2
    static let rollSpeed: Float = 200
    static let kickTime: Float = 0.5
    static let kickScale: Float = 0.6
    /// `MOVETYPE_FLY`.
    static let flyingMoveType: Float = 5
    /// Screen lines left for the 3D view at viewsize 100, above HeXen II's 46-line status bar, out of 200.
    static let viewHeightWithStatusBar: Float = 154
    static let screenSize = SIMD2<Float>(320, 200)

    private(set) var camera = Camera()
    private var smoothedStepHeight: Float = 0
    private var gunYawLag: Float = 0
    private var gunPitchLag: Float = 0
    private var kickTimeLeft: Float = 0
    private var kickRoll: Float = 0
    private var kickPitch: Float = 0
    var palette = PaletteBlender()

    /// The view kick of a hit (`V_ParseDamage`): roll and pitch away from the side the damage came from.
    mutating func kick(strength: Float, from source: SIMD3<Float>, viewer: EntityPose) {
        let direction = Self.normalized(source - viewer.origin)
        let axes = AngleMath.axes(of: viewer.angles)
        kickRoll = strength * Self.dotProduct(direction, axes.right) * Self.kickScale
        kickPitch = strength * Self.dotProduct(direction, axes.forward) * Self.kickScale
        kickTimeLeft = Self.kickTime
    }

    /// `V_CalcIntermissionRefdef`: the player's eye, always idly swaying; no weapon.
    mutating func placeIntermissionCamera(player: EntityPose, viewHeight: Float, time: Double) {
        camera.origin = player.origin
        camera.angles = player.angles
        camera.origin.z += viewHeight
        camera.angles = Self.addingIdle(to: camera.angles, scale: 1, time: time)
        setFieldOfView(screenHeight: Self.screenSize.y)
    }

    /// `V_CalcRefdef`. `player` is the view entity, whose pitch and yaw follow the view; `weapon` is
    /// `cl.viewent`, whose draw flags and tint persist between frames.
    mutating func placeCamera(_ input: Input, player: inout EntityPose, weapon: inout EntityPose) {
        player.angles.y = input.viewAngles.y
        player.angles.x = -input.viewAngles.x
        let bob = input.moveType != Self.flyingMoveType ? Self.bob(time: input.time, velocity: input.velocity) : 1
        var view = Camera(origin: player.origin, angles: input.viewAngles)
        view.origin.z += input.viewHeight + bob
        // "Never let it sit exactly on a node line": the protocol sends 1/16 units, so add 1/32.
        view.origin += SIMD3(repeating: 1.0 / 32)
        rollView(&view, input, player: player)
        let forward = AngleMath.axes(of: SIMD3(-player.angles.x, player.angles.y, player.angles.z)).forward
        view.origin = Self.bounded(view.origin, around: player.origin)
        placeWeapon(&weapon, input, view: view, player: player, forward: forward, bob: bob)
        view.angles += input.punchAngles
        smoothStairs(input, player: player, view: &view, weapon: &weapon)
        camera.origin = view.origin
        camera.angles = view.angles
        setFieldOfView(screenHeight: Self.viewHeightWithStatusBar)
    }

    /// `V_CalcViewRoll` with `V_AddIdle` at `v_idlescale` 0.
    private mutating func rollView(_ view: inout Camera, _ input: Input, player: EntityPose) {
        view.angles.z += Self.roll(angles: player.angles, velocity: input.velocity)
        if kickTimeLeft > 0 {
            view.angles.z += kickTimeLeft / Self.kickTime * kickRoll
            view.angles.x += kickTimeLeft / Self.kickTime * kickPitch
            kickTimeLeft = Float(Double(kickTimeLeft) - input.frameTime)
        }
        if input.health <= 0 { view.angles.z = 80 }  // Dead: lie on the side.
    }

    /// The weapon's half of `V_CalcRefdef`, with `CalcGunAngle`.
    private mutating func placeWeapon(
        _ weapon: inout EntityPose, _ input: Input, view: Camera, player: EntityPose, forward: SIMD3<Float>, bob: Float
    ) {
        weapon.angles = input.viewAngles
        let lag = gunLag(frameTime: input.frameTime)
        weapon.angles.y = view.angles.y + lag.yaw
        weapon.angles.x = -(view.angles.x + lag.pitch)
        weapon.origin = player.origin
        weapon.origin.z += input.viewHeight
        for axis in 0..<3 {
            weapon.origin[axis] = Float(Double(weapon.origin[axis]) + Double(forward[axis] * bob) * 0.4)
        }
        weapon.origin.z += bob
        weapon.origin.z += Self.weaponRaise(viewSize: input.viewSize)
        weapon.model = input.weaponModel
        weapon.frame = input.weaponFrame
        // The weapon glows when the player is in power mode.
        let isPowered = player.drawFlags.lightStyle == .powerMode
        weapon.drawFlags.lightStyle = isPowered ? DrawFlags.LightStyle.powerMode : .normal
    }

    /// V_CalcRefdef keeps about as much of the weapon in view at each view size.
    static func weaponRaise(viewSize: Float) -> Float {
        switch viewSize {
        case 110: 1
        case 100: 2
        case 90: 1
        case 80: 0.5
        default: 0
        }
    }

    /// `CalcGunAngle`'s lag. It measures the view against itself, so its target is always zero, and the lag
    /// only ever eases back from wherever it started.
    private mutating func gunLag(frameTime: Double) -> (yaw: Float, pitch: Float) {
        let move = Float(frameTime * 20)
        gunYawLag = Self.eased(gunYawLag, toward: 0, by: move)
        gunPitchLag = Self.eased(gunPitchLag, toward: 0, by: move)
        return (gunYawLag, gunPitchLag)
    }

    private static func eased(_ value: Float, toward target: Float, by move: Float) -> Float {
        if target > value { return min(target, value + move) }
        return max(target, value - move)
    }

    /// Eases the eye up steps instead of jumping, while the player stands on the ground.
    private mutating func smoothStairs(
        _ input: Input, player: EntityPose, view: inout Camera, weapon: inout EntityPose
    ) {
        guard input.isOnGround, player.origin.z - smoothedStepHeight > 0 else {
            smoothedStepHeight = player.origin.z
            return
        }
        let stepTime = max(0, Float(input.time - input.oldTime))
        smoothedStepHeight += stepTime * 80
        smoothedStepHeight = min(smoothedStepHeight, player.origin.z)
        if player.origin.z - smoothedStepHeight > 12 { smoothedStepHeight = player.origin.z - 12 }
        view.origin.z += smoothedStepHeight - player.origin.z
        weapon.origin.z += smoothedStepHeight - player.origin.z
    }

    private mutating func setFieldOfView(screenHeight: Float) {
        camera.fieldOfView = SIMD2(90, Float(atan(Double(screenHeight / Self.screenSize.x)) * 360 / Double.pi))
    }
}
