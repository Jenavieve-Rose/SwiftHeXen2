// SPDX-License-Identifier: GPL-2.0-or-later
// Expected values follow Raven's PR_EXEC.C: the cases of PR_ExecuteProgram that WinQuake lacks.
import HexenFoundation
import HexenVM

extension OpcodeScenario {
    static let hexenScenarios: [OpcodeScenario] =
        compoundScenarios + pointerScenarios + fetchScenarios + animationScenarios + randomScenarios
        + switchScenarios

    /// `b ⊕= a` on globals, and bit set and clear.
    static let compoundScenarios: [OpcodeScenario] = {
        func store(_ opcode: Opcode, _ target: [UInt32], _ operand: [UInt32], _ expected: [UInt32]) -> OpcodeScenario {
            var builder = ProgramBuilder()
            let value = builder.global(nil, operand.count == 3 ? .vector : .float, initial: operand)
            let result = builder.global(nil, target.count == 3 ? .vector : .float, initial: target)
            let entry = builder.function("main") { _ in [(opcode, value, result, 0), (.done, 0, 0, 0)] }
            return OpcodeScenario(name: "\(opcode)", builder: builder, entry: entry, result: result, expected: expected)
        }
        let (six, four) = (float(6), float(4))
        let (a, b) = (vector(1, 2, 3), vector(4, 5, 6))
        return [
            store(.multiplyStoreFloat, six, four, float(24)), store(.divideStoreFloat, six, four, float(1.5)),
            store(.addStoreFloat, six, four, float(10)), store(.subtractStoreFloat, six, four, float(2)),
            store(.multiplyStoreVector, a, float(2), vector(2, 4, 6)), store(.addStoreVector, a, b, vector(5, 7, 9)),
            store(.subtractStoreVector, a, b, vector(-3, -3, -3)),
            store(.bitSet, float(5), float(2), float(7)), store(.bitClear, float(7), float(2), float(5)),
        ]
    }()

    /// `e.f ⊕= a` through a pointer. The result holds the field, then the three words of `c`:
    /// the arithmetic forms copy their result there, the bit forms leave it alone.
    static let pointerScenarios: [OpcodeScenario] = {
        func store(
            _ opcode: Opcode, _ initial: [UInt32], _ operand: [UInt32], field expected: [UInt32], c: [UInt32]
        ) -> OpcodeScenario {
            var builder = ProgramBuilder()
            let type: HexenCType = initial.count == 3 ? .vector : .float
            let field = builder.field("value", type)
            let entity = builder.global(nil, .entity, initial: [1])
            let start = builder.global(nil, type, initial: initial)
            let value = builder.global(nil, operand.count == 3 ? .vector : .float, initial: operand)
            let pointer = builder.global(nil, .pointer)
            let output = builder.global(nil, .vector)
            let result = builder.global(nil, type)
            builder.global(nil, .vector)
            let initialStore: Opcode = type == .vector ? .storeThroughPointerVector : .storeThroughPointerFloat
            let load: Opcode = type == .vector ? .loadVector : .loadFloat
            let entry = builder.function("main") { _ in
                [
                    (.address, entity, field, pointer), (initialStore, start, pointer, 0),
                    (opcode, value, pointer, output), (load, entity, field, result),
                    (.storeVector, output, result + expected.count, 0), (.done, 0, 0, 0),
                ]
            }
            return OpcodeScenario(
                name: "\(opcode)", builder: builder, entry: entry, result: result, expected: expected + c)
        }
        let (six, four) = (float(6), float(4))
        let (a, b) = (vector(1, 2, 3), vector(4, 5, 6))
        func copied(_ value: Float) -> [UInt32] { float(value) + [0, 0] }
        return [
            store(.multiplyStoreThroughPointerFloat, six, four, field: float(24), c: copied(24)),
            store(.divideStoreThroughPointerFloat, six, four, field: float(1.5), c: copied(1.5)),
            store(.addStoreThroughPointerFloat, six, four, field: float(10), c: copied(10)),
            store(.subtractStoreThroughPointerFloat, six, four, field: float(2), c: copied(2)),
            // Raven writes all three products to c's first word, so only the last survives.
            store(.multiplyStoreThroughPointerVector, a, float(2), field: vector(2, 4, 6), c: copied(6)),
            store(.addStoreThroughPointerVector, a, b, field: vector(5, 7, 9), c: vector(5, 7, 9)),
            store(.subtractStoreThroughPointerVector, a, b, field: vector(-3, -3, -3), c: vector(-3, -3, -3)),
            store(.bitSetThroughPointer, float(5), float(2), field: float(7), c: [0, 0, 0]),
            store(.bitClearThroughPointer, float(7), float(2), field: float(5), c: [0, 0, 0]),
        ]
    }()

    /// `c = a[b]`, where the word before the array holds its highest index as an `int`.
    static let fetchScenarios: [OpcodeScenario] = {
        func fetch(_ opcode: Opcode, _ type: HexenCType, _ elements: [[UInt32]], index: Int) -> OpcodeScenario {
            var builder = ProgramBuilder()
            builder.global(nil, .float, initial: [UInt32(elements.count - 1)])
            let array = builder.global(nil, type, initial: elements[0])
            for element in elements.dropFirst() { builder.global(nil, type, initial: element) }
            let position = builder.constant(Float(index))
            let result = builder.global(nil, type)
            let entry = builder.function("main") { _ in [(opcode, array, position, result), (.done, 0, 0, 0)] }
            return OpcodeScenario(
                name: "\(opcode)", builder: builder, entry: entry, result: result, expected: elements[index])
        }
        return [
            fetch(.fetchGlobalFloat, .float, [float(10), float(20), float(30)], index: 2),
            fetch(.fetchGlobalVector, .vector, [vector(1, 2, 3), vector(4, 5, 6)], index: 1),
            fetch(.fetchGlobalString, .string, [[1], [2]], index: 1),
            fetch(.fetchGlobalEntity, .entity, [[1], [2]], index: 0),
            fetch(.fetchGlobalFunction, .function, [[1], [2], [3]], index: 1),
        ]
    }()
}
