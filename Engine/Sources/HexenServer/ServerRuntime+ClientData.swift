// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's SV_MAIN.C (SV_WriteClientdataToMessage) and SV_USER.C (SV_SetIdealPitch). The
// status half, `svc_update_inv`, is in ServerRuntime+StatusUpdate.swift.
import Foundation
import HexenFoundation
import HexenVM

extension ServerRuntime {
    /// `SV_SetIdealPitch`: on slopes, looks up or down the slope ahead. Six traces down in front
    /// of the player must all hit ground in one even step for the pitch to change. HeXen II skips
    /// it while flying and traces with the point hull whatever the player's `hull` field says.
    mutating func setIdealPitch(_ entity: EntityID, machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        guard machine.entities.flags(entity, fields).contains(.onGround),
            machine.entities.moveType(entity, fields) != .fly
        else { return }
        let origin = machine.entities[entity, fields.origin]
        let yaw = Float(Double(machine.entities[entity, fields.angles].y) * Double.pi * 2 / 360)
        let sine = Float(sin(Double(yaw)))
        let cosine = Float(cos(Double(yaw)))
        let savedHull = machine.entities[entity, fields.hull]
        machine.entities[entity, fields.hull] = 0
        defer { machine.entities[entity, fields.hull] = savedHull }
        var heights: [Float] = []
        for step in 0..<6 {
            let distance = Float(step + 3)
            let top = SIMD3(
                origin.x + cosine * distance * 12, origin.y + sine * distance * 12,
                origin.z + machine.entities[entity, fields.viewOffset].z)
            let bottom = SIMD3(top.x, top.y, top.z - 160)
            let trace = try world.move(
                from: top, minimum: .zero, maximum: .zero, to: bottom, kind: .noMonsters, passing: entity,
                in: machine.entities)
            if trace.allSolid || trace.fraction == 1 { return }  // Looking at a wall, or a drop.
            heights.append(top.z + trace.fraction * (bottom.z - top.z))
        }
        guard let direction = Self.slopeDirection(of: heights) else { return }
        if direction == 0 {
            machine.entities[entity, fields.idealPitch] = 0
            return
        }
        machine.entities[entity, fields.idealPitch] = Float(-direction) * settings[.idealPitchScale]
    }

    /// The one height step the floor ahead keeps changing by, 0 when it is level, or `nil` when the
    /// changes are mixed or there are fewer than two. C stores each difference in an `int`, so
    /// steps under a unit count as level.
    private static func slopeDirection(of heights: [Float]) -> Int32? {
        var direction: Int32 = 0
        var steps = 0
        for index in 1..<heights.count {
            let step = (heights[index] - heights[index - 1]).truncatedToInt32
            if step == 0 { continue }
            if direction != 0 && step != direction { return nil }  // Mixed changes.
            steps += 1
            direction = step
        }
        if direction == 0 { return 0 }
        return steps < 2 ? nil : direction
    }

    /// `SV_WriteClientdataToMessage`: damage, a forced view angle, then `svc_clientdata` with the
    /// view fields that changed since the last call and `svc_update_inv` with the status fields
    /// that changed. Returns the status update, which C writes to the client's reliable message
    /// (`host_client->message`) whichever message the client data went to.
    mutating func writeClientData(
        forClient index: Int, to message: inout NetworkMessageWriter, machine: inout VirtualMachine
    ) throws(VirtualMachineError.Fault) -> [UInt8] {
        let entity = EntityID(index + 1)
        if machine.entities[entity, fields.damageTaken] != 0 || machine.entities[entity, fields.damageSaved] != 0 {
            writeDamage(entity, to: &message, entities: &machine.entities)
        }
        try setIdealPitch(currentPlayer, machine: &machine)
        if machine.entities[entity, fields.fixAngle] != 0 {  // A fixangle might be lost with a dropped packet.
            message.write(ServerCommand.setAngle.rawValue)
            for axis in 0..<3 { message.writeAngle(converting: machine.entities[entity, fields.angles][axis]) }
            machine.entities[entity, fields.fixAngle] = 0
        }
        let current = machine.entities.record(of: entity)
        let previous = clients[index].previousFields ?? EntityRecord(wordsPerEntity: machine.entities.wordsPerEntity)
        let weaponModel = modelIndex(of: try machine.strings.string(current[fields.weaponModel]))
        writeViewData(
            current, previous: previous, weaponModel: weaponModel, sendsAll: clients[index].sendsAllStatus,
            to: &message)
        let status = try statusUpdate(current, previous: previous, forClient: index, machine: machine)
        clients[index].previousFields = machine.entities.record(of: entity)
        return status
    }

