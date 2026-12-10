// SPDX-License-Identifier: GPL-2.0-or-later
// Builtins follow Raven's PR_CMDS.C (PF_setorigin, SetMinMaxSize, PF_setmodel, PF_setpuzzlemodel,
// PF_setsize, PF_lightstyle, PF_lightstylestatic, PF_cvar, PF_cvar_set, PF_sound) and WORLD.C (the
// bounds part of SV_LinkEdict).
import HexenAssets
import HexenFoundation

/// The builtins a level needs while its entities spawn: precaching, models and sizes, light
/// styles, console variables, effect slots and the static entities and sounds of the sign-on
/// message.
///
/// Collision queries and messages to clients belong to the server, which wraps these builtins as a
/// `LevelBuiltinHost`; without one they are reported as `builtinUnavailable`.
public struct LevelBuiltins: LevelBuiltinHost, Sendable {
    public static let maximumModels = 512
    public static let maximumSounds = 512
    public static let maximumLightStyles = 64
    /// The patterns `lightstylestatic` chooses from: one brightness from `a` (dark) to `z`.
    static let staticStylePatterns = (UInt8(ascii: "a")...UInt8(ascii: "z")).map { String(UnicodeScalar($0)) }

    /// `model_precache`: index 0 is the empty name, 1 the world, then its brush submodels.
    public internal(set) var modelPrecache: [String]
    /// `sound_precache`: index 0 is the empty name.
    public internal(set) var soundPrecache: [String] = [""]
    /// `sv.lightstyles`: the HexenC strings set for each style.
    public private(set) var lightStyles: [Int: StringReference] = [:]
    /// Sets a style's pattern, as loading a saved game does.
    public mutating func setLightStyle(_ style: Int, to pattern: StringReference) {
        lightStyles[style] = pattern
    }

    /// `sv.Effects`: the effect slots `starteffect` hands out. A hub level that is returned to gets its saved slots back (SV_LoadEffects).
    public var effects = [EffectSlot?](repeating: nil, count: maximumEffects)
    /// `sv.signon`: static entities and ambient sounds for clients joining the level.
    public var signon = NetworkMessageWriter()
    public var consoleVariables: [String: String]
    /// Spawns, builtin calls and pointer stores in the reference trace format, when recording.
    public internal(set) var trace: [String]?

    public var levelBuiltins: LevelBuiltins {
        get { self }
        set { self = newValue }
    }

    /// `sv.models`: each precached model's bounds, `nil` for index 0.
    var modelBounds: [BSPBounds?]
    let resources: (any LevelResourceProvider)?
    let fields: LevelFields
    /// The strings `lightstylestatic` stored, one per pattern, made the first time each is used.
    var staticStyleStrings: [Int: StringReference] = [:]

    init(
        mapPath: String, submodelBounds: [BSPBounds], program: HexenProgram,
        resources: (any LevelResourceProvider)?, consoleVariables: [String: String], recordsTrace: Bool
    ) {
        modelPrecache = ["", mapPath] + submodelBounds.indices.dropFirst().map { "*\($0)" }
        modelBounds = [nil] + submodelBounds
        self.resources = resources
        self.consoleVariables = consoleVariables
        fields = LevelFields(program)
        trace = recordsTrace ? [] : nil
    }

    public mutating func call(_ builtin: Builtin, machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        recordCall(builtin)
        try perform(builtin, machine: &machine)
    }

    /// Adds a builtin call to the reference trace, when recording. A host that runs builtins itself records
    /// each call once here and reaches these builtins through `perform(_:machine:)`.
    public mutating func recordCall(_ builtin: Builtin) {
        trace?.append("call \(builtin.rawValue)")
    }

    /// Adds the start of a spawn function to the reference trace, when recording.
    mutating func recordSpawn(_ entity: EntityID, className: String) {
        trace?.append("spawn \(entity.index) \(className)")
    }

