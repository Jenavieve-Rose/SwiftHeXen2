<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# The C reference

SwiftHeXen2 proves each phase against Raven's own engine. This folder builds that engine from `../../hexen2/H2MP/code` as a scalar arm64 program with no window, no sound device and no network, and runs it in capture modes that write facts the Swift port must reproduce.

Nothing here ships in the app, and no file of Raven's is copied into this repository: the source is read from the source release beside the project, patched in a temporary folder and compiled there.

## Running it

From the project folder:

```bash
Scripts/parity.sh
```

That runs two checks:

| Script | Checks | Design doc row |
| --- | --- | --- |
| `verify_progdefs.py` | The header CRC rule (below) | T0.4 |
| `verify_first_frame.py` | Both variants build, and each pinned level still starts through its first server frame with the same facts as `Fixtures/` | Chunk 0.7 |

Both need the retail data: `SWIFTHEXEN2_DATA`, or `GameData/data1` (or plain `data1`) beside the project. The mission pack cases need a `portals` folder beside `data1` and are skipped, with a line saying so, when it is absent. The packs are hash-checked and linked read-only into a private run folder; nothing is ever written into the player's installation.

To pin a capture for a new case, add the case to `CASES` in `verify_first_frame.py` and run it with `--pin-new`. It never overwrites a pinned file.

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
| `reference.h` | Pre-included in every file: system headers, Visual C++ spellings (`_inline`, `stricmp`, `__cdecl`), and `rand` redirected to a seeded copy of Visual C++'s generator |
| `shim/` | A minimal `windows.h` and `winquake.h` for the handful of Win32 names the portable files use |
| `platform/` | Null drivers for video, input, CD, MIDI, sound and network (loopback only); POSIX file access; the Win32 file calls the hub-save code uses |
| `patches/10-arm64.patch` | 64-bit fixes: `offsetof` for struct offsets, pointers no longer squeezed through `int`, two places that assumed a 32-bit `long`, two prototypes the source called without declaring (one returned a pointer, one took floats), and Windows-only lines guarded |
| `patches/20-program-v111.patch` | Routes the three writes of `cl_playerclass` through one function, and lets the engine start without `infolist.txt`, which only the mission pack ships |
| `patches/30-capture-hooks.patch` | Calls into `capture.c` at the points a capture mode needs. One so far: the end of `SV_SpawnServer` |
| `capture.c` | The entry point, a static 32 MB heap (the VM's 32-bit string offsets must reach it), the injected clock, the seeded generator, and the capture modes |
| `run.py` | Finds the data, stages a private run folder and runs one capture mode. It passes `-nosound`: with no device, the original `S_Init` reads the device it failed to open |

Time never comes from the machine. Each host frame advances the clock by one server tick (0.05 s), and each read of the clock advances it by 0.1 ms so the engine's wait loops end (`NET_Connect` searches for servers for 1.5 s before joining even the local one). A run therefore repeats exactly.

## Capture modes

Chosen with `HEXEN2_REFERENCE_MODE`. Each phase that proves parity adds the modes it needs.

| Mode | Settings | Writes |
| --- | --- | --- |
| `first-frame` | `HEXEN2_REFERENCE_MAP` (default `demo1`), `HEXEN2_REFERENCE_CLASS` (default `1`) | `captures/first-frame.tsv`: the level, program CRC, class, skill, spawn and server times, edict count, model and sound precache counts, sign-on size, and how many random numbers were drawn |

## What the source release does not have in C

Raven's `#if !id386` C paths cover only what Quake's software renderer had. Everything HeXen II added to it exists in the release only as x86 assembly, about 10,000 lines in `d_polysa*.asm`, `d_draw16t.asm`, `d_spr8t*.asm`, `d_scana.asm` and `r_edgeb.asm`:

- every alias-model routine (the scalar `D_PolysetDrawFinalVerts` in `d_polyse.c` still has Quake's signature and is disabled by the arm64 patch);
- translucent world spans, translucent water and translucent sprites.

`platform/assembly_only.c` defines those 28 routines as stubs that stop the run with a message naming the routine. Nothing reaches them before the first server frame, which is all Phase 0 needs. Phase 5 (the software renderer) needs real scalar versions before it can capture a frame. Design doc decision D-10: we translate Raven's assembly ourselves, routine for routine, into `translated/` here (chunks 5.2–5.4). Each translated routine cites the assembly file and label it came from, and its stub is removed from `assembly_only.c`. No code from another engine goes into this folder.

## Adding to it

- A fix the engine needs on arm64 goes in `patches/10-arm64.patch`; a new call into the harness goes in `patches/30-capture-hooks.patch`. Keep each patch small and say why in a comment that starts `reference:`.
- A new capture mode is a function in `capture.c` (or a new `.c` file beside it; every `.c` file here is compiled) and a line in `main`.
- A new check is a `verify_*.py` script, run from `Scripts/parity.sh` in phase order.
