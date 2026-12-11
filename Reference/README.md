<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# The C reference

SwiftHeXen2 proves each phase against Raven's own engine. This folder builds that engine from `../../hexen2/H2MP/code` as a scalar arm64 program with no window, no sound device and no network, and runs it in capture modes that write facts the Swift port must reproduce.

Nothing here ships in the app, and no file of Raven's is copied into this repository: the source is read from the source release beside the project, patched in a temporary folder and compiled there.

## Running it

From the project folder:

```bash
Scripts/parity.sh
```

That runs these checks:

| Script | Checks | Design doc row |
| --- | --- | --- |
| `verify_progdefs.py` | The header CRC rule (below) | T0.4 |
| `verify_first_frame.py` | Both variants build, and each pinned level still starts through its first server frame with the same facts as `Fixtures/` | Chunk 0.7 |
| `verify_host.py` | The `host` capture (below) reproduces the Swift tests' fixtures: the clock trace, the console and command traces, and the variable and command catalogues | T1.1, T1.2, A1.1 |
| `verify_spawn.py` | The `spawn` capture (below) equals `hexentool spawn --fields` byte for byte: demo1 in all four classes, village1, rider1a (progs2.dat) and the mission pack's keep1 | Phase 3 exit gate |
| `verify_replay.py` | The `record-demo` capture records the three scripts in `demos/` twice, alike byte for byte and equal to `demos/pins.tsv`; the `replay` capture then plays each at normal pace and as a timedemo, and `hexentool replay` must give the same record and message trace and the same client state every 20 host frames | T4.8, T4.9, Phase 4 exit gate |
| `verify_frames.py` | The `frame` capture draws the 12 checkpoint frames of the three recorded demos (frames 32, 128 and 256 of each, and 230, 1000 and 1700 of crusader-village1) twice, alike index for index; `hexentool render` must then give the same six stages of the 3D view, the same finished 320 by 200 screens and the same palettes | T5.6, T5.8, Phase 5 exit gate |
| `verify_translations.py` | Builds the relatives program (below) and draws seeded synthetic triangles, spans, sprites, particles and scan lines through every routine of `translated/` and through its nearest C relative: the opaque alias routines against `d_polyse.c`'s C forms, each alias draw mode, `D_DrawSpans16T`, the translucent turbulent spans and `Turbulent8`, `D_SpriteDrawSpansT`/`T2`, `D_DrawSingleZSpans`, `D_DrawParticle` and `R_GenerateTSpans` against their opaque or C forms on inputs where the two must agree. Every colour and depth index must match; one line per routine pair. The same program then writes the translucent-writer fixture (`relatives/relatives_fixture.c`: `D_DrawSpans16T`, translucent `Turbulent8`, `D_SpriteDrawSpansT`, translucent particles and the two translucent alias modes over a known screen through synthetic tint tables), which must equal the committed `Engine/Tests/HexenSoftwareRendererTests/Fixtures/translucent-writers.bin`; `--pin` rewrites it. Needs no game data | T5.7, T5.2 |
| `verify_alias_scale.py` | Generates a synthetic alias model and has the `alias` capture (below) draw it in nine cases of entity scale (every axis choice and anchor) and absolute light; model and capture must equal the committed `alias-scale.mdl` and `alias-scale.bin` in the same fixtures folder, which the Swift test draws again; `--pin` rewrites them | T5.3 |
| `verify_play.py` | The `play` capture (below) plays each script in `play/` and must equal its pinned copy in `Fixtures/play/`, which the Swift tests compare with; `hexentool play` then plays the same scripts and must give the same rows (positions within 1/32 unit, angles within 0.1 degree, the rest exactly) and the same contacts. `demo1-opening` is Blackmarsh's first 120 ticks; `demo1-route` fights, dies, restarts the level and walks `demo1-exit.route` to Barbican; `demo1-hub` takes the Crusader to Barbican and back with `changelevel2`, then saves the hub, plays on, loads it and crosses to Barbican again from the save (T8.3); `demo1-fight` walks the Paladin up to Blackmarsh's yellow spiders, which see and bite; `--pin` rewrites the fixtures | T6.4, T6.5, T6.6, 6.7, Phase 6 exit gate, T8.3 |
| `verify_save.py` | The `save` capture (below) and `hexentool save` play `save/write-hub.txt` (demo1, `changelevel2 demo2`, `save c1`) and must write the same `c1` folder (`info.dat` and one `.gip` per level) byte for byte, and the same rows; each engine then loads the C `c1`, the Swift `c1` and the retail `s0` and `quick` samples (staged as `x`, the game folder never written), plays `save/load.txt` and saves `y`, and the two must give the same rows and the same `y` folder. The C rows after loading the retail samples are pinned in `Fixtures/save/` for `SavedGameRetailTests`; `--pin` rewrites them. A difference waiting on another chunk is listed in the script's `PENDING` and reported without failing | T8.2 |
| `verify_traces.py` | The `traces` capture (below) traces eight moves through `demo1` with `SV_Move` for a box of each of the six hulls' sizes, the hull named by the mover's `hull` field and then chosen by size, and must equal `Fixtures/traces.demo1.tsv`, which `RetailTraceTests` traces again in Swift and compares exactly; `--pin` rewrites it | T6.1 |
| `verify_menus.py` | The `menu` capture (below) plays `menus/menu-steps.txt` through HeXen II's Menu.c and writes 22 screens (the main menu without its MULTIPLAYER line on both sides, design doc D-51); `hexentool menus` plays the same keys through the Swift menus, and every index and palette byte must match. With the mission pack it runs `v112` over `data1` and `portals`; without it `v111`, skipping the two class screens (Swift offers the Demoness only with the mission pack, design doc D-34) | 8.5 |
| `verify_mix.py` | The `mix` capture (below) mixes the scene in `Engine/Tests/HexenClientTests/Fixtures/demo1-mix.tsv` through Raven's `SND_DMA.C` and `SND_MIX.C`; its SHA-256 must equal `demo1-mix.sha256` beside it, and `hexentool mix` must give the same bytes. `--pin` rewrites the digest | T8.1 |
| `verify_screenshot.py` | The `screenshot` capture (below) fills the screen with a known pattern and runs `screenshot` twice: it must print `Wrote shots/hexen00.pcx` and then `hexen01.pcx`, and the first file's SHA-256 must equal `AppTests/Fixtures/screenshot.sha256`, which the app's `ScreenshotTests` compares with its own PCX of the same screen; `--pin` rewrites it | Chunk 8.9 |

