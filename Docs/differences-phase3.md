<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 3 differences: HeXen II against WinQuake

Chunk 3.1. `PR_EXEC.C`, `Pr_edict.c`, `Pr_cmds.c` and `PR_COMP.H` of `hexen2/H2MP/code` were compared
with WinQuake 1.09 (`Quake_Mac/Quake/WinQuake`) with `diff -w`, after dropping carriage returns, and
with the parts of `SV_MAIN.C`, `WORLD.C`, `MODEL.C` and `CL_EFFECT.C` that level spawning reaches.
Changes that only swap `Q_str*` helpers for the C library's, add licence headers, Visual SourceSafe logs
or whitespace are not listed.

**Ported** means Phase 3 changes the Swift code to match; **phase N** means the difference belongs to
code another phase adapts; **not ported** says why. Everything ported is checked by
`Reference/verify_spawn.py`, which compares the full spawn trace of seven levels with the C engine's
byte for byte (every spawn, builtin call, pointer store, global, edict field, precache, sign-on byte and
light style).

## `PR_COMP.H`: the instruction set

| Difference | Port |
| --- | --- |
| 105 opcodes instead of 66. New: `MULSTORE`, `DIVSTORE`, `ADDSTORE`, `SUBSTORE` on globals and through pointers (`_F`, `_V`, and `MULSTOREP_V`, which writes `c[0]` three times), `FETCH_GBL_F/V/S/E/FNC` (bounds-checked array reads), `CSTATE` and `CWSTATE` (cycling frame and weapon-frame states), `THINKTIME`, `BITSET`, `BITCLR` and their pointer forms, `RAND0/1/2` and `RANDV0/1/2`, `SWITCH_F/V/S/E/FNC`, `CASE`, `CASERANGE` | Ported: `Opcode` names all 105 (chunk 3.3); `VirtualMachine+HexenInstructions.swift` and `+Animation.swift` run them |
| `SWITCH_V`, `_S`, `_E` and `_FNC` end the level with "… not done yet!" | Ported as `Fault.unsupportedSwitch`, with the same text |
| `SWITCH_F`, `CASE` and `CASERANGE` jump relative to the statement | Ported: the decoder resolves them to absolute targets (`Opcode+Operands.swift`) |

## `PR_EXEC.C`: the interpreter

