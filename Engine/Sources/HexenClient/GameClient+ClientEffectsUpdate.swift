// SPDX-License-Identifier: GPL-2.0-or-later
// Raven's cl_effect.c, CL_UpdateEffects: the weather, particle and sprite effects. The C mixes `float` effect
// fields with `double` constants (HX_FRAME_TIME, 0.10, M_PI); each such expression is evaluated in `Double`
// and stored back as `Float`, as C's promotion rules do.
import Foundation

extension GameClient {
    /// `CE_RAIN`: drops from the top of the box every `wait` seconds (`R_RainEffect`).
    mutating func advanceRain(_ rain: inout ClientEffect.Rain, elapsed: Float) {
        rain.sinceLastDrops += elapsed
        guard rain.sinceLastDrops >= rain.wait else { return }
        var drops = RainEffect()
        drops.origin = SIMD3(rain.minimum.x, rain.minimum.y, rain.maximum.z)
        drops.size = rain.size
        // `int x_dir = Rain.dir[0]`: truncated toward zero.
        drops.horizontalDirection = SIMD2(
            ClientEffects.truncated(rain.direction.x), ClientEffects.truncated(rain.direction.y))
        drops.color = rain.color
        drops.count = rain.count
        runRainEffect(drops)
        rain.sinceLastDrops = 0
    }

    /// `CE_SNOW`: flakes ten times a second while the camera is within 1,024 units of the box's centre
    /// across the ground (`R_SnowEffect`). The camera is last frame's (`r_origin`).
    mutating func advanceSnow(_ snow: inout ClientEffect.Snow, elapsed: Float) {
        var center = (snow.minimum + snow.maximum) * 0.5
        center.z = lastCameraOrigin.z
        let offset = center - lastCameraOrigin
        // VectorNormalize: a `float` sum of squares through the `double` sqrt.
        let squares = offset.x * offset.x + offset.y * offset.y + offset.z * offset.z
        let distance = Float(sqrt(Double(squares)))
        snow.sinceLastFlakes += elapsed
        guard Double(snow.sinceLastFlakes) >= 0.10, distance < 1024 else { return }
        // R_SnowEffect stops the C program when it finds no empty place for a flake. The effect update cannot
        // stop the client, so such a frame simply draws no more flakes.
        try? snowEffect(
            from: snow.minimum, to: snow.maximum,
            flags: ParticleSystem.SnowFlags(rawValue: UInt8(truncatingIfNeeded: snow.flags)),
            direction: snow.direction, count: snow.count)
        snow.sinceLastFlakes = 0
    }

    /// `CE_FOUNTAIN`: particles every frame with velocities between two corners spread along its axes
    /// (`R_RunParticleEffect2` with particle type 2). The C's `SV_Move` test after it is commented out.
    mutating func runFountain(_ fountain: ClientEffect.Fountain) {
        let axes = fountain.axes
        let move = fountain.moveDirection
        let low = (-3 * axes.right * move.x + -3 * axes.forward * move.y + 2 * axes.up * move.z) * 15
        let high = (3 * axes.right * move.x + 3 * axes.forward * move.y + 10 * axes.up * move.z) * 15
        runParticleEffect(
            at: fountain.position, velocityFrom: low, to: high, color: fountain.color, kind: 2, count: fountain.count)
    }

    /// The drifting sprites: they move by `velocity` per frame length and are freed after their last frame.
    mutating func advanceSmoke(_ smoke: inout ClientEffect.Smoke, elapsed: Float) -> Bool {
        smoke.elapsed += elapsed
        // A zero frame length means `HX_FRAME_TIME`. A negative one would hang the C's loop; it gets the
        // default too.
        let secondsPerFrame = smoke.frameLength > 0 ? smoke.frameLength : Float(ClientEffects.animationFrameTime)
        var pose = clientEffects.entities[smoke.entity]
        pose.origin += (elapsed / secondsPerFrame) * smoke.velocity
        while smoke.elapsed >= secondsPerFrame {
            pose.frame += 1
            smoke.elapsed -= secondsPerFrame
        }
        clientEffects.entities[smoke.entity] = pose
        guard pose.frame < frameCount(ofModel: pose.model) else { return false }
        link(pose)
        return true
    }

