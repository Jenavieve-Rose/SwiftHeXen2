// SPDX-License-Identifier: GPL-2.0-or-later
// Fault messages follow Raven's PR_EXEC.C (PR_RunError) and PR_CMDS.C.

/// A fault while running HexenC, with the function and statement that raised it.
///
/// WinQuake reports these with `PR_RunError`, which prints the statement and a stack trace and
/// then ends the level. The host turns this error into a console message and a disconnect.
public struct VirtualMachineError: Error, Equatable, Sendable, CustomStringConvertible {
    /// What went wrong, independent of where.
    public enum Fault: Error, Equatable, Sendable, CustomStringConvertible {
        case runawayLoop(limit: Int)
        case callStackOverflow(limit: Int)
        case localStackOverflow(limit: Int)
        case nullFunctionCall
        case invalidFunction(Int)
        case invalidBuiltin(Int)
        case unassignedBuiltin(Int)
        /// A builtin that the current provider cannot run, such as a world query before Phase 6.
        case builtinUnavailable(Builtin)
        case invalidEntity(Int)
        case invalidField(Int)
        case invalidPointer(UInt32)
        case invalidString(Int)
        case statementOutOfRange(Int)
        case assignmentToWorld
        case noFreeEntities
        case missingDefinition(String)
        case wrongType(name: String, found: HexenCType)
        /// A `fetchGlobal` index below zero or past the array's highest index.
        case arrayIndexOutOfBounds(Int)
        /// `caseEqual` or `caseRange` with no `switchFloat` before it in this call.
        case caseWithoutSwitch
        /// A `switch` on a vector, string, entity or function, which Raven never implemented.
        case unsupportedSwitch(Opcode)
        /// HexenC called `error`, `objerror` or `break`, or a builtin rejected its arguments.
        case programError(String)

        public var description: String {
            switch self {
            case .runawayLoop(let limit): "runaway loop error: more than \(limit) statements"
            case .callStackOverflow(let limit): "stack overflow: more than \(limit) nested calls"
            case .localStackOverflow(let limit): "locals stack overflow: more than \(limit) saved words"
            case .nullFunctionCall: "NULL function"
            case .invalidFunction(let index): "invalid function \(index)"
            case .invalidBuiltin(let number): "Bad builtin call number \(number)"
            case .unassignedBuiltin(let number): "unimplemented builtin \(number)"
            case .builtinUnavailable(let builtin): "builtin \(builtin.hexenCName) is not available here"
            case .invalidEntity(let entity): "invalid entity \(entity)"
            case .invalidField(let offset): "invalid field offset \(offset)"
            case .invalidPointer(let pointer): "invalid entity field pointer \(pointer)"
            case .invalidString(let offset): "invalid string offset \(offset)"
            case .statementOutOfRange(let index): "statement \(index) is outside the program"
            case .assignmentToWorld: "assignment to world entity"
            case .noFreeEntities: "ED_Alloc: no free edicts"
            case .missingDefinition(let name): "the program does not define \(name)"
            case .wrongType(let name, let found): "\(name) has type \(found)"
            case .arrayIndexOutOfBounds(let index): "array index out of bounds: \(index)"
            case .caseWithoutSwitch: "case without a switch"
            case .unsupportedSwitch(let opcode): "\(opcode) not done yet!"
            case .programError(let message): message
            }
        }
    }

    public let fault: Fault
    /// The HexenC function that was running, or `nil` when the fault happened before any did.
    public let function: String?
    /// The index of the statement that was running.
    public let statement: Int?

    public init(_ fault: Fault, function: String? = nil, statement: Int? = nil) {
        self.fault = fault
        self.function = function
        self.statement = statement
    }

    public var description: String {
        guard let function else { return fault.description }
        return "\(fault) in \(function)" + (statement.map { " at statement \($0)" } ?? "")
    }
}
