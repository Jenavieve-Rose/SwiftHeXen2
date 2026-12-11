<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Phase 8 audit: Player experience

Run on 10 December 2026 on Apple Silicon (arm64), macOS 27.2.1, Xcode 27.2, Swift 6.4.3,
swift-format 6.4.3. Retail data: `GameData/data1` (v1.11 `pak0`/`pak1`, Raven's original `progs.dat` and
`progs2.dat`) and `GameData/Portals` (`pak3`, its original `progs.dat`), all SHA-256 checked. The oracle is
Raven's engine, built by `Reference/` with five new capture modes (`mix`, `menu`, `hud`, `screenshot`,
`save`). The differences this phase acts on are in `Docs/differences-phase8.md`, brought up to date at this
gate: every row says where the Swift code does it, which decision keeps it different, or which phase does it.

## Tests

| Id | Result | Evidence |
| --- | --- | --- |
| T8.1 | Pass | `SoundMixerTests` "T8.1" (ledger L-24, re-enabled on `demo1`): a scripted scene of static, moving, stopped and local sounds over 512 host frames mixes to the same 94,998 stereo frames as C's `SND_DMA.C` and `SND_MIX.C`, byte for byte; `Reference/verify_mix.py` in `Scripts/parity.sh` |
| T8.2 | Pass | `Reference/verify_save.py`: both engines write the same `c1` folder (`info.dat` and two `.gip` files, 234 compared rows, the clock pinned by D-48); C loads Swift's save and Swift loads C's to the same state; the retail `s0` and `quick` saves load in both and save again identically. `SavedGameRetailTests` "T8.2" plays on from each retail save as C does. The earlier `s0` known issue is gone |
| T8.3 | Pass | `ScriptedPlayTests` "T8.3": `demo1` → `demo2` → `demo1` with a save and load between, 585 ticks identical to C (`Reference/play/demo1-hub.txt`). `SaveAndResumeTests` (ledger L-25) saves in Barbican, starts a new session, loads and crosses back to Blackmarsh from the save's `demo1.gip` |
| T8.4 | Pass | `ScriptedPlayTests` "T8.4": every artifact taken, a torch and a Crystal Vial used from the inventory row with `invright` and `invuse`, 474 ticks identical to C (`Reference/play/demo1-inventory.txt`); `Reference/verify_hud.py` draws the inventory row and info panel as C does |
| T8.5 | Pass | `FocusAndDriverCommandTests` "T8.5" at the host and `GameLoopTests` "T8.5" in the app: keys held as focus goes, crouch included and with a menu holding the keys, are released and stay released on return; a typed `+mlook` stays held |
| T8.6 | Pass | `MusicPlayerTests` (ledger L-23): all 16 retail MIDI songs load into `AVMIDIPlayer` with the system sound bank; all 27 Ogg Vorbis files in `data1/music` and `Portals/music` decode; a song with a recording plays it, one without plays the MIDI, a missing song is silence |
| T8.7 | Pass | `GameLoopTests` "T8.7" (ledger L-22): the app's own frame loop, started as the launcher starts it with a class, plays `demo1`, travels to `demo2`, saves, quits, relaunches, loads and plays on, in both renderers |

## Phase items

| Id | Result | Evidence |
| --- | --- | --- |
| 8.1 | Done | `Docs/differences-phase8.md`: `Sbar.c`, `Menu.c`, `Screen.c`, `Host_cmd.c`, `SND_*.C` and `midi.c` against WinQuake 1.09 |
| 8.2 | Done | `App/KeyMapping.swift`, `ControllerInput.swift`, `ControllerLayout.swift` (D-37), `GameHost+Input.swift`; the inventory and bar actions and `clc_inv_select`; mouse buttons 1 to 5 (D-46); next and previous weapon in the keys menu (D-62) |
| 8.3 | Done | `SoundMixer` with HeXen II's rules: moving sounds, stop-sound on dynamic channels only, attenuation 4 always starts; `AudioOutput` on `AVAudioEngine`, with `snd_spatial` as Options › Spatial Headphones (D-62); T8.1 |
| 8.4 | Done | `StatusBar*.swift` from `Sbar.c`; `Reference/verify_hud.py` (11 screens) and `verify_frames.py` (96 frames, now with the bar) identical to C; HUD styles classic and translucent (D-40, ledger L-33 closed) |
| 8.5 | Done | `MenuSystem*.swift` from `Menu.c`; `Reference/verify_menus.py`: 24 screens driven by the same keys identical to C; `MenuNavigationTests`, `RetailMenuTests`, `MacMenuAdditionsTests` |
| 8.6 | Done | `ScreenOverlay+*.swift` and `ScreenTexts` from `Screen.c`: plaques, the info plaque, the pause picture, all twelve intermission screens (D-41, D-42); `verify_hud.py` |
| 8.7 | Done | `HexenServer/Saved*.swift`, `SaveDirectory.swift`: slot folders with `info.dat` version 5 and a `.gip` per level visited (as C, no save keeps `clients.gip`); locale-independent numbers; a staged folder swapped in with one rename; saves in the game folder read in place (D-47); T8.2, T8.3 |
| 8.8 | Done | `MusicDirector`, `MusicLibrary`, `MusicPlayer`, `GameMusic`: Ogg Vorbis first (D-32), MIDI through `AVMIDIPlayer`, CD tracks from `music/trackNN`, `bgmtype` chooses (D-36); T8.6 |
| 8.9 | Done | The launcher picks data, game, class (D-39) and renderer; software mode in whole, square pixels (D-38); full screen; audio and music pause with focus and sleep; settings saved in `config.cfg`; `screenshot` writes PCX as C (`Reference/verify_screenshot.py`); orderly shutdown runs `ClientDisconnect` (D-50) |
| A8.1 | Clean | `AudioRingTests` "A8.1": `AudioRing.render` takes the lock only with `withLockIfAvailable` and plays silence otherwise; the render path holds no allocation, no I/O and no wait. The phase's only change to `AudioOutput` is `release()` off the render thread |
| A8.2 | Clean | `SavedGameTests` "A8.2": under a German locale (`de_DE`, comma decimals) saves are the same bytes and read back the same |
| A8.3 | Clean | `SaveDirectoryTests` "A8.3" (two tests): a save that fails part way, and a save into a folder that cannot be written, leave the previous save as it was |
| 8 gate | Pass | T8.7 |

