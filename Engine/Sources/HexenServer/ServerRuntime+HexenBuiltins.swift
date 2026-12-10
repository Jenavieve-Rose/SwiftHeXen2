// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's Pr_cmds.c (PF_particle2, PF_particle3, PF_particle4, PF_rain_go,
// PF_particleexplosion, PF_plaque_draw, PF_setclass, PF_updateInfoPlaque, PF_lightstylevalue,
// PF_StopSound, PF_UpdateSoundPos, PF_starteffect, PF_endeffect) and SV_MAIN.C (SV_StartParticle2,
// SV_StartParticle3, SV_StartParticle4, SV_StopSound, SV_UpdateSoundPos): the builtins HeXen II
// added that write to clients.
import HexenFoundation
import HexenVM

extension ServerRuntime {
    /// The builtins HeXen II added that send messages. Returns `false` for any other builtin.
    mutating func callHexenMessageBuiltin(_ builtin: Builtin, machine: inout VirtualMachine)
        throws(VirtualMachineError.Fault) -> Bool
    {
        switch builtin {
        case .particle2: particle2(machine.globals)
        case .particle3: particle3(machine.globals)
        case .particle4: particle4(machine.globals)
        case .startRain: startRain(machine.globals)
        case .particleExplosion: particleExplosion(machine.globals)
        case .drawPlaque: try drawPlaque(machine: &machine)
        case .setClass: try setClass(machine: &machine)
        case .updateInfoPlaque: updateInfoPlaque(machine.globals)
        case .lightStyleValue: machine.globals.setReturnValue(lightStyleValue(machine))
        case .lightStyleStatic: try staticLightStyle(machine: &machine)
        case .stopSound, .updateSoundPosition: try soundChannel(builtin, machine: machine)
        case .startEffect:
            let index = try levelBuiltins.startEffect(in: &machine, at: time)
            if let slot = levelBuiltins.effects[index] { sendEffect(slot.start, entities: machine.entities) }
        case .endEffect:
            if let index = try levelBuiltins.endEffect(in: &machine) {
                reliableDatagram.write(ServerCommand.endEffect.rawValue)
                reliableDatagram.write(UInt8(truncatingIfNeeded: index))
            }
        // PF_doWhiteFlash calls the client's V_WhiteFlash_f directly; a server apart from its
        // client cannot, so the flash is left to a later client phase.
        case .whiteFlash: break
        default: return false
        }
        return true
    }

    /// `SV_SendEffect` from PF_starteffect: the effect to every client through the reliable
    /// datagram, or, with `sv_ce_scale` above 0, to the unreliable datagram of each client near enough.
    mutating func sendEffect(_ start: EffectStart, entities: EntityStore) {
        let scale = settings[.effectScale]
        guard scale > 0, let reach = start.reach else { return start.write(to: &reliableDatagram) }
        let distance = reach.distance * scale
        let limit = distance * distance
        let maximumSize = levelBuiltins.consoleVariables["sv_ce_max_size"].map(HexenNumber.value(of:)) ?? 0
        for index in clients.indices where clients[index].isActive {
            let offset = entities[EntityID(index + 1), fields.origin] - reach.origin
            let size = offset.x * offset.x + offset.y * offset.y + offset.z * offset.z
            if size > limit { continue }
            if maximumSize > 0 && Float(clients[index].datagram.count) > maximumSize { continue }
            start.write(to: &clients[index].datagram)
        }
    }

    /// `SV_UpdateEffects`: every effect with a kind, for a client that is spawning.
    func writeRunningEffects(to message: inout NetworkMessageWriter) {
        for slot in levelBuiltins.effects.compactMap(\.self) { slot.start.write(to: &message) }
    }

    /// `SV_StartParticle2`: particles in a box with a velocity range.
    private mutating func particle2(_ arguments: GlobalMemory) {
        guard datagram.count <= HexenProtocol.maximumDatagram - 36 else { return }
        datagram.write(ServerCommand.particle2.rawValue)
        writeCoordinates(arguments.argument(0), to: &datagram)
        for vector in [arguments.argument(1, as: SIMD3<Float>.self), arguments.argument(2)] {
            for axis in 0..<3 { datagram.writeFloat(vector[axis]) }
        }
        // PF_particle2 takes (origin, minimum, maximum, color, effect, count); the count goes first.
        datagram.write(Int16(truncatingIfNeeded: integer(arguments, 3)))
        datagram.write(UInt8(truncatingIfNeeded: integer(arguments, 5)))
        datagram.write(UInt8(truncatingIfNeeded: integer(arguments, 4)))
    }

