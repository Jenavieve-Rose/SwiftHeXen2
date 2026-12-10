// SPDX-License-Identifier: GPL-2.0-or-later
// Follows Raven's PR_CMDS.C (PF_precache_*, PR_CheckEmptyString, PF_makestatic, PF_ambientsound)
// and SV_MAIN.C (SV_ModelIndex).
import HexenAssets
import HexenFoundation

extension LevelBuiltins {
    /// Server message numbers written into the sign-on buffer (PROTOCOL.H).
    private enum SignonMessage: UInt8 {
        case spawnStatic = 20
        case spawnStaticSound = 29
    }

    /// What a precache builtin adds to.
    private enum PrecacheList {
        case model, sound, none
    }

    /// PF_precache_model, _sound and _file with their numbered variants, and
    /// PF_precache_puzzle_model. The variants 2 and 4 precache only in the registered game, 3 also
    /// in the OEM one; when they skip, they return nothing. `precache_file` only names files for the
    /// tools.
    mutating func precache(_ builtin: Builtin, in machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        let argument = machine.globals.argument(0, as: StringReference.self)
        let isRegistered = HexenNumber.value(of: consoleVariables["registered"] ?? "0") != 0
        let isOEM = HexenNumber.value(of: consoleVariables["oem"] ?? "0") != 0
        switch builtin {
        case .precacheModel2, .precacheModel4, .precacheSound2, .precacheSound4:
            guard isRegistered else { return }
        case .precacheModel3, .precacheSound3:
            guard isRegistered || isOEM else { return }
        default:
            break
        }
        machine.globals.setReturnValue(argument)
        let list: PrecacheList =
            switch builtin {
            case .precacheModel, .precacheModel2, .precacheModel3, .precacheModel4, .precachePuzzleModel: .model
            case .precacheSound, .precacheSound2, .precacheSound3, .precacheSound4: .sound
            default: .none
            }
        guard list != .none else { return }
        guard !machine.isLevelActive || machine.ignoresPrecacheRestriction else {
            throw .programError("PF_Precache_*: Precache can only be done in spawn functions")
        }
        var bytes = Array(try machine.strings.bytes(of: argument))
        if builtin == .precachePuzzleModel {
            bytes = Array(Self.puzzleModelPath(NetworkMessage.text(from: bytes)).utf8)
            _ = machine.strings.allocate(bytes: bytes)
        }
        // PR_CheckEmptyString compares a signed `char`, so a high-bit first byte is also rejected.
        guard let first = bytes.first, Int8(bitPattern: first) > Int8(UInt8(ascii: " ")) else {
            throw .programError("Bad string")
        }
        try add(NetworkMessage.text(from: bytes), to: list)
    }

    private mutating func add(_ name: String, to list: PrecacheList) throws(VirtualMachineError.Fault) {
        if list == .model {
            guard !modelPrecache.contains(name) else { return }
            guard modelPrecache.count < Self.maximumModels else { throw .programError("PF_precache_model: overflow") }
            modelBounds.append(try loadBounds(of: name))
            modelPrecache.append(name)
        } else {
            guard !soundPrecache.contains(name) else { return }
            guard soundPrecache.count < Self.maximumSounds else { throw .programError("PF_precache_sound: overflow") }
            soundPrecache.append(name)
        }
    }

    func loadBounds(of path: String) throws(VirtualMachineError.Fault) -> BSPBounds? {
        guard let resources else { return nil }
        do {
            return try resources.modelBounds(at: path)
        } catch {
            throw .programError("Mod_ForName: \(path) not found or invalid: \(error)")
        }
    }

