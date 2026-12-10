// SPDX-License-Identifier: GPL-2.0-or-later
// The format matches Reference/capture_spawn.c (Ref_SpawnEntity, Ref_EntitiesLoaded), line for line.
import Foundation
import HexenFoundation

/// The spawn trace of a level, in the C reference's format, printed by `hexentool spawn` and
/// compared with the C engine by `Reference/verify_spawn.py`.
///
/// Without fields: one `entity` line per spawn function run, then the model and sound
/// precaches and the music. With fields, also every spawn, builtin call and pointer store in
/// order, the saved globals, every edict with its free flag and every field, the sign-on bytes and
/// the light styles.
public struct SpawnTrace: Sendable {
    public let lines: [String]

    public init(_ level: SpawnedLevel, includesFields: Bool) {
        var lines = level.entities.map { "entity \($0.id.index) \($0.className)" }
        lines += level.modelPrecache.dropFirst().map { "model \($0)" }
        lines += level.soundPrecache.dropFirst().map { "sound \($0)" }
        lines += ["midi \(level.music.midiName)", "cd \(level.music.cdTrack)"]
        if includesFields {
            lines += level.trace ?? []
            lines += Self.globals(of: level.machine)
            lines += Self.fields(of: level.machine)
            lines.append("signon " + level.signon.map { Self.hexadecimal($0) }.joined())
            lines += level.lightStyles.keys.sorted().compactMap { style in
                level.lightStyles[style].map { "style \(style)=\($0)" }
            }
        }
        self.lines = lines
    }

    /// The trace as 8-bit text with a newline after every line.
    public var bytes: [UInt8] {
        lines.flatMap { (NetworkMessage.bytes(of: $0) ?? Array($0.utf8)) + [UInt8(ascii: "\n")] }
    }

    /// Saved globals, plus `self`, `time` and `mapname`, in definition order.
    private static func globals(of machine: VirtualMachine) -> [String] {
        machine.program.globalDefinitions
            .filter { $0.isSaved || ["self", "time", "mapname"].contains($0.name) }
            .map { "global \($0.name)=" + text(of: machine.globals.value(of: $0), in: machine) }
    }

    /// Each edict, free or not, with its free flag and free time (C's `%.9g`), then each named field.
    private static func fields(of machine: VirtualMachine) -> [String] {
        let definitions = machine.program.fieldDefinitions.filter { !$0.name.isEmpty }
        return machine.entities.ids.flatMap { entity in
            let freeTime = String(format: "%.9g", Double(machine.entities.freeTime(of: entity)))
            let header = "edict \(entity.index) free=\(machine.entities.isFree(entity) ? 1 : 0) freetime=\(freeTime)"
            return [header]
                + definitions.map { definition in
                    "field \(entity.index) \(definition.name)="
                        + text(of: machine.entities.value(of: definition, for: entity), in: machine)
                }
        }
    }

    /// Strings print as text, entities as numbers, everything else as raw unsigned words.
    private static func text(of value: HexenCValue, in machine: VirtualMachine) -> String {
        switch value {
        case .string(let reference): (try? machine.strings.string(reference)) ?? ""
        case .entity(let entity): String(entity.index)
        default: value.words.map(String.init).joined(separator: ",")
        }
    }

    private static func hexadecimal(_ byte: UInt8) -> String {
        let digits = Array("0123456789abcdef")
        return String([digits[Int(byte >> 4)], digits[Int(byte & 0xf)]])
    }
}
