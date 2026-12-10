// SPDX-License-Identifier: GPL-2.0-or-later
// Instruction semantics follow Raven's PR_EXEC.C (the switch in PR_ExecuteProgram).

extension VirtualMachine {
    /// What the interpreter does after one statement.
    enum Continuation {
        case next
        case jump(to: Int)
        case call(function: Int)
        case `return`
    }

    /// The value a `switchFloat` instruction is testing. C keeps it in locals of
    /// `PR_ExecuteProgram`, so it lives for one `execute` call: HexenC functions that call each
    /// other share it, and a builtin that runs HexenC again starts without one.
    typealias ActiveSwitch = Float?

    private static let truth: Float = 1
    private static let falsehood: Float = 0
}

extension VirtualMachine {
    mutating func perform(
        _ statement: HexenProgram.Statement, activeSwitch: inout ActiveSwitch, builtins: inout some BuiltinProvider
    ) throws(VirtualMachineError.Fault) -> Continuation {
        let (a, b, c) = (statement.a, statement.b, statement.c)
        switch statement.opcode {
        case .done, .return:
            globals.words.replaceSubrange(
                HexenProgram.returnOffset..<HexenProgram.returnOffset + 3, with: globals.words[a..<a + 3])
            return .return
        case .multiplyFloats, .divideFloats, .addFloats, .subtractFloats, .dotProduct,
            .multiplyFloatByVector, .multiplyVectorByFloat, .addVectors, .subtractVectors:
            performArithmetic(statement.opcode, a, b, c)
        case .equalFloats, .equalVectors, .equalStrings, .equalEntities, .equalFunctions,
            .notEqualFloats, .notEqualVectors, .notEqualStrings, .notEqualEntities, .notEqualFunctions,
            .lessOrEqual, .greaterOrEqual, .less, .greater, .and, .or, .bitwiseAnd, .bitwiseOr:
            try performComparison(statement.opcode, a, b, c)
        case .notFloat, .notVector, .notString, .notEntity, .notFunction:
            try performNot(statement.opcode, a, c)
        case .loadFloat, .loadVector, .loadString, .loadEntity, .loadField, .loadFunction, .address:
            try performLoad(statement.opcode, a, b, c)
        case .storeFloat, .storeVector, .storeString, .storeEntity, .storeField, .storeFunction:
            let width = statement.opcode == .storeVector ? 3 : 1
            globals.words.replaceSubrange(b..<b + width, with: globals.words[a..<a + width])
        case .storeThroughPointerFloat, .storeThroughPointerVector, .storeThroughPointerString,
            .storeThroughPointerEntity, .storeThroughPointerField, .storeThroughPointerFunction:
            try performStoreThroughPointer(statement.opcode, a, b, builtins: &builtins)
        case .jumpIfTrue, .jumpIfFalse:
            // The test is on the raw word, so a float -0.0 counts as true, as in C.
            let isTrue = globals.words[a] != 0
            return isTrue == (statement.opcode == .jumpIfTrue) ? .jump(to: b) : .next
        case .jump:
            return .jump(to: a)
        case .call0, .call1, .call2, .call3, .call4, .call5, .call6, .call7, .call8:
            return try performCall(statement, builtins: &builtins)
        case .state:
            try performState(frame: globals[a, as: Float.self], think: globals[b, as: FunctionReference.self])
        default:
            return try performHexenInstruction(statement, activeSwitch: &activeSwitch, builtins: &builtins)
        }
        return .next
    }

    /// STOREP_*: writes through an entity field pointer, then tells the provider (trace tools record
    /// the write).
    private mutating func performStoreThroughPointer(
        _ opcode: Opcode, _ a: Int, _ b: Int, builtins: inout some BuiltinProvider
    ) throws(VirtualMachineError.Fault) {
        let width = opcode == .storeThroughPointerVector ? 3 : 1
        let target = try entities.store(globals.words[a..<a + width], through: globals.words[b])
        builtins.didStore(opcode, entity: target.entity, fieldOffset: target.fieldOffset, machine: self)
    }

    private mutating func performArithmetic(_ opcode: Opcode, _ a: Int, _ b: Int, _ c: Int) {
        let operands = globals
        func float(_ offset: Int) -> Float { operands[offset, as: Float.self] }
        func vector(_ offset: Int) -> SIMD3<Float> { operands[offset, as: SIMD3<Float>.self] }
        switch opcode {
        case .multiplyFloats: globals[c] = float(a) * float(b)
        case .divideFloats: globals[c] = float(a) / float(b)
        case .addFloats: globals[c] = float(a) + float(b)
        case .subtractFloats: globals[c] = float(a) - float(b)
        case .dotProduct:
            let (left, right) = (vector(a), vector(b))
            // Summed left to right, as the C expression is, so rounding matches.
            globals[c] = left.x * right.x + left.y * right.y + left.z * right.z
        case .multiplyFloatByVector: globals[c] = float(a) * vector(b)
        case .multiplyVectorByFloat: globals[c] = vector(a) * float(b)
        case .addVectors: globals[c] = vector(a) + vector(b)
        default: globals[c] = vector(a) - vector(b)
        }
    }

