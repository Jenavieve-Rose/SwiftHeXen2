// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's cl_effect.c (SV_SaveEffects, SV_LoadEffects, SV_ClearEffects) and cl_effect.h
// (struct EffectT): the effects section of a `.gip`, quirks included.
import Foundation
import HexenFoundation
import HexenVM

/// The `Effects:` section of a level's `.gip`: each effect slot in use, its kind, expiry time and the
/// fields of its kind.
///
/// Raven's writer has two quirks this keeps. `CE_GRAVITYWELL` prints no separator between the
/// origin's last coordinate, the colour and the lifetime, so `fscanf` reads the colour's digits
/// into the coordinate and the rest back as nonsense; and snow, bone shards and chunks end without a
/// newline, so the next `Effect:` follows on the same line.
public enum SavedEffects {
    /// SV_SaveEffects.
    public static func text(of effects: [EffectSlot?]) -> [UInt8] {
        var text = "Effects: \(effects.count { $0 != nil })\n"
        for (index, slot) in effects.enumerated() {
            guard let slot else { continue }
            text += "Effect: \(index) \(slot.kind.rawValue) \(number(slot.expiryTime ?? 0)): "
            text += fields(of: slot.start.payload)
        }
        return Array(text.utf8)
    }

    private static func number(_ value: Float) -> String { String(format: "%f", Double(value)) }
    private static func numbers(_ vector: SIMD3<Float>) -> String {
        "\(number(vector.x)) \(number(vector.y)) \(number(vector.z))"
    }

    // The fields SV_SaveEffects prints for each kind, `"%f "` and `"%d "` in struct order.
    private static func fields(of payload: EffectStart.Payload) -> String {
        switch payload {
        case .rain(let minimum, let maximum, let size, let direction, let color, let count, let wait):
            "\(numbers(minimum)) \(numbers(maximum)) \(numbers(size)) \(numbers(direction)) \(color) \(count) "
                + "\(number(wait))\n"
        case .snow(let minimum, let maximum, let flags, let direction, let count):
            "\(numbers(minimum)) \(numbers(maximum)) \(flags) \(numbers(direction)) \(count) "
        case .fountain(let position, let angles, let moveDirection, let color, let count):
            "\(numbers(position)) \(numbers(angles)) \(numbers(moveDirection)) \(color) \(count)\n"
        case .quake(let origin, let radius): "\(numbers(origin)) \(number(radius))\n"
        case .smoke(let origin, let velocity, let frameLength, let frame):
            "\(numbers(origin)) \(numbers(velocity)) \(number(frameLength)) \(number(frame))\n"
        case .burst(let origin), .teleporterBody(let origin, _, _): "\(numbers(origin))\n"
        case .gravityWell(let origin, let color, let lifetime): "\(numbers(origin))\(color)\(number(lifetime))\n"
        case .missile(let origin, let velocity, let angles, let angularVelocity):
            "\(numbers(origin)) \(numbers(velocity)) \(numbers(angles)) \(numbers(angularVelocity)) "
        case .chunk(let origin, let material, let sourceVelocity, let count):
            "\(numbers(origin)) \(material) \(numbers(sourceVelocity)) \(count) "
        }
    }

    /// SV_LoadEffects: the slots are cleared, then each saved effect is read field by field as
    /// `fscanf` reads it. A field that does not read stays zero, as after SV_ClearEffects; an expiry
    /// time of zero means the effect lasts until `endeffect`.
    public static func read(from scanner: inout FormattedTextScanner, file: String) throws(MalformedDataError)
        -> [EffectSlot?]
    {
        var effects = [EffectSlot?](repeating: nil, count: LevelBuiltins.maximumEffects)
        guard scanner.match("Effects:"), let total = scanner.integer() else { return effects }
        scanner.skipWhitespace()
        var index = 0
        for _ in 0..<max(Int(total), 0) {
            if scanner.match("Effect:"), let number = scanner.integer() {
                index = Int(number)
                scanner.skipWhitespace()
            }
            var reader = FieldReader(scanner: scanner)
            let type = reader.integer()
            let expiry = reader.float()
            _ = reader.scanner.match(": ")
            guard effects.indices.contains(index), let kind = EffectKind(rawValue: UInt8(clamping: max(type, 0))),
                type > 0
            else {
                throw MalformedDataError(
                    file: file, section: "effects", offset: reader.scanner.position, reason: "SV_SaveEffect: bad type")
            }
            let payload = payload(of: kind, reading: &reader)
            scanner = reader.scanner
            effects[index] = EffectSlot(
                start: EffectStart(slot: index, kind: kind, payload: payload), expiryTime: expiry == 0 ? nil : expiry)
        }
        return effects
    }

    private static func payload(of kind: EffectKind, reading reader: inout FieldReader) -> EffectStart.Payload {
        switch kind {
        case .rain:
            return .rain(
                minimum: reader.vector(), maximum: reader.vector(), size: reader.vector(), direction: reader.vector(),
                color: reader.integer(), count: reader.integer(), wait: reader.float())
        case .snow:
            return .snow(
                minimum: reader.vector(), maximum: reader.vector(), flags: reader.integer(),
                direction: reader.vector(), count: reader.integer())
        case .fountain:
            return .fountain(
                position: reader.vector(), angles: reader.vector(), moveDirection: reader.vector(),
                color: reader.integer(), count: reader.integer())
        case .quake: return .quake(origin: reader.vector(), radius: reader.float())
        case _ where EffectKind.smokeKinds.contains(kind):
            return .smoke(
                origin: reader.vector(), velocity: reader.vector(), frameLength: reader.float(), frame: reader.float())
        case .gravityWell:
            // `"%f "`, `"%f "`, `"%f"`, `"%d"`, `"%f\n"`: no white space between the last three.
            let x = reader.float()
            let y = reader.float()
            let z = reader.float(skippingWhitespace: false)
            let color = reader.integer(skippingWhitespace: false)
            return .gravityWell(origin: SIMD3(x, y, z), color: color, lifetime: reader.float())
        case .teleporterBody: return .teleporterBody(origin: reader.vector(), velocity: .zero, skin: 0)
        case .boneShard, .boneShrapnel:
            return .missile(
                origin: reader.vector(), velocity: reader.vector(), angles: reader.vector(),
                angularVelocity: reader.vector())
        case .chunk:
            return .chunk(
                origin: reader.vector(), material: Int(UInt8(truncatingIfNeeded: reader.integer())),
                sourceVelocity: reader.vector(), count: Int(UInt8(truncatingIfNeeded: reader.integer())))
        default: return .burst(origin: reader.vector())
        }
    }
}

/// One `fscanf` call per field, `"%f "` or `"%d "`: a field that fails to read is zero and its
/// trailing white space is not skipped.
private struct FieldReader {
    var scanner: FormattedTextScanner

    mutating func float(skippingWhitespace: Bool = true) -> Float {
        guard let value = scanner.float() else { return 0 }
        if skippingWhitespace { scanner.skipWhitespace() }
        return value
    }

    mutating func integer(skippingWhitespace: Bool = true) -> Int {
        guard let value = scanner.integer() else { return 0 }
        if skippingWhitespace { scanner.skipWhitespace() }
        return Int(value)
    }

    mutating func vector() -> SIMD3<Float> {
        let x = float()
        let y = float()
        return SIMD3(x, y, float())
    }
}
