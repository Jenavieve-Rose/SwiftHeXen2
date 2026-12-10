// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's SV_MAIN.C (the svc_update_inv half of SV_WriteClientdataToMessage).
import HexenFoundation
import HexenVM

extension ServerRuntime {
    /// `svc_update_inv`: the status fields that differ from `old_v`, or all of them after a
    /// connect or a level change. The caller puts it in the client's reliable message.
    mutating func statusUpdate(
        _ current: EntityRecord, previous: EntityRecord, forClient index: Int, machine: VirtualMachine
    ) throws(VirtualMachineError.Fault) -> [UInt8] {
        var changes: UInt64
        if clients[index].sendsAllStatus {
            changes = UInt64.max  // Both 32-bit masks set, including the eight bits no field uses.
            clients[index].sendsAllStatus = false
        } else {
            changes = changedStatus(current, previous: previous, client: index)
        }
        guard changes != 0 else { return [] }
        var message = NetworkMessageWriter()
        message.write(ServerCommand.updateInventory.rawValue)
        var present: UInt8 = 0
        for byte in 0..<8 where (changes >> (8 * UInt64(byte))) & 0xFF != 0 { present |= 1 << UInt8(byte) }
        message.write(present)
        for byte in 0..<8 where present & (1 << UInt8(byte)) != 0 {
            message.write(UInt8(truncatingIfNeeded: changes >> (8 * UInt64(byte))))
        }
        for field in StatusChanges(rawValue: changes).fields {
            try write(field, of: current, to: &message, client: index, machine: machine)
        }
        return message.bytes
    }

    /// The `SC1_*` and `SC2_*` bits of the fields that changed, as one 64-bit mask.
    private func changedStatus(_ current: EntityRecord, previous: EntityRecord, client: Int) -> UInt64 {
        var changes = StatusChanges()
        for (field, entityField) in statusFields.numbers where current[entityField] != previous[entityField] {
            changes.insert(StatusChanges([field]))
        }
        if current[fields.cameraMode] != previous[fields.cameraMode] { changes.insert(StatusChanges([.cameraMode])) }
        let puzzles: [StatusField] = [.puzzle1, .puzzle2, .puzzle3, .puzzle4, .puzzle5, .puzzle6, .puzzle7, .puzzle8]
        for (field, entityField) in zip(puzzles, statusFields.puzzlePieces)
        where current[entityField] != previous[entityField] {
            changes.insert(StatusChanges([field]))
        }
        if objectiveMasks[0] != clients[client].objectiveMasks[0] { changes.insert(StatusChanges([.objectives])) }
        if objectiveMasks[1] != clients[client].objectiveMasks[1] { changes.insert(StatusChanges([.objectives2])) }
        return changes.rawValue
    }

    /// One status field, encoded as SV_WriteClientdataToMessage writes it.
    private mutating func write(
        _ field: StatusField, of current: EntityRecord, to message: inout NetworkMessageWriter, client: Int,
        machine: VirtualMachine
    ) throws(VirtualMachineError.Fault) {
        switch field.encoding {
        case .puzzlePiece(let index):
            message.writeString(bytes: try machine.strings.bytes(of: current[statusFields.puzzlePieces[index]]))
        case .objectiveMask(let index):
            message.write(Int32(bitPattern: objectiveMasks[index]))
            clients[client].objectiveMasks[index] = objectiveMasks[index]
        case .byte, .short, .long, .float:
            let value = number(field, of: current)
            switch field.encoding {
            case .short: message.write(Int16(truncatingIfNeeded: value.truncatedToInt32))
            case .long: message.write(value.truncatedToInt32)
            case .float: message.writeFloat(value)
            default: message.write(NetworkEntityState.byte(value))
            }
        }
    }

    /// The numeric value of a status field. `cameramode` is an entity, which C writes as the low
    /// byte of its edict offset; the client only tests it against zero, so the port sends 1 for
    /// any camera entity and 0 for none.
    private func number(_ field: StatusField, of current: EntityRecord) -> Float {
        if field == .cameraMode { return current[fields.cameraMode] == .world ? 0 : 1 }
        guard let entityField = statusFields.numbers[field] else { return 0 }
        return current[entityField]
    }
}
