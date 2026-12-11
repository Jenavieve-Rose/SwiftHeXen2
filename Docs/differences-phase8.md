<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 8 differences: HeXen II's status bar, menus, screen, saves, sound and music against WinQuake 1.09

Chunk 8.1. This record compares `Sbar.c` (with `SBAR.H`), `Menu.c` (`MENU.H`), `Screen.c` (`SCREEN.H`),
`Host_cmd.c`, `SND_DMA.C`, `SND_MEM.C`, `SND_MIX.C` (`SOUND.H`) and `midi.c` (`midi.h`) in
`hexen2/H2MP/code` with the same files in WinQuake 1.09. The method was `diff -w` after stripping CRs and
licence headers. WinQuake has no MIDI, so `midi.c` is described in full. Where a difference reaches into
another file (`Cl_parse.c`, `cl_effect.c`, `KEYS.C`, `SND_WIN.C`, `cd_win.c`), that file is cited.

Not listed: the `Q_` wrappers (`Q_strcpy`, `Q_memset`, `Q_malloc`), the `$Header` and `$Log` blocks,
reworded comments, `#if 0` blocks, GL-only code, and console wording that has no behavioural effect.

Raven builds with `QUAKE2RJ` and `RJNET` defined and `QUAKE2` undefined, so only those branches are
described.

The record was written before the work and brought up to date at the Phase 8 gate. The Port column says
how the Swift code in `Engine/Sources` and `App/` handles each difference: **Done** (the files that have
it), **Keep** (an intended departure, citing its design decision, or behaviour that has no effect), or
**Not done** (the reason, and the phase that takes it). Phase 8's chunks were:

- 8.2 Input
- 8.3 Sound
- 8.4 Status bar
- 8.5 Menus
- 8.6 Plaques and intermissions
- 8.7 Hub saves
- 8.8 Music
- 8.9 Lifecycle

Network menus belong to Phase 9.

The client state the status bar needs is already in place. Phase 6 brought `cl.v` over `svc_update_inv`
into `HUDState.status` (`PlayerStatus`, with `StatusField` matching `SC1_*`/`SC2_*`). `HUDState` also holds
`intermission`, `plaque` (a 1-based `strings.txt` index), `kingOfHill` and the objective masks.

Phase 5 drew the primitives: the 512-glyph `conchars`, `Draw_SmallCharacter`/`String`, cropped pictures
and `Draw_FadeScreen` (`IndexedFramebuffer+HexenDrawing.swift`).

The assets layer reads several of the game's files:

- `strings.txt` as `StringTable`, 1-based
- `infolist.txt` as `ObjectiveList`
- `puzzles.txt` as `PuzzleNames`
- MIDI files as `MusicSequence`
- `fontsize.lmp` as `BigFontKerning`

`pr_string_index[n]` is 0-based by line, so C's index `n` is `StringTable` index `n + 1` throughout.

## `Sbar.c`: constants and state