## Standard audit

| Id | Result | Evidence |
| --- | --- | --- |
| S1 | Clean | `Scripts/verify.sh` exits 0: engine package and app, Debug and Release, arm64 only, 0 compiler warnings. `Scripts/parity.sh` exits 0 with the five Phase 8 comparisons added in phase order (`verify_hud`, `verify_menus`, `verify_mix`, `verify_screenshot`, `verify_save`); every earlier phase still matches C |
| S2 | Clean | `swift format lint --strict --recursive Engine App AppTests` reports nothing |
| S3 | Clean after fixes | No `!` force unwrap, `try!`, `as!`, `fatalError`, `@unchecked Sendable` or `nonisolated(unsafe)` in the 106 Swift files this phase added or changed. One `preconditionFailure` on an unknown server message became a thrown `ProtocolViolation`, as C's "Illegible server message" ends the connection |
| S4 | Clean | Menu pages, option lines and key actions are enums (`MenuSystem.Page`, `OptionLine`, `MoreOptionLine`); status fields are `StatusField`; save sections are typed records (`SavedGameInfo`, `SavedLevel`, `SavedClients`), not integer codes; music sources are `MusicSource` |
| S5 | Clean | Every changed source file cites Raven's C (`Sbar.c`, `Menu.c`, `Screen.c`, `Host_cmd.c`, `SND_DMA.C`, `midi.c`, `KEYS.C`, `Cl_parse.c`, `cl_effect.c`) or the WinQuake file it keeps |
| S6 | Clean after fixes | No changed file is over 300 lines: `GameHost.swift` reached 312 and its input handling moved to `GameHost+Input.swift`. No new or changed function is over 40 lines |
| S7 | Clean | New decoders reject bad input with typed errors: `SaveFileError` for a short or malformed `info.dat` or `.gip`, `FormattedTextScanner` for C's `%f` and `%i` fields; a missing song or picture is silence or nothing drawn, never a crash |
| S8 | Clean | Ledger rows L-21 to L-25 and L-33 are re-enabled or closed and pass. The package and app hold 484 tests (421 at Phase 7); 469 pass and 15 are parked for Phases 9 and 10. No Phase 8 test remains parked |
| S9 | Clean | Every new or changed file starts with `SPDX-License-Identifier: GPL-2.0-or-later`. No retail bytes are committed: the save, menu and HUD comparisons read the packs and the player's saves at run time, and `Reference/` holds patches and capture programs only |

## Found and fixed by this audit

| Finding | Fix |
| --- | --- |
| Picking up a class-dependent weapon (`create wp_weapon2` as the Crusader, or walking over one) crashed: `sentModelIndex` indexed the string table's `ArraySlice` from 0, outside the name | The name is copied into an array first; `CreateCommandTests` "classDependentModel" reproduces the crash without the fix |
| An unknown server message stopped the app with `preconditionFailure` | A thrown `ProtocolViolation`, so the connection ends as in C |
| `GameHost.swift` over 300 lines (S6) | Split into `GameHost+Input.swift` |
| The retail `s0` save's comparison was still marked a known issue after the fix landed | Marker removed from `SavedGameRetailTests` and `verify_save.py`; all five save comparisons match |
| Two comment lines in `Scripts/parity.sh` had lost their `#` | Restored |
| Merging the work left behind three files the port had deleted (`StatusBar+MissionPacks.swift`, `StatusBar+Modern.swift`, `SavedGame.swift`) | Deleted |
| The save menu opened with `maxplayers` above 1, where `M_Menu_Save_f` refuses | `canSave` requires one client; `SaveMenuGateTests` |
| `showpause 0` still drew the pause picture | `SCR_DrawPause`'s check added; `PauseAndLoadingTests` |
| `scr_centertime` was fixed at 4 | Read each frame; `PauseAndLoadingTests` |
| The Metal renderer drew the 3D view under intermission screens 1 to 12, which `SCR_UpdateScreen` skips; the crosshair was drawn there too | The Metal scene pass only clears under an intermission; the crosshair is drawn only with the view |

## Notes

- **Left for Phase 9.** The multiplayer menus (Setup, Join, New Game, Load) and network play from them.
- **Left for Phase 10.** The mission pack's intro and loading screens: nothing sets `intro_playing` or `loading_stage` yet, so the loading bars and the intro's bottom plaque, which the renderer can draw, are not shown. `commands` is catalogued but does nothing.
- **Unit tests only.** The deathmatch overlays with real scores, the pause picture and the loading bars have no C comparison yet.
- **Kept on purpose.** Saves in Application Support, swapped in atomically (D-47); Ogg Vorbis music first (D-32); two HUD styles (D-40); Spatial Headphones and the weapon actions (D-45, D-62); MOUSE4 and MOUSE5 (D-46). Under an intermission the Metal renderer clears around the picture, where the software renderer, like C, leaves the last view.
