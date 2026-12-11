<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 4 audit: Client and demos

Run on 9 December 2026 on Apple Silicon (arm64), macOS 27.2.1, Xcode 27.2, Swift 6.4.3,
swift-format 6.4.3. Retail data: `GameData/data1` (v1.11 `pak0`/`pak1`) and `GameData/Portals` (`pak3`),
all SHA-256 checked. Source release: `hexen2/H2MP/code`. The differences this phase acts on are in
`Docs/differences-phase4.md`.

## Tests

| Id | Result | Evidence |
| --- | --- | --- |
| T4.1 | Pass | `ServerMessageParserTests` "Truncating a message at any byte is reported, never read past" cuts twelve message kinds at every byte; "Invalid values name what is wrong" checks eight bad values (unknown and illegible commands, protocol 15, stat 64, light style 64, temporary entity 14, maxclients 0 and 17). `DemoRecordingTests` "A broken record fails with the file, record and byte offset" (5 cases) |
| T4.2 | Pass | `ReferenceFramesTests` (5 tests): a new sequence merges the recorded states in entity order less removed entities; a dropped first message leaves the old base; a reference frame outside 1...5 has expired and is not merged; a cleared entry starts from nothing; the 301st state is a protocol violation |
| T4.3 | Pass | `ServerMessageParserTests` "Every status field round-trips through svc_update_inv into the player's status": all 56 fields, each alone, byte, short, long, float, puzzle string and objective mask |
| T4.4 | Pass | `DemoPlaybackTests` "Entities interpolate between messages, snap on teleports and turn the short way round" |
| T4.5 | Pass | `DemoPlaybackTests` "Timedemo reads one record per frame once signed on and never interpolates"; `RetailDemoTests` plays each reference demo in 500, 571 and 579 timedemo frames, as the C engine does |
| T4.6 | Pass | `DemoPlaybackTests` "An explosion's particles expire on time, and it makes no light"; `ParticleSystemTests` "A particle is freed only once its die time is before the clock" and "Drawing frees particles whose die time has passed and keeps those dying now"; `StreamSystemTests` "A live stream draws one segment every 30 units until it ends" and "Lightning lingers a quarter second after it ends"; `ClientEffectsTests` "endeffect frees the slot", "The rider's death … ends after stage 13", "A gravity well … until its lifetime passes" |
| T4.7 | Pass | `DemoPlaybackTests` "A missing map stops playback naming its path" (as `Host_Error` does) and "A missing sound is reported and playback continues" (as `S_PrecacheSound` does) |
| T4.8 | Pass | `RetailDemoTests` (ledger L-6, re-enabled): each of `paladin-demo1`, `crusader-village1` and `paladin-rider1a` has the SHA-256 and record count (504, 575, 583) pinned in `Reference/demos/pins.tsv` and plays to its disconnect at both paces. `Reference/verify_replay.py` records each twice with the C engine and gets the same bytes |
| T4.9 | Pass | `Reference/verify_replay.py` (run by `Scripts/parity.sh`): all 6 replays (3 demos, `playdemo` and `timedemo`) match the C engine at all 14,541 message boundaries each, and at all 264 checkpoints (every 20 host frames): camera, client state, every visible entity, view weapon, stats, the 46 status fields, objectives, light styles, dynamic lights, effects, every particle, the palette and the random generator's state, within 1/32 unit and 0.1° (the largest error is 0) |

## Phase items

| Id | Result | Evidence |
| --- | --- | --- |
| A4.1 | Clean | Every read goes through `ServerMessageParser`'s bounded reads, which throw `ProtocolViolation` at the end of the datagram. The truncation test (T4.1) cuts every message kind at every byte, and "Random bytes either decode within the datagram or fail cleanly" feeds 5,000 random datagrams and checks the offset never passes the end |
| A4.2 | Clean | `RenderFrame` and everything it holds are value types: `DemoPlaybackTests` "A frame kept by a renderer is unchanged after the map changes" keeps a frame, plays a second level, and checks the frame is unchanged and that `ReferenceFinder` finds no class instance in it |
| 4 gate | Pass | T4.9 passes on all three reference demos |

## Standard audit

