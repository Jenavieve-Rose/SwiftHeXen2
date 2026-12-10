// SPDX-License-Identifier: GPL-2.0-or-later
// Expected values follow Raven's PR_EXEC.C (OP_CSTATE, OP_CWSTATE, OP_THINKTIME, OP_RAND*, OP_SWITCH_F,
// OP_CASE and OP_CASERANGE).
import HexenFoundation
import HexenVM

extension OpcodeScenario {
    /// `cycleState` and `cycleWeaponState` over frames 3 to 6 on `self` at time 5, and `thinktime`.
    /// The result holds the stepped frame, `cycle_wrapped`, `nextthink` and `think`.
    static let animationScenarios: [OpcodeScenario] = {
        func cycle(_ opcode: Opcode, from frame: Float, frame expected: Float, wrapped: Bool) -> OpcodeScenario {
            var builder = ProgramBuilder()
            let frameField = builder.field(opcode == .cycleState ? "frame" : "weaponframe", .float)
            let nextThink = builder.field("nextthink", .float)
            let think = builder.field("think", .function)
            builder.global("self", .entity, initial: [1])
            builder.global("time", .float, initial: float(5))
            let wrappedGlobal = builder.global("cycle_wrapped", .float, initial: float(1))
            let (entity, start, first, last) = (
                builder.global(nil, .entity, initial: [1]), builder.constant(frame), builder.constant(3),
                builder.constant(6)
            )
            let result = builder.global(nil, .vector)
            builder.global(nil, .float)
            let mainIndex = builder.nextFunctionIndex
            let pointer = builder.global(nil, .pointer)
            let entry = builder.function("main") { _ in
                [
                    (.address, entity, frameField, pointer), (.storeThroughPointerFloat, start, pointer, 0),
                    (opcode, first, last, 0), (.loadFloat, entity, frameField, result),
                    (.storeFloat, wrappedGlobal, result + 1, 0), (.loadFloat, entity, nextThink, result + 2),
                    (.loadFunction, entity, think, result + 3), (.done, 0, 0, 0),
                ]
            }
            return OpcodeScenario(
                name: "\(opcode) from frame \(frame)", builder: builder, entry: entry, result: result,
                expected: float(expected) + float(wrapped ? 1 : 0) + [Float(Double(5) + 0.05).bitPattern]
                    + [UInt32(mainIndex)])
        }
        return [
            cycle(.cycleState, from: 4, frame: 5, wrapped: false),
            cycle(.cycleState, from: 6, frame: 3, wrapped: true),
            cycle(.cycleWeaponState, from: 0, frame: 3, wrapped: false),
            thinkTime,
        ]
    }()

    /// `thinktime entity : 2.5` at time 5.
    static var thinkTime: OpcodeScenario {
        var builder = ProgramBuilder()
        let nextThink = builder.field("nextthink", .float)
        builder.global("time", .float, initial: float(5))
        let entity = builder.global(nil, .entity, initial: [1])
        let delay = builder.constant(2.5)
        let result = builder.global(nil, .float)
        let entry = builder.function("main") { _ in
            [(.thinkTime, entity, delay, 0), (.loadFloat, entity, nextThink, result), (.done, 0, 0, 0)]
        }
        return OpcodeScenario(name: "thinkTime", builder: builder, entry: entry, result: result, expected: float(7.5))
    }

    /// The random instructions from a fresh generator, into the return slot and copied out.
    static let randomScenarios: [OpcodeScenario] = {
        var draws = HexenRandomGenerator()
        let fractions = (0..<3).map { _ in Double(draws.next()) * (1.0 / Double(HexenRandomGenerator.maximum)) }
        func random(_ opcode: Opcode, _ a: [UInt32], _ b: [UInt32], expected: [Float]) -> OpcodeScenario {
            var builder = ProgramBuilder()
            let first = builder.global(nil, .vector, initial: a)
            let second = builder.global(nil, .vector, initial: b)
            let result = builder.global(nil, .vector)
            let entry = builder.function("main") { _ in
                [(opcode, first, second, 0), (.storeVector, HexenProgram.returnOffset, result, 0), (.done, 0, 0, 0)]
            }
            return OpcodeScenario(
                name: "\(opcode)", builder: builder, entry: entry, result: result,
                expected: Array(expected.map(\.bitPattern).prefix(3)))
        }
        func between(_ low: Float, _ high: Float, _ fraction: Double) -> Float {
            Float(Double(low) + fraction * Double(high - low))
        }
        let (f0, f1, f2) = (fractions[0], fractions[1], fractions[2])
        return [
            random(.randomFraction, [], [], expected: [Float(f0)]),
            random(.randomUpTo, float(10), [], expected: [Float(f0 * 10)]),
            // The operands are put in order first: 8 and 2 draw between 2 and 8.
            random(.randomBetween, float(8), float(2), expected: [between(2, 8, f0)]),
            random(.randomVector, [], [], expected: [Float(f0), Float(f1), Float(f2)]),
            random(
                .randomVectorUpTo, vector(10, 20, 30), [],
                expected: [Float(f0 * 10), Float(f1 * 20), Float(f2 * 30)]),
            random(
                .randomVectorBetween, vector(8, 0, 5), vector(2, 4, 5),
                expected: [between(2, 8, f0), between(0, 4, f1), between(5, 5, f2)]),
        ]
    }()

    /// `switch (value) { case 1: 10; case 2 .. 4: 20; default: 30 }` as HexenC compiles it: the
    /// case tests come after the bodies.
    static let switchScenarios: [OpcodeScenario] = [(1, 10), (3, 20), (9, 30)].map { value, expected in
        var builder = ProgramBuilder()
        let tested = builder.constant(Float(value))
        let (one, two, four) = (builder.constant(1), builder.constant(2), builder.constant(4))
        let (ten, twenty, thirty) = (builder.constant(10), builder.constant(20), builder.constant(30))
        let result = builder.global(nil, .float)
        let entry = builder.function("main") { _ in
            [
                (.switchFloat, tested, 5, 0), (.storeFloat, ten, result, 0), (.done, 0, 0, 0),
                (.storeFloat, twenty, result, 0), (.done, 0, 0, 0), (.caseEqual, one, -4, 0),
                (.caseRange, two, four, -3), (.storeFloat, thirty, result, 0), (.done, 0, 0, 0),
            ]
        }
        return OpcodeScenario(
            name: "switch on \(value)", builder: builder, entry: entry, result: result,
            expected: float(Float(expected)))
    }
}
