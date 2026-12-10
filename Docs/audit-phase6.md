<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 6 audit: Server and playable map

Run on 10 December 2026 on Apple Silicon (arm64), macOS 27.2.1, Xcode 27.2, Swift 6.4.3,
swift-format 6.4.3. Retail data: `GameData/data1` (v1.11 `pak0`/`pak1`) and `GameData/Portals` (`pak3`),
all SHA-256 checked. Source release: `hexen2/H2MP/code`. The differences this phase acts on are in
`Docs/differences-phase6.md`; decisions D-25 to D-28 are in the design doc.

## Tests

| Id | Result | Evidence |
| --- | --- | --- |
| T6.1 | Pass | `RetailTraceTests` "Every hull, chosen by field and by size, traces demo1 as C does": 96 traces (eight moves through `demo1` for a box of each of the six hulls' sizes, the hull named by the mover's `hull` field and then chosen by size) equal `Reference/Fixtures/traces.demo1.tsv` in fraction, end, plane normal, solid flags and entity hit, bit for bit. `Reference/verify_traces.py` (run by `Scripts/parity.sh`) captures them again from C's `SV_Move` and finds the pin unchanged |
| T6.2 | Pass | `WorldBuiltinTests` (ledger L-14, re-enabled): `droptofloor` lands an archer and fails in solid, `walkmove` steps a grounded monster and refuses one in the air, `movetogoal` closes on its goal by at most the distance given; `checkclient` and HeXen II's three-argument `aim` too |
| T6.3 | Pass | `PusherTests` (ledger L-12): a Blackmarsh door carrying two riders moves them both, and when the second is wedged the door, its clock and the first rider go back and `door_blocked` reverses it. `PushPullTests`: a player running into one of Blackmarsh's `MOVETYPE_PUSHPULL` barrels walks it 4.18 units along the push through `obj_push`; a still player, or a barrel of mass 1000, does not move it |
| T6.4 | Pass | `ScriptedPlayTests` "T6.4" (ledger L-10): the Paladin's first 120 ticks of Blackmarsh, 157 rows of player state (the view model's light included, D-28), equal to the C capture `Fixtures/play/demo1-opening.play.tsv`. The tolerance is 1/32 unit; the largest difference is 0 |
| T6.5 | Pass | `ScriptedPlayTests` "T6.5": the route script fights, dies, restarts and walks `demo1-exit.route`; the player touches `trigger_once` 148, `trigger_multiple` 207 and the `trigger_changelevel` 175 at host frames 587, 629 and 641, as C does |
| T6.6 | Pass | `ScriptedPlayTests` "T6.6": all 677 rows of that run equal C's, the level change included, so both engines enter `demo2` with the same health, mana, experience, weapon, flags and inventory. `Reference/verify_play.py` runs the scripts in C and through `hexentool play` and finds 0 differences |
| 6.7 | Pass | `ScriptedPlayTests` "Hub travel": the Crusader goes to `demo2` and back with `changelevel2`; 301 rows equal C's, and `demo1` comes back with its own clock (5.85 s, not a fresh 1.45 s) |

## Phase items

| Id | Result | Evidence |
| --- | --- | --- |
| A6.1 | Clean | `CollisionWorld`, `AreaTree`, `HullTree` and `HullTrace` take the map, the collision field offsets and the `EntityStore` they are given; none holds or takes a `VirtualMachine`, a client or the host. The only setting they read, `sys_quake2`, is pushed into `CollisionWorld.rotatesBrushModels` by the server when its settings change |
| A6.2 | Clean | `TouchRemovalTests` (ledger L-13): a `multi_touch` trigger that kills the next trigger in the same area list during the walk; the walk goes on, skips the freed trigger and never runs it. `touchLinks` walks a copy of each list and checks each trigger is still linked and still overlapping before it runs |
| A6.3 | Clean | `HexenClient` depends on `HexenAssets`, `HexenCommands` and `HexenFoundation` only (`Package.swift`); the renderers and the app's sources do not import `HexenServer`. Only `HexenHost`, `hexentool` and tests do. `EffectStart`, which both ends need, moved from the client to `HexenFoundation` |
| 6.8 | Pass | `ScriptedPlayTests` "Monsters see the lit player and bite as in C": the Paladin walks up to Blackmarsh's yellow spiders; 443 rows equal C's `Fixtures/play/demo1-fight.play.tsv`, health falls from 72 to 62.67 in nine bites on the same frames, and every row carries the view model's light (D-28) |
| 6 gate | Pass | T6.6: both engines enter `demo2` in the same state; played in the app, the player walks and stops, monsters see, attack and die, and the player dies |

## Standard audit