    /// Runs a builtin without recording it.
    public mutating func perform(_ builtin: Builtin, machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        switch builtin {
        case .setOrigin:
            let entity = try machine.entities.validated(machine.globals.argument(0))
            machine.entities[entity, try require(fields.origin, "origin")] = machine.globals.argument(1)
            try link(entity, in: &machine)
        case .setModel, .setPuzzleModel: try setModel(builtin, in: &machine)
        case .setSize:
            let entity = try machine.entities.validated(machine.globals.argument(0))
            try setBounds(of: entity, machine.globals.argument(1), machine.globals.argument(2), in: &machine)
        case .precacheModel, .precacheModel2, .precacheModel3, .precacheModel4, .precacheSound, .precacheSound2,
            .precacheSound3, .precacheSound4, .precacheFile, .precacheFile2, .precacheFile3, .precacheFile4,
            .precachePuzzleModel:
            try precache(builtin, in: &machine)
        case .lightStyle:
            lightStyles[try lightStyleNumber(machine)] = machine.globals.argument(1)
        case .lightStyleStatic: try setStaticLightStyle(in: &machine)
        case .consoleVariable:
            let name = try machine.strings.string(machine.globals.argument(0))
            machine.globals.setReturnValue(HexenNumber.value(of: consoleVariables[name] ?? "0"))
        case .setConsoleVariable:
            let name = try machine.strings.string(machine.globals.argument(0))
            if consoleVariables[name] != nil {
                consoleVariables[name] = try machine.strings.string(machine.globals.argument(1))
            }
        case .makeStatic: try makeStatic(in: &machine)
        case .startEffect:
            // While a level spawns, `time` holds `sv.time` exactly (1).
            let time = machine.globals[try require(machine.systemGlobals.time, "time")]
            try startEffect(in: &machine, at: Double(time))
        case .endEffect: _ = try endEffect(in: &machine)
        case .ambientSound: try ambientSound(in: &machine)
        case .sound: try checkSound(machine)
        // Con_DPrintf prints only with `developer` set.
        case .developerPrint, .developerPrintNumber, .developerPrintVector: break
        case .objectError: throw .programError("objerror: " + (try machine.variableString(from: 0)))
        default:
            guard builtin.provider == .virtualMachine else { throw .builtinUnavailable(builtin) }
            try machine.performOwnBuiltin(builtin)
        }
    }

    // MARK: Models and bounds

    /// PF_setmodel, and PF_setpuzzlemodel, which names `models/puzzle/<name>.mdl` and precaches it
    /// on the spot when the level forgot to.
    private mutating func setModel(
        _ builtin: Builtin, in machine: inout VirtualMachine
    ) throws(VirtualMachineError.Fault) {
        let entity = try machine.entities.validated(machine.globals.argument(0))
        var reference = machine.globals.argument(1, as: StringReference.self)
        var name = try machine.strings.string(reference)
        if builtin == .setPuzzleModel {
            name = Self.puzzleModelPath(name)
            reference = machine.strings.allocate(name)
            if !modelPrecache.contains(name) {
                modelBounds.append(try loadBounds(of: name))
                modelPrecache.append(name)
            }
        }
        guard let index = modelPrecache.firstIndex(of: name) else { throw .programError("no precache: \(name)") }
        machine.entities[entity, try require(fields.model, "model")] = reference
        machine.entities[entity, try require(fields.modelIndex, "modelindex")] = Float(index)
        let bounds = modelBounds[index] ?? BSPBounds(minimum: .zero, maximum: .zero)
        try setBounds(of: entity, bounds.minimum, bounds.maximum, in: &machine)
    }

    static func puzzleModelPath(_ name: String) -> String { "models/puzzle/\(name).mdl" }

    /// SetMinMaxSize: store `mins`, `maxs` and `size`, then relink. Raven turned off rotating the
    /// box by the entity's yaw (`rotate = false; // FIXME`).
    private func setBounds(
        of entity: EntityID, _ minimum: SIMD3<Float>, _ maximum: SIMD3<Float>, in machine: inout VirtualMachine
    ) throws(VirtualMachineError.Fault) {
        guard !any(minimum .> maximum) else { throw .programError("backwards mins/maxs") }
        machine.entities[entity, try require(fields.minimum, "mins")] = minimum
        machine.entities[entity, try require(fields.maximum, "maxs")] = maximum
        machine.entities[entity, try require(fields.size, "size")] = maximum - minimum
        try link(entity, in: &machine)
    }

