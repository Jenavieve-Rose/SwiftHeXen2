// SPDX-License-Identifier: GPL-2.0-or-later
// Execution follows Raven's PR_EXEC.C (PR_ExecuteProgram, EnterFunction, LeaveFunction).
import HexenFoundation

/// Runs a HexenC program: owns its globals, entities and strings, and executes functions.
///
/// One `VirtualMachine` belongs to one server; it is a value, so a copy is a full snapshot.
/// Builtins are run by a `BuiltinProvider` passed to `execute(_:builtins:)`, which receives the
/// machine itself so it can read arguments and change state.
public struct VirtualMachine: Sendable {
    /// `PR_ExecuteProgram`'s `runaway` counter: one call may run fewer statements than this.
    public static let statementBudget = 100_000
    /// `MAX_STACK_DEPTH`. The engine's own call takes one of the frames.
    public static let maximumCallDepth = 32
    /// `LOCALSTACK_SIZE`: words of caller locals saved across nested calls.
    public static let localStackCapacity = 2048

    public let program: HexenProgram
    public var globals: GlobalMemory
    public var entities: EntityStore
    public var strings: StringTable
    /// Shared with the rest of the engine so the C and Swift random sequences stay identical.
    public var random = HexenRandomGenerator()
    /// WinQuake's `sv.state == ss_active`: once set, the world entity can no longer be changed
    /// and precaching is an error.
    public var isLevelActive = false
    /// `ignore_precache`: the `create` command lets a spawn function precache after the level started.
    public var ignoresPrecacheRestriction = false
    /// How many parameters the current builtin call received (`pr_argc`).
    public private(set) var argumentCount = 0
    /// Set by the `traceon` builtin; tools may print statements while it is on.
    public internal(set) var isTracing = false
    /// ED_ParseEpair's `string[128]`: an uninitialised stack buffer that keeps the previous vector's text, which
    /// a vector with fewer than three numbers reads past its own end into. See `EntityFieldParser`.
    var vectorParseBuffer = [UInt8](repeating: 0, count: 128)
    /// The lines of `strings.txt` in the string table, for `getstring`.
    public internal(set) var localizedStrings: [StringReference] = []

    let systemGlobals: SystemGlobals
    let systemFields: SystemFields

    struct CallFrame: Sendable {
        let function: Int
        let savedLocalCount: Int
        /// Where the caller resumes, or `nil` for the engine's own call.
        let returnStatement: Int?
    }

    private var callStack: [CallFrame] = []
    private var localStack: [UInt32] = []

    /// A fresh machine with the program's initial globals, the world, `clientSlots` players and
    /// `temporarySlots` free edicts for `spawn_temp` (SV_SpawnServer's `max_temp_edicts`).
    public init(program: HexenProgram, clientSlots: Int = 1, temporarySlots: Int = 0) {
        self.program = program
        globals = GlobalMemory(program.initialGlobals)
        entities = EntityStore(
            wordsPerEntity: program.wordsPerEntity, clientSlots: clientSlots, temporarySlots: temporarySlots)
        strings = StringTable(pool: program.stringPool)
        systemGlobals = SystemGlobals(program)
        systemFields = SystemFields(program)
    }

    /// The current `time` global, which `state` instructions read.
    public var time: Float {
        systemGlobals.time.map { globals[$0] } ?? 0
    }

    /// `sv.time`, which ED_Alloc, ED_Alloc_Temp and ED_Free read (PR_EDICT.C). A think runs with the `time`
    /// global at its own think time, so the two differ; the server sets this before it runs a function. `nil`,
    /// as while a level spawns, reads the `time` global.
    public var serverTime: Double?

    /// The time edicts are allocated and freed at: `sv.time`, a double.
    var entityTime: Double { serverTime ?? Double(time) }

    /// Sets the mission pack's `cl_playerclass` global, as Host_Loadgame_f and PR_LoadProgs do; the
    /// original game's programs have none, so nothing changes for them.
    public mutating func setPlayerClassGlobal(_ playerClass: Float) {
        if let global = systemGlobals.playerClass { globals[global] = playerClass }
    }

