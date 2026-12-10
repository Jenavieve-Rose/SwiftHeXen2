// SPDX-License-Identifier: GPL-2.0-or-later
import HexenVM

extension OpcodeScenario {
    /// For each field type: take the address of entity 1's field, store through it, load it back.
    static let fieldScenarios: [OpcodeScenario] = {
        let cases: [(HexenCType, Opcode, Opcode, [UInt32])] = [
            (.float, .storeThroughPointerFloat, .loadFloat, float(9)),
            (.vector, .storeThroughPointerVector, .loadVector, vector(4, 5, 6)),
            (.string, .storeThroughPointerString, .loadString, [1]),
            (.entity, .storeThroughPointerEntity, .loadEntity, [1]),
            (.field, .storeThroughPointerField, .loadField, [1]),
            (.function, .storeThroughPointerFunction, .loadFunction, [1]),
        ]
        return cases.map { type, store, load, value in
            var builder = ProgramBuilder()
            builder.field("padding", .float)
            let field = builder.field("value", type)
            let entity = builder.global(nil, .entity, initial: [1])
            let source = builder.global(nil, type, initial: value)
            let pointer = builder.global(nil, .pointer)
            let result = builder.global(nil, type)
            let entry = builder.function("main") { _ in
                [
                    (.address, entity, field, pointer), (store, source, pointer, 0), (load, entity, field, result),
                    (.done, 0, 0, 0),
                ]
            }
            return OpcodeScenario(
                name: "\(store) then \(load)", builder: builder, entry: entry, result: result, expected: value)
        }
    }()

    static let controlScenarios: [OpcodeScenario] = [loop, factorial, state]

    /// Sums 1 through 5 with `if` and `goto`; `return` gives the sum back.
    static var loop: OpcodeScenario {
        var builder = ProgramBuilder()
        let (zero, one, five) = (builder.constant(0), builder.constant(1), builder.constant(5))
        let result = builder.global(nil, .float)
        let sum = builder.function("sum", extraLocals: 3) { local in
            let (index, total, test) = (local, local + 1, local + 2)
            return [
                (.storeFloat, zero, total, 0), (.storeFloat, one, index, 0),
                (.greater, index, five, test), (.jumpIfTrue, test, 4, 0),
                (.addFloats, total, index, total), (.addFloats, index, one, index), (.jump, -4, 0, 0),
                (.return, total, 0, 0),
            ]
        }
        let reference = builder.reference(toFunction: sum)
        let entry = builder.function("main") { _ in
            [ProgramBuilder.call(0, reference), (.storeFloat, HexenProgram.returnOffset, result, 0), (.done, 0, 0, 0)]
        }
        return OpcodeScenario(
            name: "loop with if and goto", builder: builder, entry: entry, result: result, expected: float(15))
    }

    /// 5! by recursion: `n` must be restored after each nested call for the product to be right.
    static var factorial: OpcodeScenario {
        var builder = ProgramBuilder()
        let (one, five) = (builder.constant(1), builder.constant(5))
        let result = builder.global(nil, .float)
        let reference = builder.reference(toFunction: builder.nextFunctionIndex)
        let parameter = HexenProgram.firstParameterOffset
        builder.function("factorial", parameters: [1], extraLocals: 2) { local in
            let (n, test, product) = (local, local + 1, local + 2)
            return [
                (.lessOrEqual, n, one, test), (.jumpIfFalse, test, 2, 0), (.return, one, 0, 0),
                (.subtractFloats, n, one, product), (.storeFloat, product, parameter, 0),
                ProgramBuilder.call(1, reference),
                (.multiplyFloats, n, HexenProgram.returnOffset, product), (.return, product, 0, 0),
            ]
        }
        let entry = builder.function("main") { _ in
            [
                (.storeFloat, five, parameter, 0), ProgramBuilder.call(1, reference),
                (.storeFloat, HexenProgram.returnOffset, result, 0), (.done, 0, 0, 0),
            ]
        }
        return OpcodeScenario(
            name: "recursive factorial", builder: builder, entry: entry, result: result, expected: float(120))
    }