| Id | Result | Evidence |
| --- | --- | --- |
| S1 | Clean | `Scripts/verify.sh` exits 0: engine package and app, Debug and Release, arm64 only, 0 compiler warnings, with SwiftQuake `main` (eaab9c4) merged: window sizing and spatial sound (`Docs/SEED.md`) |
| S2 | Clean | `swift format lint --strict --recursive Engine App AppTests` reports nothing |
| S3 | Clean after fixes | No `try!`, `as!`, `fatalError`, `preconditionFailure`, `@unchecked Sendable`, `nonisolated(unsafe)` in the files this phase added or changed. Three force unwraps in the new play and trace tests were replaced with `HexenNumber.value(of:)` |
| S4 | Clean | Move types, solid kinds and clip hulls are enums (`MoveType`, `SolidKind`, `ClipHull`); entity and update flags are option sets (`EntityFlags`, `UpdateFlags`); a wrapped clip child is the `nil` contents (D-26), a missed trace has no entity (`TraceResult.entity: EntityID?`) |
| S5 | Clean | Changed files cite Raven's files (`WORLD.C`, `SV_PHYS.C`, `SV_MOVE.C`, `SV_USER.C`, `SV_MAIN.C`, `HOST.C`, `HOST_CMD.C`, `PR_CMDS.C`, `CL_INPUT.C`, and the HexenC sources `DOORS.HC`, `OBJECT.HC`, `STATS.HC` in tests) |
| S6 | Clean after fixes | No changed file is over 300 lines: `CollisionWorld.swift` reached 304 and its leaf search moved to `CollisionWorld+Leaves.swift` (272 now). Fourteen functions were over 40 lines and were split, among them `writeEntities` (62), `changes` (56), `HullTrace.check` (53, its floating-point order kept), `GameServer.init` (49) and `hexentool`'s `run` (48). Four remain over 40 as tables or flat dispatch: `ServerFields.init` and `ServerGlobals.init` (one field per line), `EffectStart.write` (a case per effect kind) and `LevelBuiltins.perform` (a case per builtin) |
| S7 | Clean | A bad `hull` number throws naming it; a play capture that does not match names the row, column and both values; a stalled route names the waypoint and position, in C and in Swift |
| S8 | Clean | Tests cover success, limits (all six hulls, a wedged door rider, a barrel too heavy to push, a trigger freed mid-walk) and the quirks kept on purpose (wrapped clip links, D-26; zero friction, D-27). Ledger rows L-10 to L-14 are re-enabled and pass; no `.disabled` mark names Phase 6. The package and app hold 419 tests (399 at Phase 5), 42 of them parked for later phases |
| S9 | Clean | Every new or changed file starts with `SPDX-License-Identifier: GPL-2.0-or-later`. No retail bytes are committed: the play and trace fixtures are numbers the engines print (positions, fractions, class names). The C reference changes are a patch (`80-play-trace.patch`) and harness files (`capture_play.c`, `capture_traces.c`) |

## Found and fixed by this audit

| Finding | Fix |
| --- | --- |
| `sys_quake2` was registered but never read: setting it to 0 left turned brush models traced turned (chunk 6.1) | `ServerVariable.quake2Features` and `CollisionWorld.rotatesBrushModels`; `BrushRotationTests` |
| The Swift hull walk cited a decision D-25 that was never recorded | Recorded as D-26; the comments cite it |
| The play log and C's contact list looked for `func_door` and `func_button`, names that doors and buttons drop when they spawn | Both look for `door` and `button` too; the pinned contacts did not change |
| Force unwraps in new tests (S3) | Replaced |
| Fourteen functions over 40 lines and one file over 300 (S6) | Split; the play and trace parity tests still match C |
| Played in the app, the player slid as on ice: the original game's `PlayerPreThink` stores 0 in `friction` every frame and the v1.12 `SV_UserFriction` multiplies by it. The C reference did the same, so parity never saw it | A `friction` of 0 counts as 1 for the original game's program, in Swift and in C (D-27). The Phase 4 demos were recorded again from C; crusader-village1's script reaches the barrier with `noclip`; the T4.8 frame counts and T5.5 screen digests were taken again after `verify_replay.py` and `verify_frames.py` found C and Swift equal |
| Played in the app, monsters never noticed the player: the client never set `cl.light_level`, so every move reported 0 light and `get_visibility` (MG_AI.HC) failed. The C play capture drew nothing and also sent 0 | `GameClient.measureViewLighting` ports `R_DrawViewModel`'s lighting; the C play capture runs `R_DrawViewModel` (D-28); the play table records `light`; `demo1-fight` added |
| The server never loaded `strings.txt`, so the first `getstring` (a door's, trigger's or puzzle's message) stopped the level with `PF_GetString: index >= pr_string_count(0)` | `LevelSpawner` loads it into each level's machine before anything spawns (`PR_LoadStrings`); `LevelResourceProvider.localizedStrings` |

## Notes

- **Left for later phases.** The client commands `status`, `tell`, `kick`, `ping` and `ban` pass the server's
  allow-list but do nothing yet (Phase 9, with remote players); the `sv_edicts` dump and the loading
  plaque's progress are Phase 8's. Hub levels are held in memory; Phase 8 writes them to disk.
- **C behaviour not reproduced.** A `hull` field outside 1–6 makes C read past the brush model's hulls;
  Swift throws. The other deviations, each harmless to play, are listed in `Docs/differences-phase6.md`.
