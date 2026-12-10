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
| `platform/` | Null drivers for video, input, CD, MIDI, sound and network (loopback only); POSIX file access; the Win32 file calls the hub-save code uses |
| `patches/10-arm64.patch` | 64-bit fixes: `offsetof` for struct offsets, pointers no longer squeezed through `int`, two places that assumed a 32-bit `long`, two prototypes the source called without declaring (one returned a pointer, one took floats), and Windows-only lines guarded |
| `patches/20-program-v111.patch` | Routes the three writes of `cl_playerclass` through one function, and lets the engine start without `infolist.txt`, which only the mission pack ships |
| `patches/25-program-maplist.patch` | Restores, for the v111 variant only, the `maplist.txt` loop the mission pack's engine commented out, so the original game's maps that need `progs2.dat` get it (design doc D-17) |
| `patches/30-capture-hooks.patch` | Calls into the capture modes at the points they need: the end of `SV_SpawnServer`; each tick of `_Host_Frame`'s loop, after `CL_UpdateEffects` (`Ref_HostStep`); and every `Con_Printf` (`Ref_ConsolePrint`) |
| `patches/50-replay-trace.patch` | Calls the replay trace at each demo record read and each message's command byte, and, in the demo modes only, stops `R_RenderView` after `R_SetupFrame` (keeping `R_DrawParticles`' kill pass and `V_SetContentsColor`, the two things drawing changes) and `D_DrawParticle` before it draws |
| `patches/40-spawn-trace.patch` | Calls the spawn trace from `ED_LoadFromFile` (before it starts, at each spawn function, when it returns), from each builtin call and from each store through an entity pointer |
| `capture.c`, `capture_host.c`, `capture_spawn.c`, `capture_demo.c` | The entry point, a static 32 MB heap (the VM's 32-bit string offsets must reach it), the injected clock, the seeded generator, `Ref_Atof`, and the capture modes |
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

Both demo modes first close the main menu that `hexen.rc` opens (`togglemenu`), as a player pressing Escape would: left open, the menu fades the screen every frame, and `Draw_FadeScreen` draws 2,248 random numbers each time.

To find which C function draws a random number, build with `-DREF_RANDOM_CALLERS` (`build.build(..., extra_flags=('-DREF_RANDOM_CALLERS',))`) and run the replay with `REF_RANDOM_CALLERS=<host frame>`: each draw in that frame prints its caller.

## What the source release does not have in C

Raven's `#if !id386` C paths cover only what Quake's software renderer had. Everything HeXen II added to it exists in the release only as x86 assembly, about 10,000 lines in `d_polysa*.asm`, `d_draw16t.asm`, `d_spr8t*.asm`, `d_scana.asm` and `r_edgeb.asm`:

- every alias-model routine (the scalar `D_PolysetDrawFinalVerts` in `d_polyse.c` still has Quake's signature and is disabled by the arm64 patch);
- translucent world spans, translucent water and translucent sprites.

`platform/assembly_only.c` defines those 28 routines as stubs that stop the run with a message naming the routine. Nothing reaches them before the first server frame, which is all Phase 0 needs. Phase 5 (the software renderer) needs real scalar versions before it can capture a frame. Design doc decision D-10: we translate Raven's assembly ourselves, routine for routine, into `translated/` here (chunks 5.2–5.4). Each translated routine cites the assembly file and label it came from, and its stub is removed from `assembly_only.c`. No code from another engine goes into this folder.

## Adding to it

- A fix the engine needs on arm64 goes in `patches/10-arm64.patch`; a new call into the harness goes in `patches/30-capture-hooks.patch`. Keep each patch small and say why in a comment that starts `reference:`.
- A new capture mode is a function in `capture.c` (or a new `.c` file beside it; every `.c` file here is compiled) and a line in `main`.
- A new check is a `verify_*.py` script, run from `Scripts/parity.sh` in phase order.
