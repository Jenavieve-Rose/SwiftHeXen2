// SPDX-License-Identifier: GPL-2.0-or-later
// Opcode numbering follows Raven's PR_COMP.H; semantics follow PR_EXEC.C (PR_ExecuteProgram).

/// One HexenC instruction. The raw value is the opcode number stored in `progs.dat`.
///
/// HeXen II keeps Quake's 66 instructions and adds 39: compound assignment, indexed global
/// arrays, the animation instructions, bit set and clear, random numbers and `switch`. Arithmetic
/// and comparisons read operands `a` and `b` and write `c`. Stores copy `a` into `b`. Branches use
/// an operand as a statement offset relative to the branch itself. `Opcode+Operands.swift` says how
/// each instruction uses its operands.
public enum Opcode: UInt16, CaseIterable, Sendable {
    case done
    case multiplyFloats, dotProduct, multiplyFloatByVector, multiplyVectorByFloat
    case divideFloats
    case addFloats, addVectors
    case subtractFloats, subtractVectors
    case equalFloats, equalVectors, equalStrings, equalEntities, equalFunctions
    case notEqualFloats, notEqualVectors, notEqualStrings, notEqualEntities, notEqualFunctions
    case lessOrEqual, greaterOrEqual, less, greater
    case loadFloat, loadVector, loadString, loadEntity, loadField, loadFunction
    case address
    case storeFloat, storeVector, storeString, storeEntity, storeField, storeFunction
    case storeThroughPointerFloat, storeThroughPointerVector, storeThroughPointerString
    case storeThroughPointerEntity, storeThroughPointerField, storeThroughPointerFunction
    case `return`
    case notFloat, notVector, notString, notEntity, notFunction
    case jumpIfTrue, jumpIfFalse
    case call0, call1, call2, call3, call4, call5, call6, call7, call8
    case state
    case jump
    case and, or
    case bitwiseAnd, bitwiseOr

    // HeXen II's additions.
    case multiplyStoreFloat, multiplyStoreVector
    case multiplyStoreThroughPointerFloat, multiplyStoreThroughPointerVector
    case divideStoreFloat, divideStoreThroughPointerFloat
    case addStoreFloat, addStoreVector, addStoreThroughPointerFloat, addStoreThroughPointerVector
    case subtractStoreFloat, subtractStoreVector, subtractStoreThroughPointerFloat, subtractStoreThroughPointerVector
    case fetchGlobalFloat, fetchGlobalVector, fetchGlobalString, fetchGlobalEntity, fetchGlobalFunction
    case cycleState, cycleWeaponState
    case thinkTime
    case bitSet, bitSetThroughPointer, bitClear, bitClearThroughPointer
    case randomFraction, randomUpTo, randomBetween
    case randomVector, randomVectorUpTo, randomVectorBetween
    case switchFloat, switchVector, switchString, switchEntity, switchFunction
    case caseEqual, caseRange

    /// For the `call` instructions, how many arguments the caller placed in the parameter globals.
    var argumentCount: Int? {
        guard rawValue >= Self.call0.rawValue, rawValue <= Self.call8.rawValue else { return nil }
        return Int(rawValue - Self.call0.rawValue)
    }

    /// For instructions that write an entity field through a pointer, how many words they write.
    var wordsStoredThroughPointer: Int? {
        switch self {
        case .storeThroughPointerVector, .multiplyStoreThroughPointerVector, .addStoreThroughPointerVector,
            .subtractStoreThroughPointerVector:
            3
        case .storeThroughPointerFloat, .storeThroughPointerString, .storeThroughPointerEntity,
            .storeThroughPointerField, .storeThroughPointerFunction, .multiplyStoreThroughPointerFloat,
            .divideStoreThroughPointerFloat, .addStoreThroughPointerFloat, .subtractStoreThroughPointerFloat,
            .bitSetThroughPointer, .bitClearThroughPointer:
            1
        default:
            nil
        }
    }
}