| Id | Result | Evidence |
| --- | --- | --- |
| S1 | Clean | `Scripts/verify.sh` exits 0: engine package and app, Debug and Release, arm64 only, 0 compiler warnings |
| S2 | Clean after fixes | `swift format lint --strict --recursive Engine App AppTests` reports nothing |
| S3 | Clean | No `try!`, `as!`, `fatalError`, `preconditionFailure`, `@unchecked Sendable`, `nonisolated(unsafe)` or force unwrap in the 78 Swift files this phase added or changed |
| S4 | Clean | Integer codes became enums (`TemporaryEntityKind`, `StreamKind`, `StatusField`, `ParticleSystem.Kind`, `TrailKind`, `Particle.Shape`), bit masks option sets (`UpdateFlags`'s second extension byte, `ClientDataFlags`, `StatusChanges`, `ParticleSystem.SnowFlags`, `DrawFlags`). C's `-1` "no entity" and "no particle" became optionals; `Host_Error` and `Sys_Error` became typed throws (`ProtocolViolation`) |
| S5 | Clean | Changed files cite Raven's files (`Cl_parse.c`, `CL_MAIN.C`, `CL_DEMO.C`, `CL_TENT.C`, `cl_effect.c`, `R_PART.C`, `VIEW.C`, `PROTOCOL.H`, `D_IFACE.H`) |
| S6 | Clean after fixes | No changed file is over 300 lines and no function in the changed source files is over 40 lines |
| S7 | Clean | Demo errors name the file, record, message and byte offset (`changelevel.dem [record 6, svc_signonnum, byte 249]: …`); bad values name what is wrong (A4.1) |
| S8 | Clean | Tests cover success, faults and limits (300 recorded states, the 7,000-particle pool, maxclients 0 and 17, stat 64). Ledger row L-6 is re-enabled and passes; 30 `.disabled` marks remain, none naming Phase 4. The package holds 376 tests (349 at Phase 3), 77 of them skipped for later phases |
| S9 | Clean | Every new or changed file starts with `SPDX-License-Identifier: GPL-2.0-or-later`. No retail bytes: the reference demos are recorded into `Reference/build/demos` (ignored) and only their SHA-256 and record counts are committed; the protocol 15 fixture `changelevel.dem` is replaced by a protocol 19 one built in the test. The C reference changes are a patch (`50-replay-trace.patch`) and a capture file, not Raven's files |

## Found and fixed by this audit

| Finding | Fix |
| --- | --- |
| The client copied a baseline into an entity only when the entity already existed: `ensureEntity`'s guard was inverted, so reference frames were empty and the player sat at the origin | Guard corrected; the first checkpoints then matched |
| The C engine's random stream ran 2,248 draws a frame ahead from frame 40: `hexen.rc` ends with `menu_main`, and the open menu's `Draw_FadeScreen` calls `rand()` | Both capture modes send `togglemenu` first, as a player closing the menu would |
| `record` writes to `com_gamedir` (`./portals`), which did not exist in the v111 run directory | The capture mode creates it |
| `TE_EXPLOSION` makes no light or sound in HeXen II: `CL_TENT.C` breaks before Quake's code | The port and its test follow the C |
| `EF_DARKFIELD` particles (live under `QUAKE2RJ`) were not drawn | `lightEntity` calls `darkFieldParticles`, as `CL_RelinkEntities` does |
| Stream durations were multiplied in float; C multiplies `MSG_ReadByte()*0.05` in double | Multiplied in double, stored as float |
| `room.dem`, `changelevel.dem` and the parser tests were protocol 15 | Rebuilt for protocol 19 (short model index, maxclients and gametype bytes) |
| 12 lint findings (S2) | Formatted, one case a line, synthesized initializers |

## Notes

- **C behaviour not reproduced.** Where C reads outside an array (a stream walk past `cl_Streams`, `EffectEntities[-1]`,
  ramp tables), the port stops at the end or reads 0. A missing stream model throws instead of `Sys_Error`, and
  a full stream list drops the stream without printing. None of these occur in the reference demos.
- **The software renderer draws every particle as a dot.** Rain streaks and snow flakes (`Particle.Shape`) are
  drawn by `SoftwareRenderer+Particles.swift` in Phase 5, which owns the renderer.
- **The server is still protocol 15 underneath.** `SeededProtocolFlags.swift` (removed 2026-12-11) kept the seeded server's bit
  layouts until Phase 6 (chunk 6.6) writes protocol 19; the client parses only protocol 19.
