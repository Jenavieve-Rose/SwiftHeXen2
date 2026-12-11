// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's SV_MAIN.C (SV_AddToFatPVS, SV_FatPVS, SV_CleanupEnts, SV_CreateBaseline). The
// entity updates are in ServerRuntime+EntityUpdates.swift.
import HexenAssets
import HexenFoundation
import HexenVM

extension ServerRuntime {
    /// `SV_FatPVS`: every leaf visible from any leaf within 8 units of the point, as bytes.
    func fatVisibility(from point: SIMD3<Float>) throws(VirtualMachineError.Fault) -> [UInt8] {
        var bits = [UInt8](repeating: 0, count: (world.map.world.visibleLeafCount + 31) >> 3)
        try addVisibility(from: point, child: world.map.world.pointHullRoot, into: &bits)
        return bits
    }

    private func addVisibility(from point: SIMD3<Float>, child: BSPChild, into bits: inout [UInt8])
        throws(VirtualMachineError.Fault)
    {
        var child = child
        while true {
            switch child {
            case .leaf(let index):
                guard world.map.leaves[index].contents != .solid else { return }
                let visible: PotentiallyVisibleSet
                do {
                    visible = try world.map.potentiallyVisibleSet(fromLeaf: index)
                } catch {
                    throw .programError("SV_FatPVS: \(error)")
                }
                for (offset, byte) in visible.bits.enumerated() where offset < bits.count { bits[offset] |= byte }
                return
            case .node(let index):
                let node = world.map.nodes[index]
                let plane = world.map.planes[node.planeIndex]
                let distance = CMath.dot(point, plane.normal) - plane.distance
                if distance > 8 {
                    child = node.front
                } else if distance < -8 {
                    child = node.back
                } else {  // Go down both.
                    try addVisibility(from: point, child: node.front, into: &bits)
                    child = node.back
                }
            }
        }
    }

    /// `SV_CleanupEnts`: a muzzle flash lasts one frame.
    func clearMuzzleFlashes(_ entities: inout EntityStore) {
        for index in 1..<entities.count {
            let entity = EntityID(index)
            let effects = entities[entity, fields.effects].truncatedToInt32 & ~Int32(EntityEffects.muzzleFlash.rawValue)
            entities[entity, fields.effects] = Float(effects)
        }
    }

    /// `SV_CreateBaseline`: what each entity looks like when the level starts, sent in the
    /// sign-on message so updates need only the differences. Player slots get no model here.
    mutating func createBaselines(machine: VirtualMachine) throws(VirtualMachineError.Fault) {
        let entities = machine.entities
        for number in 0..<entities.count { baselineClearings[number] = entities.clearings(of: EntityID(number)) }
        for index in 0..<entities.count {
            let entity = EntityID(index)
            guard !entities.isFree(entity) else { continue }
            let isClient = index > 0 && index <= maxClients
            if index > maxClients && entities[entity, fields.modelIndex] == 0 { continue }
            var baseline = NetworkEntityState()
            baseline.origin = entities[entity, fields.origin]
            baseline.angles = entities[entity, fields.angles]
            baseline.frame = NetworkEntityState.byte(entities[entity, fields.frame])
            baseline.skin = NetworkEntityState.byte(entities[entity, fields.skin])
            baseline.scale = NetworkEntityState.scaleByte(entities[entity, fields.scale])
            baseline.drawFlags = NetworkEntityState.byte(entities[entity, fields.drawFlags])
            baseline.absoluteLight = NetworkEntityState.lightByte(entities[entity, fields.absoluteLight])
            if isClient {
                baseline.colormap = UInt8(index)
            } else {
                let model = try machine.strings.string(entities[entity, fields.model])
                baseline.modelIndex = Int16(truncatingIfNeeded: modelIndex(of: model))
            }
            baselines[entity] = baseline
            clearCounts.markBaseline(index)
            var signon = NetworkMessageWriter()
            signon.write(ServerCommand.spawnBaseline.rawValue)
            signon.write(Int16(truncatingIfNeeded: index))
            signon.write(baseline.modelIndex)
            for value in [
                baseline.frame, baseline.colormap, baseline.skin, baseline.scale, baseline.drawFlags,
                baseline.absoluteLight,
            ] {
                signon.write(value)
            }
            for axis in 0..<3 {
                signon.writeCoordinate(converting: baseline.origin[axis])
                signon.writeAngle(converting: baseline.angles[axis])
            }
            levelBuiltins.signon.writeBytes(signon.bytes)
        }
    }
}
