<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 4 differences: HeXen II against WinQuake

Chunk 4.1. `Cl_parse.c`, `CL_MAIN.C`, `CL_DEMO.C`, `CL_TENT.C`, `cl_effect.c` (the client half),
`R_PART.C`, `VIEW.C` and `PROTOCOL.H` of `hexen2/H2MP/code` were compared with WinQuake 1.09
(`Quake_Mac/Quake/WinQuake`) with `diff -w`, after dropping carriage returns, together with the parts of
`HOST.C`, `SCREEN.C`, `R_MAIN.C`, `R_LIGHT.C` and `CL_INPUT.C` that a client frame reaches. Changes that
only swap string helpers, add licence headers, Visual SourceSafe logs or whitespace are not listed.

**Ported** means Phase 4 changes the Swift code to match; **phase N** means the difference belongs to
code another phase adapts; **not ported** says why. Everything ported is checked by
`Reference/verify_replay.py`, which records three demos in the C engine and compares their playback in
both engines: every record and message boundary, and the client state at each checkpoint frame.

## `PROTOCOL.H`: the messages

| Difference | Port |
| --- | --- |
| Protocol 19. Server messages 0–53: Quake's 0–34 (with `svc_updatecolors` 17 kept, `svc_sellscreen` 33 still defined) and 35–53: `particle2`, `cutscene`, `midi_name`, `updatepclass`, `particle3`, `particle4`, `set_view_flags`, `clear_view_flags`, `start_effect`, `end_effect`, `plaque`, `particle_explosion`, `set_view_tint`, `reference`, `clear_edicts`, `update_inv`, `setangle_interpolate`, `update_kingofhill`, `toggle_statbar` | Ported: `ServerCommand` names all 54; `ServerMessageParser` decodes each into a `ServerMessage` case (chunk 4.2) |
| Entity updates gain `U_MOREBITS2`, `U_CLEAR_ENT`, `U_COLORMAP`, `U_SKIN`, `U_EFFECTS`, `U_SCALE`, `U_DRAWFLAGS`, `U_ABSLIGHT`, `U_SOUND`, `U_MOREBITS2` and `U_NOLERP`; `svc_update` frames carry a sequence and reference frame | Ported: `UpdateFlags` (HexenFoundation), `ReferenceFrames` (chunk 4.3) |
| Client data: two status-change sets (`SC1_*`, `SC2_*`) of 64 bits replace `STAT_*` items for the player's status | Ported: `StatusChanges`, `PlayerStatus` (chunk 4.4) |
| `MAX_MODELS` and `MAX_SOUNDS` 512 (Quake 256); `MAX_EDICTS` 768; `MAX_LIGHTSTYLES` 64 | Ported (chunk 4.5) |
| `svc_finale`, `svc_cutscene` and `svc_sellscreen` show full-screen text or pictures | Parsed; drawing them is phase 7 (HUD and menus) |

## `Cl_parse.c`

| Difference | Port |
| --- | --- |
| `CL_ParseServerInfo` rejects a protocol or client count it does not expect with a console line and returns, leaving the client half set up | Not ported: the Swift client throws `ProtocolViolation`, which ends the connection or demo with a message naming the record; a half-set-up client is not a state worth reproducing |
| `CL_ParseServerInfo` reads `sv_kingofhill` in deathmatch, clears temp entities, effects and the reference frames | Ported (`startLevel`) |
| A model the precache names that is missing ends the parse | Ported as a thrown `MissingAssetError` (T4.6) |
| `CL_ParseUpdate`: `BE_ON` set first; reference from frame 0 or the baseline; `U_CLEAR_ENT` wipes the entity and its reference entry; a model change picks a random `syncbase`; `U_COLORMAP` and `U_SKIN` read a byte each; nonzero `colorshade` builds a translation; `U_NOLERP` snaps | Ported line for line (`applyUpdate`) |
| `svc_reference` / `svc_clear_edicts` rebuild the base frame and remove the listed entities | Ported (`ReferenceFrames`), including delta across a dropped or expired frame (T4.2) |
| `CL_ParseClientdata`: the items field is read only when bit 3 is set, and the client takes the value `3`-and-up quirk | Ported as written, with a comment |
| `svc_updatestat` in Quake checks the weapon model; HeXen II does not | Ported |
| `svc_setview` accepts any entity number | Not ported: Swift checks it against the entity limit and throws, since a bad number would index outside the table (audit A4.1) |
| `svc_time` | Ported; Swift also refuses a time that is not finite or is negative (A4.1) |
| `svc_signonnum` accepts any stage | Swift refuses a stage that does not move forward or is above 4 (A4.1) |
| `svc_setangle_interpolate` turns the view over an eighth of a second with C's own angle normalisation | Ported (`turnedAnEighth`) |
| `svc_update_inv` copies status fields | Ported (`StatusUpdate`) |
| `svc_plaque`, `svc_update_kingofhill`, `svc_toggle_statbar` | Ported into `HUDState` |