All of them need the retail data: `SWIFTHEXEN2_DATA`, or `GameData/data1` (or plain `data1`) beside the project. The mission pack cases need a `portals` folder beside `data1` and are skipped, with a line saying so, when it is absent. The packs are hash-checked and linked read-only into a private run folder; nothing is ever written into the player's installation.

To pin a capture for a new case, add the case to `CASES` in `verify_first_frame.py` and run it with `--pin-new`. It never overwrites a pinned file. `verify_host.py --pin` rewrites the host fixtures in the Swift test folders, after a change to `console-steps.txt` or to the capture; review the diff before keeping it.

## Two variants from one source

The source release is the v1.12 mission-pack engine. Its `progdefs.h` lays out the system variables of the mission pack's game program (CRC 26905). The original game's program (CRC 38488) declares slightly different system globals, so the released engine refuses to load it.

| Variant | Built against | Runs |
| --- | --- | --- |
| `v112` | Raven's `progdefs.h`, as released | `data1` + `portals`, the mission pack's program |
| `v111` | A header regenerated from the original game's `progs.dat` (`-DREF_PROGRAM_V111`) | `data1` only, the original game's programs |

`progdefs.py` regenerates the header the way the HexenC compiler wrote it. **The header CRC rule** is what makes that trustworthy:

1. The text of Raven's `progdefs.h` hashes to 26905, the CRC its last line claims.
2. The header regenerated from the original `progs.dat` and `progs2.dat` hashes to 38488, the CRC stored in those programs.
3. The header regenerated from the mission pack's `progs.dat` is Raven's `progdefs.h`, byte for byte.