    /// The part of SV_LinkEdict that changes fields: the absolute bounds, a cube around a turned
    /// brush model (QUAKE2RJ), grown by 15 units sideways for items so they are easy to pick up
    /// and by one unit otherwise. A server's own link replaces this one.
    private func link(_ entity: EntityID, in machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        guard !entity.isWorld, !machine.entities.isFree(entity) else { return }
        let origin = machine.entities[entity, try require(fields.origin, "origin")]
        let mins = machine.entities[entity, try require(fields.minimum, "mins")]
        let maxs = machine.entities[entity, try require(fields.maximum, "maxs")]
        var minimum = origin + mins
        var maximum = origin + maxs
        let isBrushModel = machine.entities[entity, try require(fields.solid, "solid")] == LevelFields.solidBSP
        let angles = machine.entities[entity, try require(fields.angles, "angles")]
        if isBrushModel && angles != .zero {
            var reach: Float = 0
            for axis in 0..<3 { reach = max(reach, abs(mins[axis]), abs(maxs[axis])) }
            minimum = origin - SIMD3(repeating: reach)
            maximum = origin + SIMD3(repeating: reach)
        }
        let flags = Int(machine.entities[entity, try require(fields.flags, "flags")].truncatedToInt32)
        let growth: SIMD3<Float> = flags & LevelFields.itemFlag != 0 ? SIMD3(15, 15, 0) : SIMD3(repeating: 1)
        minimum -= growth
        maximum += growth
        machine.entities[entity, try require(fields.absoluteMinimum, "absmin")] = minimum
        machine.entities[entity, try require(fields.absoluteMaximum, "absmax")] = maximum
    }

    // MARK: Light styles and sounds

    /// PF_lightstyle converts the style with `(int)` and does not check it; an index C would
    /// write past `sv.lightstyles` with is a fault here.
    private func lightStyleNumber(_ machine: VirtualMachine) throws(VirtualMachineError.Fault) -> Int {
        let style = Int(machine.globals.argument(0, as: Float.self).truncatedToInt32)
        guard (0..<Self.maximumLightStyles).contains(style) else { throw .programError("bad light style \(style)") }
        return style
    }

    /// PF_lightstylestatic: a fixed brightness, 0 (`a`) to 25 (`z`), clamped.
    private mutating func setStaticLightStyle(in machine: inout VirtualMachine) throws(VirtualMachineError.Fault) {
        let style = try lightStyleNumber(machine)
        let value = Int(machine.globals.argument(1, as: Float.self).truncatedToInt32)
        let pattern = min(max(value, 0), Self.staticStylePatterns.count - 1)
        let reference = staticStyleStrings[pattern] ?? machine.strings.allocate(Self.staticStylePatterns[pattern])
        staticStyleStrings[pattern] = reference
        lightStyles[style] = reference
    }

    /// PF_sound's checks, which end the game when they fail. Sending the sound is the server's.
    private func checkSound(_ machine: VirtualMachine) throws(VirtualMachineError.Fault) {
        let channel = Int(machine.globals.argument(1, as: Float.self).truncatedToInt32)
        let volume = Int((machine.globals.argument(3, as: Float.self) * 255).truncatedToInt32)
        let attenuation = machine.globals.argument(4, as: Float.self)
        guard (0...255).contains(volume) else { throw .programError("SV_StartSound: volume = \(volume)") }
        guard attenuation >= 0, attenuation <= 4 else {
            throw .programError("SV_StartSound: attenuation = \(attenuation)")
        }
        guard (0...7).contains(channel) else { throw .programError("SV_StartSound: channel = \(channel)") }
    }
}