    /// `svc_clientdata`: a short of `SU_*` bits, then each field that changed, plus the one the
    /// shared rolling refresh forces this call.
    private mutating func writeViewData(
        _ current: EntityRecord, previous: EntityRecord, weaponModel: Int, sendsAll: Bool,
        to message: inout NetworkMessageWriter
    ) {
        let refreshed: [ClientDataFlags] = [
            .viewHeight, .idealPitch, .idealRoll, .velocityX, .velocityY, .velocityZ, .punchPitch, .punchYaw,
            .punchRoll, .weaponFrame, .armor, .weapon,
        ]
        var bits = sendsAll ? ClientDataFlags(refreshed) : changedViewFields(current, previous: previous)
        if current[fields.flags].truncatedToInt32 & Int32(EntityFlags.onGround.rawValue) != 0 {
            bits.insert(.onGround)
        }
        clientDataRefresh.count += 1
        if clientDataRefresh.count >= 3 {
            clientDataRefresh.count = 0
            clientDataRefresh.field = clientDataRefresh.field >= 11 ? 0 : clientDataRefresh.field + 1
            bits.insert(refreshed[clientDataRefresh.field])
        }
        message.write(ServerCommand.clientData.rawValue)
        message.write(Int16(bitPattern: bits.rawValue))
        func char(_ value: Float) { message.write(Int8(truncatingIfNeeded: value.truncatedToInt32)) }
        if bits.contains(.viewHeight) { char(current[fields.viewOffset].z) }
        if bits.contains(.idealPitch) { char(current[fields.idealPitch]) }
        if bits.contains(.idealRoll) { char(current[fields.idealRoll]) }
        for axis in 0..<3 {
            if bits.contains(ClientDataFlags.punchAxes[axis]) { char(current[fields.punchAngle][axis]) }
            if bits.contains(ClientDataFlags.velocityAxes[axis]) { char(current[fields.velocity][axis] / 16) }
        }
        if bits.contains(.weaponFrame) { message.write(NetworkEntityState.byte(current[fields.weaponFrame])) }
        if bits.contains(.armor) { message.write(NetworkEntityState.byte(current[fields.armorValue])) }
        if bits.contains(.weapon) { message.write(Int16(truncatingIfNeeded: weaponModel)) }
    }

    /// The `SU_*` bits of the view fields that differ from `old_v`.
    private func changedViewFields(_ current: EntityRecord, previous: EntityRecord) -> ClientDataFlags {
        var bits: ClientDataFlags = []
        if current[fields.viewOffset].z != previous[fields.viewOffset].z { bits.insert(.viewHeight) }
        if current[fields.idealPitch] != previous[fields.idealPitch] { bits.insert(.idealPitch) }
        if current[fields.idealRoll] != previous[fields.idealRoll] { bits.insert(.idealRoll) }
        for axis in 0..<3 {
            if current[fields.punchAngle][axis] != previous[fields.punchAngle][axis] {
                bits.insert(ClientDataFlags.punchAxes[axis])
            }
            if current[fields.velocity][axis] != previous[fields.velocity][axis] {
                bits.insert(ClientDataFlags.velocityAxes[axis])
            }
        }
        if current[fields.weaponFrame] != previous[fields.weaponFrame] { bits.insert(.weaponFrame) }
        if current[fields.armorValue] != previous[fields.armorValue] { bits.insert(.armor) }
        if current[fields.weaponModel] != previous[fields.weaponModel] { bits.insert(.weapon) }
        return bits
    }

    /// `svc_damage`: how much armor and health a hit took, and where it came from.
    private func writeDamage(_ entity: EntityID, to message: inout NetworkMessageWriter, entities: inout EntityStore) {
        let inflictor = entities[entity, fields.damageInflictor]
        message.write(ServerCommand.damage.rawValue)
        message.write(UInt8(truncatingIfNeeded: entities[entity, fields.damageSaved].truncatedToInt32))
        message.write(UInt8(truncatingIfNeeded: entities[entity, fields.damageTaken].truncatedToInt32))
        let origin = entities[inflictor, fields.origin]
        let middle = entities[inflictor, fields.minimum] + entities[inflictor, fields.maximum]
        for axis in 0..<3 {
            message.writeCoordinate(converting: Float(Double(origin[axis]) + 0.5 * Double(middle[axis])))
        }
        entities[entity, fields.damageTaken] = 0
        entities[entity, fields.damageSaved] = 0
    }
}