`Sbar.c` is a rewrite, not an edit: nothing of Quake's status bar survives. Chunk 8.4 replaced the Swift
`StatusBar.swift` (Quake's, with `+Modern`, `+MissionPacks`, `+Scores`) with HeXen II's.

| Difference | Port |
| --- | --- |
| Bar heights: `BAR_TOP_HEIGHT` 46, `BAR_BOTTOM_HEIGHT` 98, `BAR_TOTAL_HEIGHT` 144, `BAR_BUMP_HEIGHT` 23 | Done (`StatusBarControls.swift`, `StatusBar.swift`) |
| Inventory limits: `INVENTORY_DISPLAY_TIME` 4, `INV_MAX_CNT` 15, `INV_MAX_ICON` 6 | Done (`InventorySelection.swift`) |
| Other constants: `STAT_MINUS` 10; ring bits `RING_FLIGHT` 1, `RING_WATER` 2, `RING_REGENERATION` 4, `RING_TURNING` 8 | Done (`StatusBar.swift`, `StatusBar+Artifacts.swift`) |
| Cvars: `barspeed` "5", `sbtemp` "5", `dm_mode` "1" (archived) | Done (`ConsoleVariable+Client.swift`, read in `GameSession.swift`); `sbtemp` is registered and unused, as in C |
| `BarHeight` and `BarTargetHeight` (floats, both 46 at `SB_Init`), `inv_order[]`/`inv_count`/`inv_startpos`, `inv_flg`, `InventoryHideTime`, `ChainPosition`, `sb_ShowInfo`, `sb_ShowDM` | Done (`StatusBarControls.swift`, `InventorySelection.swift`, `StatusBarMotion.swift`; client-side state, not saved) |
| Armour class tables, indexed by class (Paladin, Crusader, Necromancer, Assassin, Demoness): `AmuletAC` {8,4,2,6,6}, `BracerAC` {6,8,4,2,2}, `BreastplateAC` {2,6,8,4,4}, `HelmetAC` {4,2,6,8,8} | Done (`PlayerStatus+ArmorClass.swift`) |
| `SB_Init`: the WAD pictures `num_0`–`num_9`, `num_minus`, `num_colon`, `num_slash`; Quake's weapon, ammo, item, face and scoreboard pictures are gone | Done (`StatusBar.swift`) |
| `SB_Init` registers `+showinfo`/`-showinfo`, `+showdm`/`-showdm`, `invleft`, `invright`, `invuse`, `invoff`, `toggle_dm`; `+showscores` is gone | Done (`LocalGame+StatusBar.swift`, `GameClient+StatusBar.swift`) |
| `SB_Changed`, called from `Cl_parse.c` when a `SC1_STAT_BAR` (`0x01ffffff`) field changes, only marks the bar for redraw | Keep (Swift redraws every frame) |
| `SB_InvChanged`, called when a `SC1_INV` (`0x01fffc00`) field changes, rebuilds `inv_order` from the 15 counts `cnt_torch`… and keeps the selected item if it is still held; `SB_InvReset` (from `CL_ClearState`) empties it | Done (`InventorySelection.swift`, `GameClient+StatusBar.swift`) |
| `SB_ViewSizeChanged` (from `SCR_SizeUp_f`/`SizeDown_f`): target height 46, or -23 at `viewsize` ≥ 110 or in intermission | Done (`StatusBarControls.swift`, `GameClient+StatusBar.swift`) |

## `Sbar.c`: drawing

All the positions below are relative to `x + ((vid.width - 320) >> 1)` and `y + vid.height - (int)BarHeight`.
Pictures come from `gfx/` through `Draw_PicCropped` or `Draw_TransPicCropped`, so they are clipped at the
bar's sliding edge.

| Difference | Port |
| --- | --- |
| `SB_Draw` returns while `intro_playing` or when the console fills the screen | Done (Phase 10): `ScreenOverlay.swift` tests both; `playdemo t9` sets `GameClient.isIntroPlaying` (`LocalGame+Demo.swift`), which `HUDState.isIntroPlaying` carries; `MissionPackIntroTests` |
| `BarHeight` slides toward `BarTargetHeight` by `diff * barspeed * host_frametime` a frame, at least 0.5 | Done (`StatusBarMotion.swift`, `ScreenOverlay.swift`) |
| `BarHeight < 0`: `DrawFullScreenInfo` instead of the bar | Done (`StatusBar.swift`, `StatusBar+Panel.swift`) |
| Top bar: `topbar1` at (0,0) and `topbar2` at (160,0); transparent bumps `topbumpl` (0,-23), `topbumpm` (138,-8), `topbumpr` (269,-23) | Done (`StatusBar.swift`) |
| Blue mana: clamped to 0..`max_mana`; `"%03d"` small string at (201,22); when non-zero, `bmana` at (190, 26 - (int)(mana*18.0/max + 0.5)), then `bmanacov` at (190,27) | Done (`StatusBar.swift`) |
| Green mana: the same at x 243 (string) and 232 (`gmana`, `gmanacov`) | Done (`StatusBar.swift`) |
| Health: `Sbar_DrawNum (58, 14, health, 3)`, clamped below at -99 | Done (`StatusBar.swift`) |
| Health chain, `SetChainPosition`: target `health * 195 / max_health`; moves at `diff * 5 * frametime`, at least 0.5, and stops within 0.1 | Done (`StatusBarMotion.swift`) |
| Chain drawing: `hpchain` trans at (45 + ((int)ChainPosition & 7), 38); `hpgem` trans at (45 + ChainPosition, 36); `chnlcov` at (43,36); `chnrcov` at (267,36) | Done (`StatusBar.swift`) |
| Armour class: `Sbar_DrawNum (105, 14, CalcAC(), 2)` | Done (`StatusBar.swift`, `PlayerStatus+ArmorClass.swift`) |
| `CalcAC`: class from the `cl_playerclass` cvar (out of range counts as Demoness); for each armour piece > 0, adds its table value plus `armor / 5` | Done (`PlayerStatus+ArmorClass.swift`) |
| Selected artifact icon at (144,3) through `DrawBarArtifactIcon` | Done (`StatusBar.swift`, `StatusBar+Artifacts.swift`) |
| `BarHeight > 46`: `DrawLowerBar`; then `DrawArtifactInventory`, `DrawActiveRings`, `DrawActiveArtifacts` | Done (`StatusBar.swift`, `StatusBar+Artifacts.swift`) |
| Overlays: with `sb_ShowDM`, `Sbar_DeathmatchOverlay` in deathmatch, else `Sbar_NormalOverlay` | Done (`StatusBar+Scores.swift`) |
| Overlays without `sb_ShowDM`: in deathmatch with `dm_mode` set, `Sbar_SmallDeathmatchOverlay` | Done (`StatusBar+Scores.swift`) |
| `DrawFullScreenInfo`, at y = `BarHeight - 37`: `bmmana` at (3,y) and `gmmana` at (3,y+18); mana strings at (10,y+6) and (10,y+24); health number at (38,y+18); artifact icon at (288,y+7) | Done (`StatusBar+Panel.swift`) |
| `DrawLowerBar`, panel: `btmbar1` at (0,46) and `btmbar2` at (160,46); the class name in small type at (11,48) | Done (`StatusBar+Panel.swift`); a class outside 1–5 is 4 (design doc D-43) |
| `DrawLowerBar`, statistics (label x, value x, y), values `"%02d"`: int (11,33,58), wis (11,33,64), dex (11,33,70), str (58,80,58), lvl (58,80,64) | Done (`StatusBar+Panel.swift`) |
| `DrawLowerBar`, experience: (58,80,70), printed `"%06d"` | Done (`StatusBar+Panel.swift`) |
| `DrawLowerBar`, abilities: the label at (11,79). String `ABILITIES_STR_INDEX` (400) + (class-1)*2 at (8,89) when `FL_SPECIAL_ABILITY1` (4194304) is set; the next string at (8,96) when `FL_SPECIAL_ABILITY2` (8388608) is set; each only if it is below `pr_string_count` | Done (`StatusBar+Panel.swift`) |
| `DrawLowerBar`, portrait `gfx/cport%d.lmp` at (134,50) | Done (`StatusBar+Panel.swift`); class 5 on `data1` draws no portrait, as there is no `cport5` (design doc D-43) |
| `DrawLowerBar`, armour pictures with a `"+%d"` string under each: helmet `armor1` at (164,115)/(168,136), amulet `armor2` at (205,115)/(208,136), breastplate `armor3` at (246,115)/(249,136), bracer `armor4` at (285,115)/(288,136) | Done (`StatusBar+Panel.swift`) |
| `DrawLowerBar`, rings (trans) at y 119: `ring_f` at x 6, `ring_w` at x 44, `ring_t` at x 81, `ring_r` at x 119 | Done (`StatusBar+Panel.swift`) |
| Ring health bars: `ringhlth` at x = base - (int)(26 * min(h,100) / 100), y 142, then the cover at the base x. Bases 35, 73, 110, 148; covers `rhlthcvr`, `rhlthcvr`, `rhlthcvr`, `rhlthcv2` | Done (`StatusBar+Panel.swift`) |
| `DrawLowerBar`, puzzle pieces `gfx/puzzle/%s.lmp` at (194 + (n%4)*31, n<4 ? 51 : 82) | Done (`StatusBar+Panel.swift`) |
| `Sbar_DrawNum`: `Sbar_itoa`; a number too long keeps its last digits; a short one is centred by `((digits - len) * 13) / 2`; 13 pixels a digit, drawn trans | Done (`StatusBar.swift`) |
| `Sbar_IntermissionNumber` steps 24 pixels a digit | Keep (unused: its only caller, Quake's scoreboard, is gone) |
| `DrawActiveRings`: frame `1 + ((int)(cl.time*16) & 15)`, at x `vid.width - 50`. Rows from y 1, +33 each, in the order `rngtrn`, `rngwtr`, `rngfly`; regeneration is commented out | Done (`StatusBar+Artifacts.swift`) |
| `DrawActiveArtifacts`: column 50 (100 when a ring is shown), +50 each, y 1, frames as for the rings. Order: `pwrbook` (`ART_TOMEOFPOWER` 4), `durhst` (`ART_HASTE` 1), `durshd` (`ART_INVINCIBILITY` 2) | Done (`StatusBar+Artifacts.swift`) |
| `DrawBarArtifactIcon`: `gfx/arti%02d` for artifacts 0–14. When the count `(&cl.v.cnt_torch)[n]` > 0, it is drawn from `artinum` digits at (x+20, y+21), tens at x and units at x+4 | Done (`StatusBar+Artifacts.swift`) |
| `DrawArtifactInventory`: hidden again, with `Inv_Update(false)`, once `InventoryHideTime` passes | Done (`GameClient+StatusBar.swift`, `expireInventoryRow`) |
| `DrawArtifactInventory` layout: y -37, or `BarHeight - 34` when the bar is down; six icons from x 64, 33 apart; `artisel` at (x+9, y-12) | Done (`StatusBar+Artifacts.swift`) |
| `FindColor`: each player's top and bottom colour through the class translation table `playerTranslation` | Done (`StatusBar+Scores.swift`, `ClassColorTranslation.swift`) |
| `Sbar_DeathmatchOverlay`: `title8` centred; x = 80 + ((w-320)>>1), y 62, rows 10 apart while `y + 10` is above the bottom | Done (`StatusBar+Scores.swift`) |
| `Sbar_DeathmatchOverlay` rows: `Draw_Fill` 40x4 for top and bottom colour; frags `"%3i"` at x+8/16/24; glyph 130 at x-12 for `sv_kingofhill`; glyph 12 at x-8 for you; the name at x+64 | Done (`StatusBar+Scores.swift`) |
| `Sbar_NormalOverlay` (`+showdm` outside deathmatch): the puzzle pieces with `FindName` names. Pieces 0–3 at (10,y), name at (45,y); pieces 4+ at (278,y), name at (310-32-3-len*8, y+18); y from 40, +32 a piece | Done (`StatusBar+Scores.swift`) |
| `Sbar_SmallDeathmatchOverlay`: `dm_mode` 1 gives 8 rows from y 46; `dm_mode` 2 gives 4 rows at `vid.height - 46`, only when the bar is at its top height | Done (`StatusBar+Scores.swift`) |
| `Sbar_SmallDeathmatchOverlay` cells: fills 28x4; your own row uses glyphs +256 | Done (`StatusBar+Scores.swift`) |
| `Sbar_DrawScoreboard`, `Sbar_DrawFace`, `Sbar_DrawInventory`, ammo, weapons, sigils and the mission-pack items are gone | Done: Quake's bar is gone; `StatusBar.swift` and its extensions are HeXen II's |
| `SB_IntermissionOverlay`: see `Screen.c` below; Quake's completion screen (time, secrets, kills) is gone | Done (`ScreenOverlay+Intermission.swift`) |
| `SB_FinaleOverlay` draws `gfx/finale.lmp`, but its one call in `Screen.c` is commented out and the picture is in no pak | Keep (dead) |

## `Sbar.c`: inventory and bar commands

| Difference | Port |
| --- | --- |
| `invleft`/`invright` (`InvLeft_f`, `InvRight_f`): the first press only shows the inventory row. Later presses move `inv_selected` (scrolling `inv_startpos` by 6) and play `misc/invmove.wav`; each press sets `InventoryHideTime` to now + 4 | Done (`InventorySelection.swift`, `GameClient+StatusBar.swift`) |
| `invuse` (`InvUse_f`): `misc/invuse.wav`, `Inv_Update(true)`, then `in_impulse = 23` | Done (`GameClient+StatusBar.swift`, `LocalGame+StatusBar.swift`) |
| `invoff`: hides the row with `Inv_Update(false)` | Done (`GameClient+StatusBar.swift`) |
| `Inv_Update(force)`: when the row is shown or forced, sets `cl.v.inventory` to `inv_order[inv_selected] + 1` and sends `clc_inv_select` plus that byte. The server already handles it (`.inventorySelect`, `ServerRuntime+Clients.swift`); the client never sends it | Done (`GameClient+StatusBar.swift`) |
| `+showinfo` (`ShowInfoDown_f`): `misc/barmovup.wav`, target height 144. `-showinfo`: `misc/barmovdn.wav`, target -23 in intermission or at `viewsize` ≥ 110, else 46 | Done (`GameClient+StatusBar.swift`) |
| `+showdm`/`-showdm` set `sb_ShowDM` (Quake's `+showscores`) | Done (`GameClient+StatusBar.swift`) |
| `toggle_dm` cycles `dm_mode` 0 → 1 → 2 → 0 | Done (`LocalGame+StatusBar.swift`); Keep: it sets the string, where C changes only the value (design doc D-44) |

## `Screen.c` and `SCREEN.H`: centre text, plaques, pause, loading

Phase 5 already recorded `SCR_CalcRefdef`, `scr_topupdate`/`scr_needfull` and `Draw_FadeScreen` in
`differences-phase5.md`. `SCREEN.H` adds `total_loading_size`, `current_loading_size`,
`entity_file_size`, `loading_stage` and drops `block_drawing`. `MENU.H` exports `plaquemessage`,
`errormessage` and `BigCharWidth`.

| Difference | Port |
| --- | --- |
| `scr_centertime` defaults to "4" (Quake "2") | Done (`ScreenOverlay.swift`, 4); the `scr_centertime` variable itself is not read |
| `SCR_CenterPrint` breaks lines with `FindTextBreaks(…, 38)`; `@` forces a break; at most `MAXLINES` 27 lines | Done (`ScreenOverlay+CenterText.swift`) |
| Centre text is centred on 320x200 by `((25 - lines) * 8) / 2` and `((40 - len) * 8) / 2`, and drawn with `M_Print2` (glyph + 256) | Done (`ScreenOverlay+CenterText.swift`) |
| `SCR_CheckDrawCenterString2` returns false when the time is up and there is no intermission, or when `key_dest != key_game`; it is not drawn during intermissions 1–12 at all | Done (`ScreenOverlay.swift`, `ScreenOverlay+CenterText.swift`) |
| While `intro_playing`, centre text goes to `Bottom_Plaque_Draw` instead | Done (Phase 10, `ScreenOverlay+CenterText.swift`, `LocalGame+Demo.swift`); the intro also drops `svc_print` (`GameClient+Messages.swift`) and skips recorded-angle interpolation (`GameClient+Frame.swift`) |
| The `scr_needfull` test calls `SCR_CheckDrawCenterString2` again whenever `plaquemessage` is non-empty, so the centre time counts down twice a frame while a plaque is up | Done (`ScreenOverlay.swift`, reproduced) |
| `Plaque_Draw (message, AlwaysDraw)`: `PLAQUE_WIDTH` 26; lines from `FindTextBreaks`; `M_DrawTextBox2 (32, by-16, 30, lines+2, false)`; each line by `M_Print2`. Drawn after `SB_Draw` from `plaquemessage` (set by `svc_plaque` to `pr_string_index[index-1]`, cleared by index 0) | Done (`ScreenOverlay+Plaques.swift`) |
| `Info_Plaque_Draw` (`+infoplaque`, `info_up`): width 30; box (15, by-16, 34, lines+2); lines capped at `MAXLINES - 1` with a `Con_DPrintf` | Done (`ScreenOverlay+Plaques.swift`; `+infoplaque` in `ButtonAction.swift`, `GameSession.swift`) |
| `UpdateInfoMessage`: "Objectives:", then `@@` and each `infolist.txt` line whose bit is set, `info_mask` for lines 0–31 and `info_mask2` for 32 on | Done (`ScreenOverlay+Plaques.swift`) |
| `Bottom_Plaque_Draw`: by = ((vid.height / 8) - lines - 2) * 8; box (32, by-16, 30, lines+2, true); lines by `M_Print` | Done (`ScreenOverlay+Plaques.swift`); reached during the intro (Phase 10) |
| `SCR_DrawNotifyString` now draws through `Plaque_Draw (scr_notifystring, 1)` (the modal question box) | Done (`MenuSystem+Drawing.swift`: the new-game question, the port's one modal) |
| `errormessage` plaques (missing CD, expired beta) | Keep (not needed) |
| `SCR_DrawPause`: `gfx/menu/paused.lmp`, not `gfx/pause.lmp`. It slides down: `percent += max(((1 - p) / 0.5) * frametime, 0.004)`, y = h*p - h; drawn trans cropped, centred across; reset when not paused | Done (`ScreenOverlay+Pause.swift`); `showpause 0` does not hide it |
| `SCR_DrawLoading`, the picture: `gfx/menu/loading.lmp` trans at the top centre | Done (`ScreenOverlay+Pause.swift`); shown on the loading plaque (Phase 10, see `Host_Map_f` below) |
| `SCR_DrawLoading`, bar 1: 106 pixels wide at offset+42; row 87 colour 136, rows 88–91 colour 138, row 92 colour 136 | Done (`ScreenOverlay+Pause.swift`); shown on the loading plaque (Phase 10) |
| `SCR_DrawLoading`, bar 2 (`loading_stage` 2): rows 97, 98–101 and 102 in colours 168, 170, 168 | Done (`ScreenOverlay+Pause.swift`); shown on the loading plaque (Phase 10) |
| `SCR_DrawLoading`, length `current_loading_size * 106 / total_loading_size`; drawn whenever `loading_stage` is non-zero | Done (`ScreenOverlay+Pause.swift`, `LoadingProgress.swift`); shown on the loading plaque (Phase 10) |
| `Host_Map_f` sets `loading_stage` 2; `SV_SpawnServer` and `D_ShowLoadingSize` advance the counters, and the screen is redrawn during the load | Done (Phase 10, `LoadingScreen.swift`, `LocalGame+Commands.swift`, `GameClient+Entities.swift`): the counters step as `SV_SpawnServer`, `ED_LoadFromFile` and `CL_ParseServerInfo` step them (`LoadingScreenTests`). Keep: the load is synchronous, so the mid-load screens are recorded (`LoadingScreen.shownSteps`), not presented |
| The loading disc | Done (`ScreenOverlay+LoadingDisc.swift`) |
| `SCR_ScreenShot_f` writes `shots/hexen00.pcx`…`hexen99.pcx`, creating `shots` | Done (`ScreenshotFolder.swift`, `GameController.swift`); Keep: `shots` is in Application Support, and the Metal renderer prints a message (design doc D-38) |
| `SCR_UpdateScreen`, the 3D view: rendered only outside intermissions 1–12 | Done (`SoftwareRenderer+Frame.swift`); the Metal renderer still renders the scene under the picture |
| `SCR_UpdateScreen`, the dialog and loading branches: `scr_drawdialog` is `SB_Draw`, fade, notify; `scr_drawloading` is `SB_Draw`, fade, `SCR_DrawLoading` | Done: the loading branch (Phase 10, `ScreenOverlay.swift` `drawLoadingPlaqueScreen`, over the frozen frame from `SCR_BeginLoadingPlaque` in `LocalGame.swift`) and the dialog branch (`MenuSystem+Drawing.swift`) |
| `SCR_UpdateScreen`, the intermission branch: `SB_IntermissionOverlay`, then the console and menu unless the intermission is 12 | Done (`ScreenOverlay.swift`) |
| `SCR_UpdateScreen`, otherwise: `Ram`, `Net`, `Turtle`, `Pause`, centre string, `SB_Draw`, `Plaque_Draw (plaquemessage, 0)`, console, `M_Draw`, the error plaque, `Info_Plaque_Draw` when `info_up`; last, `SCR_DrawLoading` when `loading_stage` is set | Done (`ScreenOverlay.swift`); Keep: no Ram, Net or Turtle icons (diagnostics) |
| `SCR_SizeUp_f`/`SizeDown_f` also call `SB_ViewSizeChanged` | Done (`LocalGame+StatusBar.swift`) |

## `Screen.c`: `SB_IntermissionOverlay`

| Difference | Port |
| --- | --- |
| In deathmatch it draws `Sbar_DeathmatchOverlay` and nothing else | Done (`ScreenOverlay+Intermission.swift`, `StatusBar+Scores.swift`) |
| Picture by `cl.intermission`, drawn with `Draw_Pic` at ((w-320)>>1, (h-200)>>1): 1 `meso`, 2 `egypt`, 3 `roman`, 4 `castle`, 5 `castle`, 6 `end-1`, 7 `end-2`, 8 `end-3`, 9 `castle`, 10 `mpend`, 11 `mpmid`, 12 `end-3`; any other value is a `Sys_Error`. `roman` and `egypt` are in pak1 only | Done (`ScreenOverlay+Intermission.swift`); no other value reaches it, as in C |
| Message for intermissions 1–4: strings index `intermission + 394` (0-based, 395–398), only if below `pr_string_count` | Done (`ScreenOverlay+Intermission.swift`) |
| Message for intermission 5: `ABILITIES_STR_INDEX + NUM_CLASSES*2 + 1` = 411, with no bounds check (see "Surprises") | Keep (design doc D-41): `ScreenOverlay+Intermission.swift` reads 411 as each file holds it; past the table it shows nothing |
| Messages for intermissions 6–8: `intermission + 386`, so 392–394 | Done (`ScreenOverlay+Intermission.swift`) |
| Messages for intermissions 9–12: 391, 538, 545, 561, unchecked | Done (`ScreenOverlay+Intermission.swift`); past the table nothing shows (design doc D-41) |
| Characters shown, `elapsed`, for 6–8: `(time - completed_time) * 20 - 50`, at least 0 | Done (`ScreenOverlay+Intermission.swift`) |
| `elapsed` for 12: `introTime`, +0.25 a frame up to 500 | Done (`ScreenOverlay+Intermission.swift`); Keep: the counter restarts each time screen 12 starts (design doc D-42) |
| `elapsed` otherwise: `(time - completed_time) * 20` | Done (`ScreenOverlay+Intermission.swift`) |
| Lines from `FindTextBreaks(…, 38)`; by = 16 for intermission 8, else centred vertically | Done (`ScreenOverlay+Intermission.swift`) |
| Text is drawn with `I_Print` (glyph + 256, centred both ways), except 6–9, which use `M_PrintWhite`; only `elapsed` characters are shown | Done (`ScreenOverlay+Intermission.swift`) |
| Intermissions 6 and 7: once all the text is shown and `elapsed` ≥ 300, `cl.intermission++` and `completed_time = time`, so the ending runs 6 → 7 → 8 | Done (`ScreenOverlay+Intermission.swift`) |
| `KEYS.C`: any key at intermission 12 runs `map keep1` | Done (Phase 1) |

## `Menu.c` and `MENU.H`: drawing helpers

Every menu is redrawn. Chunk 8.5 replaced Quake's menus in `HexenHost/MenuSystem*.swift` and
`ScreenOverlay+Menu.swift` with HeXen II's.

| Difference | Port |
| --- | --- |
| `m_state` gains `m_class`, `m_difficulty`, `m_mload`, `m_msave` | Done (`MenuSystem.swift`) |
| New cvar `m_oldmission` "0", archived | Done (`ConsoleVariable+Host.swift`, `MenuSystem+SinglePlayer.swift`, `MenuSystem+Pages.swift`) |
| `ClassNames`: Paladin, Crusader, Necromancer, Assassin, Demoness; `ClassNamesU` is the same in capitals | Done (`StatusBar.swift`, `MenuSystem+SinglePlayer.swift`) |
| `DiffNames`, four skills per class. Paladin: APPRENTICE, SQUIRE, ADEPT, LORD. Crusader: GALLANT, HOLY AVENGER, DIVINE HERO, LEGEND | Done (`MenuSystem+SinglePlayer.swift`) |
| `DiffNames`, continued. Necromancer: SORCERER, DARK SERVANT, WARLOCK, LICH KING. Assassin: ROGUE, CUTTHROAT, EXECUTIONER, WIDOW MAKER. Demoness: LARVA, SPAWN, FIEND, SHE BITCH | Done (`MenuSystem+SinglePlayer.swift`) |
| `M_Print` uses glyph + 256 (Quake + 128); `M_PrintWhite` the plain glyph | Done (`MenuSystem+Drawing.swift`) |
| `M_DrawCharacter2`, `M_Print2`, `M_DrawTransPic2` also centre vertically (`(vid.height - 200) >> 1`) | Done (`ScreenOverlay+CenterText.swift`, `ScreenOverlay+Plaques.swift`) |
| `M_DrawTransPicCropped` | Done (`ScreenOverlay+Menu.swift`, `slidingPicture`) |
| `M_DrawTextBox` uses the `box_*` pictures as in Quake | Done (`drawTextBox`) |
| `M_DrawTextBox2` adds a `bottom` flag: true draws with `M_DrawTransPic`, false with `M_DrawTransPic2` | Done (`ScreenOverlay+Plaques.swift`) |
| `M_BuildTranslationTable (top, bottom)`: `playerTranslation + 256 + color_offsets[setup_class-1]`; a colour above 10 counts as 0 | Phase 9 (setup menu) |
| `BigCharWidth[27][27]` from `gfx/menu/fontsize.lmp` | Done (`BigFontKerning`, Phase 2) |
| `M_DrawBigCharacter`: `gfx/menu/bigfont.lmp`, cells 20 apart, 8 a row, 19x19; colour 0 is clear; written straight to `vid.buffer` | Done (`IndexedFramebuffer+BigFont.swift`, `ScreenOverlay+Menu.swift`) |
| `M_DrawBigString`: ' ' advances 32; '/' is glyph 26; only A–Z; the advance is the kerning with the next character; "CP" gets +3; the string is offset by the horizontal centring | Done (`MenuSystem+Drawing.swift`, `BigFontKerning.swift`) |
| `ScrollTitle (name)`: the title slides down as `TitlePercent` rises at `/0.5` (at least 0.004 a frame) and falls at `/0.15` (at least 0.02); the new title replaces the old when it reaches 0 | Done (`TitleScroll.swift`, `MenuSystem+Drawing.swift`) |
| `ScrollTitle`, the plaque: `gfx/menu/hplaque.lmp` slides at (10, y) at `/0.15` (at least 0.02), except on the keys menu. Uses `host_frametime`; `M_ToggleMenu_f` resets both animations | Done (`TitleScroll.swift`, `MenuSystem+Drawing.swift`, `HostScreen.swift`) |
| Menu sounds: `raven/menu1.wav` moves, `menu2` enters, `menu3` moves a slider (Quake `misc/menu1–3`) | Done (`MenuSystem.swift`) |
| `M_Draw`: the console background if the console is down, else `Draw_FadeScreen` | Done (`MenuDrawing.fadeScreen`, `.consoleBackground`) |
| `M_Init` registers `menu_class` (`M_Menu_Class2_f`) | Done (`HostScreen.swift`, `MenuSystem+SinglePlayer.swift`) |

## `Menu.c`: main, single player, class and difficulty

| Difference | Port |
| --- | --- |
| Main menu: `title0`; big strings at (72, 60 + i*20): SINGLE PLAYER, MULTIPLAYER, OPTIONS, HELP, QUIT | Done (`MenuSystem+Drawing.swift`, `MenuSystem+SinglePlayer.swift`) |
| Main menu cursor: `gfx/menu/menudot%i.lmp`, frame `(int)(host_time*10) % 8 + 1`, at (43, 54 + cursor*20) | Done (`MenuSystem+Drawing.swift`) |
| Single player menu: `title1`; NEW MISSION, LOAD, SAVE, OLD MISSION (only when `m_oldmission` is set), VIEW INTRO; the cursor skips item 3 when it is off | Done (`MenuSystem+Pages.swift`, `MenuSystem+SinglePlayer.swift`) |
| `M_Menu_SinglePlayer_f` sets `timelimit` 0 | Done (`MenuSystem+SinglePlayer.swift`) |
| NEW MISSION sets `m_enter_portals` and falls into OLD MISSION | Keep (design doc D-33): `MenuSystem+SinglePlayer.swift` sets it only with the mission pack; without it NEW MISSION starts `map demo1` |
| OLD MISSION: `SCR_ModalMessage` "Are you sure you want to start a new game?" when `sv.active`, then `disconnect`, `CL_RemoveGIPFiles(NULL)`, `maxplayers 1`, and the class menu | Done (`MenuSystem+SinglePlayer.swift`; `disconnect` empties the hub) |
| VIEW INTRO: `playdemo t9` (pak3), which sets `intro_playing` | Done (`MenuSystem+SinglePlayer.swift`); `intro_playing` tracked (Phase 10, `LocalGame+Demo.swift`) |
| Class menu: `title2`; the class names; `cport%d` at (251,75) inside `menu/frame` at (242,54) | Done (`MenuSystem+Pages.swift`); Keep: the Demoness only with the mission pack (design doc D-34) |
| Class menu, Enter: sends `playerclass N`, then the difficulty menu, or straight back to the game when opened by `menu_class`. Left and right do nothing; any other key leaves | Done (`MenuSystem+SinglePlayer.swift`) |
| Difficulty menu: `title5`; `DiffNames` for the class in `cl_playerclass` | Done (`MenuSystem+Drawing.swift`, `MenuSystem+SinglePlayer.swift`) |
| Difficulty menu, Enter: sets `skill` to the cursor. With `m_enter_portals`: `introTime = 0`, `cl.intermission = 12`, `completed_time = time`, back to the game (any key then runs `map keep1`). Otherwise `map demo1` | Done (`MenuSystem+SinglePlayer.swift`, `GameClient+MissionPackIntro.swift`); `m_enter_portals` as D-33 |

## `Menu.c`: load and save

| Difference | Port |
| --- | --- |
| `MAX_SAVEGAMES` 12 (Quake 12) | Done (`MenuSystem.swift`) |
| `M_ScanSaves` reads `com_gamedir/s%i/info.dat`: the version line, then the comment with `fscanf "%79s"`, turning '_' back into ' ' | Done (`SaveDirectory.swift`, `SaveComment.swift`) |
| An empty slot reads `--- UNUSED SLOT ---` | Done (`MenuSystem.swift`, `MenuSystem+Pages.swift`) |
| `gfx/menu/load.lmp` and `save.lmp` titles; `M_Print` at (16, 60 + 8i); cursor glyph 12/13 at x 8 | Done (`MenuSystem+Pages.swift`, `MenuSystem+Drawing.swift`) |
| Load: `SCR_BeginLoadingPlaque`, then `load s%i` | Done (`MenuSystem+SinglePlayer.swift`); no loading plaque, as nothing sets `HUDState.loading` |
| Save: `save s%i`. `M_Menu_Save_f` needs `sv.active`, no intermission and `svs.maxclients == 1` | Done (`MenuSystem+SinglePlayer.swift`); `canSave` (`LocalGame.swift`) does not test `svs.maxclients == 1` |
| `m_mload`/`m_msave`: the same with `ms%i` slots | Phase 9 |

## `Menu.c`: options, keys, help, quit, multiplayer

| Difference | Port |
| --- | --- |
| Options: `title3`; rows at 60 + i*8; values at x 220; cursor at x 200; checkboxes print "on"/"off"; slider glyphs 256–259 | Done (`MenuSystem+Pages.swift`, `MenuSystem+Drawing.swift`) |
| Option rows, first part: Customize controls, Go to console, Reset to defaults, Screen size (30–120), Brightness, Mouse Speed | Done (`MenuSystem+Options.swift`) |
| Option rows, second part: Music Type (MIDI/CD/None, cycles `bgmtype`; SwiftHeXen2 adds All Codecs after CD, hidden in the C comparison, D-63), Music Volume, Sound Volume, Always Run (speeds 200↔400) | Done (`MenuSystem+Options.swift`); the music `bgmtype` picks is D-36's |
| Option rows, third part: Invert Mouse, Lookspring, Lookstrafe, Show Crosshair, Mouse Look (`+mlook`/`-mlook`), Video Options, Use Mouse (windowed only) | Done (`MenuSystem+Options.swift`); Keep: the Use Mouse row is Spatial Headphones (design doc D-45) |
| Screen size: the menu steps it up to 120, but `SCR_CalcRefdef` caps `viewsize` at 110 | Done (`MenuSystem+Options.swift`, reproduced) |
| Keys menu: `title6` and `bindnames`. Movement and combat: `+attack`, `impulse 10`, `+jump`, `+forward`, `+back`, `+left`, `+right`, `+speed`, `+moveleft`, `+moveright`, `+strafe`, `+crouch`, `+lookup`, `+lookdown`, `centerview`, `+mlook`, `+klook`, `+moveup`, `+movedown` | Done (`MenuSystem+Keys.swift`) |
| `bindnames`, continued: `impulse 13` (lift), `invuse`, `impulse 44` (drop), `+showinfo`, `+showdm`, `toggle_dm`, `+infoplaque`, `invleft`, `invright`, `impulse 100`–`114` (each inventory item); 43 entries in all | Done (`MenuSystem+Keys.swift`) |
| Keys menu layout: `KEYS_SIZE` 14 rows with scrolling and arrow glyphs 128/129; keys at x 140 | Done (`MenuSystem+Pages.swift`, `MenuSystem+Keys.swift`) |
| Keys menu text: "Press a key or button for this action" and "Enter to change, backspace to clear" | Done (`MenuSystem+Pages.swift`) |
| Help: 5 pages, `gfx/menu/help%02i.lmp` (Swift has Quake's 6 `gfx/help%i.lmp`) | Done (`MenuSystem+Drawing.swift`, `MenuSystem+Multiplayer.swift`) |
| Quit menu: a credits box `M_DrawTextBox (0, 0, 38, 23)` headed "Hexen II version 1.12" / "by Raven Software". `LinePos += frametime * 1.75`; `QUIT_SIZE` 18 lines visible | Done (`QuitCredits.swift`, `MenuSystem+Pages.swift`) |
| Credits: `CreditText` (138 lines); after two loops it switches to `Credit2Text` (150 entries) and plays CD track 12 once; `rj/steve.wav` plays when `LinePos > 55` | Done (`QuitCreditText.swift`, retyped; `QuitCredits.swift`, `GameMusic.swift`) |
| Quit menu keys: "Press y to exit"; y quits, n and Esc return | Done (`MenuSystem+Multiplayer.swift`) |
| Multiplayer menu (`title4`: JOIN A GAME, NEW GAME, SETUP, LOAD, SAVE), Setup (hostname, name, class, colours 0–10, `netp%i` preview), Game Options (episodes, class, difficulty, random class), LAN, serial and modem | Phase 9 |

## `Host_cmd.c`: saving (`SAVEGAME_VERSION` 5)

Quake writes one `.sav` file per slot. HeXen II writes a folder per slot holding `info.dat` and one
`.gip` per visited map. Phase 6 ported the hub in memory (`HubState.swift`, `GameServer+Hub.swift`,
`LocalGame+Hub.swift`). Chunk 8.7 put the files on disk: `SavedGameInfo.swift`, `SavedLevel.swift`,
`SavedClients.swift`, `SavedEffects.swift`, `LocalGame+SavedGames.swift` and `SaveDirectory.swift` write
and read HeXen II's format.

All the files are text written with `fprintf` in text mode, so each line ends with CRLF on Windows.
Floats are `%f` (six decimals), integers `%d`/`%i`.

| Difference | Port |
| --- | --- |
| `TESTSAVE` is defined, so `Host_Savegame_f` skips Quake's "Can't save multiplayer games" check | Done (`GameServer+SavedGame.swift`) |
| `Host_SavegameComment`: 39 characters; the level title at column 0 and local time `strftime "%m/%d/%Y %H:%M"` (`ShortTime`) at column 21, not kills; spaces become '_' | Done (`SaveComment.swift`, `LocalGame+SavedGames.swift`) |
| `Host_Savegame_f` refuses with no server, in an intermission, with the wrong argument count, with `..` in the name, and for a dead player | Done (`LocalGame+SavedGames.swift`, `GameServer+SavedGame.swift`) |
| Saving: `SaveGamestate(false)` (the current map's `.gip` in the temp folder); create `com_savedir/<name>`; `CL_RemoveGIPFiles(folder)` | Done (`LocalGame+SavedGames.swift`, `LocalGame+Hub.swift`, `SaveDirectory.swift`) |
| Saving, continued: delete the temp `clients.gip`, so a save never contains one; copy every temp `*.gip` into the folder; write `info.dat`. On a write error it shows `SCR_ModalMessage` and retries | Done (`LocalGame+SavedGames.swift`, `SaveDirectory.swift`); Keep: written beside the folder and swapped in, no retry modal (design doc D-47) |
| `info.dat` lines 1–3: the version `"%i"`, the comment, 16 `spawn_parms` as `"%f"` | Done (`SavedGameInfo.swift`) |
| `info.dat` lines 4–8: `current_skill` `"%d"`, `sv.name`, `sv.time` `"%f"`, `svs.maxclients` `"%d"`, `deathmatch` `"%f"` | Done (`SavedGameInfo.swift`) |
| `info.dat` lines 9–14: `coop`, `teamplay`, `randomclass`, `cl_playerclass` (all `"%f"`), `info_mask` `"%d"`, `info_mask2` `"%d"` (unsigned, printed signed, so `0x80000000` is `-2147483648`) | Done (`SavedGameInfo.swift`) |
| `SaveGamestate`, the temp `<sv.name>.gip`: version `"%i"`, comment, `skill.value` `"%f"` (a float, unlike `info.dat`), `sv.name`, `sv.time` `"%f"`, then 64 light styles (`"m"` when empty) | Done (`SavedLevel.swift`, `GameServer+Hub.swift`) |
| `.gip`, continued: `SV_SaveEffects`, a line `-1`, `ED_WriteGlobals`, then each edict 1..`num_edicts-1` as `"%i"` and an `ED_Write` block, skipping those with `FL_ARCHIVE_OVERRIDE` (1048576). Edict 0, the world, is never saved | Done (`SavedLevel.swift`, `SavedBlock.swift`, `GameServer+Hub.swift`) |
| `ED_Write` writes `"%f"` for floats and `"%f %f %f"` for vectors; a free edict is `{` `}` | Done (`VirtualMachine+SavedText.swift`) |
| `SaveGamestate(true)`, `clients.gip`: version, then the active clients' edicts 1..`maxclients`, each as `"%i"` plus a block | Done (`SavedClients.swift`, `GameServer+Hub.swift`) |
| `SV_SaveEffects` (`cl_effect.c`), header: `Effects: %d`, then each `Effect: %d %d %f: ` (index, type, expire time) | Done (`SavedEffects.swift`) |
| `SV_SaveEffects`, fields: written by type with `"%f "`/`"%d "`; 62 types; `PR_RunError ("SV_SaveEffect: bad type")` for others | Done (`SavedEffects.swift`) |
| `SV_SaveEffects` quirks: `CE_GRAVITYWELL` writes no separator between `origin[2]`, `color` and `lifetime`; bone shards and chunks end without a newline | Done (`SavedEffects.swift`, reproduced on write, accepted on read) |
| `Host_Loadgame_f`, start: `CL_Disconnect`, `CL_RemoveGIPFiles(NULL)`, read `info.dat`, check the version ("Savegame is version %i, not %i") | Done (`LocalGame+SavedGames.swift`, `SaveFileError.swift`) |
| Loading `info.dat`: the 16 spawn parms are read and thrown away. Skill is read as a float and set to `(int)(f + 0.1)` | Done (`SavedGameInfo.swift`) |
| Loading `info.dat`, settings: `deathmatch`, `coop`, `teamplay` and `randomclass` are first set to 0, then from the file when ≥ 0; `maxclients` when ≥ 1; then the info masks | Done (`SavedGameInfo.swift`, `LocalGame+SavedGames.swift`) |
| Loading, then: removes the temp `.gip`s, copies the save's `*.gip` into temp, and runs `LoadGamestate (map, NULL, 2)` and `SV_SaveSpawnparms` | Done (`LocalGame+SavedGames.swift`) |
| Loading, last: `_cl_playerclass`, the `cl_playerclass` global and the client's class come from edict 1; the game is paused; `loadgame` is set; it connects locally | Done (`LocalGame+SavedGames.swift`, `GameServer+SavedGame.swift`) |
| `LoadGamestate` modes: 0 (`changelevel2` back into a visited map: paused, `serverflags`, `RestoreClients`), 1 (clients only), 2 (`loadgame`: the time only), 3 (`restart`: `serverflags`, `RestoreClients`) | Done (`GameServer+Hub.swift`; files read by `SavedLevel.swift`) |
| `LoadGamestate` per entity: `memset`, `ED_ParseEdict`; `stats_restored` is set in modes 1–3; a used entity is linked and its model index corrected | Done in memory |
| `LoadGamestate`, globals: `startspot` is kept across the load | Done in memory |
| `RestoreClients`: `ClientReEnter (sv.time - old_time)`, then `SaveGamestate(true)` | Done (Phase 6) |
| `CL_RemoveGIPFiles`, and the save and scan folders: `com_savedir` for saving, `com_gamedir` for `M_ScanSaves` (the same in the retail game) | Done (`SaveDirectory.swift`); Keep: saves in Application Support, the game folder read only (design doc D-47) |

## `Host_cmd.c`: other commands

| Difference | Port |
| --- | --- |
| `Host_Changelevel2_f` (hub change) | Done (Phase 6, `LocalGame+Hub.swift`) |
| `Host_Map_f` with no argument prints the current map | Done (`LocalGame+Commands.swift`) |
| `Host_Map_f` resets `info_mask` (and sets `info_mask2` to `0x80000000` in deathmatch without coop) and sets `loading_stage` 2 | Masks done (Phase 6). `loading_stage` done (Phase 10, `LoadingScreen.swift`); `CL_Disconnect` clears it at once, as in C |
| `Host_Reconnect_f`: an `oem` build at intermission 9 disconnects | Keep (no OEM build) |
| `god`, `noclip`, `notarget` and `give` are also refused in coop or above skill 2; `fly` is gone | Done (`ServerRuntime+ClientCommands.swift`) |
| `playerclass` (`Host_Class_f`) | Done (Phase 6) |
| `create` (`Host_Create_f`, a cheat that spawns an entity by class name) | Done (`LocalGame+Create.swift`, `GameServer+Create.swift`); several matches are listed, but the console line is not completed |
| `commands` (writes `commands.txt`) | Done (Phase 10, `GameHost.commandList`, `GameProfile.writeCommandList`, `GameController.swift`); Keep: `commands.txt` is written to the settings folder, not the game folder (`CommandListTests`) |
| `Host_Name_f` strips '{'; `Host_Color_f` wording | Done |
| `Host_Spawn_f`: `stats_restored`, `svc_updateclass`, `SV_UpdateEffects` | Done (`ServerRuntime+Send.swift`) |
| `Host_Quit_f` opens the (new) quit menu outside the console | Done (`HostScreen.swift`) |

## `SND_DMA.C`, `SND_MEM.C`, `SND_MIX.C`, `SOUND.H`

The mixer carried over from SwiftQuake (`HexenClient/SoundMixer.swift`) already matches most of this.

| Difference | Port |
| --- | --- |
| `bgmtype` "cd", archived, registered in `S_Init`; `precache` is registered earlier | Done (`ConsoleVariable+Sound.swift`, `GameMusic.swift`) |
| `S_StartSound`: an attenuation of 4 (`ATTN_LOOP`) sets `skip_dist_check` and plays at attenuation 1. The flag is not initialised for other attenuations (undefined C; in practice false) | Done (`SoundMixer.startSound`, `loopingAttenuation`) |
| `S_StartSound`: a sound with both volumes 0 is kept instead of returned | Done: only at `ATTN_LOOP`; at any other attenuation the channel is claimed and left silent, as in WinQuake (`SoundMixer.startSound`) |
| `S_StartSound`: `target_chan->pos = 0` is commented out, but the `memset` already zeroes it | Keep |
| `S_StopSound` searches the dynamic channels `NUM_AMBIENTS`..+`MAX_DYNAMIC_CHANNELS` (Quake searches 0..7, the ambients) | Done (`SoundMixer.stopSound`) |
| `S_StopSound`: entchannel 0 stops every channel of the entity; any other stops the first match | Done (`SoundMixer.stopSound`) |
| `S_UpdateSoundPos` (moving sounds) | Done (`SoundMixer.moveSound`) |
| Static sound overflow: "StaticSound: MAX_CHANNELS reached" plus " failed at (%.2f, %.2f, %.2f)" | Done (`SoundMixer.addStaticSound`) |
| `snd_show` prints each audible channel "%s %3i %3i", then "----(%i)----" | Not implemented: a diagnostic; `snd_show` is registered and does nothing (see Deviations kept) |
| `channel_t` has lost `looping` | Keep (unused) |
| `MAX_SFX` 512, `MAX_CHANNELS` 128 and 8 dynamic channels are as in Quake | Done |
| `SND_MEM.C` and `SND_MIX.C`: only the `Q_` wrappers changed | Done |
| `SND_WIN.C`: `WAV_BUFFERS` 128; `Snd_AcquireBuffer`/`Snd_ReleaseBuffer` (and `CDAudio_Pause`/`Resume`) on focus changes | Done (`GameController.swift`, `AudioOutput.swift`, `MusicPlayer.swift`); Keep: no `WAV_BUFFERS`, as Core Audio buffers itself |
| Ambient sounds are `ambience/water1.wav` and `ambience/wind2.wav` | Done (`GameAudio.swift`) |

## `midi.c` and the music messages

| Difference | Port |
| --- | --- |
| `MIDI_Init` (skipped with `-nomidi`) opens a Windows MIDI stream and registers `midi_play`, `midi_stop`, `midi_pause` and `midi_loop` (on/1, off/0, toggle; prints the state) | Done (`MusicDirector.swift`, `GameController.swift`); Keep: no `-nomidi`, as there is no MIDI device (see Deviations kept) |
| `midi_volume`: a percentage, scaled by 65535 / 100; prints the volume | Done (`MusicDirector.swift`); Keep: `AVMIDIPlayer` has no volume, so it scales recordings only (design doc D-36) |
| Songs loop by default (`bLooped` TRUE; the converter rewinds at the end) | Done (`MusicDirector.swift`, `MusicPlayer.swift`) |
| `MIDI_Play (name)`: loads `midi/%s.mid` with `COM_LoadHunkFile2`, so from the paks. Prints "Playing midi file %s" or "Couldn't load midi file %s". The files are in pak0, pak1 and pak3 (`tulku*`) | Done (`MusicLibrary.swift`, `MusicPlayer.swift`); Keep: an Ogg Vorbis recording first (design doc D-32) |
| `Cl_parse.c`: `svc_midi_name` plays the song when `bgmtype` is "midi", else `MIDI_Stop` | Done (`GameMusic.swift`, `MusicDirector.swift`) |
| `Cl_parse.c`: `svc_cdtrack` plays `CDAudio_Play (track, true)` when `bgmtype` is "cd", else `CDAudio_Stop`; a demo's `forcetrack` wins | Done (`GameMusic.swift`, `MusicDirector.swift`, `MusicLibrary.swift`); Keep: with no `music/trackNN` the recording of the level's song plays, `all` falls back to MIDI, and demo `forcetrack` is not ported (design doc D-36, D-63) |
| `cd_win.c`: `bgmvolume` sets the CD volume (with `-usecdvolume`) and is no longer forced to 0 or 1 | Done (`GameMusic.swift`, `MusicPlayer.swift`); Keep: a MIDI song plays at full volume until it reaches 0 (design doc D-36) |
| `svc_cdtrack` pause/resume via `CDAudio_Pause`/`Resume` | Done (`GameController` pauses `MusicPlayer`) |

## Input

| Difference | Port |
| --- | --- |
| The inventory and bar actions (`invleft`, `invright`, `invuse`, `invoff`, `+showinfo`, `+showdm`, `toggle_dm`, `+infoplaque`), `impulse 23` on use, and `clc_inv_select` | Done (`LocalGame+StatusBar.swift`, `GameClient+StatusBar.swift`, `ButtonAction.swift`) |
| `bindnames` (above) defines the Customize Controls list | Done (`MenuSystem+Keys.swift`) |
| `+crouch` and mouse look | Done (`ButtonAction.swift`, `GameClient+Input.swift`, `GameView.swift`) |
| Key and controller mapping (`App/KeyMapping.swift`, `App/ControllerInput.swift`, controller keys from 203) is SwiftQuake's | Done (`KeyMapping.swift`, `ControllerLayout.swift`, `ControllerInput.swift`); Keep: the controller layout (design doc D-37), `MOUSE4` and `MOUSE5` (D-46) |

## Surprises

| Finding | Effect on the port |
| --- | --- |
| Intermission 5 reads string 411 (0-based). In `Portals/strings.txt` (562 lines) the message is line 410 and 411 is blank. In `data1/Strings.txt` (409 lines) 411 is past `pr_string_index`, which is undefined | Keep (design doc D-41): `ScreenOverlay+Intermission.swift` shows what each file holds, a blank line with Portals and nothing with `data1` |
| NEW MISSION always starts the mission pack (intermission 12, then `map keep1`); the original game needs `m_oldmission` 1 and OLD MISSION (`map demo1`) | Keep (design doc D-33): without the mission pack NEW MISSION starts `map demo1` (`MenuSystem+SinglePlayer.swift`); the Demoness needs the pack too (D-34) |
| No save contains `clients.gip`: it is deleted before the copy | Done: `save` drops the hub's `clients.gip` first (`LocalGame+SavedGames.swift`) |
| The 16 spawn parms in `info.dat` are ignored on load | Done: written and ignored on load (`SavedGameInfo.swift`) |
| `info_mask2` is written signed; the `.gip` skill is a float, the `info.dat` skill an integer | Done: formatted exactly (`SavedGameInfo.swift`, `SavedLevel.swift`) |
| The comment holds a date and time, not kills | Done (`SaveComment.swift`); the save comparison pins the clock (design doc D-48) |
| `TESTSAVE` allows saving with more than one player | Done: only a dead player refuses a save (`GameServer+SavedGame.swift`) |
| Attenuation 4 relies on an uninitialised flag | Done: read as false (`SoundMixer.startSound`) |
| The centre text times out twice as fast while a plaque is up | Done: reproduced (`ScreenOverlay.swift`) |
| The options screen-size slider goes to 120; the view stops at 110 | Done: reproduced (`MenuSystem+Options.swift`) |
| Help has 5 pages; the credits play CD track 12 | Done (`MenuSystem+Multiplayer.swift`, `QuitCredits.swift`, `GameMusic.swift`) |

## Deviations kept

| Deviation | Where |
| --- | --- |
| Saves live in Application Support (`SaveDirectory.swift`), not in `data1`; existing `s%i` and `quick` folders in the game folder still load from there, and that folder is never written | Done (`SaveDirectory.swift`, design doc D-47) |
| A save is written into a new folder beside its own, which is swapped into place in one rename, instead of the retry modal | Done (`SaveDirectory.swift`, design doc D-47) |
| Numbers are formatted and parsed independently of locale (C `%f` with '.'), whatever the Mac's region | Done (`SavedLevel.swift`, `SavedGameInfo.swift`) |
| Files are written with LF line endings and read with either LF or CRLF | Done (`SavedLevel.swift`, `FormattedTextScanner.swift`) |
| MIDI is played by a software synthesizer (AVFoundation), not a Windows MIDI stream; there is no MIDI device to open or fail | Done (`MusicPlayer.swift`) |
| A song with an Ogg Vorbis file (`music/<name>.ogg`, the mission pack's folder first) plays that file instead of the MIDI, as the player asked (design doc D-32) | Done (`MusicLibrary.swift`) |
| `snd_show` lists nothing: a diagnostic of the Windows mixer, not needed to play | Done (`ConsoleVariable+Sound.swift`: the variable is read by nothing) |
| The skip that staggers two copies of one sound draws from the mixer's own generator, not the game's `rand()`, so sound never changes the game's random choices (as SwiftQuake) | Done (`SoundMixer.swift`) |
| CD tracks come from `music/trackNN` files | Done (`MusicPlayer.swift`) |
| Errors that are `Sys_Error` in C (a bad intermission number, a bad effect type) end the game with a message, as elsewhere in the port | Done (`SavedEffects.swift`); a bad intermission number never reaches the overlay, as in C |
| The HUD has two styles: HeXen II's bar, and the same bar with see-through backgrounds over a full-height view; vkQuake's modern HUD is gone and `scr_hudstyle` 2 draws the classic bar (design doc D-40) | Done (`ScreenOverlay.swift`, `GameController+Video.swift`) |
| The options menu's Use Mouse row, which HeXen II shows only in a Windows window, is the Spatial Headphones toggle (`snd_spatial`), and the keys menu has next and previous weapon in place of change weapon; the C comparison hides both (design doc D-45) | Done (`MenuSystem+Options.swift`, `MenuSystem+Keys.swift`) |
| The mouse's side buttons are `MOUSE4` and `MOUSE5`, keys HeXen II does not have, so they can be bound (design doc D-46) | Done (`KeyMapping.swift`, `Key.swift`) |

## Retail sample saves

`GameData/data1` holds two saves from the retail game, with CRLF line endings:

| Folder | Files |
| --- | --- |
| `s0` | `demo1.gip` (128,424 bytes), `demo2.gip` (216,559 bytes), `info.dat` (284 bytes) |
| `quick` | `demo1.gip` (160,877 bytes), `info.dat` (284 bytes) |

Neither has a `clients.gip`, and no `.gip` of that name exists anywhere in `GameData`. `config.cfg` binds F6 to
`echo Quicksaving...; wait; save quick` and F9 to `load quick` (F2 `menu_save`, F3 `menu_load`). It sets
`bgmtype "cd"` and `bgmvolume "0.700000"`.

`s0/info.dat`, complete (16 spawn parms elided after the first):

```
5
Barbican_____________08/12/2020_09:00__
0.000000
...               (15 more spawn parms, all 0.000000)
1
demo2
88.833004
1
0.000000
0.000000
0.000000
0.000000
1.000000
0
0
```

In order these are:

- version, comment, spawn parms
- skill 1, map `demo2`, time, `maxclients` 1
- `deathmatch`, `coop`, `teamplay`, `randomclass`
- class 1 (Paladin), `info_mask`, `info_mask2`

`quick/info.dat` is the same with `Blackmarsh___________05/30/2022_19:25__`, skill `0`, map `demo1` and
time `71.969003`.

`s0/demo1.gip`, the first lines. The 64 light styles run from line 6 to line 69; `-1` is line 78.

```
5
Blackmarsh___________08/12/2020_08:58__
1.000000
demo1
221.797009
m
mmnmmommommnonmmonqnmmo
abcdefghijklmnopqrstuvwxyzyxwvutsrqponmlkjihgfedcba
...               (61 more light styles)
Effects: 7
Effect: 0 39 211.051010: -423.446686 130.170105 -519.991821
Effect: 1 38 211.051010: -423.446686 130.170105 -519.991821
Effect: 2 38 211.051010: -423.446686 130.170105 -455.991821
Effect: 3 39 211.093002: -835.957581 2296.000000 -709.000000
Effect: 4 38 211.093002: -835.957581 2296.000000 -709.000000
Effect: 5 38 211.093002: -835.957581 2296.000000 -645.000000
Effect: 6 25 135.747009: 1455.266113 -538.309204 -144.496048
-1
{
"self" "72"
"other" "0"
"world" "0"
"time" "221.787048"
"frametime" "0.014000"
"force_retouch" "0.000000"
"mapname" "demo1"
"startspot" ""
...
}
1
{
"modelindex" "187.000000"
"absmin" "-2082.425293 2506.210938 -536.973022"
"absmax" "-2048.425293 2540.210938 -478.973022"
"movetype" "3.000000"
"solid" "3.000000"
"origin" "-2065.425293 2523.210938 -535.973022"
"oldorigin" "-2060.768555 2522.045898 -535.973022"
"velocity" "-332.618652 83.218040 0.000000"
"angles" "-1.875000 -174.375000 4.911103"
"classname" "player"
"model" "models/paladin.mdl"
...
```

Block counts:

| File | Blocks | Edicts | Free |
| --- | --- | --- | --- |
| `s0/demo1.gip` | 293 (globals and edicts 1–292) | 292 | 74 (written as `{` `}`) |
| `s0/demo2.gip` | 345 | 344 | 42 |
| `quick/demo1.gip` | 310 | 309 | 44 |

In `s0/demo2.gip` the player block carries `"stats_restored"`. Global strings that are empty are
written as `""` (for example `"startspot" ""` and `"parm3" ""`).

`clients.gip` has no retail sample. Its form, from `SaveGamestate(true)`, is the version line, then
for each active client `"%i"` (the edict number from 1) and an `ED_Write` block, with no comment, time,
light styles, effects or globals.