    /// The function running now, for error messages and traces.
    public var currentFunction: HexenProgram.Function? {
        runningFunctionIndex.map { program.functions[$0] }
    }

    /// `pr_xfunction - pr_functions`: the index of the function running now.
    var runningFunctionIndex: Int? { callStack.last?.function }

    // MARK: Execution

    /// Runs a HexenC function to completion. Builtins it calls go to `builtins`.
    ///
    /// A builtin may call `execute` again (touch and think functions do); each call has its own
    /// statement budget. A fault abandons every frame, as `PR_RunError` does.
    public mutating func execute(
        _ function: FunctionReference, builtins: inout some BuiltinProvider
    ) throws(VirtualMachineError) {
        guard !function.isNone, program.functions.indices.contains(function.index) else {
            throw VirtualMachineError(.nullFunctionCall, function: currentFunction?.name)
        }
        let exitDepth = callStack.count
        var statement = 0
        var activeSwitch: ActiveSwitch = nil
        do throws(VirtualMachineError.Fault) {
            statement = try enter(function.index, returningTo: nil)
            var budget = Self.statementBudget
            while true {
                budget -= 1
                guard budget > 0 else { throw .runawayLoop(limit: Self.statementBudget) }
                guard program.statements.indices.contains(statement) else { throw .statementOutOfRange(statement) }
                switch try perform(program.statements[statement], activeSwitch: &activeSwitch, builtins: &builtins) {
                case .next:
                    statement += 1
                case .jump(let target):
                    statement = target
                case .call(let callee):
                    statement = try enter(callee, returningTo: statement + 1)
                case .return:
                    guard let resume = leave(), callStack.count > exitDepth else { return }
                    statement = resume
                }
            }
        } catch {
            let failure = VirtualMachineError(error, function: currentFunction?.name, statement: statement)
            callStack.removeAll()
            localStack.removeAll()
            throw failure
        }
    }

    /// EnterFunction: save the callee's locals, copy the parameters in, and return its first
    /// statement. Builtins never get here.
    private mutating func enter(_ index: Int, returningTo resume: Int?) throws(VirtualMachineError.Fault) -> Int {
        let function = program.functions[index]
        guard case .bytecode(let firstStatement) = function.body else { throw .invalidFunction(index) }
        guard callStack.count + 1 < Self.maximumCallDepth else {
            throw .callStackOverflow(limit: Self.maximumCallDepth)
        }
        let locals = function.locals
        guard localStack.count + locals.count <= Self.localStackCapacity else {
            throw .localStackOverflow(limit: Self.localStackCapacity)
        }
        localStack.append(contentsOf: globals.words[locals])
        callStack.append(CallFrame(function: index, savedLocalCount: locals.count, returnStatement: resume))
        var destination = locals.lowerBound
        for (parameter, width) in function.parameterWidths.enumerated() {
            let source = GlobalMemory.parameterOffset(parameter)
            globals.words.replaceSubrange(
                destination..<destination + width, with: globals.words[source..<source + width])
            destination += width
        }
        return firstStatement
    }

    /// LeaveFunction: restore the caller's view of the locals and return where it resumes.
    private mutating func leave() -> Int? {
        let frame = callStack.removeLast()
        let locals = program.functions[frame.function].locals
        globals.words.replaceSubrange(locals, with: localStack.suffix(frame.savedLocalCount))
        localStack.removeLast(frame.savedLocalCount)
        return frame.returnStatement
    }

    /// Runs one builtin for a `call` instruction.
    mutating func callBuiltin(
        number: Int, argumentCount: Int, builtins: inout some BuiltinProvider
    ) throws(VirtualMachineError.Fault) {
        guard let builtin = Builtin(rawValue: number) else { throw .invalidBuiltin(number) }
        guard builtin.provider != .none else { throw .unassignedBuiltin(number) }
        self.argumentCount = argumentCount
        try builtins.call(builtin, machine: &self)
    }
}
