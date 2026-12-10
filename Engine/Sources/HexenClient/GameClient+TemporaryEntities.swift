// SPDX-License-Identifier: GPL-2.0-or-later
// Raven's CL_TENT.C: what CL_ParseTEnt and ParseStream do once the message is read.

extension GameClient {
    /// `CL_ParseTEnt`'s effects.
    mutating func runTemporaryEntity(_ entity: TemporaryEntity) throws(ProtocolViolation) {
        switch entity {
        case .impact(let kind, let origin): try runImpact(kind, at: origin)
        case .explosion(let origin):
            // CL_TENT.C breaks out of TE_EXPLOSION right after the particles, so its light and sound never run.
            particleExplosion(at: origin)
        case .lightning:
            // Quake's bolts: HeXen II reads them and draws nothing.
            break
        case .stream(let start): try startStream(start)
        case .lavaSplash(let origin): lavaSplash(at: origin)
        case .teleportSplash(let origin): teleportSplash(at: origin)
        }
    }

    /// Spikes, nails and bullets hitting a wall.
    private mutating func runImpact(_ kind: TemporaryEntityKind, at origin: SIMD3<Float>) throws(ProtocolViolation) {
        switch kind {
        case .wizardSpike: runParticleEffect(at: origin, direction: .zero, color: 20, count: 30)
        case .knightSpike: runParticleEffect(at: origin, direction: .zero, color: 226, count: 20)
        case .spike:
            runParticleEffect(at: origin, direction: .zero, color: 0, count: 10)
            playRicochet(at: origin)
        case .superSpike:
            runParticleEffect(at: origin, direction: .zero, color: 0, count: 20)
            playRicochet(at: origin)
        case .gunshot: runParticleEffect(at: origin, direction: .zero, color: 0, count: 20)
        default: throw ProtocolViolation("CL_ParseTEnt: bad type")
        }
    }

    /// A tink four times in five, else one of three ricochets (the third twice as likely).
    private mutating func playRicochet(at origin: SIMD3<Float>) {
        if randomNumber() % 5 != 0 {
            playSound("weapons/tink1.wav", at: origin)
            return
        }
        switch randomNumber() & 3 {
        case 1: playSound("weapons/ric1.wav", at: origin)
        case 2: playSound("weapons/ric2.wav", at: origin)
        default: playSound("weapons/ric3.wav", at: origin)
        }
    }

    /// `ParseStream`: loads the stream's models, then starts it in its entity's slot for the tag or a free one.
    /// With no slot free C prints "stream list overflow" and drops it; the models stay loaded. A model that
    /// cannot load stops C (`Mod_ForName(name, true)`), so it throws here.
    private mutating func startStream(_ start: StreamStart) throws(ProtocolViolation) {
        var models: [Int?] = []
        for path in start.kind.modelPaths {
            guard let path else {
                models.append(nil)
                continue
            }
            let index = modelIndex(loading: path)
            guard index != 0 else { throw ProtocolViolation("Mod_NumForName: \(path) not found") }
            models.append(index)
        }
        guard let slot = streams.slot(entity: start.entity, tag: start.tag, time: state.time) else { return }
        // A reused stream keeps the fields ParseStream does not set, such as the offset of a detached stream.
        var stream = streams[slot]
        stream.kind = start.kind
        stream.tag = start.tag
        stream.flags = start.flags
        stream.entity = start.entity
        stream.skin = start.skin
        stream.models = models
        stream.endTime = Float(state.time + Double(start.duration))
        stream.lastTrailTime = 0
        stream.source = start.source
        stream.destination = start.destination
        if stream.isAttached { stream.offset = start.source - entityOrigin(start.entity) }
        streams[slot] = stream
    }

    /// `cl_entities[number].origin`; the origin for a number outside the table, which C would read past.
    func entityOrigin(_ number: Int) -> SIMD3<Float> {
        state.entities.indices.contains(number) ? state.entities[number].pose.origin : .zero
    }
}
