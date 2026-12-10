// SPDX-License-Identifier: GPL-2.0-or-later
// Instruction semantics follow Raven's PR_EXEC.C: the cases of PR_ExecuteProgram that WinQuake lacks.
import HexenFoundation

extension VirtualMachine {
    /// Runs one of the instructions HeXen II added to Quake's set.
    mutating func performHexenInstruction(
        _ statement: HexenProgram.Statement, activeSwitch: inout ActiveSwitch, builtins: inout some BuiltinProvider
    ) throws(VirtualMachineError.Fault) -> Continuation {
        let (a, b) = (statement.a, statement.b)
        let opcode = statement.opcode
        switch opcode {
        case .multiplyStoreFloat, .divideStoreFloat, .addStoreFloat, .subtractStoreFloat:
            globals[b] = Self.combine(globals[b, as: Float.self], globals[a, as: Float.self], opcode)
        case .multiplyStoreVector:
            globals[b] = globals[b, as: SIMD3<Float>.self] * globals[a, as: Float.self]
        case .addStoreVector, .subtractStoreVector:
            globals[b] = Self.combine(globals[b, as: SIMD3<Float>.self], globals[a, as: SIMD3<Float>.self], opcode)
        case .multiplyStoreThroughPointerFloat, .divideStoreThroughPointerFloat, .addStoreThroughPointerFloat,
            .subtractStoreThroughPointerFloat, .multiplyStoreThroughPointerVector, .addStoreThroughPointerVector,
            .subtractStoreThroughPointerVector, .bitSetThroughPointer, .bitClearThroughPointer:
            try performStoreThroughPointer(statement, builtins: &builtins)
        case .fetchGlobalFloat, .fetchGlobalVector, .fetchGlobalString, .fetchGlobalEntity, .fetchGlobalFunction:
            try fetchGlobal(statement)
        case .cycleState, .cycleWeaponState:
            try performCycle(
                opcode == .cycleState ? .model : .weapon, first: globals[a, as: Float.self],
                last: globals[b, as: Float.self])
        case .thinkTime:
            try performThinkTime(entity: globals[a, as: EntityID.self], delay: globals[b, as: Float.self])
        case .bitSet, .bitClear:
            globals[b] = Self.combine(globals[b, as: Float.self], globals[a, as: Float.self], opcode)
        case .randomFraction, .randomUpTo, .randomBetween, .randomVector, .randomVectorUpTo, .randomVectorBetween:
            performRandom(opcode, a, b)
        default:
            return try performSwitch(statement, activeSwitch: &activeSwitch)
        }
        return .next
    }

    // MARK: Compound assignment

    /// `b = b ⊕ a` for the float compound stores and bit set and clear, in single precision. Bits
    /// are set and cleared on the values converted to `int`.
    private static func combine(_ target: Float, _ operand: Float, _ opcode: Opcode) -> Float {
        switch opcode {
        case .multiplyStoreFloat, .multiplyStoreThroughPointerFloat, .multiplyStoreThroughPointerVector:
            target * operand
        case .divideStoreFloat, .divideStoreThroughPointerFloat: target / operand
        case .addStoreFloat, .addStoreThroughPointerFloat: target + operand
        case .subtractStoreFloat, .subtractStoreThroughPointerFloat: target - operand
        case .bitSet, .bitSetThroughPointer: Float(target.truncatedToInt32 | operand.truncatedToInt32)
        default: Float(target.truncatedToInt32 & ~operand.truncatedToInt32)
        }
    }

    private static func combine(_ target: SIMD3<Float>, _ operand: SIMD3<Float>, _ opcode: Opcode) -> SIMD3<Float> {
        switch opcode {
        case .addStoreVector, .addStoreThroughPointerVector: target + operand
        default: target - operand
        }
    }

    /// `e.f ⊕= a` through the pointer in `b`. The arithmetic forms also copy the result into `c`;
    /// the vector multiply writes all three results into `c`'s first word, so the last one stays.
    private mutating func performStoreThroughPointer(
        _ statement: HexenProgram.Statement, builtins: inout some BuiltinProvider
    ) throws(VirtualMachineError.Fault) {
        let (a, b, c) = (statement.a, statement.b, statement.c)
        let opcode = statement.opcode
        let pointer = globals.words[b]
        let width = opcode.wordsStoredThroughPointer ?? 1
        let current = try entities.loadWords(through: pointer, count: width)
        let result: [UInt32]
        switch opcode {
        case .multiplyStoreThroughPointerVector:
            let vector = SIMD3<Float>.read(from: current, at: 0) * globals[a, as: Float.self]
            result = [vector.x.bitPattern, vector.y.bitPattern, vector.z.bitPattern]
            globals.words[c] = vector.z.bitPattern
        case .addStoreThroughPointerVector, .subtractStoreThroughPointerVector:
            let stored = SIMD3<Float>.read(from: current, at: 0)
            let vector = Self.combine(stored, globals[a, as: SIMD3<Float>.self], opcode)
            result = [vector.x.bitPattern, vector.y.bitPattern, vector.z.bitPattern]
            globals[c] = vector
        default:
            let value = Self.combine(Float(bitPattern: current[0]), globals[a, as: Float.self], opcode)
            result = [value.bitPattern]
            if opcode != .bitSetThroughPointer && opcode != .bitClearThroughPointer { globals[c] = value }
        }
        let target = try entities.store(result, through: pointer)
        builtins.didStore(opcode, entity: target.entity, fieldOffset: target.fieldOffset, machine: self)
    }

