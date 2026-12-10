// SPDX-License-Identifier: GPL-2.0-or-later
// Operand use follows Raven's PR_EXEC.C: what each case of PR_ExecuteProgram reads and writes.

extension Opcode {
    /// How an instruction uses one of its three operands.
    enum OperandUse: Equatable {
        case unused
        /// A global variable that is read or written, `width` words long.
        case global(width: Int)
        /// The first element of a global array whose element count minus one is stored in the word
        /// before it (the `FETCH_GBL` instructions). Elements are `width` words long.
        case arrayBase(width: Int)
        /// A signed offset from this statement to the next one to run.
        case jumpOffset
    }

    /// The use of operands `a`, `b` and `c`, so a program can be validated before it runs.
    var operandUses: (a: OperandUse, b: OperandUse, c: OperandUse) {
        quakeOperandUses ?? hexenOperandUses
    }

    private static let scalar = OperandUse.global(width: 1)
    private static let vector = OperandUse.global(width: 3)

    /// Quake's instructions. In HeXen II every `call` but `call0` also copies operand `b`, and from
    /// `call2` operand `c`, into the first two parameter slots.
    private var quakeOperandUses: (a: OperandUse, b: OperandUse, c: OperandUse)? {
        let (scalar, vector) = (Self.scalar, Self.vector)
        switch self {
        case .done, .return: return (vector, .unused, .unused)
        case .multiplyFloats, .divideFloats, .addFloats, .subtractFloats,
            .equalFloats, .equalStrings, .equalEntities, .equalFunctions,
            .notEqualFloats, .notEqualStrings, .notEqualEntities, .notEqualFunctions,
            .lessOrEqual, .greaterOrEqual, .less, .greater, .and, .or, .bitwiseAnd, .bitwiseOr:
            return (scalar, scalar, scalar)
        case .dotProduct, .equalVectors, .notEqualVectors: return (vector, vector, scalar)
        case .multiplyFloatByVector: return (scalar, vector, vector)
        case .multiplyVectorByFloat: return (vector, scalar, vector)
        case .addVectors, .subtractVectors: return (vector, vector, vector)
        case .loadFloat, .loadString, .loadEntity, .loadField, .loadFunction, .address:
            return (scalar, scalar, scalar)
        case .loadVector: return (scalar, scalar, vector)
        case .storeFloat, .storeString, .storeEntity, .storeField, .storeFunction: return (scalar, scalar, .unused)
        case .storeVector: return (vector, vector, .unused)
        case .storeThroughPointerVector: return (vector, scalar, .unused)
        case .storeThroughPointerFloat, .storeThroughPointerString, .storeThroughPointerEntity,
            .storeThroughPointerField, .storeThroughPointerFunction:
            return (scalar, scalar, .unused)
        case .notFloat, .notString, .notEntity, .notFunction: return (scalar, .unused, scalar)
        case .notVector: return (vector, .unused, scalar)
        case .jumpIfTrue, .jumpIfFalse: return (scalar, .jumpOffset, .unused)
        case .call0: return (scalar, .unused, .unused)
        case .call1: return (scalar, vector, .unused)
        case .call2, .call3, .call4, .call5, .call6, .call7, .call8: return (scalar, vector, vector)
        case .state: return (scalar, scalar, .unused)
        case .jump: return (.jumpOffset, .unused, .unused)
        default: return nil
        }
    }

    /// HeXen II's additions. The compound stores through a pointer also write their result to `c`;
    /// `multiplyStoreThroughPointerVector` writes only the first word of it, three times, as C does.
    private var hexenOperandUses: (a: OperandUse, b: OperandUse, c: OperandUse) {
        let (scalar, vector) = (Self.scalar, Self.vector)
        switch self {
        case .multiplyStoreFloat, .divideStoreFloat, .addStoreFloat, .subtractStoreFloat, .cycleState,
            .cycleWeaponState, .thinkTime, .bitSet, .bitSetThroughPointer, .bitClear, .bitClearThroughPointer,
            .randomBetween:
            return (scalar, scalar, .unused)
        case .multiplyStoreVector: return (scalar, vector, .unused)
        case .addStoreVector, .subtractStoreVector, .randomVectorBetween: return (vector, vector, .unused)
        case .multiplyStoreThroughPointerFloat, .divideStoreThroughPointerFloat, .addStoreThroughPointerFloat,
            .subtractStoreThroughPointerFloat, .multiplyStoreThroughPointerVector:
            return (scalar, scalar, scalar)
        case .addStoreThroughPointerVector, .subtractStoreThroughPointerVector: return (vector, scalar, vector)
        case .fetchGlobalFloat, .fetchGlobalString, .fetchGlobalEntity, .fetchGlobalFunction:
            return (.arrayBase(width: 1), scalar, scalar)
        case .fetchGlobalVector: return (.arrayBase(width: 3), scalar, vector)
        case .randomUpTo: return (scalar, .unused, .unused)
        case .randomVectorUpTo: return (vector, .unused, .unused)
        case .switchFloat, .caseEqual: return (scalar, .jumpOffset, .unused)
        case .caseRange: return (scalar, scalar, .jumpOffset)
        // The other switches stop the program before reading anything (`switch v not done yet!`).
        default: return (.unused, .unused, .unused)
        }
    }
}
