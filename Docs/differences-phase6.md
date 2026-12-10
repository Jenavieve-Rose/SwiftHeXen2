<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 6 differences: HeXen II against WinQuake

Chunk 6.1. `World.c`, `SV_PHYS.C`, `SV_MOVE.C`, `SV_USER.C` and `SV_MAIN.C` of `hexen2/H2MP/code` were
compared with WinQuake 1.09 (`Quake_Mac/Quake/WinQuake`) with `diff -w`, after dropping carriage returns
and id's licence header, together with the parts of `HOST.C` that cut a frame into server ticks. The
server was adapted before this record was written, so the table says how the Swift server already
handles each change. Changes that only swap `fabs` for `fastfabs` (which clears the sign bit and gives the
same result), `Q_memset` for `memset`, add Visual SourceSafe headers and logs, rename locals, add debug
messages under `#if 0` or in comments, or change a console message's wording are not listed.

Raven's project defines `QUAKE2RJ` and `RJNET` in every configuration, so the `#ifdef QUAKE2RJ` and
`#if RJNET` branches below are the ones the game ran. `QUAKE2` is not defined: code under it is dead.

The **Port** column says how the Swift server (`Engine/Sources/HexenServer` unless another module is
named) follows HeXen II. **Keep** means WinQuake's behaviour, which the seeded Swift code had, is still
right. **Not implemented** says plainly what the Swift code leaves out. Intentional departures are
listed at the end.

## `World.c`: hulls