    private mutating func performComparison(
        _ opcode: Opcode, _ a: Int, _ b: Int, _ c: Int
    ) throws(VirtualMachineError.Fault) {
        let operands = globals
        func float(_ offset: Int) -> Float { operands[offset, as: Float.self] }
        func vector(_ offset: Int) -> SIMD3<Float> { operands[offset, as: SIMD3<Float>.self] }
        let result: Float
        switch opcode {
        case .equalFloats: result = Self.boolean(float(a) == float(b))
        case .notEqualFloats: result = Self.boolean(float(a) != float(b))
        case .equalVectors: result = Self.boolean(vector(a) == vector(b))
        case .notEqualVectors: result = Self.boolean(vector(a) != vector(b))
        case .equalStrings:
            result = Self.boolean(try strings.compare(globals[a], globals[b]) == 0)
        case .notEqualStrings:
            // C stores `strcmp`'s value itself, not just whether it is nonzero.
            result = Float(try strings.compare(globals[a], globals[b]))
        case .equalEntities, .equalFunctions: result = Self.boolean(globals.words[a] == globals.words[b])
        case .notEqualEntities, .notEqualFunctions: result = Self.boolean(globals.words[a] != globals.words[b])
        case .lessOrEqual: result = Self.boolean(float(a) <= float(b))
        case .greaterOrEqual: result = Self.boolean(float(a) >= float(b))
        case .less: result = Self.boolean(float(a) < float(b))
        case .greater: result = Self.boolean(float(a) > float(b))
        case .and: result = Self.boolean(float(a) != 0 && float(b) != 0)
        case .or: result = Self.boolean(float(a) != 0 || float(b) != 0)
        case .bitwiseAnd: result = Float(float(a).truncatedToInt32 & float(b).truncatedToInt32)
        default: result = Float(float(a).truncatedToInt32 | float(b).truncatedToInt32)
        }
        globals[c] = result
    }

    private mutating func performNot(_ opcode: Opcode, _ a: Int, _ c: Int) throws(VirtualMachineError.Fault) {
        let isFalse: Bool
        switch opcode {
        case .notFloat: isFalse = globals[a, as: Float.self] == 0
        case .notVector: isFalse = globals[a, as: SIMD3<Float>.self] == .zero
        case .notString: isFalse = try strings.isEmpty(globals[a])
        case .notEntity: isFalse = globals[a, as: EntityID.self].isWorld
        default: isFalse = globals[a, as: FunctionReference.self].isNone
        }
        globals[c] = Self.boolean(isFalse)
    }

    private mutating func performLoad(_ opcode: Opcode, _ a: Int, _ b: Int, _ c: Int) throws(VirtualMachineError.Fault)
    {
        let entity = globals[a, as: EntityID.self]
        let fieldOffset = globals[b, as: FieldReference.self].offset
        if opcode == .address {
            if entity.isWorld && isLevelActive { throw .assignmentToWorld }
            globals.words[c] = try entities.pointer(to: entity, fieldOffset: fieldOffset)
            return
        }
        let width = opcode == .loadVector ? 3 : 1
        let loaded = try entities.loadWords(of: entity, fieldOffset: fieldOffset, count: width)
        globals.words.replaceSubrange(c..<c + width, with: loaded)
    }

    /// A `call`. HeXen II's compiler passes the first two arguments in operands `b` and `c`; they
    /// are copied into the parameter slots, `c` first, before anything else happens.
    private mutating func performCall(
        _ statement: HexenProgram.Statement, builtins: inout some BuiltinProvider
    ) throws(VirtualMachineError.Fault) -> Continuation {
        let argumentCount = statement.opcode.argumentCount ?? 0
        if argumentCount >= 2 { copyArgument(from: statement.c, toParameter: 1) }
        if argumentCount >= 1 { copyArgument(from: statement.b, toParameter: 0) }
        let callee = globals[statement.a, as: FunctionReference.self]
        guard !callee.isNone else { throw .nullFunctionCall }
        guard let function = program.function(callee) else { throw .invalidFunction(callee.index) }
        switch function.body {
        case .builtin(let number):
            try callBuiltin(number: number, argumentCount: argumentCount, builtins: &builtins)
            return .next
        case .bytecode:
            return .call(function: callee.index)
        }
    }

    private mutating func copyArgument(from offset: Int, toParameter parameter: Int) {
        let destination = GlobalMemory.parameterOffset(parameter)
        globals.words.replaceSubrange(destination..<destination + 3, with: globals.words[offset..<offset + 3])
    }

    static func boolean(_ value: Bool) -> Float { value ? truth : falsehood }
}