The two layouts differ in one place. v1.12 has the global `cl_playerclass`; v1.11 does not, and has four `modelindex_*` class globals instead. The system entity fields are identical.

## What is changed, and why

The harness changes the engine as little as it can. Every change is in one of these places.

| Where | What |
| --- | --- |
| `build.py` | Copies the `.c` and `.h` files with lower-case names and Unix line endings, applies `patches/`, compiles with `-ffp-contract=off` (no fused multiply-add, design doc R1), `-fwrapv`, `-fno-strict-aliasing`, and the two defines every configuration of Raven's project sets (`QUAKE2RJ`, `RJNET`). `id386` stays off, so no assembly is used |
| `reference.h` | Pre-included in every file: system headers, Visual C++ spellings (`_inline`, `stricmp`, `__cdecl`), `rand` redirected to a seeded copy of Visual C++'s generator and `RAND_MAX` set to its 0x7fff (macOS's is 0x7fffffff, which made every HexenC `random()` 65536 times too small), and `atof` redirected to `Ref_Atof`, which reads numbers as Visual C++ 5's did: no hexadecimal, `inf` or `nan`, which macOS's C99 `atof` would accept (design doc D-12) |
| `shim/` | A minimal `windows.h` and `winquake.h` for the handful of Win32 names the portable files use |
| `platform/` | Null drivers for video, input, CD, MIDI and network (loopback only); a sound device that is a capture buffer in the `mix` mode and absent otherwise (`sound_reference.c`); POSIX file access; the Win32 file calls the hub-save code uses |
| `patches/10-arm64.patch` | 64-bit fixes: `offsetof` for struct offsets, pointers no longer squeezed through `int`, two places that assumed a 32-bit `long`, two prototypes the source called without declaring (one returned a pointer, one took floats), and Windows-only lines guarded |
| `patches/20-program-v111.patch` | Routes the three writes of `cl_playerclass` through one function, lets the engine start without `infolist.txt`, which only the mission pack ships, and has `SV_UserFriction` count a `friction` of 0 as 1: the original game's `PlayerPreThink` stores 0 every frame (design doc D-27) |
| `patches/25-program-maplist.patch` | Restores, for the v111 variant only, the `maplist.txt` loop the mission pack's engine commented out, so the original game's maps that need `progs2.dat` get it (design doc D-17) |
| `patches/30-capture-hooks.patch` | Calls into the capture modes at the points they need: the end of `SV_SpawnServer`; each tick of `_Host_Frame`'s loop, after `CL_UpdateEffects` (`Ref_HostStep`); and every `Con_Printf` (`Ref_ConsolePrint`) |
| `patches/50-replay-trace.patch` | Calls the replay trace at each demo record read and each message's command byte, and, in the demo and play modes, stops `R_RenderView` after `R_SetupFrame` (keeping `R_DrawParticles`' kill pass and `V_SetContentsColor`, the two things drawing changes, and in the play mode `R_DrawViewModel`, which sets `cl.light_level` for the move that monsters read) and `D_DrawParticle` before it draws |
| `patches/60-translated-renderer.patch` | Leaves `d_polyse.c`'s C forms of the alias-model routines out of the build (they compile only with `-DREF_C_RELATIVES`, for comparing a translation with its C relative): `translated/d_polysa.c` replaces them (design doc D-10). Under `-DREF_C_RELATIVES` it also compiles Quake's `D_PolysetDrawFinalVerts` (an array and a count), renamed `D_PolysetDrawFinalVertsQuake` so it does not clash with HeXen II's three-vertex prototype |
| `patches/65-frame-stages.patch` | Reports each stage of the 3D view from `R_RenderView` to the frame capture (`Ref_RenderStage`: world, models, translucent, particles, view model, warp) |
| `patches/70-translated-particles.patch` | Leaves `d_part.c`'s `D_DrawParticle` out of the build in the same way: HeXen II drew particles with `d_parta.asm`, translated in `translated/d_parta.c` (design doc D-22) |
| `patches/80-play-trace.patch` | Reports each touch function about to run (`SV_TouchLinks`, `SV_Impact`) to the play capture's contact list (`Ref_PlayTouch`), and in the play mode only returns from `Draw_FadeScreen` before it draws its 2,248 random numbers (design doc D-25) |
| `patches/85-save-clock.patch` | Has `Host_SavegameComment` stamp each save with `Ref_SaveClock ()` in place of `time (NULL)`, so the comment in `info.dat` can be compared byte for byte (run with `TZ=UTC`) |
| `patches/87-no-multiplayer.patch` | Takes MULTIPLAYER out of `M_Main_Draw` and `M_Main_Key` in `menu.c`: SINGLE PLAYER, OPTIONS, HELP and QUIT at rows 0 to 3 and a cursor that wraps over four, as SwiftHeXen2's main menu has them, since the port has no network play (design doc D-51). The other captures close the main menu without choosing from it |
| `patches/40-spawn-trace.patch` | Calls the spawn trace from `ED_LoadFromFile` (before it starts, at each spawn function, when it returns), from each builtin call and from each store through an entity pointer |
| `capture.c`, `capture_host.c`, `capture_spawn.c`, `capture_demo.c`, `capture_frame.c`, `capture_alias.c`, `capture_play.c`, `capture_traces.c`, `capture_mix.c`, `capture_menu.c`, `capture_screenshot.c`, `capture_hud.c`, `capture_save.c` | The entry point, a static 32 MB heap (the VM's 32-bit string offsets must reach it), the injected clock, the seeded generator, `Ref_Atof`, and the capture modes |
| `build.py --relatives`, `relatives/` | A third program, `hexen2-reference-v112-relatives`, for `verify_translations.py` only: the reference's objects, plus `d_polyse.c` and `d_part.c` compiled a second time with `-DREF_C_RELATIVES` and every symbol they define renamed `Cref_<name>` (a header generated from `nm`), so a translation and its C relative link side by side; `capture.c`'s `main` is renamed and `relatives/relatives.c` supplies the program's own. The `v111` and `v112` programs are built exactly as before |
| `run.py` | Finds the data, stages a private run folder and runs one capture mode. It passes `-nosound`: with no device, the original `S_Init` reads the device it failed to open. The `host` mode passes `-simsound` instead, so `S_Init` registers its variables and commands without opening a device |

Time never comes from the machine. Each host frame advances the clock by one server tick (0.05 s), and each read of the clock advances it by 0.1 ms so the engine's wait loops end (`NET_Connect` searches for servers for 1.5 s before joining even the local one). A run therefore repeats exactly.

## Capture modes

Chosen with `HEXEN2_REFERENCE_MODE`. Each phase that proves parity adds the modes it needs.

| Mode | Settings | Writes |
| --- | --- | --- |
| `first-frame` | `HEXEN2_REFERENCE_MAP` (default `demo1`), `HEXEN2_REFERENCE_CLASS` (default `1`) | `captures/first-frame.tsv`: the level, program CRC, class, skill, spawn and server times, edict count, model and sound precache counts, sign-on size, and how many random numbers were drawn |
| `spawn` | `HEXEN2_REFERENCE_MAP` (default `demo1`), `HEXEN2_REFERENCE_CLASS` (default `1`), `HEXEN2_REFERENCE_SKILL` (default `1`), `HEXEN2_SPAWN_FIELDS` for the full trace | `captures/spawn.txt`, written when `ED_LoadFromFile` returns, before any physics: each spawn function run, the precaches and the music; with fields, also every spawn, builtin call and pointer store in order, the saved globals, every edict with its free flag and every field, the sign-on bytes and the light styles. The generator restarts at its first state as the entities start loading, as the Swift spawner's does |
| `host` | `console-steps.txt` and `data1/reftrace.cfg` in the run folder (`verify_host.py` links them from the Swift fixtures); `v111`, `-simsound` | `variables.tsv` (every variable after `Host_Init`, newest first, with its flags), `command-list.txt` (`list`'s output), `host-time.tsv` (15 `Host_Frame` calls: the inputs, `realtime`, `oldrealtime`, `host_frametime`, `host_time`, ticks and tick length), `commands.txt` (alias, quoted semicolon and `wait`) and `console.txt` (the console steps replayed, with every button and four variables after each frame). Before each key step the mode sets `key_dest` to the game, as the Swift replay assumes. It registers one command of its own, `refmark`, before `Host_Init` |
| `record-demo` | `demo-steps.txt` in the run folder (a line per step: host frames, a tab, console text), `HEXEN2_REFERENCE_DEMO` | `captures/<demo>.dem`. Each host frame is one 0.05 s tick, so a recording repeats byte for byte. The engine writes demos into the mission pack's folder even in `v111`, so the mode creates it |
| `replay` | `HEXEN2_REFERENCE_DEMO`, `HEXEN2_REFERENCE_CHECKPOINTS` (host frames, comma-separated), `HEXEN2_REFERENCE_TIMEDEMO` | `captures/opcodes.txt` (`P <record> <host frame> <size>` for each record, then each message's start offset and command) and `checkpoint-NNNNNN.tsv` after each listed frame: client times, camera, the entities linked that frame (statics are added while drawing, so they are absent), the view weapon, stats, status fields, objectives, light styles and their values, dynamic lights, client effects, every active particle, the palette and the random generator's state. Runs at 60 host frames a second |

| `frame` | `HEXEN2_REFERENCE_DEMO`, `HEXEN2_REFERENCE_CHECKPOINTS` (default 32, 128, 256) | In each checkpoint frame, `captures/frame-NNNNNN.<stage>.idx` (the view's rows after each stage), `frame-NNNNNN.z16` (the depth buffer after the particles), `demo-NNN.idx` (the finished 320 by 200 screen) and `demo-NNN.pal`; and `translucent-frames.txt`, every host frame whose translucent pass changed the view. Plays at 60 host frames a second at viewsize 110 (design doc D-21). The status bar is drawn, at the 46 rows `SB_Init` gives it, over the view (Phase 8 undid D-24) |
| `alias` | none (the model is `data1/models/t53.mdl`, which `verify_alias_scale.py` writes into the run folder) | `captures/alias-scale.bin`: nine cases of one synthetic alias model under entity scale, scale axes and anchors and absolute light, each drawn by `R_AliasCheckBBox` and `R_AliasDrawModel` (fixed lighting in place of `R_LightPoint`) over a hashed screen with a cleared depth buffer, written as the changed runs of colour and depth (design doc T5.3) |
| `play` | `play-steps.txt` in the run folder (host frames, a tab, console text; `route <file>` walks a waypoint table, also in the run folder: x, y, radius and height limit per leg) | `captures/play.tsv`, a row per host frame once the player is signed on (frame, level, server time, origin, velocity, view angles, health, both manas, experience, level, class, weapon, flags, vials, torches and `light_level`), and `captures/contacts.tsv`, the player's first touch of each trigger, button, door and exit. Each host frame is one 0.05 s tick; nothing is drawn, the loading plaque's fade included (design doc D-25), but the view model is still lit so the player's light reaches the server |
| `hud` | `HEXEN2_REFERENCE_DEMO`, `HEXEN2_REFERENCE_HUD` (a script in `hud/`: a host frame, a tab, then `command <console text>`, `message <hex bytes>` or `capture`) | `captures/hud-NNNNNN.idx`, the finished 320 by 200 screen after each `capture` frame. Plays the demo as the `frame` mode does; before a frame it parses the script's server messages with `CL_ParseServerMessage` (`svc_update_inv`, `svc_plaque`, `svc_intermission`) and queues its console text (`invright`, `+showinfo`, `_cl_playerclass`), so the status bar, inventory row, information panel, plaques and intermission screens can be compared (design doc 8.4, 8.6). `hexentool hud` plays the same script |
| `save` | As `play`; `HEXEN2_REFERENCE_CLOCK` (seconds since 1970, default 1600000000) is the wall clock every save comment is stamped with. Run with `TZ=UTC` | As `play`, and the save folders under `portals/` (the engine saves into the mission pack's folder even in `v111`, so the mode creates it); the hub's temporary folder is `temp/` |
| `traces` | Nothing: it starts `demo1` as the Paladin and stops after the first server frame | `captures/traces.tsv`, one row per trace: the hull, how it was chosen (`field` or `size`), the box, the move, then the fraction, end, plane normal, start-solid and all-solid flags and the entity hit |
| `mix` | `demo1-mix.tsv` in the run folder; run without `-nosound`, so `S_Init` starts the capture device (`platform/sound_reference.c`: 11,025 Hz 16-bit stereo, 2^20 samples) | `captures/mix.raw`: the scene's events (`static`, `start`, `stop`, `move` for `S_UpdateSoundPos`, `local`) played with demo1's ambient levels, the play position moved to `frame * 11025 / 60` before each `listener` line's `S_Update`; the buffer from time 0 to `paintedtime` |
| `menu` | `menu-steps.txt` in the run folder (per line: key names or `-`, a tab, host frames, a tab, a capture name or `-`; the pseudo-key `SAVEMENU` opens the save menu with `sv.active` set for the call); `-simsound` | `captures/<name>.idx` (the finished 320 by 200 screen) and `<name>.pal` for each named step. Each key is a `Key_Event` press and release; each host frame is one 0.05 s tick. No level is loaded, so the menus draw over the console background and `Draw_FadeScreen`'s random numbers never enter a screen (design doc D-19, D-25). The reference has no video driver menu, so `vid_menudrawfn` and `vid_menukeyfn` are set to empty functions: the options menu then shows its Video Options line as the Windows game does |
| `screenshot` | Nothing: it fills the 320 by 200 screen with (3x + 5y) mod 256 after `Host_Init` | `shots/hexen00.pcx` and `shots/hexen01.pcx` in the game folder, written by `SCR_ScreenShot_f` with `host_basepal`. v1.12 always makes `portals` the game folder, so the mode creates it first |

Both demo modes, `frame` and `play` first close the main menu that `hexen.rc` opens (`togglemenu`), as a player pressing Escape would (the `menu` mode keeps it, and the Swift app now draws it: design doc D-31 is closed by Phase 8's menus): left open, the menu fades the screen every frame, and `Draw_FadeScreen` draws 2,248 random numbers each time.

To find which C function draws a random number, build with `-DREF_RANDOM_CALLERS` (`build.build(..., extra_flags=('-DREF_RANDOM_CALLERS',))`) and run the replay with `REF_RANDOM_CALLERS=<host frame>`: each draw in that frame prints its caller.

## What the source release does not have in C

Raven's `#if !id386` C paths cover only what Quake's software renderer had. Everything HeXen II added to it exists in the release only as x86 assembly, about 10,000 lines in `d_polysa*.asm`, `d_draw16t.asm`, `d_spr8t*.asm`, `d_scana.asm` and `r_edgeb.asm`:

- every alias-model routine (the scalar `D_PolysetDrawFinalVerts` in `d_polyse.c` still has Quake's signature and is disabled by the arm64 patch);
- translucent world spans, translucent water and translucent sprites.

Design doc decision D-10: we translate Raven's assembly ourselves, routine for routine, into `translated/` here (chunks 5.2–5.4), as scalar C that keeps the registers' widths, the x87 operations' order and every quirk (each marked `QUIRK:`). Each file cites the assembly file it came from and each routine its label; no code from another engine goes into this folder. Phase 0 left a stub for each of the 28 routines in `platform/assembly_only.c`; none is left. `d_parta.asm` is translated too (D-22), so particles draw as the shipped game drew them, although `d_part.c` has a C form. `R_GenerateSpans` and `D_DrawSpans8` keep their C forms, which draw what their assembly drew.

## Adding to it

- A fix the engine needs on arm64 goes in `patches/10-arm64.patch`; a new call into the harness goes in `patches/30-capture-hooks.patch`. Keep each patch small and say why in a comment that starts `reference:`.
- A new capture mode is a function in `capture.c` (or a new `.c` file beside it; every `.c` file here is compiled) and a line in `main`.
- A new check is a `verify_*.py` script, run from `Scripts/parity.sh` in phase order.