| Difference | Port |
| --- | --- |
| `OP_CALL1`… copy operand `b` into `PARM0` and, from `OP_CALL2`, `c` into `PARM1` before the call (HCC's register-style argument passing) | Ported (`performCall`) |
| `OP_STATE` sets `nextthink` to `time + 0.05`, the 20 Hz tick, not `0.1` | Ported |
| `RAND*` scale `rand()` by `1.0 / RAND_MAX`, with Visual C++'s `RAND_MAX` of 0x7fff | Ported (`HexenRandomGenerator`). The C reference had macOS's 0x7fffffff, which made every random number 65,536 times too small; `reference.h` now defines Visual C++'s value (see `Docs/audit-phase3.md`) |
| `FETCH_GBL_*` checks `i < 0 || i > G_INT(a - 1)`: the word before the array holds its highest index | Ported; an index outside throws `Fault.arrayIndexOutOfRange` |
| `MAX_STACK_DEPTH` 32, `LOCALSTACK_SIZE` 2,048, runaway limit 100,000 statements | Unchanged from WinQuake; kept |

## `Pr_edict.c`: loading and spawning

| Difference | Port |
| --- | --- |
| `PROGHEADER_CRC` 26905 (v1.12). The original game's programs have CRC 38488: only the system globals differ (v1.11 has four `modelindex_*` globals and no `cl_playerclass`) | Ported: `HexenProgram.SystemLayout` accepts either CRC and resolves system variables by name (chunk 3.2) |
| `PR_LoadProgs` copies `cl_playerclass` into the mission pack's global of the same name | Ported: `LevelSpawner` sets it when the program has it |
| `PR_LoadProgs`'s `maplist.txt` loop, which picks `progs2.dat` for ten of the original game's maps, is commented out in v1.12 | Ported as v1.11 ran it (D-17): `ProgramLibrary` chooses with HexenAssets' `ProgramMapList` and swaps programs on a map change (chunk 3.6). The v111 reference restores the loop (`patches/25-program-maplist.patch`) |
| `PR_LoadStrings` and `PF_GetString` (`localized_string`): 1-based lookups in `strings.txt` | Ported (`localizedString(number:)`) |
| `ED_Alloc` starts after the clients and `max_temp_edicts` (30) temporary edicts; `ED_Alloc_Temp` takes the first free temporary edict, else the one allocated longest ago, which it frees and clears | Ported (`EntityStore+Allocation.swift`, chunk 3.4) |
| `ED_Free` also sets `solid` to 0, `alloctime` to -1 | Ported (`freeEntity`) |
| `ED_ParseEdict`: case-insensitive `MIDI` and `CD` keys set the level's music before any field lookup; the `angle` rename writes `0 <yaw> 0` only once a field matched | Ported (`EntityFieldParser`, `LevelMusic`) |
| `ED_LoadFromFile` filters: `NOT_DEATHMATCH`, else `NOT_COOP`, else `NOT_SINGLE` plus the player class's flag (`NOT_PALADIN`…`NOT_THEIF`; class 5 counts as the necromancer), then `NOT_EASY`/`NOT_MEDIUM`/`NOT_HARD` with HeXen II's values (0x100–0x20000) | Ported (`LevelSpawner.excludedFlags`, chunk 3.7) |
| `ED_Print`, `ED_PrintEdicts`, `PR_Profile` print to the console | Not ported: console debugging, no game effect |
| `ED_Write`/`ED_ParseGlobals` for saves | Phase 8 (hub saves) |

## `SV_MAIN.C` (`SV_SpawnServer`) as far as `ED_LoadFromFile`

| Difference | Port |
| --- | --- |
| `current_skill = (int)(skill + 0.1)`, clamped to 0–4, written back to the `skill` variable | Ported (`Settings.effectiveSkill`) |
| `num_edicts` starts past the 30 temporary edicts, which are free with `freetime` -999 | Ported |
| The world gets `SOLID_BSP` and `MOVETYPE_PUSH`; the `randomclass` and `startspot` globals are set | Ported (`prepareWorld`) |

## `Pr_cmds.c`: builtins

The builtin table runs to slot 113: slots 0 and 39 are empty, 107–113 are `PF_Fixme`, and anything
higher is "Bad builtin call number". `Builtin` names every slot (chunk 3.5) and gives each a provider:
the virtual machine, the level, the world (Phase 6) or the server (Phases 4 and 6).

| Difference | Port |
| --- | --- |
| New pure builtins: `cos`, `sin`, `sqrt`, `vhlen`, `concatv`, `v_factor`, `v_factorrange`, `AdvanceFrame`, `RewindFrame`, `advanceweaponframe`, `getstring`, `spawn_temp`, `matchAngleToSlope` | Ported (`VirtualMachine+MathBuiltins.swift`, `+Animation.swift`, `+Builtins.swift`) |
| `rint` rounds with ±0.1 offsets, not ±0.5 | Ported |
| `ChangeYaw` returns the unclamped move | Ported |
| `remove` refuses the world and the clients | Ported |
| `setmodel` and `setsize` never rotate the box (`rotate = false; // FIXME`) | Ported |
| `setmodel` takes alias-model bounds computed from every vertex (`MODEL.C`), not WinQuake's ±16 | Ported (`LevelResources.swift`, both MDL versions) |
| Sprite bounds negate and halve the integer size, so a zero-size sprite spans +0, never −0 | Ported |
| `precache_*2` and `*4` run only when `registered` is set; `*3` also with `oem`; `precache_puzzle_model` and `setpuzzlemodel` name `models/puzzle/<name>.mdl` | Ported (`LevelBuiltins+Signon.swift`) |
| `lightstylestatic` sets one brightness, `a`–`z` | Ported |
| `makestatic` sends the model as a short and adds scale, draw flags and absolute light | Ported |
| `ambientsound` sends the sound as a short | Ported |
| `starteffect`/`endeffect` keep 256 server effect slots; a slot is reused when empty or its time is up, and `starteffect` returns the slot | Ported: the slots and their lifetimes (`EffectKind`, `LevelBuiltins+Effects.swift`). Sending the effect is Phase 6 (chunk 6.6) |
| `lightstylevalue` reads the client's animated light table | Phase 4: it is a client value |
| `tracearea`, `movestep`, `walkmove`, `checkbottom`, `movetogoal`, `findradius`, `aim`, `checkclient` | Phase 6 (chunk 6.5) |
| `traceline` clears the passing entity's `hull` for the trace; `droptofloor` and `pointcontents` use HeXen II's hull choice | Ported early (decision D-18): spawn functions on `demo1` call them, so spawning needs HeXen II's collision. `HexenServer/SpawnHost.swift`, `CollisionWorld.swift` |
| Particles, plaques, `stuffcmd`, `centerprint`, `setclass`, `updateInfoPlaque`, the sound builtins' messages | Phase 4 (client) and Phase 6 (server); at spawn time `sound` is only checked |

## `WORLD.C` and `MODEL.C` (pulled forward, D-18)

| Difference | Port |
| --- | --- |
| Six hulls, chosen by the moving entity's `hull` field or by size (point under 3 wide, the hydra up to 8 when the world allows it, crouch up to 32 wide and 28 high, player up to 32, else golem); monsters keep their sideways offset at zero | Ported (`CollisionWorld.hull(of:…)`, `MapHulls.hull(forBoxSize:…)`) |
| `SOLID_BSP` entities turned by more than a degree are traced in their own frame (`sys_quake2`) and linked with a cube around them | Ported (`CollisionWorld+Rotation.swift`) |
| `MOVE_WATER` and `MOVE_PHASE`, `SOLID_PHASE`; missiles and phasing movers get ±15 against monsters | Ported |
| Wrapped clip-node children in hulls 4 and 5 (D-15) | Phase 6 (chunk 6.2) still chooses the reading; no spawn trace reaches one |