    /// `SV_StartParticle3`: particles in a box of byte half-sizes.
    private mutating func particle3(_ arguments: GlobalMemory) {
        guard datagram.count <= HexenProtocol.maximumDatagram - 15 else { return }
        datagram.write(ServerCommand.particle3.rawValue)
        writeCoordinates(arguments.argument(0), to: &datagram)
        let box: SIMD3<Float> = arguments.argument(1)
        for axis in 0..<3 { datagram.write(NetworkEntityState.byte(box[axis])) }
        datagram.write(Int16(truncatingIfNeeded: integer(arguments, 2)))
        datagram.write(UInt8(truncatingIfNeeded: integer(arguments, 4)))
        datagram.write(UInt8(truncatingIfNeeded: integer(arguments, 3)))
    }

    /// `SV_StartParticle4`: particles in a sphere.
    private mutating func particle4(_ arguments: GlobalMemory) {
        guard datagram.count <= HexenProtocol.maximumDatagram - 13 else { return }
        datagram.write(ServerCommand.particle4.rawValue)
        writeCoordinates(arguments.argument(0), to: &datagram)
        datagram.write(UInt8(truncatingIfNeeded: integer(arguments, 1)))
        datagram.write(Int16(truncatingIfNeeded: integer(arguments, 2)))
        datagram.write(UInt8(truncatingIfNeeded: integer(arguments, 4)))
        datagram.write(UInt8(truncatingIfNeeded: integer(arguments, 3)))
    }

    /// PF_rain_go: `svc_raineffect` with no overflow check. The box's top corner mixes the
    /// minimum's x and y with the maximum's z, and each direction is a truncated integer angle.
    private mutating func startRain(_ arguments: GlobalMemory) {
        let minimum: SIMD3<Float> = arguments.argument(0)
        let maximum: SIMD3<Float> = arguments.argument(1)
        let direction: SIMD3<Float> = arguments.argument(3)
        datagram.write(ServerCommand.rainEffect.rawValue)
        writeCoordinates(SIMD3(minimum.x, minimum.y, maximum.z), to: &datagram)
        writeCoordinates(arguments.argument(2), to: &datagram)
        datagram.writeAngle(converting: Float(direction.x.truncatedToInt32))
        datagram.writeAngle(converting: Float(direction.y.truncatedToInt32))
        datagram.write(Int16(truncatingIfNeeded: integer(arguments, 4)))
        datagram.write(Int16(truncatingIfNeeded: integer(arguments, 5)))
    }

    /// PF_particleexplosion: `svc_particle_explosion` with no overflow check.
    private mutating func particleExplosion(_ arguments: GlobalMemory) {
        datagram.write(ServerCommand.particleExplosion.rawValue)
        writeCoordinates(arguments.argument(0), to: &datagram)
        for index in 1...3 { datagram.write(Int16(truncatingIfNeeded: integer(arguments, index))) }
    }

    /// PF_plaque_draw: `svc_plaque` and a `strings.txt` index, through `WriteDest`.
    private mutating func drawPlaque(machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        let index = integer(machine.globals, 1)
        if index < 0 { throw .programError("PF_plaque_draw: index(\(index)) < 1") }
        let count = machine.localizedStrings.count
        if index > count { throw .programError("PF_plaque_draw: index(\(index)) >= pr_string_count(\(count))") }
        var message = NetworkMessageWriter()
        message.write(ServerCommand.plaque.rawValue)
        message.write(Int16(truncatingIfNeeded: index))
        try writeToDestination(message.bytes, machine: machine)
    }

    /// PF_setclass: tells the client to run `playerclass`, which it sends back, and sets the class
    /// at once so it takes effect before that round trip.
    private mutating func setClass(machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        let entity = machine.globals.argument(0, as: EntityID.self)
        let newClass: Float = machine.globals.argument(1)
        guard (1...maxClients).contains(entity.index) else { return print("tried to sprint to a non-client\n") }
        let index = entity.index - 1
        clients[index].message.write(ServerCommand.stuffText.rawValue)
        clients[index].message.writeString(bytes: Array("playerclass \(newClass.truncatedToInt32)\n".utf8))
        machine.entities[entity, fields.playerClass] = newClass
        clients[index].playerClass = newClass
    }

    /// PF_updateInfoPlaque: toggles an objective's bit. Mode 1 only sets it and mode 2 only clears
    /// it; objectives 32 and up are in the second mask.
    private mutating func updateInfoPlaque(_ arguments: GlobalMemory) {
        let index = UInt32(truncatingIfNeeded: integer(arguments, 0))
        let mode = UInt32(truncatingIfNeeded: integer(arguments, 1))
        let word = index > 31 ? 1 : 0
        let check: UInt32 = 1 << ((index - UInt32(word * 32)) & 31)
        let isSet = objectiveMasks[word] & check != 0
        if (mode & 1 != 0 && isSet) || (mode & 2 != 0 && !isSet) { return }
        objectiveMasks[word] ^= check
    }