    // MARK: Global arrays

    /// `c = a[b]`: the word before the array holds the highest valid index, as an `int`.
    private mutating func fetchGlobal(_ statement: HexenProgram.Statement) throws(VirtualMachineError.Fault) {
        let index = Int(globals[statement.b, as: Float.self].truncatedToInt32)
        let highestIndex = Int(Int32(bitPattern: globals.words[statement.a - 1]))
        guard index >= 0, index <= highestIndex else { throw .arrayIndexOutOfBounds(index) }
        let width = statement.opcode == .fetchGlobalVector ? 3 : 1
        let element = statement.a + index * width
        guard element + width <= globals.words.count else { throw .arrayIndexOutOfBounds(index) }
        globals.words.replaceSubrange(
            statement.c..<statement.c + width, with: globals.words[element..<element + width])
    }

    // MARK: Random numbers

    /// The `random` instructions, into the return slot. Each number is `rand() * (1.0 / RAND_MAX)` in
    /// double precision, scaled or shifted, then rounded once to float.
    private mutating func performRandom(_ opcode: Opcode, _ a: Int, _ b: Int) {
        let operands = globals
        switch opcode {
        case .randomFraction: globals.setReturnValue(Float(nextFraction()))
        case .randomUpTo: globals.setReturnValue(Float(nextFraction() * Double(operands[a, as: Float.self])))
        case .randomBetween:
            globals.setReturnValue(randomBetween(operands[a, as: Float.self], operands[b, as: Float.self]))
        case .randomVector:
            var vector = SIMD3<Float>()
            for axis in 0..<3 { vector[axis] = Float(nextFraction()) }
            globals.setReturnValue(vector)
        case .randomVectorUpTo:
            let limit = operands[a, as: SIMD3<Float>.self]
            var vector = SIMD3<Float>()
            for axis in 0..<3 { vector[axis] = Float(nextFraction() * Double(limit[axis])) }
            globals.setReturnValue(vector)
        default:
            let (first, second) = (operands[a, as: SIMD3<Float>.self], operands[b, as: SIMD3<Float>.self])
            var vector = SIMD3<Float>()
            for axis in 0..<3 { vector[axis] = randomBetween(first[axis], second[axis]) }
            globals.setReturnValue(vector)
        }
    }

    /// `rand() * (1.0 / RAND_MAX)`: a multiply by the reciprocal, as C writes it, not a division.
    mutating func nextFraction() -> Double {
        Double(random.next()) * (1.0 / Double(HexenRandomGenerator.maximum))
    }

    /// `low + fraction * (high - low)` with the operands ordered; the difference is a float.
    private mutating func randomBetween(_ first: Float, _ second: Float) -> Float {
        let (low, high) = first < second ? (first, second) : (second, first)
        return Float(Double(low) + nextFraction() * Double(high - low))
    }

    // MARK: Switch

    /// `switchFloat` remembers its value and jumps to the case tests; `caseEqual` and `caseRange`
    /// jump into a case's body when it matches. Raven never finished the other kinds of switch.
    private func performSwitch(
        _ statement: HexenProgram.Statement, activeSwitch: inout ActiveSwitch
    ) throws(VirtualMachineError.Fault) -> Continuation {
        let (a, b, c) = (statement.a, statement.b, statement.c)
        switch statement.opcode {
        case .switchFloat:
            activeSwitch = globals[a, as: Float.self]
            return .jump(to: b)
        case .caseEqual:
            guard let value = activeSwitch else { throw .caseWithoutSwitch }
            return value == globals[a, as: Float.self] ? .jump(to: b) : .next
        case .caseRange:
            guard let value = activeSwitch else { throw .caseWithoutSwitch }
            let isInRange = value >= globals[a, as: Float.self] && value <= globals[b, as: Float.self]
            return isInRange ? .jump(to: c) : .next
        default:
            throw .unsupportedSwitch(statement.opcode)
        }
    }
}