    /// Sprites that play once: a frame per `HX_FRAME_TIME` (two for `CE_BG_CIRCLE_EXP`).
    mutating func advanceAnimation(_ animation: inout ClientEffect.Animation, elapsed: Float) -> Bool {
        animation.elapsed += elapsed
        var pose = clientEffects.entities[animation.entity]
        while Double(animation.elapsed) >= animation.secondsPerFrame {
            pose.frame += 1
            animation.elapsed = Float(Double(animation.elapsed) - animation.secondsPerFrame)
        }
        clientEffects.entities[animation.entity] = pose
        guard pose.frame < frameCount(ofModel: pose.model) else { return false }
        link(pose)
        return true
    }

    /// `CE_LSHOCK`: flips between skins 0 and 1 and shrinks by 10 a frame, whatever the frame's length.
    mutating func advanceLightningShock(entity: Int) -> Bool {
        var pose = clientEffects.entities[entity]
        switch pose.skin {
        case 0: pose.skin = 1
        case 1: pose.skin = 0
        default: break
        }
        pose.scale -= 10
        clientEffects.entities[entity] = pose
        guard pose.scale > 10 else { return false }
        link(pose)
        return true
    }

    /// Flashes run their frames forward, then back to frame 0.
    mutating func advanceFlash(_ flash: inout ClientEffect.Flash, elapsed: Float) -> Bool {
        flash.elapsed += elapsed
        var pose = clientEffects.entities[flash.entity]
        let lastFrame = frameCount(ofModel: pose.model) - 1
        while Double(flash.elapsed) >= ClientEffects.animationFrameTime {
            if flash.isReversing {
                pose.frame -= 1
            } else if pose.frame >= lastFrame {
                flash.isReversing = true
                pose.frame -= 1
            } else {
                pose.frame += 1
            }
            flash.elapsed = Float(Double(flash.elapsed) - ClientEffects.animationFrameTime)
        }
        clientEffects.entities[flash.entity] = pose
        if pose.frame <= 0 && flash.isReversing { return false }
        link(pose)
        return true
    }

    /// `CE_RIDER_DEATH`: a stage a second. Stages 0–6 draw that many plus one rings of particles; stage 7
    /// flashes the screen white; after stage 13 the effect ends.
    mutating func advanceRiderDeath(_ death: inout ClientEffect.RiderDeath, elapsed: Float) -> Bool {
        death.elapsed += elapsed
        if death.elapsed >= 1 {
            death.stage += 1
            death.elapsed -= 1
        }
        let origin = Self.circling(death.origin, phase: death.elapsed)
        if death.stage <= 6 {
            riderParticles(count: death.stage + 1, around: origin)
            return true
        }
        // A count of 0 only moves the point the rider's particles gather to.
        riderParticles(count: 0, around: origin)
        if death.stage == 7 {
            state[shift: .bonus] = ColorShift(color: SIMD3(255, 255, 255), percent: 256)
        } else if death.stage > 13 {
            return false
        }
        return true
    }

    /// `CE_GRAVITYWELL`: a random number of particles circling twice a second until `lifetime`, a time the
    /// game code set on the server's clock, which the C compares with `cl.time`.
    mutating func advanceGravityWell(_ well: inout ClientEffect.GravityWell, elapsed: Float) -> Bool {
        well.elapsed += elapsed * 2
        if well.elapsed >= 1 { well.elapsed -= 1 }
        let origin = Self.circling(well.origin, phase: well.elapsed)
        if Double(well.lifetime) < state.time { return false }
        gravityWellParticles(count: randomNumber() % 8, around: origin, color: well.color)
        return true
    }

    /// A point 30 units from `center` around a circle, `phase` turns along it:
    /// `org[0] += sin(time_amount * 2 * M_PI) * 30`, in `double`.
    static func circling(_ center: SIMD3<Float>, phase: Float) -> SIMD3<Float> {
        let radians = Double(phase * 2) * Double.pi
        var point = center
        point.x = Float(Double(point.x) + sin(radians) * 30)
        point.y = Float(Double(point.y) + cos(radians) * 30)
        return point
    }
}