    /// PF_lightstylevalue: the style's current brightness letter, 0 for "a" to 25 for "z". Raven
    /// reads the client renderer's `d_lightstylevalue`; the server works it out the way
    /// R_AnimateLight does, from the style's pattern at 10 frames a second of server time.
    private func lightStyleValue(_ machine: VirtualMachine) -> Float {
        let style = integer(machine.globals, 0)
        guard (0..<LevelBuiltins.maximumLightStyles).contains(style) else { return 0 }
        let pattern =
            levelBuiltins.lightStyles[style].map { ((try? machine.strings.bytes(of: $0)).map(Array.init)) ?? [] } ?? []
        let value = Self.animatedLightValue(pattern, time: time)
        return Float((Double(Float(value)) / 22).truncatedToInt32)
    }

    /// One style's `d_lightstylevalue` as R_AnimateLight (R_LIGHT.C) works it out: 256 for no
    /// pattern; a leading `1`, `2` or `3` steps the rest of the pattern at 10, 20 or 30 Hz;
    /// otherwise the whole pattern steps at 10 Hz. Each letter is worth 22.
    static func animatedLightValue(_ pattern: [UInt8], time: Double) -> Int {
        guard let first = pattern.first else { return 256 }
        let ascii = (one: UInt8(ascii: "1"), three: UInt8(ascii: "3"), a: Int(UInt8(ascii: "a")))
        if (ascii.one...ascii.three).contains(first) {
            guard pattern.count > 1 else { return 256 }
            let locus = Int((time * Double(10 * Int(first - ascii.one + 1))).truncatedToInt32)
            return (Int(pattern[locus % (pattern.count - 1) + 1]) - ascii.a) * 22
        }
        let locus = Int((time * 10).truncatedToInt32)
        return (Int(pattern[locus % pattern.count]) - ascii.a) * 22
    }

    /// PF_lightstylestatic: stores the one-letter style, then sends it as PF_lightstyle does.
    private mutating func staticLightStyle(machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        try levelBuiltins.perform(.lightStyleStatic, machine: &machine)
        guard machine.isLevelActive else { return }
        let style = integer(machine.globals, 0)
        let pattern = levelBuiltins.lightStyles[style].map { try? machine.strings.bytes(of: $0) } ?? nil
        for index in clients.indices where clients[index].isActive || clients[index].isSpawned {
            clients[index].message.write(ServerCommand.lightStyle.rawValue)
            clients[index].message.write(UInt8(truncatingIfNeeded: style))
            clients[index].message.writeString(bytes: pattern ?? [])
        }
    }

    /// PF_StopSound and PF_UpdateSoundPos.
    private mutating func soundChannel(_ builtin: Builtin, machine: VirtualMachine) throws(VirtualMachineError.Fault) {
        let entity = try machine.entities.validated(machine.globals.argument(0))
        let channel = integer(machine.globals, 1)
        guard (0...7).contains(channel) else { throw .programError("pr_cmds.c: channel = \(channel)") }
        if builtin == .stopSound {
            stopSound(on: entity, channel: channel)
        } else {
            updateSoundPosition(of: entity, channel: channel, entities: machine.entities)
        }
    }

    /// `SV_StopSound`.
    mutating func stopSound(on entity: EntityID, channel: Int) {
        guard datagram.count <= HexenProtocol.maximumDatagram - 4 else { return }
        datagram.write(ServerCommand.stopSound.rawValue)
        datagram.write(Int16(truncatingIfNeeded: entity.index << 3 | channel))
    }

    /// `SV_UpdateSoundPos`: moves a playing sound to the entity's centre. The room check counts
    /// only four of the message's thirteen bytes, as Raven's does.
    private mutating func updateSoundPosition(of entity: EntityID, channel: Int, entities: EntityStore) {
        guard datagram.count <= HexenProtocol.maximumDatagram - 4 else { return }
        datagram.write(ServerCommand.soundUpdatePosition.rawValue)
        datagram.write(Int16(truncatingIfNeeded: entity.index << 3 | channel))
        let origin = entities[entity, fields.origin]
        let middle = entities[entity, fields.minimum] + entities[entity, fields.maximum]
        for axis in 0..<3 {
            datagram.writeCoordinate(converting: Float(Double(origin[axis]) + 0.5 * Double(middle[axis])))
        }
    }

    private func writeCoordinates(_ vector: SIMD3<Float>, to message: inout NetworkMessageWriter) {
        for axis in 0..<3 { message.writeCoordinate(converting: vector[axis]) }
    }

    /// A float argument converted to `int`, as C passes it.
    private func integer(_ arguments: GlobalMemory, _ index: Int) -> Int {
        Int(arguments.argument(index, as: Float.self).truncatedToInt32)
    }
}
