// SPDX-License-Identifier: GPL-2.0-or-later
// Layout follows Raven's PR_COMP.H (dprograms_t, dfunction_t, ddef_t) and PR_EDICT.C (PR_LoadProgs).

/// A compiled HexenC program, `progs.dat`: the game logic for monsters, weapons and triggers.
///
/// Decoding (`HexenProgram+Decoding.swift`) validates every operand, jump target and definition,
/// so the interpreter only has to check values that change while the program runs.
public struct HexenProgram: Sendable {
    public static let version = 6

    /// The system-variable layouts the engine accepts, named by the CRC of the `progdefs.h` each
    /// program was compiled against. The two differ only in their globals: the mission pack's has
    /// `cl_playerclass`, the original game's has four `modelindex_*` class globals instead.
    public enum SystemLayout: Int, CaseIterable, Sendable {
        /// The original game's `progs.dat` and `progs2.dat` (v1.11).
        case originalGame = 38488
        /// The mission pack's `progs.dat` (v1.12, Raven's released `progdefs.h`).
        case missionPack = 26905
    }
    /// Globals 0 through 27 hold the return value and the eight three-word parameters.
    public static let reservedGlobalCount = 28
    public static let returnOffset = 1
    public static let firstParameterOffset = 4
    public static let maximumParameterCount = 8

    /// One instruction. Operands that name globals are unsigned word offsets; jump operands are
    /// already the absolute index of the statement to run next.
    public struct Statement: Equatable, Sendable {
        public let opcode: Opcode
        public let a: Int
        public let b: Int
        public let c: Int
    }

    /// A named global or entity field.
    public struct Definition: Equatable, Sendable {
        public let name: String
        public let type: HexenCType
        /// The word offset among the globals, or within each entity.
        public let offset: Int
        /// Saved games include globals marked this way.
        public let isSaved: Bool
    }

    public struct Function: Equatable, Sendable {
        public enum Body: Equatable, Sendable {
            /// Implemented by the engine; the number selects the builtin slot.
            case builtin(number: Int)
            case bytecode(firstStatement: Int)
        }

        public let name: String
        public let sourceFile: String
        public let body: Body
        /// The globals holding this function's parameters and locals, saved across calls.
        public let locals: Range<Int>
        /// Width in words, 1 or 3, of each declared parameter.
        public let parameterWidths: [Int]
    }

    public let layout: SystemLayout
    /// The header CRC stored in the file, the raw value of `layout`.
    public var crc: Int { layout.rawValue }
    public let statements: [Statement]
    public let globalDefinitions: [Definition]
    public let fieldDefinitions: [Definition]
    public let functions: [Function]
    /// The string pool. Offset 0 is the empty string.
    public let stringPool: [UInt8]
    /// Global values when the program loads.
    public let initialGlobals: [UInt32]
    public let wordsPerEntity: Int

    let globalsByName: [String: Definition]
    let fieldsByName: [String: Definition]
    let functionsByName: [String: Int]

    // MARK: Lookup

    /// WinQuake searches definitions in order, so the first of two equal names wins.
    public func globalDefinition(named name: String) -> Definition? { globalsByName[name] }
    public func fieldDefinition(named name: String) -> FieldDefinition? { fieldsByName[name] }

    public func function(named name: String) -> FunctionReference? {
        functionsByName[name].map(FunctionReference.init(index:))
    }

    public func function(_ reference: FunctionReference) -> Function? {
        functions.indices.contains(reference.index) ? functions[reference.index] : nil
    }

    /// Resolves a global by name, checking that its declared type matches `Value`.
    public func global<Value: ProgramValue>(
        _ name: String, as type: Value.Type = Value.self
    ) throws(VirtualMachineError.Fault) -> GlobalVariable<Value> {
        GlobalVariable(offset: try Self.offset(of: globalsByName[name], named: name, as: type))
    }

    /// Resolves an entity field by name, checking that its declared type matches `Value`.
    public func field<Value: ProgramValue>(
        _ name: String, as type: Value.Type = Value.self
    ) throws(VirtualMachineError.Fault) -> EntityField<Value> {
        EntityField(offset: try Self.offset(of: fieldsByName[name], named: name, as: type))
    }

    private static func offset<Value: ProgramValue>(
        of definition: Definition?, named name: String, as type: Value.Type
    ) throws(VirtualMachineError.Fault) -> Int {
        guard let definition else { throw .missingDefinition(name) }
        guard Value.canRepresent(definition.type) else { throw .wrongType(name: name, found: definition.type) }
        return definition.offset
    }
}

/// An entity field's definition: its name, type and word offset within every entity.
public typealias FieldDefinition = HexenProgram.Definition
/// A global variable's definition.
public typealias GlobalDefinition = HexenProgram.Definition
