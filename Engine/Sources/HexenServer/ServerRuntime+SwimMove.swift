// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's SV_USER.C (SV_WaterMove, SV_FlightMove). `host_frametime` is a double, so the
// speed updates that use it round once.
import HexenFoundation
import HexenVM

extension ServerRuntime {
    /// `SV_WaterMove`: swimming, with water friction and sinking when idle. Each class swims at its
    /// own share of the wished speed; the Paladin's share grows with his level.
    func waterMove(_ move: PlayerMove, _ entities: inout EntityStore) {
        let entity = move.entity
        let (forward, right, _) = CMath.angleVectors(entities[entity, fields.viewAngle])
        var wish = forward * move.command.forward + right * move.command.side
        if move.command.forward == 0 && move.command.side == 0 && move.command.up == 0 {
            wish.z -= 60  // Drift towards bottom.
        } else {
            wish.z += move.command.up
        }
        let wishSpeed = limitedSpeed(of: &wish)
        let share = swimmingShare(
            playerClass: entities[entity, fields.playerClass], level: entities[entity, fields.level])
        let swimSpeed = share.map { Float(Double(wishSpeed) * $0) } ?? wishSpeed
        dragAndAccelerate(entity, wish: wish, wishSpeed: swimSpeed, &entities)
    }

    /// `SV_FlightMove`: SV_WaterMove's friction and acceleration in every direction the player looks,
    /// with no sinking and no class share.
    ///
    /// C also restarts the local client's pitch drift here (`cl.nodrift`, `cl.driftmove`); the
    /// server cannot reach the client's state, so that is left out.
    func flightMove(_ move: PlayerMove, _ entities: inout EntityStore) {
        let entity = move.entity
        let (forward, right, up) = CMath.angleVectors(entities[entity, fields.viewAngle])
        var wish = forward * move.command.forward + right * move.command.side + up * move.command.up
        let wishSpeed = limitedSpeed(of: &wish)
        dragAndAccelerate(entity, wish: wish, wishSpeed: wishSpeed, &entities)
    }

    /// The wished speed, with the wish cut to `sv_maxspeed`.
    private func limitedSpeed(of wish: inout SIMD3<Float>) -> Float {
        let wishSpeed = CMath.length(wish)
        let maximumSpeed = settings[.maximumSpeed]
        guard wishSpeed > maximumSpeed else { return wishSpeed }
        wish *= maximumSpeed / wishSpeed
        return maximumSpeed
    }

    /// The share of the wished speed a class swims at (SV_WaterMove), or `nil` for all of it.
    private func swimmingShare(playerClass: Float, level: Float) -> Double? {
        if playerClass == 5 { return 0.5 }  // CLASS_DEMON.
        if playerClass != 1 { return 0.7 }  // Every class but CLASS_PALADIN.
        switch level {
        case 1: return 0.75
        case 2: return 0.80
        case 3, 4: return 0.85
        case 5, 6: return 0.90
        case 7, 8: return 0.95
        default: return nil
        }
    }

    /// Water friction, then water acceleration toward the wish.
    private func dragAndAccelerate(
        _ entity: EntityID, wish: SIMD3<Float>, wishSpeed: Float, _ entities: inout EntityStore
    ) {
        var velocity = entities[entity, fields.velocity]
        let speed = CMath.length(velocity)
        var newSpeed: Float = 0
        if speed != 0 {
            newSpeed = max(Float(Double(speed) - frameTime * Double(speed) * Double(settings[.friction])), 0)
            velocity *= newSpeed / speed
        }
        defer { entities[entity, fields.velocity] = velocity }
        guard wishSpeed != 0 else { return }
        let addSpeed = wishSpeed - newSpeed
        guard addSpeed > 0 else { return }
        let direction = CMath.normalized(wish)
        let accelerate = min(Float(Double(settings[.acceleration] * wishSpeed) * frameTime), addSpeed)
        velocity += accelerate * direction
    }
}