| Difference | Port |
| --- | --- |
| `SV_HullForEntity` takes a fifth argument, `move_ent`. When it has a nonzero `hull` field, hull `hull - 1` of the brush model is used. Its null test never fires, so a bad number reads past the six hulls | `CollisionWorld.hull(of:boxMinimum:boxMaximum:moving:in:)` and `ClipHull`. Swift tests the float before truncating, as C does, but throws `programError("hull N is null")` for a hull outside 1–6 where C reads past the array |
| Otherwise the box size picks one of six hulls: point (width under 3), pentacle hull 4 (width up to 8, only when the world's `spawnflags & 1`), crouching player hull 3 (width up to 32 and height up to 28), player hull 1 (width up to 32), golem hull 5. Hull 2 is never chosen by size | `MapHulls.hull(forBoxSize:allowsPentacleHull:)`; `MapHulls` builds the point hull and clip hulls 1–5 for every submodel |
| The monster offset fix: when `move_ent` has `FL_MONSTER`, the x and y of the hull offset (`clip_mins - mins`) are zeroed before the origin is added, so a monster's test box is never shifted sideways | `CollisionWorld.hull(...)`, the `.monster` test |
| Which entity is `move_ent`: `SV_Move` passes `passedict` for the world clip; `SV_ClipToLinks` passes the entity being clipped against (`touch`), so a door's own `hull` and flags pick its hull | `CollisionWorld.move` (`moving: passing`) and `clipToLinks` (`moving: touch`) |
| `SV_HullPointContents` and `SV_RecursiveHullCheck`: the contents test is stored in a local and the midpoint is computed in `WackyBugFixer`, with the same arithmetic; a water-only test is commented out | Keep (`HullTrace.swift`, `HullTree.swift`) |

## `World.c`: traces, linking and contents

| Difference | Port |
| --- | --- |
| `SV_ClipMoveToEntity`: the rotated-brush trace is no longer under `#ifdef QUAKE2` but under the cvar `sys_quake2` (default 1), and applies only when an angle exceeds 1 degree | `CollisionWorld.clipMove` and `CollisionWorld+Rotation.swift`, switched by `CollisionWorld.rotatesBrushModels`, which the server sets from `ServerVariable.quake2Features` (`BrushRotationTests`) |
| `SV_LinkEdict` (`QUAKE2RJ`): a `SOLID_BSP` entity with any nonzero angle gets a cube for its absolute box, as far as its farthest bound on every axis | `CollisionWorld.absoluteBounds` |
| `SV_PointContents` (`QUAKE2RJ`): the current contents (`CONTENTS_CURRENT_0` to `CURRENT_DOWN`) read as water; `SV_TruePointContents` does not convert | `CollisionWorld.pointContents` and `truePointContents` |
| `MOVE_WATER` (kept in the file-static `move_type` by `SV_Move`): after each hull trace, an end point that is not in water gives fraction 0 and the start point, in the hull's own frame, before the offset is added back | `CollisionWorld.clipMove`, `kind == .water` |
| `MOVE_PHASE` clips only against `SOLID_BSP` entities, as `MOVE_NOMONSTERS` does, and gets the missile's 15-unit box against monsters | `CollisionWorld.clipToLinks` and `move` |
| `SV_TouchLinks` stops walking a trigger list whose link became null under it ("my area got removed") | Swift walks a copy of the list instead (see Documented deviations) |

## `SV_PHYS.C`: move types

| Difference | Port |
| --- | --- |
| `SV_Physics`: `MOVETYPE_PUSHPULL` runs `SV_Physics_Step`; `MOVETYPE_BOUNCEMISSILE` (always, not only under `QUAKE2`) and `MOVETYPE_SWIM` run `SV_Physics_Toss`. `SV_Physics_Follow` is under `#ifdef QUAKE2`, so `MOVETYPE_FOLLOW` is not compiled and a follow entity ends the game with "bad movetype" | `ServerRuntime.runPhysics(of:)`; `.follow` falls to the `default` case and throws `programError` |
| Move chains: before an entity moves, its origin and angles are saved when `movechain` is set; afterwards up to 10 chained entities move by the same amount (turning too with `FL_MOVECHAIN_ANGLE`), without relinking, and each runs `chainmoved` when the origin moved | `runPhysics(machine:)` and `moveChain(of:from:first:machine:)` |
| `SV_PushEntity`: `FLYMISSILE` and `BOUNCEMISSILE` trace as `MOVE_MISSILE`; after the trigger and not-solid test, `SWIM` traces as `MOVE_WATER`. A `BOUNCE` entity whose trace is all or start solid does not move, gets fraction 0, and returns before relinking and impact | `ServerRuntime.pushEntity(_:by:machine:)` |
| `SOLID_PHASE` in `SV_PushEntity`: when the trace hits a monster or a `MOVETYPE_WALK` entity, the move is traced again as `MOVE_PHASE`; the entity is put at the first impact point, `SV_Impact` runs there, then it goes to the phased trace's end, links and runs the second impact as usual | `pushEntity`, the `.phase` branch |
| `SV_Physics_Toss`: no gravity for `BOUNCEMISSILE` and `SWIM` either. `BOUNCEMISSILE` bounces with backoff 2 and never comes to rest; a phased one that hits a monster or walking entity returns before the bounce | `ServerRuntime.runToss` |
| `SV_Physics_Step`: the landing sound becomes `fx/thngland.wav` behind `!ent->v.flags & FL_MONSTER`, which is always 0, so it never plays | `ServerRuntime.runStep` plays no sound (comment records why) |
| `SV_CheckWaterTransition`: the splash is `misc/hith2o.wav` | `checkWaterTransition` |
| `SV_Physics_Client`: `MOVETYPE_FLY` and `MOVETYPE_SWIM` run `SV_CheckWater`, `SV_FlyMove`, then `SV_FlyExtras` | `ServerRuntime.runClientPhysics` |
| `SV_FlyExtras`: a flying player keeps `FL_ONGROUND` and bobs by `hoverz` (steps of 0.4) while its climb is within ±6; otherwise the climb loses a tenth of `sv_player`'s vertical speed, the last client read, not the entity's own | `flyExtras`, which reads `currentPlayer` as C reads `sv_player` |
| `SV_FlyMove` and `SV_WalkMove`: only commented-out code | Keep |
| `SV_CheckVelocity` NaN messages and `SV_CheckStuck` messages move to the developer console | Keep (`print`) |
| `sv_flypitch` (20) and `sv_walkpitch` (0) are registered; their only readers in `Cl_parse.c` are commented out | Registered in `ConsoleVariable+Server.swift`; nothing reads them, as in C |

## `SV_PHYS.C`: pushers

| Difference | Port |
| --- | --- |
| `SV_Physics_Pusher` (`QUAKE2RJ`): a pusher with any angular velocity runs `SV_PushRotate`, otherwise `SV_PushMove (ent, movetime, true)`. The new `update_time` argument is always true, so `SV_PushMove` behaves as WinQuake's | `ServerRuntime.runPusher`; `pushMove` as WinQuake's |
| `SV_PushRotate` (the second copy; the first is commented out): moves and turns the pusher and advances `ltime`, then for each entity that rides it or is stuck in its new bounds (skipping push, none, noclip and follow), pushes it by the move plus the turn of its box centre about the pusher's origin, up to 13 tries, adding the turn's yaw to the rider each try. The slave (`aiment`) code is commented out | `ServerRuntime+PushRotate.swift` (`pushRotate`, `tryTurns`, `testMove`), including C's quirk that every try pushes by the full move while winding the origin back by the previous try's vector |
| `SV_PushRotate` when blocked: point entities never block and corpses are crushed flat as in `SV_PushMove`; otherwise the rider and the pusher (origin and angles) go back, `ltime` is wound back, `blocked` runs, and every moved rider goes back with its yaw turned back | `turnBlocks`, `undoPush` and the restore loop in `pushRotate` |

## `SV_MOVE.C`: monsters

| Difference | Port |
| --- | --- |
| `SV_CheckBottom` sets the monster's `hull` to 0 around each point trace, so the monster offset rules cannot shift them; the hull-size version above it is commented out | `ServerRuntime.hasGroundBelow` |
| `SV_movestep` takes `noenemy` (no height change toward the enemy, one try) and `set_trace` (each trace is copied into the `trace_*` globals by the new `set_move_trace`) | `MonsterStep`, `moveStep`, `setTraceGlobals`; HexenC reaches both arguments through the builtins in `ServerRuntime+WorldBuiltins.swift` |
| `SV_movestep`: a flier or swimmer with `FL_NOZ` or `FL_HUNTFACE` takes the walking branch. The `FL_HUNTFACE` height rule inside the flying branch is therefore never reached | `moveStep`; the dead rule is not ported |
| `SV_movestep`, swimmers: a target out of the water keeps the current height; that single trace fails the move at once if it is blocked or ends out of the water. WinQuake tested the water only after a full move | `flyStep` |
| `SV_StepDirection` passes `set_trace` when the monster has `FL_SET_TRACE` | `stepDirection` |
| `SV_NewChaseDir` computes `deltaz` and never uses it | Keep (`ServerRuntime+ChaseDirection.swift`) |
| `SV_MoveToGoal` clears `trace_plane_normal`, returns 0 or 1, and tries the step before drawing `rand()`: a new chase direction follows a failed step, or one step in four that succeeded. WinQuake drew `rand()` first | `ServerRuntime.moveToGoal` |

## `SV_USER.C`: player movement

| Difference | Port |
| --- | --- |
| `SV_UserFriction`: friction is scaled by the player's `friction` field, which triggers change; the drop-off trace runs with `hull` set to 0 | `applyFriction` in `ServerRuntime+PlayerMove.swift` |
| `SV_SetIdealPitch`: skipped while flying; the six traces run with `hull` set to 0. `SV_WriteClientdataToMessage` calls it for `sv_player`, the last client read, whichever client is being sent | `setIdealPitch`, called with `currentPlayer` in `writeClientData` |
| `sv_maxspeed` defaults to 640 (WinQuake 320); `sv_idealrollscale` (0.8) is added for the client | `ServerSettings` (`.maximumSpeed`); `sv_idealrollscale` in `ConsoleVariable+Server.swift` |
| `SV_WaterMove`: the wished speed is scaled by class: demoness 0.5, every class but the paladin 0.7, the paladin by level (1: 0.75, 2: 0.8, 3–4: 0.85, 5–6: 0.9, 7–8: 0.95, above: 1) | `waterMove` and `swimmingShare` in `ServerRuntime+SwimMove.swift` |
| New `SV_FlightMove`: water friction and acceleration toward the view's forward, right and up, with no sinking and no class share; `SV_ClientThink` runs it for `MOVETYPE_FLY` when not in water | `flightMove`, dispatched by `think(client:machine:)` |

## `SV_USER.C`: client messages

| Difference | Port |
| --- | --- |
| `SV_ReadClientMove`: button bit 4 sets or clears `FL2_CROUCHED` in `flags2`; under `QUAKE2RJ` a trailing byte is stored in `light_level` | `readMove` in `ServerRuntime+Clients.swift` |
| `SV_ReadClientMessage`: `clc_inv_select` stores a byte in `inventory`; `clc_frame` stores the acknowledged frame and sequence | `readMessages` |
| `playerclass` joins the commands a client may run | `runClientCommand`. `status`, `tell`, `kick`, `ping` and `ban` pass the check but do nothing yet, as in the *Quake* seed: they matter only with remote players, and Phase 9 implements them |

## `SV_MAIN.C`: sounds and effects

| Difference | Port |
| --- | --- |
| New `SV_StartParticle2` (box and velocity range as floats), `SV_StartParticle3` (box of bytes) and `SV_StartParticle4` (radius), each with colour, count and effect, dropped when the datagram is nearly full | `particle2`, `particle3`, `particle4` in `ServerRuntime+HexenBuiltins.swift` |
| New `SV_StopSound` and `SV_UpdateSoundPos` (`svc_stopsound`, `svc_sound_update_pos`) | `stopSound`, `updateSoundPosition` |
| `SV_StartSound`: `misc/null.wav` stops the channel instead; a sound number above 255 sets the attenuation bit and sends `number - 255`. The distance-limited version is under `#if RJNETa`, which is never defined, so `sv_sound_distance` does nothing | `startSound` in `ServerRuntime+MessageBuiltins.swift`; the variable is registered only |
| `sv_ce_scale` and `sv_ce_max_size` limit which clients get effects | `ServerRuntime+HexenBuiltins.swift` (`settings[.effectScale]`, `sv_ce_max_size`) |
| New console command `sv_edicts` writes every edict's think, touch and use to a file | Not implemented yet: the name is only in `CommandInterpreter+Catalogue.swift`. A debugging dump that no gate needs; Phase 8 adds it with the other file-writing commands |

## `SV_MAIN.C`: entity updates (protocol 19)

| Difference | Port |
| --- | --- |
| `SV_WriteEntitiesToClient` is commented out; `SV_PrepareClientEntities` replaces it. Each update opens with `svc_reference` (frame, sequence); the frame and sequence advance from the client's `clc_frame`, an acknowledged frame becoming reference frame 0 | `writeEntities` in `ServerRuntime+EntityUpdates.swift`; `ClientReferenceFrames.advance` in `EntityNetworkState.swift` |
| The visibility point is the `cameramode` entity's origin when one is set | `writeEntities` |
| An entity whose `effects` equal `EF_NODRAW`, or (except the client's own) without a model or outside the visible leaves, is dropped: listed in `svc_clear_edicts` if the reference has it, else skipped | `isHidden`, the removal list |
| `sv_update_player`, `sv_update_monsters`, `sv_update_missiles` and `sv_update_misc` send each category only every n-th sequence; an entity not due keeps its reference state | `isDue` |
| Deltas are against the reference frame, or the baseline for an entity not in it. `ClearCount` and `CLEAR_LIMIT` (2): an entity not yet acknowledged twice since it was cleared is sent from zero with `U_CLEAR_ENT` | `writeEntities`, `ClearCounts`, `ClientReferenceFrames.clearLimit` |
| Fields: skin with `drawflags`, scale with `abslight`, colormap, frame, effects, a short model index, `U_MOREBITS2`; `U_NOLERP` for `MOVETYPE_STEP`. A `FL_CLASS_DEPENDENT` model's name gets the client's class digit 5 characters from its end. Flags in the top byte end the game (`Host_Error`). At most `MAX_CLIENT_STATES` entities a frame | `changes(of:from:into:client:machine:)`, the class-dependent model lookup and `writeUpdate` |
| `SV_SendClientDatagram`: buffer of `NET_MAXMESSAGE`; the client's own datagram is appended when it fits | `sendDatagram` in `ServerRuntime+Send.swift` |
| `SV_CreateBaseline`: player slots get model 0; scale, drawflags and abslight are added; the model index is a short; `ClearCount` is set to 99 | `createBaselines` in `ServerRuntime+Entities.swift`; `ClearCounts.markBaseline` |

## `SV_MAIN.C`: client data

| Difference | Port |
| --- | --- |
| `SV_WriteClientdataToMessage`: fields are sent when they differ from the client's copy of last frame (`old_v`), all of them when `send_all_v` is set. `idealroll` is added; items, health, ammunition and `SU_INWATER` are no longer sent; the weapon model is a short; `SU_ONGROUND` is sent when on ground | `writeClientData`, `writeViewData`, `changedViewFields` in `ServerRuntime+ClientData.swift` |
| A rolling refresh, in static variables shared by all clients, forces one of twelve fields every third call | `clientDataRefresh` on the runtime |
| `svc_update_inv` with the `SC1_*` and `SC2_*` bits of the status fields that changed (all on `send_all_v`), to the reliable message, including the objective masks `info_mask` and `info_mask2` | `statusUpdate` in `ServerRuntime+StatusUpdate.swift` |

## `SV_MAIN.C`: level start and sign-on

| Difference | Port |
| --- | --- |
| `SV_SendServerinfo`: version 1.12; the king of the hill in deathmatch; the level title from `strings.txt` by `message` number, else `netname`; the CD track from `sv.cd_track` and `svc_midi_name` | `sendServerInfo` and `levelTitle` |
| `SV_ConnectClient` runs no `SetNewParms` and sets `send_all_v`; `SV_SaveSpawnparms` runs no `SetChangeParms` | `connectClient`, `saveSpawnParameters`, `ClientSlot.sendsAllStatus` |
| `SV_ModelIndex`: a model not precached prints a message and returns 0 instead of `Sys_Error` | `ServerRuntime.modelIndex(of:)` |
| `SV_SpawnServer`: skill is `skill + 0.1` truncated, 0 to 4; after a `changelevel` the players are saved first (`SaveGamestate (true)`); `max_temp_edicts` free edicts with `freetime` -999 follow the client slots; the `randomclass` global is set; `changelevel_issued` is cleared at the end | `GameServer` (skill), `GameServer+Hub.swift`, `EntityStore+Allocation.swift` in HexenVM, `SpawnHost` |
| `SV_SpawnServer` drives the loading plaque's progress (`loading_stage`, `D_ShowLoadingSize`) | Not in the server: the plaque is Phase 8's |
| `SV_SpawnServer`'s `memset (&sv, …)` is commented out, but `Host_ClearMemory` just before it still clears `sv` | Keep |

## `HOST.C`: the 20 Hz tick

| Difference | Port |
| --- | --- |
| `Host_FilterTime` clamps a frame to 0.05 s only when `sys_adaptive` (default 1, archived) is 0. `_Host_Frame` (`FPS_20` is not defined) then runs the server and client in ticks of at most 0.05 s; a remainder under a tick is carried into the next frame by moving `oldrealtime` back, and a frame over 1 s runs one tick | `HostClock` in HexenHost (`advance`, `planTicks`); `ConsoleVariable.adaptiveTick` |

## Documented deviations

| Deviation | Where |
| --- | --- |
| `cameramode` is an entity, and C writes it in `svc_update_inv` as a byte of the entity's offset; Swift sends 1 for any camera and 0 for none | `ServerRuntime+StatusUpdate.swift` |
| `SV_TouchLinks` walks a copy of each trigger list and skips triggers removed or moved meanwhile, instead of Raven's null-link test | `ServerRuntime+Links.swift` (`touchLinks`) |
| `LoadGamestate` parses hub edicts past `sv.num_edicts` without counting them and leaves freed edicts linked; Swift grows the entity count and unlinks them | `GameServer+Hub.swift` |
| `PF_doWhiteFlash` calls the client's `V_WhiteFlash_f`; the server builtin does nothing | `ServerRuntime+HexenBuiltins.swift` |
| `PF_lightstylevalue` reads the client renderer's `d_lightstylevalue`; Swift computes it from the style pattern at server time | `lightStyleValue` in `ServerRuntime+HexenBuiltins.swift` |
| `SV_FlightMove` also resets the local client's pitch drift (`cl.nodrift`, `cl.driftmove`); the server cannot reach the client, so that is omitted | `flightMove` |
| The play capture skips drawing and `Draw_FadeScreen`'s random numbers (design doc D-25), but still runs `R_DrawViewModel` (D-28), so `cl.light_level` reaches every move as in the game; the scripted route uses `noclip` to reach the exit | `Reference/patches/50-replay-trace.patch`, `80-play-trace.patch`; the route's `play-steps.txt` |
| A `hull` field outside 1–6 makes C read past the brush model's hulls; Swift throws `programError("hull N is null")` instead | `CollisionWorld.hull(of:boxMinimum:boxMaximum:moving:in:)` |
| A hull trace through a wrapped clip child treats it as a leaf of unnamed, non-solid contents, as C's `while (num >= 0)` does; design doc D-26 | `HullTree.contents`, `HullTrace.swift` |
| The original game's `PlayerPreThink` sets the player's `friction` to 0 every frame, and the released v1.12 `SV_UserFriction` multiplies by it, so the player would slide as on ice. The original game never did; for its program (CRC 38488) a `friction` of 0 counts as 1, in the reference and in Swift (design doc D-27) | `applyFriction`; `Reference/patches/20-program-v111.patch` |