    /// PF_makestatic: describe the entity in the sign-on message, then free it. HeXen II adds the
    /// scale, draw flags and absolute light, and sends the model as a short.
    mutating func makeStatic(in machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        let entity = try machine.entities.validated(machine.globals.argument(0))
        let entities = machine.entities
        func number(_ field: EntityField<Float>?, _ name: String) throws(VirtualMachineError.Fault) -> Float {
            entities[entity, try require(field, name)]
        }
        let modelName = try machine.strings.string(entities[entity, try require(fields.model, "model")])
        signon.write(SignonMessage.spawnStatic.rawValue)
        signon.write(Int16(truncatingIfNeeded: try modelIndex(of: modelName)))
        signon.write(Self.byte(try number(fields.frame, "frame")))
        signon.write(Self.byte(try number(fields.colormap, "colormap")))
        signon.write(Self.byte(try number(fields.skin, "skin")))
        // `(int)(scale * 100.0) & 255` and `(int)(abslight * 255.0) & 255`, in double.
        signon.write(Self.byte(Double(try number(fields.scale, "scale")) * 100))
        signon.write(Self.byte(try number(fields.drawFlags, "drawflags")))
        signon.write(Self.byte(Double(try number(fields.absoluteLight, "abslight")) * 255))
        let origin = entities[entity, try require(fields.origin, "origin")]
        let angles = entities[entity, try require(fields.angles, "angles")]
        for axis in 0..<3 {
            signon.writeCoordinate(converting: origin[axis])
            signon.writeAngle(converting: angles[axis])
        }
        machine.freeEntity(entity)
    }

    /// PF_ambientsound: a looping sound at a fixed point, its number sent as a short. An unknown
    /// sample is skipped, as in C.
    mutating func ambientSound(in machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        let position = machine.globals.argument(0, as: SIMD3<Float>.self)
        let sample = try machine.strings.string(machine.globals.argument(1))
        let volume = machine.globals.argument(2, as: Float.self)
        let attenuation = machine.globals.argument(3, as: Float.self)
        guard let soundIndex = soundPrecache.firstIndex(of: sample) else { return }
        signon.write(SignonMessage.spawnStaticSound.rawValue)
        for axis in 0..<3 { signon.writeCoordinate(converting: position[axis]) }
        signon.write(Int16(truncatingIfNeeded: soundIndex))
        signon.write(Self.byte(volume * 255))
        signon.write(Self.byte(attenuation * 64))
    }

    /// SV_ModelIndex: the precache slot of a model name; the empty name is slot 0.
    private func modelIndex(of name: String) throws(VirtualMachineError.Fault) -> Int {
        guard !name.isEmpty else { return 0 }
        guard let index = modelPrecache.firstIndex(of: name) else {
            throw .programError("SV_ModelIndex: model \(name) not precached")
        }
        return index
    }

    /// MSG_WriteByte of a float: converted to `int` as C passes it, then truncated to a byte.
    static func byte(_ value: Float) -> UInt8 {
        UInt8(truncatingIfNeeded: value.truncatedToInt32)
    }

    static func byte(_ value: Double) -> UInt8 {
        UInt8(truncatingIfNeeded: Int32(saturating: value))
    }

    // MARK: Trace

    /// Records a store through an entity field pointer as the C reference does: the opcode, the
    /// entity, the field's word offset and the value now there. Strings print as text, entities as
    /// numbers, anything else as its words.
    public mutating func didStore(_ opcode: Opcode, entity: EntityID, fieldOffset: Int, machine: VirtualMachine) {
        guard trace != nil else { return }
        let count = opcode.wordsStoredThroughPointer ?? 1
        let words = (try? machine.entities.loadWords(of: entity, fieldOffset: fieldOffset, count: count)) ?? []
        guard let first = words.first else { return }
        let value: String
        switch opcode {
        case .storeThroughPointerString:
            value = (try? machine.strings.string(StringReference(offset: Int(first)))) ?? ""
        case .storeThroughPointerEntity:
            value = String(first)
        default:
            value = words.map(String.init).joined(separator: ",")
        }
        trace?.append("write \(opcode.rawValue) \(entity.index) \(fieldOffset) \(value)")
    }
}