## `CL_MAIN.C`

| Difference | Port |
| --- | --- |
| `CL_RelinkEntities`: removal when `msgtime != mtime[0]` and not `BE_ON`; dynamic lights for `EF_MUZZLEFLASH`, `EF_BRIGHTLIGHT`, `EF_DIMLIGHT`, `EF_DARKLIGHT` (negative light) and `EF_LIGHT`, each drawing `rand()`; model-flag trails (18 kinds) and the dynamic lights that fireballs, acid balls and spit leave; `EF_NODRAW` skips drawing; `EF_ROTATE` moved to the renderer | Ported (`GameClient+Frame.swift`). `EF_ROTATE`'s bobbing and spin are drawn in phase 5 |
| `CL_SignonReply` sends `playerclass` at stage 2 and drops the loading plaque at stage 4 | Ported |
| `CL_DecayLights` runs only when signed on | Ported |
| `cl_prettylights` | Kept at its default of 1 |

## `CL_DEMO.C`

| Difference | Port |
| --- | --- |
| Playback paces as Quake's; `CL_Stop_f` writes `svc_disconnect`; intro-demo code is commented out | Ported unchanged from the Quake port (`DemoPlayer`) |

## `CL_TENT.C`, `cl_effect.c`, `R_PART.C`

| Difference | Port |
| --- | --- |
| Temp entities: Quake's set plus HeXen II's streams (lightning, sunstaff, color beams, ice, gaze, famine) and their sounds, up to 32 streams | Ported (`StreamSystem`, chunk 4.8) |
| `svc_start_effect` / `svc_end_effect`: 62 client effect kinds with their own entities (256), chunks, missiles, fountains, quakes, and teleport smoke | Ported (`ClientEffects`, chunk 4.7). The fountain's `SV_Move` line test is done against the client's world model |
| 29 particle kinds, including rain and snow volumes, with their own ramps and gravity; `R_DrawParticles` kills dead particles | Ported (`ParticleSystem`), with the same `rand()` draws in the same order |
| `R_RocketTrail` takes 18 trail kinds | Ported (`TrailKind`) |

## `VIEW.C`

| Difference | Port |
| --- | --- |
| No bob while flying (`movetype` 5); camera offset 1/32 on each axis; `V_BoundOffsets` 0–86 vertically | Ported (`ViewCalculator`) |
| Roll and pitch drift are skipped in camera mode; damage kick takes armour into account | Ported |
| The weapon's power mode copies the player's draw-flag light style | Ported |
| Intermission camera from the player entity with idle sway | Ported |
| `V_CalcPowerupCshift` from `artifact_active`: divine intervention, frozen, stoned (greyscale), invisibility, invincibility; `bf`, `df`, `wf` and `v_cshift` | Ported (`PaletteBlender`) |
| Status bar 46 lines tall | Ported into the field of view |

## Not reached by playback

| Difference | Port |
| --- | --- |
| Cutscene and finale drawing, the inventory bar, the plaque text | Phase 7 |
| Sound positions (`S_UpdateSoundPos`) | Ported in `SoundMixer`; audio parity is phase 6 |
