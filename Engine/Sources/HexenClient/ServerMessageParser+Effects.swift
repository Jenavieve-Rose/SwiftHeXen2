// SPDX-License-Identifier: GPL-2.0-or-later
// Field order follows Raven's R_PART.C (R_ParseParticleEffect 1–4), Cl_parse.c (CL_ParticleExplosion,
// CL_ParseRainEffect, svc_update_inv), CL_TENT.C (CL_ParseTEnt, ParseStream) and cl_effect.c (CL_ParseEffect).
import HexenFoundation

extension ServerMessageParser {
    mutating func particleBurst(_ command: ServerCommand) throws(ProtocolViolation) -> ParticleBurst {
        let origin = try position()
        switch command {
        case .particle:
            let direction = SIMD3(try char(), try char(), try char()) * (1.0 / 16)
            let count = try byte()
            // A count of 255 asks for a full explosion (`R_ParseParticleEffect`).
            return .puff(origin: origin, direction: direction, count: count == 255 ? 1024 : count, color: try byte())
        case .particle2:
            let minimum = SIMD3(try float(), try float(), try float())
            let maximum = SIMD3(try float(), try float(), try float())
            let color = try short()
            let count = try byte()
            return .velocityRange(
                origin: origin, minimum: minimum, maximum: maximum, color: color, kind: try byte(), count: count)
        case .particle3:
            let size = SIMD3(Float(try byte()), Float(try byte()), Float(try byte()))
            let color = try short()
            let count = try byte()
            return .box(origin: origin, size: size, color: color, kind: try byte(), count: count)
        case .particle4:
            let radius = Float(try byte())
            let color = try short()
            let count = try byte()
            return .sphere(origin: origin, radius: radius, color: color, kind: try byte(), count: count)
        default:
            return .explosion(origin: origin, color: try short(), radius: try short(), counter: try short())
        }
    }

    mutating func rainEffect() throws(ProtocolViolation) -> RainEffect {
        var rain = RainEffect()
        rain.origin = try position()
        rain.size = try position()
        // `int x_dir = MSG_ReadAngle()`: the float is truncated toward zero.
        rain.horizontalDirection = SIMD2(Int(try angle()), Int(try angle()))
        rain.color = try short()
        rain.count = try short()
        return rain
    }

    mutating func temporaryEntity() throws(ProtocolViolation) -> TemporaryEntity {
        let code = try byte()
        guard let kind = TemporaryEntityKind(rawValue: UInt8(code)) else {
            throw ProtocolViolation("CL_ParseTEnt: bad type \(code)")
        }
        if let stream = kind.stream { return .stream(try streamStart(stream)) }
        switch kind {
        case .lightning1, .lightning2, .lightning3:
            return .lightning(kind, entity: try short(), start: try position(), end: try position())
        case .explosion: return .explosion(origin: try position())
        case .lavaSplash: return .lavaSplash(origin: try position())
        case .teleport: return .teleportSplash(origin: try position())
        default: return .impact(kind, origin: try position())
        }
    }

    private mutating func streamStart(_ kind: StreamKind) throws(ProtocolViolation) -> StreamStart {
        let entity = try short()
        let flags = try byte()
        // `(float)MSG_ReadByte()*0.05` multiplies in double, then stores a float.
        let duration = Float(Double(try byte()) * 0.05)
        let skin = kind == .colorBeam ? try byte() : 0
        return StreamStart(
            kind: kind, entity: entity, flags: flags, duration: duration, skin: skin, source: try position(),
            destination: try position())
    }

    mutating func effectStart() throws(ProtocolViolation) -> EffectStart {
        let slot = try byte()
        let code = try byte()
        guard let kind = EffectKind(rawValue: UInt8(code)) else {
            throw ProtocolViolation("CL_ParseEffect: bad type \(code)")
        }
        return EffectStart(slot: slot, kind: kind, payload: try effectPayload(kind))
    }

    private mutating func vector() throws(ProtocolViolation) -> SIMD3<Float> {
        SIMD3(try float(), try float(), try float())
    }

    private mutating func effectPayload(_ kind: EffectKind) throws(ProtocolViolation) -> EffectStart.Payload {
        if EffectKind.smokeKinds.contains(kind) {
            return .smoke(origin: try position(), velocity: try vector(), frameLength: try float(), frame: try float())
        }
        switch kind {
        case .rain:
            return .rain(
                minimum: try position(), maximum: try position(), size: try position(), direction: try position(),
                color: try short(), count: try short(), wait: try float())
        case .snow:
            return .snow(
                minimum: try position(), maximum: try position(), flags: try byte(), direction: try position(),
                count: try byte())
        case .fountain:
            return .fountain(
                position: try position(), angles: SIMD3(try angle(), try angle(), try angle()),
                moveDirection: try position(), color: try short(), count: try byte())
        case .quake: return .quake(origin: try position(), radius: try float())
        case .gravityWell: return .gravityWell(origin: try position(), color: try short(), lifetime: try float())
        case .teleporterBody: return .teleporterBody(origin: try position(), velocity: try vector(), skin: try float())
        case .boneShard, .boneShrapnel:
            return .missile(
                origin: try position(), velocity: try vector(), angles: try vector(), angularVelocity: try vector())
        case .chunk:
            return .chunk(
                origin: try position(), material: try byte(), sourceVelocity: try position(), count: try byte())
        default: return .burst(origin: try position())
        }
    }

    mutating func statusUpdate() throws(ProtocolViolation) -> StatusUpdate {
        // One byte says which of the eight change bytes follow.
        let present = try byte()
        var bits: UInt64 = 0
        for index in 0..<8 where present & 1 << index != 0 {
            let shift = UInt64(index < 4 ? index * 8 : 32 + (index - 4) * 8)
            bits |= UInt64(try byte()) << shift
        }
        var update = StatusUpdate()
        update.changes = StatusChanges(rawValue: bits)
        for field in update.changes.fields {
            switch field.encoding {
            case .byte: update.numbers[field] = Float(try byte())
            case .short: update.numbers[field] = Float(try short())
            case .long: update.numbers[field] = Float(try long())
            case .float: update.numbers[field] = try float()
            case .puzzlePiece(let index): update.puzzlePieces[index] = try string()
            case .objectiveMask(let index): update.objectiveMasks[index] = UInt32(truncatingIfNeeded: try long())
            }
        }
        return update
    }
}