    /// `state 7, think` on `self`: frame 7, think set, next think one HeXen frame (0.05 s) ahead.
    static var state: OpcodeScenario {
        var builder = ProgramBuilder()
        let frame = builder.field("frame", .float)
        let nextThink = builder.field("nextthink", .float)
        let think = builder.field("think", .function)
        builder.global("self", .entity, initial: [1])
        builder.global("time", .float, initial: float(5))
        let entity = builder.global(nil, .entity, initial: [1])
        let seven = builder.constant(7)
        let mainIndex = builder.nextFunctionIndex
        let thinkFunction = builder.reference(toFunction: mainIndex)
        let result = builder.global(nil, .vector)
        let entry = builder.function("main") { _ in
            [
                (.state, seven, thinkFunction, 0), (.loadFloat, entity, nextThink, result),
                (.loadFloat, entity, frame, result + 1), (.loadFunction, entity, think, result + 2), (.done, 0, 0, 0),
            ]
        }
        return OpcodeScenario(
            name: "state", builder: builder, entry: entry, result: result,
            expected: [Float(Double(5) + 0.05).bitPattern, Float(7).bitPattern, UInt32(mainIndex)])
    }

    /// `call0` through `call8`: the callee adds its parameters, so each must have been copied in.
    static let callScenarios: [OpcodeScenario] =
        (0...8).map { count in
            var builder = ProgramBuilder()
            let values = (0..<count).map { builder.constant(Float($0 + 1)) }
            let zero = builder.constant(0)
            let result = builder.global(nil, .float)
            let sum = builder.function("sum\(count)", parameters: Array(repeating: 1, count: count), extraLocals: 1) {
                local in
                let total = local + count
                return [(.storeFloat, zero, total, 0)] + (0..<count).map { (.addFloats, total, local + $0, total) }
                    + [(.return, total, 0, 0)]
            }
            let reference = builder.reference(toFunction: sum)
            let call = ProgramBuilder.call(count, reference)
            let entry = builder.function("main") { _ in
                values.enumerated().map {
                    (.storeFloat, $0.element, HexenProgram.firstParameterOffset + 3 * $0.offset, 0)
                }
                    + [
                        call, (.storeFloat, HexenProgram.returnOffset, result, 0),
                        (.done, 0, 0, 0),
                    ]
            }
            return OpcodeScenario(
                name: "\(call.opcode) copies \(count) parameters", builder: builder, entry: entry, result: result,
                expected: float(Float(count * (count + 1) / 2)))
        } + [vectorParameter, operandParameters]

    /// A three-word parameter followed by a one-word one.
    static var vectorParameter: OpcodeScenario {
        var builder = ProgramBuilder()
        let vectorValue = builder.constant(SIMD3<Float>(1, 2, 3))
        let scale = builder.constant(10)
        let result = builder.global(nil, .vector)
        let scaled = builder.function("scale", parameters: [3, 1], extraLocals: 3) { local in
            [(.multiplyVectorByFloat, local, local + 3, local + 4), (.return, local + 4, 0, 0)]
        }
        let reference = builder.reference(toFunction: scaled)
        let entry = builder.function("main") { _ in
            [
                (.storeVector, vectorValue, HexenProgram.firstParameterOffset, 0),
                (.storeFloat, scale, HexenProgram.firstParameterOffset + 3, 0), ProgramBuilder.call(2, reference),
                (.storeVector, HexenProgram.returnOffset, result, 0), (.done, 0, 0, 0),
            ]
        }
        return OpcodeScenario(
            name: "vector parameter", builder: builder, entry: entry, result: result, expected: vector(10, 20, 30))
    }

    /// HeXen's calls copy operand b into the first parameter and c into the second before
    /// entering the callee, so HexenC passes its first two arguments without a store.
    static var operandParameters: OpcodeScenario {
        var builder = ProgramBuilder()
        let vectorValue = builder.constant(SIMD3<Float>(1, 2, 3))
        let scale = builder.constant(10)
        let result = builder.global(nil, .vector)
        let scaled = builder.function("scale", parameters: [3, 1], extraLocals: 3) { local in
            [(.multiplyVectorByFloat, local, local + 3, local + 4), (.return, local + 4, 0, 0)]
        }
        let reference = builder.reference(toFunction: scaled)
        let entry = builder.function("main") { _ in
            [
                (.call2, reference, vectorValue, scale), (.storeVector, HexenProgram.returnOffset, result, 0),
                (.done, 0, 0, 0),
            ]
        }
        return OpcodeScenario(
            name: "call2 copies operands b and c", builder: builder, entry: entry, result: result,
            expected: vector(10, 20, 30))
    }
}
