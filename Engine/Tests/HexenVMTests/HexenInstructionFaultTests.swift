// SPDX-License-Identifier: GPL-2.0-or-later
// Faults follow Raven's PR_EXEC.C: the PR_RunError calls in the instructions WinQuake lacks.
import HexenVM
import Testing

/// T3.2, continued: the faults of HeXen II's own instructions also name the function and statement.
@Suite("HeXen instruction faults")
struct HexenInstructionFaultTests {
    private func fault(_ builder: ProgramBuilder, entry: Int) throws -> VirtualMachineError {
        var machine = VirtualMachine(program: try builder.program())
        var builtins = StandardBuiltins()
        let error = #expect(throws: VirtualMachineError.self) {
            try machine.execute(FunctionReference(index: entry), builtins: &builtins)
        }
        return try #require(error)
    }

    @Test(
        "The switches Raven never finished stop the program",
        arguments: [Opcode.switchVector, .switchString, .switchEntity, .switchFunction])
    func unfinishedSwitch(_ opcode: Opcode) throws {
        var builder = ProgramBuilder()
        let value = builder.constant(1)
        let entry = builder.function("choose") { _ in [(.storeFloat, value, value, 0), (opcode, value, 1, 0)] }
        let error = try fault(builder, entry: entry)
        #expect(error.fault == .unsupportedSwitch(opcode))
        #expect(error.function == "choose")
        #expect(error.statement == 2)
    }

    @Test("A case with no switch before it is a fault", arguments: [Opcode.caseEqual, .caseRange])
    func caseWithoutSwitch(_ opcode: Opcode) throws {
        var builder = ProgramBuilder()
        let value = builder.constant(1)
        let entry = builder.function("orphan") { _ in
            [opcode == .caseEqual ? (opcode, value, 1, 0) : (opcode, value, value, 1), (.done, 0, 0, 0)]
        }
        let error = try fault(builder, entry: entry)
        #expect(error.fault == .caseWithoutSwitch)
        #expect(error.function == "orphan")
        #expect(error.statement == 1)
    }

    @Test("Fetching outside a global array is a fault", arguments: [-1, 3])
    func arrayBounds(_ index: Int) throws {
        var builder = ProgramBuilder()
        builder.global(nil, .float, initial: [2])
        let array = builder.global(nil, .float)
        builder.global(nil, .float)
        builder.global(nil, .float)
        let position = builder.constant(Float(index))
        let result = builder.global(nil, .float)
        let entry = builder.function("lookup") { _ in [(.fetchGlobalFloat, array, position, result)] }
        let error = try fault(builder, entry: entry)
        #expect(error.fault == .arrayIndexOutOfBounds(index))
        #expect(error.function == "lookup")
        #expect(error.statement == 1)
    }

    @Test("A compound store through a bad pointer is rejected")
    func compoundStoreBadPointer() throws {
        var builder = ProgramBuilder()
        builder.field("health", .float)
        let value = builder.constant(1)
        let target = builder.global(nil, .pointer, initial: [1_000_000])
        let output = builder.global(nil, .float)
        let entry = builder.function("poke") { _ in [(.addStoreThroughPointerFloat, value, target, output)] }
        let error = try fault(builder, entry: entry)
        #expect(error.fault == .invalidPointer(1_000_000))
        #expect(error.function == "poke")
    }

    @Test("thinktime on the world fails once the level is active")
    func thinkTimeOnWorld() throws {
        var builder = ProgramBuilder()
        builder.field("nextthink", .float)
        builder.global("time", .float)
        let world = builder.global(nil, .entity)
        let delay = builder.constant(1)
        let entry = builder.function("wake") { _ in [(.thinkTime, world, delay, 0), (.done, 0, 0, 0)] }
        var machine = VirtualMachine(program: try builder.program())
        machine.isLevelActive = true
        var builtins = StandardBuiltins()
        let error = #expect(throws: VirtualMachineError.self) {
            try machine.execute(FunctionReference(index: entry), builtins: &builtins)
        }
        #expect(error?.fault == .assignmentToWorld)
        #expect(error?.function == "wake")
    }
}
