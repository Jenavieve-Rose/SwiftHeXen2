<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 1 audit: core runtime

Run on 9 December 2026 on Apple Silicon (arm64), macOS 27.2.1, Xcode 27.2, Swift 6.4.3,
swift-format 6.4.3. Retail data: `GameData/data1` (v1.11 `pak0`/`pak1`) and `GameData/Portals` (`pak3`),
all SHA-256 checked. Source release: `hexen2/H2MP/code`. The differences this phase acts on are in
`Docs/differences-phase1.md`.

## Tests

| Id | Result | Evidence |
| --- | --- | --- |
| T1.1 | Pass | `HostClockTests` "T1.1: every frame matches the C engine's clock trace": all 15 rows of `host-time.tsv`, captured from the C engine by `Reference/verify_host.py`, match exactly (no tolerance) in `realtime`, `oldrealtime`, `host_frametime`, `host_time`, tick count and tick length. The rows cover rejected frames, the 0.05 s ticks with a carried remainder, a frame over 1 s, timedemo, `host_framerate` and `sys_adaptive` 0. Further tests cover the stage order per tick and `sys_adaptive` changed by the frame's own commands |
| T1.2 | Pass | `CommandInterpreterTests` "Aliases, wait and quoting match the C engine's trace" (`commands.txt`), and `ConsoleTraceTests`: the console steps replayed through the host match `console.txt` line for line (output, every button, four variables after each of 25 frames), including `list` and the new buttons |
| T1.3 | Pass | `CommandTextTests` "Tokenizer splits words like Cmd_TokenizeString", 8 cases. CMD.C's tokenizer is unchanged from WinQuake |
| T1.4 | Pass | `MessageLimitTests` (4 tests): the constants, a 16,384-byte reliable message across two `ReliableChannel`s, refusal one byte over each limit, and the loopback queue's capacity. `DemoRecordingTests`: a record may hold 20,000 bytes |
| T1.5 | Pass | `HostClockTests` "T1.5: losing focus releases held buttons, crouch included" and "T1.5: crouch and the information plaque act only while keys go to the game"; the console trace checks both buttons' states against C |
| T1.6 | Pass | `GameProfileTests` "T1.6: hexen.rc runs default, config, autoexec, the main menu, then launch commands": the retail `hexen.rc` text, `developer 0` before `config.cfg`, the main menu open before the launch commands |
| T1.7 | Pass | `GameProfileTests` "T1.7: a saved config.cfg reloads to the same bindings, variables and held mouse look" (the file ends `+mlook` and reloads with mouse look held), and "saveconfig writes another file that exec finds, and refuses relative paths" |

## Phase items

| Id | Result | Evidence |
| --- | --- | --- |
| A1.1 | Clean | Every variable HeXen II's engine core registers is a named `ConsoleVariable` (170, in seven files by subsystem), listed in registration order by `hexenCatalogue`. `CatalogueTests` compares names, order, defaults and both flags with the C capture `variables.tsv`; the only differences are five values `Host_Init` sets after registering, each listed with its C source. Commands are registered in C's order (`hexenCommandCatalogue`), and `list` reproduces `command-list.txt`. Actions are the `ButtonAction` enum, now 19 cases with `crouch` and `informationPlaque` |
| A1.2 | Clean | `HexenProtocol.maximumReliableMessage` 20,000 = `MAX_MSGLEN` (Quakedef.h:90); `maximumNetworkMessage` 16,384 = `NET_MAXMESSAGE` (NET.H:13); `maximumDatagram` 1,024 = `MAX_DATAGRAM` (Quakedef.h:92); `CommandBuffer.capacity` 8,192 = `SZ_Alloc (&cmd_text, 8192)` (CMD.C:63); alias names under 32 bytes = `MAX_ALIAS_NAME` (CMD.C:13) |
| A1.3 | Clean | No `static var`, global `var` or `nonisolated(unsafe)` in the 30 source files this phase changed. The catalogues are `static let` arrays of value types. `saveconfig` requests are host state handed to the app (`takeConfigurationSaveRequests`), not a shared queue |

## Standard audit

| Id | Result | Evidence |
| --- | --- | --- |
| S1 | Clean | `Scripts/verify.sh` exits 0: engine package and app, Debug and Release, arm64 only, 0 compiler warnings |
| S2 | Clean after fixes | `swift format lint --strict --recursive Engine App AppTests` reports nothing |
| S3 | Clean | No `try!`, `as!`, `fatalError`, `preconditionFailure`, `@unchecked Sendable` or force unwrap in the changed source files |
| S4 | Clean | Review against design doc 5.3: the clock's tick plan is named state (`tickCount`, `tickDuration`, `accountedRealTime`), not reused globals; `sys_adaptive` and the other limits are named constants with their C names in comments; an unsafe configuration name is a typed error (`GameProfile.UnsafeFileName`) |
| S5 | Clean after fixes | The Phase 1 files (commands, variables, keys and buttons, the host clock and frame, the profile) cite HeXen II's C files where they describe its behaviour. Files this phase touched only for the message limits (networking, demos, the protocol constants, the app) keep their WinQuake citations until the phase that adapts them |
| S6 | Clean after fixes | No changed source file is over 300 lines and no function in one is over 40. `GameHost.swift` reached 322 lines; its own commands moved to `GameHost+Commands.swift` (now 280 and 49). None of the 25 inherited long functions is in a file this phase adapted |
| S7 | Clean | Phase 1 adds no decoder. The seeded malformed-input tests still pass |
| S8 | Clean | New tests cover success, refusal and boundaries: one byte over each message limit, rejected frames and the 1 s cap, `saveconfig` without a name, with two, and with `..`, catalogue registrations that must fail. The deferred-test ledger is unchanged and current: 34 `.disabled` marks park the same 72 functions; `swift test list` lists 315 tests (303 at Phase 0) |
| S9 | Clean | Every new or changed file starts with `SPDX-License-Identifier: GPL-2.0-or-later`. No retail bytes: the new fixtures are text captured from the C engine (variable and command names, numbers, console text) |

## Found and fixed by this audit

| Finding | Fix |
| --- | --- |
| Three lines were not formatted as `swift format` wants after the message-limit rename and one test line was too long (S2) | Formatted |
| `GameHost.swift` grew to 322 lines (S6) | The host's own commands moved to `GameHost+Commands.swift` |
| Doc comments in Phase 1's own files still described behaviour as WinQuake's (S5) | They cite HeXen II's `CMD.C`, `CVAR.C`, `CL_INPUT.C` and `HOST.C` |
| A new console step pair broke the steps file's rule that text comes before keys within a frame, so the Swift and C replays ran them in different orders | A frame now separates them; the C trace was re-pinned |

## Notes

- **Variables the Mac drivers own (D-14).** `VID_WIN.C`, `IN_WIN.C` and `SYS_WIN.C` are replaced, so their
  variables are not in the engine's catalogue. The Mac drivers register the archived ones a retail
  `config.cfg` names, with C's defaults, so such a file loads and saves without loss. `vid_mode` keeps the
  port's -1 until a mode is chosen.
- **Commands registered before they work.** Every HeXen II command exists from start-up, as `list`,
  bindings and scripts expect. Those a later phase implements (`invleft`, `+showinfo`, `menu_class`,
  `playerclass` and others) do nothing until then. ZONE.C's `flush`, `sys_memory`, `sys_cache` and
  `sys_stats` are not ported: the port has no hunk or cache.
- **Parity.** `Scripts/parity.sh` now runs `verify_host.py`, which rebuilds the v111 reference and
  reproduces all five host fixtures, besides T0.4 and the five first frames.
