<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 3 audit: HexenC VM

Run on 9 December 2026 on Apple Silicon (arm64), macOS 27.2.1, Xcode 27.2, Swift 6.4.3,
swift-format 6.4.3. Retail data: `GameData/data1` (v1.11 `pak0`/`pak1`) and `GameData/Portals` (`pak3`),
all SHA-256 checked. Source release: `hexen2/H2MP/code`. The differences this phase acts on are in
`Docs/differences-phase3.md`.

## Tests

| Id | Result | Evidence |
| --- | --- | --- |
| T3.1 | Pass | `InterpreterTests` "Each scenario leaves the expected words" runs a hand-built program per opcode; "The scenarios and the unfinished switches cover all 105 opcodes" checks that none is missed. The HeXen II instructions (compound stores, `FETCH_GBL_*`, `CSTATE`/`CWSTATE`, `THINKTIME`, bit sets, `RAND*`, `SWITCH_F`/`CASE`/`CASERANGE`) are in `OpcodeScenario+Hexen.swift` and `+Animation.swift` |
| T3.2 | Pass | `InterpreterFaultTests` and `HexenInstructionFaultTests`: a runaway loop stops at 100,000 statements; bad entity, field and pointer loads and stores, a world-field address or `thinktime` on the world once the level is active, the null function, call-stack and local-stack overflow, a `CASE` with no `SWITCH`, a global-array index outside the array and the unfinished switches each fail with the function's name and the statement's index |
| T3.3 | Pass | `BuiltinDispatchTests`: `Builtin` names slots 0 to 113 with 0, 39 and 107 to 113 unassigned; each assigned slot reaches its provider as its own case (113 arguments); a slot past the table is "Bad builtin call number"; world and server builtins are reported unavailable without a server |
| T3.4 | Pass | `HexenProgramTests` "Retail progs.dat facts" (ledger L-4, re-enabled): `progs.dat` 61,718 statements, 1,634 functions, 49,080 globals; `progs2.dat` 58,202, 1,477, 47,069; both 392 words an entity, the system variables and fields resolve and `worldspawn` exists. "The mission pack's program has its own layout": `cl_playerclass` is a float |
| T3.5 | Pass | `SystemLayoutTests`: the original game's layout (CRC 38488) and the mission pack's (26905) each resolve every system variable at its own offset; CRCs 5927 (Quake's), 0 and 12,345 are refused |
| T3.6 | Pass | `RetailSpawnTests` "Each map runs the program maplist.txt gives it": `rider1a` gets `progs2.dat` (58,202 statements), `demo1` gets `progs.dat` (61,718); `ProgramLibraryTests` loads each program once across swaps |
| T3.7 | Pass | `RetailSpawnTests` "Retail start map spawn" (ledger L-5, re-enabled, moved from `HexenVMTests` because spawning needs the server's collision): `demo1` for classes 1 to 4 gives 592 spawn functions, 330 models, 215 sounds, MIDI `casa1`, CD track 2, and the SHA-256 of the plain and full traces that `Reference/verify_spawn.py` matched against the C engine |

## Phase items

| Id | Result | Evidence |
| --- | --- | --- |
| A3.1 | Clean | Entity memory is reached only through `EntityStore` (subscripts by `EntityID` and `EntityField`, `pointer(to:fieldOffset:)`, `store(_:through:)`, `loadWords`). Raw `globals.words` indexing stays in the interpreter, where operands are global offsets the decoder bounds-checked; `HexenProgram+Decoding` checks every operand against the global count |
| A3.2 | Clean | `GlobalVariable` and `EntityField` are made only by `HexenProgram.global(_:as:)` and `field(_:as:)`, which look the name up and check its type. The only fixed offsets are `returnOffset` (1) and `firstParameterOffset` (4), which `PR_COMP.H` fixes for every program |
| A3.3 | Clean | `VirtualMachine.execute` wraps every `Fault` in `VirtualMachineError` with the running function's name and statement index; the fault tests (T3.2) check both for each kind. A fault in a spawn function also names the class (`LevelSpawner`) |
| 3 gate | Pass | `Reference/verify_spawn.py` (now run by `Scripts/parity.sh`): the full spawn trace with fields of `demo1` for classes 1 to 4, `village1` (class 2), `rider1a` (`progs2.dat`) and the mission pack's `keep1` (class 5) match the C engine byte for byte, 63,567 to 218,713 lines each |

## Standard audit

| Id | Result | Evidence |
| --- | --- | --- |
| S1 | Clean | `Scripts/verify.sh` exits 0: engine package and app, Debug and Release, arm64 only, 0 compiler warnings |
| S2 | Clean after fixes | `swift format lint --strict --recursive Engine App AppTests` reports nothing |
| S3 | Clean | No `try!`, `as!`, `fatalError`, `preconditionFailure`, `@unchecked Sendable`, `nonisolated(unsafe)` or force unwrap in `HexenVM`, `HexenServer`'s changed files or `hexentool` |
| S4 | Clean | Sentinels became optionals (`EffectSlot?`, `EffectSlot.expiryTime`, `LevelMusic` fields), integer codes became enums (`Opcode`, `Builtin`, `EffectKind`, `HexenProgram.SystemLayout`, `ClipHull`), spawn flags an option set (`LevelSpawner.Inhibit`). `Sys_Error` and `PR_RunError` became typed throws (`VirtualMachineError.Fault`) |
| S5 | Clean | Changed files cite Raven's files (`PR_EXEC.C`, `Pr_edict.c`, `Pr_cmds.c`, `SV_MAIN.C`, `WORLD.C`, `MODEL.C`, `CL_EFFECT.C`). The VM's names are HeXen II's (`HexenProgram`, `HexenCValue`, `HexenCType`) |
| S6 | Clean after fixes | No changed file is over 300 lines. No function in `HexenVM` or the files this phase added is over 40 lines: `HexenProgram.init(data:file:)`, `VirtualMachine.perform`, two `hexentool` functions and `LevelSpawnerTests.init` were split. `HullTrace.check` (46 lines, seeded) waits for Phase 6, which adapts the hull trace |
| S7 | Clean | Program decoding throws `MalformedDataError` with file, section and record (`HexenProgramTests`); running faults throw `VirtualMachineError` with function and statement (A3.3); unknown CRCs and unknown effect types are refused |
| S8 | Clean | Tests cover success, faults and limits (the 600th edict, call depth 29 and 30, global-array indices −1 and past the end, the statement budget). Ledger rows L-4 and L-5 are re-enabled and pass; 29 `.disabled` marks remain (31 at Phase 2). the package's eleven test targets run 349 tests (336 listed at Phase 2), 79 of them skipped |
| S9 | Clean | Every new or changed file starts with `SPDX-License-Identifier: GPL-2.0-or-later`. No retail bytes: the trace tests pin SHA-256 hashes, not traces; the C reference changes are patches (`25-program-maplist.patch`, `40-spawn-trace.patch`) and a capture file, not Raven's files |

## Found and fixed by this audit

| Finding | Fix |
| --- | --- |
| The C reference drew random numbers 65,536 times too small: macOS's `RAND_MAX` is 0x7fffffff, Visual C++'s 0x7fff | `Reference/reference.h` defines Visual C++'s value; the first-frame fixtures were captured again (only `random_calls` changed for the original game's maps) |
| `rider1a` ran `progs.dat`: v1.12 comments out the `maplist.txt` loop | Restored in the v111 reference (`25-program-maplist.patch`) and ported as `ProgramLibrary` (D-17) |
| Alias-model bounds used WinQuake's ±16; sprite bounds gave −0 | `LevelResources` computes bounds from every vertex, and sprites halve the integer size |
| Spawning on `demo1` and `keep1` reaches `traceline`, `droptofloor`, `starteffect` and `matchAngleToSlope` | HeXen II's hull choice, rotated-brush tracing and the effect slots are ported now (D-18); `SpawnHost` gives spawning the server's collision without the rest of the Quake server |
| `starteffect` declares −1 parameters, which the decoder refused | Builtins may declare a variable count, as `PR_LoadProgs` allows |
| A second `ProgramMapList` in `HexenVM` duplicated the one in `HexenAssets` | Removed; `ProgramLibrary` uses the `HexenAssets` type |
| Effect types were bare numbers | `EffectKind` in `HexenFoundation`, shared with the client in Phase 4 |
| 13 lines were not formatted as `swift format` wants (S2); 5 functions were over 40 lines (S6) | Formatted and split |

## Notes

- **A slice of Phase 6 came forward.** `CollisionWorld`'s HeXen II hulls and rotation, and the `traceline`,
  `droptofloor` and `pointcontents` builtins, are exercised here only by spawning. Phase 6's chunk 6.2 still
  owns the hull-trace parity check, wrapped clip nodes (D-15) and the remaining world builtins.
- **Effects are kept, not sent.** The slots and lifetimes match `SV_ParseEffect`; the messages that carry
  them to clients are Phase 6 (chunk 6.6), and drawing them is Phase 4.
- **`lightstylevalue`** reads the client's animated light table, so its provider is now the server, which
  Phase 4 gives a client.
