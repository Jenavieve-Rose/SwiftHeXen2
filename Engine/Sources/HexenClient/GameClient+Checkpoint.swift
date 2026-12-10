// SPDX-License-Identifier: GPL-2.0-or-later
// The rows the C reference's replay capture prints after a checkpoint frame (Reference/capture_demo.c,
// write_checkpoint), so Reference/verify_replay.py can compare the two clients line for line.
import Foundation
import HexenAssets
import HexenFoundation

extension GameClient {
    /// What the client holds after the latest host frame, one tab-separated row per fact, in the C capture's
    /// order and number format (`%.9g`).
    ///
    /// Entities are those this frame made visible, in the order they were linked. Static entities are left
    /// out: the C engine adds them while it draws, and the capture draws nothing.
    public func referenceCheckpoint() -> String {
        var rows = [
            row(
                "client", state.world?.map.file ?? "", signOn, number(state.time),
                number(state.serverTime), number(state.previousServerTime), state.viewEntity, state.intermission,
                state.items.rawValue),
            row(
                "camera", number(view.camera.origin.x), number(view.camera.origin.y), number(view.camera.origin.z),
                number(view.camera.angles.x), number(view.camera.angles.y), number(view.camera.angles.z),
                number(view.camera.fieldOfView.x)),
        ]
        for pose in visibleEntities where pose.id < Self.staticEntityBase {
            rows.append(entityRow("entity", number: pose.id, pose))
        }
        for pose in visibleEntities where pose.id >= Self.effectEntityBase {
            rows.append(entityRow("entity", number: -1, pose))
        }
        if state.viewWeapon.model != 0 { rows.append(entityRow("weapon", number: -1, state.viewWeapon)) }
        for (index, value) in state.stats.values.enumerated() where value != 0 {
            rows.append(row("stat", index, value))
        }
        rows.append(statusRow())
        rows.append(row("objectives", state.status.objectiveMasks[0], state.status.objectiveMasks[1]))
        let styleValues = lightStyleValues()
        for (index, pattern) in state.lightStyles.enumerated() where !pattern.isEmpty {
            rows.append(row("style", index, pattern, styleValues[index]))
        }
        rows += lightRows() + effectRows() + particleRows()
        rows.append("palette\t" + view.palette.colors.map { String(format: "%02x", $0) }.joined())
        rows.append(row("random", random.state))
        return rows.joined(separator: "\n") + "\n"
    }

    private func row(_ fields: Any...) -> String {
        fields.map { "\($0)" }.joined(separator: "\t")
    }

    /// C's `%.9g`; a float argument is printed as the double it promotes to.
    private func number(_ value: Float) -> String { number(Double(value)) }
    private func number(_ value: Double) -> String { String(format: "%.9g", value) }

    private func modelName(_ index: Int) -> String {
        guard index != 0, let names = state.world?.modelNames, names.indices.contains(index) else { return "" }
        return names[index]
    }

    private func entityRow(_ kind: String, number entityNumber: Int, _ pose: EntityPose) -> String {
        row(
            kind, entityNumber, modelName(pose.model), pose.frame, pose.skin, number(pose.origin.x),
            number(pose.origin.y), number(pose.origin.z), number(pose.angles.x), number(pose.angles.y),
            number(pose.angles.z), pose.scale, pose.drawFlags.rawValue, pose.absoluteLight, pose.colorShade,
            pose.effects.rawValue)
    }

    /// The numeric status fields in the order of the first status-change set, then the maximums and flags.
    private func statusRow() -> String {
        let fields = StatusField.allCases.filter {
            $0.rawValue <= StatusField.tomeTime.rawValue || [.maximumHealth, .maximumMana, .flags].contains($0)
        }
        return (["status"] + fields.map { number(state.status[$0]) }).joined(separator: "\t")
    }

    private func lightRows() -> [String] {
        (0..<DynamicLights.capacity).compactMap { index in
            let light = lights[index]
            guard Double(light.dieTime) >= state.time, light.radius > 0 else { return nil }
            return row(
                "light", index, light.key, number(light.origin.x), number(light.origin.y), number(light.origin.z),
                number(light.radius), number(light.dieTime), light.isDark ? 1 : 0)
        }
    }

    private func effectRows() -> [String] {
        clientEffects.kinds.enumerated().compactMap { slot, kind in kind.map { row("effect", slot, $0.rawValue) } }
    }

    private func particleRows() -> [String] {
        var rows: [String] = []
        var cursor = particles.firstActive
        while let index = cursor {
            let particle = particles[index]
            rows.append(
                row(
                    "particle", particle.kind.map { Int($0.rawValue) } ?? -1, number(particle.color),
                    number(particle.origin.x), number(particle.origin.y), number(particle.origin.z),
                    number(particle.die)))
            cursor = particles.next(after: index)
        }
        return rows
    }
}
