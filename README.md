<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
<div align="center">

# SwiftHeXen2

**Raven Software's *HeXen II* (engine v1.12), rebuilt in Swift 6 for Apple Silicon Macs on the foundation of [SwiftQuake](https://github.com/Jenavieve-Rose/SwiftQuake).**

[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://swift.org)
[![macOS 26+](https://img.shields.io/badge/macOS-26%2B-000000?logo=apple&logoColor=white)](https://www.apple.com/macos/)
[![Apple Silicon](https://img.shields.io/badge/arm64-Apple%20Silicon%20only-5e5ce6)](#apple-silicon-specifics)
[![Metal 4](https://img.shields.io/badge/Metal-4-8e8e93)](https://developer.apple.com/metal/)
[![Licence: GPL-2.0-or-later](https://img.shields.io/badge/licence-GPL--2.0--or--later-blue)](COPYING)
[![All phases closed](https://img.shields.io/badge/roadmap-all%20phases%20closed-1f7a4d)](#roadmap)
[![Release 0.9.1](https://img.shields.io/badge/release-0.9.1-5e5ce6)](https://github.com/Jenavieve-Rose/SwiftHeXen2/releases/tag/v0.9.1)

<img src="https://upload.wikimedia.org/wikipedia/en/b/b1/HexenIIbox.jpg" alt="Hexen II (1997) box art" height="330">

<sub>*Hexen II* box art (Raven Software / id Software, 1997), via Wikipedia. See [image credits](#image-credits).</sub>

</div>

---

## Contents

- [What SwiftHeXen2 is](#what-swifthexen2-is)
- [Goals](#goals)
- [Roadmap](#roadmap)
- [Building](#building)
- [Playing](#playing)
- [How the engine works](#how-the-engine-works)
- [History of the engine](#history-of-the-engine)
- [The project in numbers](#the-project-in-numbers)
- [Repository layout](#repository-layout)
- [Image credits](#image-credits)
- [Licence](#licence)

---

## What SwiftHeXen2 is

SwiftHeXen2 is a port of ***HeXen II*** (the v1.12 engine of the *Portal of Praevus* source release, protocol 19) to Swift 6. *HeXen II* is a heavily extended *Quake* engine, and SwiftQuake already is that *Quake* engine in modern Swift with parity proven against C. So this port does not start from nothing: it **forks SwiftQuake and adapts it**, module by module, phase by phase.

Raven's C source, released under the GPL on 10 November 2000, is the **behavioural oracle**. Every phase proves parity against a scalar C build of that source, byte for byte where it can and within a stated tolerance where floating point allows.

**Where it stands today: every phase is closed and SwiftHeXen2 0.9.1 is released. Phase 9 (networking) was withdrawn: SwiftHeXen2 is single player only.** The console, its commands and variables, the key actions and the host clock behave exactly like *HeXen II*'s, checked line for line against traces of Raven's own engine. Every file of the retail game data, and of the mission pack, now decodes: maps with eight hulls, both model formats, the tint and colour tables and the text tables. The game logic runs: *HeXen II*'s compiled programs load in Swift, and spawning a level, for any class, gives the same edicts, precaches and sign-on bytes as Raven's engine, byte for byte. The client speaks protocol 19: three demos recorded by Raven's engine play back in Swift with the same camera, entities, status, effects and every particle at every message, frame after frame. The software renderer draws those demos as Raven's engine drew them, index for index, translucent water, model draw modes and particles included, with Raven's x86 assembly translated to scalar C to prove it. The server is now *HeXen II*'s: a Paladin starts Blackmarsh, fights, dies, restarts and leaves for Barbican, and a Crusader travels the hub to Barbican and back, with every 20 Hz tick of the player's state equal to Raven's engine. The Metal renderer draws the same frames on the GPU, translucency, model modes and particles included, and the two renderers can be swapped mid-game. And it is now a game you can play from start to save: *HeXen II*'s own menus, status bar, inventory, plaques and intermission screens, its sound mix and its music (Ogg Vorbis or MIDI), and its hub saves, which load and write byte for byte as Raven's engine does, your own saves included. Every one of the 42 levels, and *Portal of Praevus* with its Demoness, starts and plays as Raven's engine does, and a fresh clone builds and passes every test. Network play is not planned: SwiftHeXen2 is single player only (see the [roadmap](#roadmap)).

It is not a wrapper around the C code and not a line-by-line translation. Each type is rewritten so that its name, its stored properties and its method names say what it does before you open a single method body:

| HeXen II in C | SwiftHeXen2 |
| --- | --- |
| `-1` and `0` sentinels | Optionals: `lightmapOffset: Int?` |
| A negative child index means "leaf" | `enum BSPChild { case node(Int), leaf(Int) }` |
| `#define` bit flags (`U_*`, `SC1_*`, `DRF_*`, `EF_*`) | `OptionSet` types: `UpdateFlags`, `StatusChanges`, `DrawFlags`, `ModelFlags` |
| Three settings packed into one `drawflags` integer | A struct of enums, decoded once: `LightMode`, `ScaleAxes`, `ScaleOrigin` |
| Integer codes (`svc_*`, `CE_*`, class 1–5) | Enums with raw values: `ServerMessage`, `ClientEffectKind`, `PlayerClass` |
| System variables at fixed struct offsets (`progdefs.h`) | `SystemGlobals` and `SystemFields`, resolved by name when a program loads |
| `memcpy` struct reads and pointer arithmetic | A bounds-checked `BinaryReader` with typed reads |
| `Sys_Error` and `longjmp` | Typed throws that name the file, section and byte offset |

You bring your own copy of *HeXen II*. **No game data is ever bundled or committed.** You point SwiftHeXen2 at your `data1` folder, which it only ever reads.

## Goals

1. Play the single-player campaign, protocol 19 demos and version 5 hub saves with retail `data1` and its unmodified `progs.dat`, as each of the four classes.
2. Provide the console, the menus, the status bar with its inventory, the plaques, and MIDI or CD-track music.
3. ~~Play co-op and deathmatch with classic *HeXen II* peers~~: withdrawn. SwiftHeXen2 is single player only (design doc D-51).
4. Run the *Portal of Praevus* mission pack through the `portals` game folder, with its fifth class.
5. Ship **two renderers that can be swapped mid-game**: a faithful 320 × 200 software renderer and a native Metal 4 renderer.
6. Give every phase a test suite and a code audit, and close a phase only when every test passes.

**The contract:** macOS 26 or later, arm64 only (M1 or newer), Swift 6 language mode with strict concurrency and warnings as errors, and Apple frameworks only. The shipping app contains no C, C++ or Objective-C.

**Not in 1.0:** network play of any kind, HexenWorld, protocol 18 (v1.11 demos), other Apple platforms, and signed or notarized downloads. Players build the app from source.

## Roadmap

The work runs in **eleven gated phases**, one of them withdrawn: Phase 9, networking, was dropped when SwiftHeXen2 became single player only (D-51). Each phase lists its chunks, tests and audit items in the [design document](Docs/DesignDoc.html). A phase closes, and gets one commit, only when every row is ticked and `Scripts/verify.sh` is green. A test that cannot pass until a later phase is disabled, never deleted, and listed in the document's deferred-test ledger until that phase re-runs it.

<p align="center"><img src="Docs/images/chart-roadmap.svg" alt="Bar chart: roadmap progress. Phases 0 and 1 have all 17 of 17 rows ticked, Phase 2 all 24 of 24, Phase 3 all 18 of 18, Phase 4 all 22 of 22, Phase 5 all 23 of 23, Phase 6 all 18 of 18, Phase 7 all 16 of 16 and Phase 8 all 20 of 20. Phase 9 is withdrawn. Phase 10 has all 14 of 14." width="760"></p>

```mermaid
flowchart LR
    P0["0 · Foundation and seed"] --> P1["1 · Core runtime"] --> P2["2 · Game data"]
    P2 --> P3["3 · HexenC VM"]
    P2 --> P4["4 · Client & demos"]
    P4 --> P5["5 · Software renderer"]
    P3 --> P6["6 · Server & playable map"]
    P4 --> P6
    P4 --> P7["7 · Metal renderer"]
    P5 --> P7
    P5 --> P8["8 · Player experience"]
    P6 --> P8
    P9["9 · Networking (withdrawn)"]
    P7 --> P10["10 · Mission pack & release"]
    P8 --> P10
    classDef done fill:#1f7a4d,stroke:#1f7a4d,color:#ffffff
    classDef withdrawn fill:none,stroke:#8e8e93,stroke-dasharray:4 3,color:#8e8e93
    class P0,P1,P2,P3,P4,P5,P6,P7,P8,P10 done
    class P9 withdrawn
```

| Phase | Its exit gate |
| --- | --- |
| 0 · Foundation and seed | A clean checkout runs `Scripts/verify.sh` green, and `Scripts/parity.sh` reproduces the header CRC rule ✅ |
| 1 · Core runtime | The console, commands and host clock match the C traces with no game data ✅ |
| 2 · Game data | 42 BSPs, 367 MDLs, 50 SPRs, 431 WAVs, 297 LMPs and 16 MIDI headers decode with no errors ✅ |
| 3 · HexenC VM | `hexentool spawn --map demo1` matches the C trace for all four classes ✅ |
| 4 · Client and demos | Three demos recorded by the C reference match C at every message boundary ✅ |
| 5 · Software renderer | Twelve retail checkpoint frames match the C reference exactly, every stage of the 3D view and the finished screen ✅ |
| 6 · Server and playable map | Both engines leave Blackmarsh and enter `demo2` in the same state ✅ |
| 7 · Metal renderer | Switch renderers during live `demo1`, pause, resume, and capture a frame that replays in Xcode ✅ |
| 8 · Player experience | Launch, pick data and a class, travel `demo1` to `demo2`, save, quit, relaunch, load and play on, in both renderers ✅ |
| 9 · Networking | Withdrawn: single player only (D-51) |
| 10 · Mission pack and release | Every map reaches its checkpoints in both renderers; a clean clone builds and passes every test ✅ |

## Building

The short version is in **[BUILDING.md](BUILDING.md)**. The details follow.

### You need

- An Apple Silicon Mac (M1 or newer) on **macOS 26** or later
- **Xcode 26** or later (Swift 6.4+)
- Your own copy of *HeXen II*, patched to v1.11: `pak0.pak` and `pak1.pak`, with the loose `progs.dat`, `progs2.dat`, `strings.txt` and `hexen.rc`
- Optional: *Portal of Praevus*, as a `portals` folder with `pak3.pak`
- To run `Scripts/verify.sh` or change `project.yml`: [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`); `verify.sh` regenerates the project to check the committed one is current
- Only for the C parity harness: Python 3 and Raven's source release in `../hexen2`

### Build and run

```bash
git clone https://github.com/Jenavieve-Rose/SwiftHeXen2.git
```

```bash
cd SwiftHeXen2 && open SwiftHeXen2.xcodeproj
```

Press **⌘R**. The Xcode project is committed, so XcodeGen is not needed to build.

From the command line instead:

```bash
xcodebuild -project SwiftHeXen2.xcodeproj -scheme SwiftHeXen2 -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath build build
```

### Test

Put the game data where the tests find it: set `SWIFTHEXEN2_DATA` to your `data1` folder, or place it in `GameData/data1` beside the checkout. The mission pack is the `portals` folder next to `data1`. Without data, retail-data tests are skipped, never silently passed. The tests that replay the three demos recorded by the C reference (Phase 4 and 5) also need `Scripts/parity.sh` to have run once, which records them into `Reference/build/demos`; until then they are skipped too.

```text
HeXen2_Mac/
├── GameData/
│   ├── data1/           pak0.pak, pak1.pak, progs.dat, progs2.dat, strings.txt (never committed)
│   └── Portals/         pak3.pak, progs.dat, strings.txt, infolist.txt (never committed)
├── hexen2/H2MP/code/    Raven's GPL source (parity harness only)
└── SwiftHeXen2/         this repository
```

Run the full gate (lint, project check, Debug and Release builds, all tests). From a fresh clone, with `GameData` beside it as above, it takes about seven minutes on an M4 Pro:

```bash
Scripts/verify.sh
```

Or only the engine package tests:

```bash
MTL_CAPTURE_ENABLED=1 swift test --package-path Engine
```

Check the C reference (it builds Raven's source headless for arm64 and replays the pinned captures; it needs `hexen2` beside the clone as above):

```bash
Scripts/parity.sh
```

Audit a release build (arm64 only, system libraries only, `COPYING` and `NOTICE` in the app, no game data in the repository or the app; the record is [Docs/release-audit.md](Docs/release-audit.md)):

```bash
Scripts/release-audit.sh
```

After editing `project.yml`, regenerate and commit the project (`verify.sh` fails if it is stale):

```bash
xcodegen generate
```

How the C reference is built, what is patched and how to add a capture mode are in [Reference/README.md](Reference/README.md).

## Playing

**Yes, on your own.** The app builds and launches, and its launcher asks for your *HeXen II* folder (the one holding `data1`, and `portals` for the mission pack) and the renderer. *HeXen II*'s main menu opens: start a new mission, pick a class and a difficulty, and play. The status bar, inventory (`[` and `]` to choose, Enter to use), information panel (Tab), plaques and intermission screens are *HeXen II*'s; the sound is mixed as Raven's engine mixes it; Options › Music Type picks the music: **MIDI** plays the packs' MIDI through Apple's synthesizer, **CD** plays the CD's music from the Ogg Vorbis files in `music/`, and **All Codecs** plays the CD's music and falls back to MIDI on levels that have none. Save and load from the menus or with `save` and `load`: saves are *HeXen II*'s slot folders, kept in the app's Application Support folder, and the saves already in your game folder load too. A game controller works, Options › Spatial Headphones turns on macOS spatial sound, and Customize Controls binds the next and previous weapon (to the mouse wheel, say). *HeXen II* became playable in stages:

| After | You can |
| --- | --- |
| Phase 4 | Watch demos recorded by the C reference play back in the client |
| Phase 5 | See them drawn by the 320 × 200 software renderer |
| Phase 6 | Start Blackmarsh as any class, fight, and leave for Barbican |
| Phase 7 | Play it through the Metal renderer at the window's resolution, and switch renderers mid-game |
| Phase 8 | Pick data and a class in the launcher, travel a hub, save, quit and resume, with sound and music ✅ |
| Phase 10 | Play *Portal of Praevus* as the Demoness, its intro and objectives included, and every level of the campaign ✅ |

Since Phase 1 the console is already *HeXen II*'s: its commands (`list`, `saveconfig`, `+crouch`, `+infoplaque`), its variables and its start-up through `hexen.rc`. Since Phase 2 every asset of `data1` and `portals` loads, since Phase 3 `hexentool spawn --map demo1 --class 2` spawns a level through the game's own program exactly as the original does, since Phase 4 `hexentool replay --data <folder> --demo <name> --frames 32 --out <folder>` plays a protocol 19 demo through the client and writes its state at the frames asked for, since Phase 5 `hexentool render` with the same options draws it and writes every stage of the 3D view and the finished screen, and since Phase 6 `hexentool play` plays a script of console commands and host frames (the format of `Reference/play/*.txt`) on the Swift server and writes the player's state at every tick. This section is rewritten as each of the phases above closes.

Two things come from SwiftQuake as it is now. A windowed game opens and resizes in whole multiples of the screen's shown size, so the picture fills the window with no black bars (`vid_fill` and **native 4:3** size freely), and **Options → Spatial Headphones** (`snd_spatial 1`) places each sound in the world around you, for headphones or speakers. Spatial sound is off by default; with it off the mix is the original's, byte for byte.

## How the engine works

### Architecture

SwiftHeXen2 is one Swift package of ten engine modules plus two executables. The layers never depend upward, and the renderers and audio only ever read an immutable snapshot of the frame. The modules exist today as SwiftQuake's code under these names; the labels below say what each becomes.

```mermaid
flowchart TB
    subgraph APPS["Apps"]
        APP["SwiftHeXen2 app<br/>SwiftUI shell · AppKit game view · display-linked frame loop"]
        TOOL["hexentool<br/>headless inspection, replay and capture"]
    end
    subgraph RENDER["Rendering"]
        SW["HexenSoftwareRenderer<br/>edges · spans · surface cache<br/>tint-table translucency · indexed 320 × 200"]
        MTL["HexenMetalRenderer<br/>BSP triangles · lightmaps · MSL<br/>frames in flight on unified memory"]
    end
    subgraph GAME["Game"]
        HOST["HexenHost<br/>clock · adaptive 20 Hz tick · hub saves"]
        CL["HexenClient<br/>protocol 19 · demos · effects · mixer"]
        SV["HexenServer<br/>physics · six hulls · spawn · hub travel"]
        NET["HexenNetworking<br/>loopback between client and server"]
    end
    subgraph RUNTIME["Runtime"]
        VM["HexenVM<br/>progs.dat v6 · 105 opcodes · edicts<br/>a program per map"]
        CMD["HexenCommands<br/>tokenizer · buffer · cvars · bindings"]
    end
    subgraph DATA["Data"]
        AST["HexenAssets<br/>PAK · BSP29 · MDL · SPR · WAD2 · WAV<br/>tint and text tables"]
        FND["HexenFoundation<br/>BinaryReader · message codec · errors"]
    end
    APPS --> RENDER --> GAME --> RUNTIME --> DATA
```

### What HeXen II adds to Quake

Raven licensed the *Quake* engine and rebuilt much of it around classes, inventories and hubs. These differences are the port's work list: each phase opens with a **difference chunk** that diffs its C files against *WinQuake*'s and ports every change.

| | *Quake* (SwiftQuake) | *HeXen II* (SwiftHeXen2) |
| --- | --- | --- |
| Player | One marine | Four classes (Paladin, Crusader, Necromancer, Assassin), a fifth in the mission pack, with levels and experience |
| Levels | A sequence of maps | Hubs: connected maps that keep their state while you travel between them |
| Game logic | QuakeC, 66 opcodes, 79 builtin slots | HexenC, 105 opcodes, builtins to slot 106, and a second program for ten of the maps |
| Game program | One system-variable layout (CRC 5927) | Two: the original game (CRC 38488) and the mission pack (CRC 26905) |
| Network protocol | 15 | 19, with delta-compressed entity updates and 60 server-driven client effects |
| Server tick | Every host frame | 20 Hz, interpolated by the client |
| Collision | Three hulls per map | Eight hull slots per map model, six sizes in use |
| Rendering | Opaque world and models | Translucent water, surfaces, models and sprites through tint tables; scaled and absolutely lit models |
| Models | MDL version 6 | Version 6 and the mission pack's version 50 |
| Saves | One text file | A folder per slot with a file for every map visited in the hub |
| Music | CD tracks | MIDI by name, or CD tracks |
| Text | In the program | `strings.txt`, `infolist.txt` and `puzzles.txt`, indexed by number |

### One host frame

*HeXen II* keeps *Quake*'s design: a client–server game **even in single player**, with your keyboard driving a client that talks to a server in the same process over a loopback channel. It is what makes demos and saves fall out of one code path; SwiftHeXen2 keeps the loopback and drops the network play the design also gave *HeXen II* (D-51). What changes is the clock. The server no longer runs every frame; it ticks twenty times a second, and the client interpolates between ticks.

```mermaid
sequenceDiagram
    autonumber
    participant D as Display link
    participant H as HexenHost
    participant C as HexenCommands
    participant S as HexenServer + HexenVM
    participant L as Client (HexenClient)
    participant R as Renderer
    D->>H: tick (wall-clock delta)
    H->>H: HostClock filters the delta (≥ 1/72 s)
    H->>C: run the command buffer (aliases, binds, wait)
    H->>S: zero or more 20 Hz server ticks:<br/>physics, thinks, touches
    S-->>L: protocol 19 messages over the loopback
    L->>L: parse, interpolate between ticks,<br/>update view, effects and player status
    L->>R: RenderFrame (immutable, Sendable snapshot)
    R-->>D: pixels (software 320 × 200 or Metal)
```

### The console and the clock

Phase 1 made the runtime *HeXen II*'s. Three things changed that a player would notice, and each is checked against a trace of Raven's engine, captured by the reference's `host` mode:

- **The clock ticks at 20 Hz.** `HostClock` still allows at most 72 frames a second, but the game now advances in ticks of 0.05 s (`HX_FRAME_TIME`). With `sys_adaptive` on, a long frame runs several ticks; a remainder shorter than a tick is not simulated but carried into the next frame, and a stall of over a second counts as one tick. `GameHost` runs the server, the client's read and the client effects once per tick. Fifteen frames of the C clock, adaptive and not, match to the last bit.
- **The console knows *HeXen II*'s names.** All 170 variables the engine registers are typed Swift values with C's defaults and flags, such as `ConsoleVariable.adaptiveTick` for `sys_adaptive`. Every command exists in the order C registers it, so `list` prints what the original prints. Numbers are read as the shipped game's `atof` read them, which, unlike *Quake*'s own reader, takes no hexadecimal.
- **New actions and start-up.** `+crouch` and `+infoplaque` act only while keys go to the game. Start-up runs `hexen.rc`; `config.cfg` keeps mouse look held across launches, and `saveconfig` writes another configuration file, always into Application Support, never the game folder.

The message limits rose too: a reliable message or demo record may hold 20,000 bytes, and the transport buffer 16,384.

### The game data

Phase 2 taught the asset layer *HeXen II*'s files. Everything decodes into immutable, `Sendable` values, and a damaged file fails with its name, the section and the byte offset.

- **The search path is Raven's.** `GameFileSystem` mounts `data1`, then a game folder such as `portals` above it. Each folder's loose files come before its own packs, which is how the retail game's loose `progs.dat` and `strings.txt` win; `pak0` to `pak9` are each tried and gaps skipped. `gfx/pop.lmp` decides the registered check, as in `COMMON.C`.
- **Maps carry eight hulls.** A map model's record holds eight head nodes, so it is 80 bytes, not 64. `ClipHull` names the six hulls `MODEL.C` sizes: point, player, scorpion, crouch, hydra and golem. Five retail maps have so many clip nodes that their 16-bit links wrap past 32,767; the decoder keeps those as `wrappedNode`, and Phase 6 decides how the server reads them.
- **Models in two formats.** `AliasModel` reads *Quake*'s `IDPO` version 6 and the mission pack's `RAPO` version 50, whose triangles index texture coordinates separately. `ModelFlags` names all 25 model flags, and a model's bounds come from every pose.
- **Tables for colour and text.** `TintTable` holds the two 65,536-byte translucency tables, `ClassColorTranslation` the per-class colour rows of `player.lmp`, and `ConsoleFont`, `BigFontKerning` and `InversePalette` the rest. `StringTable`, `ObjectiveList`, `PuzzleNames` and `ProgramMapList` split their text files exactly as Raven's loaders do, carriage returns and all.

`GameAssets.decodeAsset(at:)` picks the decoder from a file's name, and the T2.8 retail scan runs it over every packed file.

### The game logic

Phase 3 runs *HeXen II*'s game logic: the compiled HexenC programs `progs.dat` and `progs2.dat`, and the mission pack's own. The engine only interprets them; every monster, weapon and door is in the program.

- **One loader, two layouts.** `HexenProgram` reads the version 6 file and accepts either system-globals CRC: 38488 for the original game, 26905 for the mission pack. System variables are found by name, never at a fixed offset, so one engine runs both; `cl_playerclass` exists only in the mission pack's.
- **105 instructions.** `Opcode` names them all. *HeXen II* added compound assignment (`+=`, `*=` and the rest, also through entity fields), bounds-checked global arrays, `switch` with `case` ranges, random numbers, bit set and clear, and the `CSTATE` and `CWSTATE` frame cycles that animate monsters and weapons. A fault, such as a bad pointer or a loop that never ends, names the function and the statement.
- **Builtins.** `Builtin` names all 114 slots and says who provides each: the virtual machine itself (math, strings, random numbers, frame stepping), the level (precaches, light styles, static entities, effects), or the server (traces and movement, which Phase 6 completes).
- **A program per map.** `maplist.txt` sends ten of the original game's maps, `rider1a` among them, to `progs2.dat`. The released v1.12 engine had switched that off; SwiftHeXen2 follows v1.11, which the data was made for, and `ProgramLibrary` swaps programs on a map change.
- **Spawning a level.** `LevelSpawner` turns the map's entity text into edicts, drops those the game mode, class or skill excludes, and calls each one's spawn function. The spawn functions already trace lines, drop items to the floor and start effects, so the HeXen II hull choice and rotated-brush collision came forward from Phase 6.

`hexentool spawn --map demo1 --class 3 --fields` prints every spawn, builtin call, field write, precache, sign-on byte and light style. The C reference prints the same trace, and `Scripts/parity.sh` compares them on seven levels and classes.

### The client and demos

Phase 4 gives the client *HeXen II*'s protocol 19, everything it draws on top of the world, and demo playback.

- **Messages.** `ServerMessageParser` reads messages 0 to 53 into the `ServerMessage` enum. Every read is bounded: a cut or corrupt message fails with the record, the message and the byte offset, and never reads past its datagram.
- **Delta updates.** The server sends each entity against a *reference frame*, a snapshot the client acknowledged earlier. `ReferenceFrames` keeps them as `Cl_parse.c` does: a new sequence merges what the last one recorded, a lost or expired frame falls back to the old base, and `svc_clear_edicts` removes entities from it.
- **The player's status.** Health, mana, level, experience, the six attributes, fifteen artifact counts, rings, puzzle pieces and objectives arrive as bits in `svc_update_inv`; `StatusChanges` names all 56 and `PlayerStatus` keeps them.
- **Effects.** The server starts and ends 60 kinds of client effect (rain, fountains, teleport smoke, the rider's death); temporary entities start streams such as the lightning and sunstaff beams. Raven's 29 particle kinds, rain and snow among them, run in a 7,000-slot pool that draws from the same seeded `rand()` as the C, in the same order.
- **The view.** `ViewCalculator` interpolates between the 20 Hz updates, then adds bob, roll, punch, the crouch height and the palette tints.

**Proving it.** The C reference gained two modes. `record-demo` plays scripted input into Raven's engine and records three demos: Blackmarsh as the Paladin, the village as the Crusader and the rider's lair as the Paladin, each with `god`, every weapon and every attack. `replay` plays them back. `Reference/verify_replay.py` records each demo twice (the bytes must match the pinned SHA-256), then replays it in C and in Swift at normal pace and as a `timedemo`. The two must agree at every one of 14,541 message boundaries, and at a checkpoint every 20 host frames that holds the camera, every entity, the status, the lights, the effects, every particle, the palette and the random generator's state. They agree exactly.

### The software renderer

Phase 5 turns SwiftQuake's 320 × 200 software renderer into *HeXen II*'s. Most of what Raven added exists only as x86 assembly, so the Swift code follows the assembly's scalar translation, quirks and all.

- **Two passes for translucency.** The first scan leaves translucent surfaces out and remembers the rows they cover; after the models, the edges are restored and those rows are scanned again. Translucent spans test the depth buffer but never write it, and blend through `gfx/tinttab2.lmp` (`mainTransTable`): `table[texel × 256 + screen]`. Water is translucent when `r_transwater` is on, `*lowlight` always is, and `*BLACK` draws solid black.
- **Models in five draw modes.** Opaque, translucent, transparent, holey and special-translucent, with scale by axis and anchor, absolute light, class colours, `colorshade` tints and the 160 × 480 skins `skin100` and `skin101`.
- **Sprites, particles and lights.** Translucent sprites keep the assembly's end-around carry in 1/z. Particles follow `d_parta.asm`: single-precision projection, translucent colours, rain streaks and snow flakes. Dynamic lights can be negative or dark, as `R_AddDynamicLights` lets them.
- **The 2D layer.** A 512-glyph console font, the version stamped on the console background, centred messages broken at `@` and drawn in red, the small font, cropped pictures and the random fade.

**Proving it.** The C reference gained a `frame` capture mode, and `hexentool render` writes the same files: after each stage of the 3D view (world, models, translucent pass, view model, particles, warp) and the finished screen with its palette. `Reference/verify_frames.py` draws twelve checkpoint frames of the three reference demos twice in C, then once in Swift: all 72 stage images and 12 screens agree, every one of their 64,000 palette indices. Fixtures drawn by the translated assembly also pin the translucent writers and scaled, absolutely lit models.

### The server

Phase 6 turns SwiftQuake's server into *HeXen II*'s, from collision to hub travel, and plays the game's own program on it.

- **Collision.** Six hull sizes, chosen as `SV_HullForEntity` does: by the moving entity's `hull` field when the game sets one, otherwise by the box's size (point, crouching player, player or golem, and the small pentacle hull on maps that ask for it), with monsters' boxes kept centred. The scorpion and hydra hulls are reached only through the field. Traces walk the clip nodes recursively, and point contents report water currents.
- **Movement.** Fifteen move types. Push-pull objects such as barrels step like monsters when the player walks into them; fly-missiles and bounce-missiles have their own clip rules; a phase-through solid lets some missiles pass bodies. Friction reads each entity's `friction` field, except that the original game's program stores 0 there every frame, which its own engine read as normal friction (D-27); swimming and flying share speed by class, as `SV_USER.C` does.
- **The 20 Hz tick.** The server runs only when 0.05 s have gathered, and a level change runs two ticks in its first frame, as Raven's adaptive clock does. Client commands carry the reference frame, the crouch button, inventory impulses and a light level: the light on the player's weapon, as `R_DrawViewModel` measures it, which is all monsters see the player by (D-28).
- **Hub travel.** `changelevel` starts a new unit. `changelevel2` keeps the level being left in memory and brings it back as it was, with its own clock, when the player returns; Phase 8 writes the same state to disk.

**Proving it.** The C reference gained a `traces` mode, which traces eight moves through Blackmarsh for every hull, by field and by size: Swift gives the same 96 results, bit for bit. A `play` mode runs a script of console text and host frames in Raven's engine and records the player's state at every tick and every trigger touched; `hexentool play` runs the same scripts on the Swift server. Four scripts (the 120-tick opening; a Paladin who walks into Blackmarsh's spiders and is bitten; a Paladin who fights, dies, restarts and walks to the exit; a Crusader who travels to Barbican and back with `changelevel2`) give 1,578 rows, identical to C's. One harness choice makes that possible: C's loading-plaque fade draws 2,248 random numbers from the generator the server shares, so the play capture skips it, as the Swift session draws no plaque (D-25).

### The Metal renderer

Phase 7 turns SwiftQuake's Metal 4 renderer into *HeXen II*'s. It draws the same `RenderFrame` as the software renderer, in palette indices, and shares that renderer's code for everything that is not drawing: where a model stands, how it is lit, which skin and colour table it uses, and where each particle lands.

- **Indices, not colours.** The scene is drawn into an 8-bit index target with an object ID and depth beside it. The palette is applied only when the finished screen is presented, so the tint tables can be used as the game used them.
- **Tint tables on the GPU.** `tinttab.lmp` and `tinttab2.lmp` are 256 × 256 textures. A blending fragment reads the index already on screen (Apple GPUs read the framebuffer in the shader) and looks up the row it draws against it, as the assembly did.
- **Translucent surfaces once each.** Translucent water and brush entities draw in two passes over a tile-memory depth: the first finds the nearest translucent surface at each pixel, the second blends only that one, so a pixel never blends twice and nothing behind it is lost.
- **Models as WinQuake placed them.** Opaque, holey, transparent, translucent and special-translucent models each get their own rule. The vertex shader snaps every vertex to the pixel WinQuake truncated it to, which brought the weapon from about 55% of its pixels matching to 96%.
- **The order of the frame.** Opaque world, opaque models, the blended models in list order, translucent world, weapon and particles, as `R_RenderView_` draws them.

**Proving it.** The software renderer is the oracle here, already proved against Raven's engine. The Metal tests play the three reference demos through both renderers and compare them: flat regions of the image match exactly, 94% to 99% of each view matches index for index, and so does every status bar pixel the 2D layer draws, and all 131,072 tint-table entries read back through the GPU's lookup. A calibration room checks silhouettes, object IDs and depth. A live test switches renderers during `demo1`, pauses, resumes and writes a GPU capture for Xcode. `Docs/differences-phase7.md` lists what still differs and why: the GPU samples every pixel centre where WinQuake stepped across 16-pixel spans, and a face's vertex lying on another face's edge can leave a one-pixel crack.

### The player's game

Phase 8 replaces what was still *Quake*'s between the player and the game with Raven's own code, ported from `Sbar.c`, `Menu.c`, `Screen.c`, `Host_cmd.c`, `SND_DMA.C` and `midi.c`. `Docs/differences-phase8.md` lists every difference it acted on.

- **Status bar.** The sliding bar with its health chain, mana, armour class and level, the inventory row with its own selection (`invleft`, `invright`, `invuse`, sent to the server as `clc_inv_select`), the information panel, active rings and artifacts, puzzle pieces and the deathmatch overlays. It draws in both renderers, and the frame checks now include it.
- **Menus.** The main, single player, class, difficulty, load and save (12 slots), options, keys (44 actions: HeXen II's 43, with next and previous weapon in place of change weapon) and help pages, drawn in the big font with its kerning, the sliding titles and the quit credits. NEW MISSION starts the mission pack's opening text when `portals` is there. Options adds one Mac setting the original never had: Spatial Headphones.
- **Plaques and intermissions.** String-table plaques, the objectives plaque, the pause picture, the loading bars and all twelve intermission screens, typed out as the original types them.
- **Sound.** The mixer gains *HeXen II*'s rules: a sound can be moved while it plays, stopping a channel stops only the dynamic channels, and a looping sound (attenuation 4) always starts, however far away.
- **Music.** `bgmtype midi` plays a level's song as MIDI from the packs; `cd` plays the CD's music from `music/trackNN` or `music/<song>.ogg` (macOS decodes Ogg Vorbis itself); `all` (All Codecs) plays the CD's music and falls back to MIDI. *Portal of Praevus* plays its own songs from `portals`; missing music never stops the game.
- **Hub saves.** A save is *HeXen II*'s slot folder: `info.dat` and one `.gip` per level visited, written to a sibling folder and swapped in at once, so a failed write never harms the last save. Saves in the game folder are read, never written.
- **The app.** A launcher that picks the data, the game, the class and the renderer; *HeXen II*'s keys and a game controller; square, whole pixels in software mode; audio and music that pause in the background; `screenshot` writes PCX files as the original does.

**Proving it.** Five new C comparisons join `Scripts/parity.sh`. A scripted scene of static, moving, stopped and local sounds mixes to the same 94,998 stereo frames in both engines, byte for byte. Raven's menus, driven by the same key presses, draw the same 24 screens index for index (22 since the multiplayer menu went, D-51); so do 11 status bar, plaque and intermission screens injected into a demo, and the 96 frame checks now with the bar drawn. Both engines write the same save folder, byte for byte; each loads its own save, the other's and the player's retail `s0` and `quick` saves to the same state; and a fifth play script takes every artifact and uses them from the inventory, tick for tick with C. `screenshot` writes the same PCX file.

### The mission pack and the release

Phase 10 finishes the port. *Portal of Praevus* mounts as the `portals` game folder over `data1`, with its own program (CRC 26905), strings and objectives text. Its fifth class, the Demoness, plays with the version 50 models, the objectives plaque, and the four messages the mission pack added to protocol 19 (50 to 53: interpolated view angles, King of the Hill, the status bar toggle and moving sounds). The mission pack's intro plays as a demo with the status bar hidden, the loading bars advance as a level loads, and `commands` lists every console command.

**Every level, checked against C.** A versioned checkpoint file, written by Raven's engine and never by hand, holds each level's state after 200 host frames: the program it runs, its edicts, precaches and sign-on size, and the player after the last frame. The Swift game reproduces all 47 rows (all 42 levels of `data1`, every class at Blackmarsh, and the Demoness), and both renderers draw each one. The checkpoints caught two real bugs: live play ran `progs.dat` on the five levels that need `progs2.dat`, and a reused entity kept its old network baseline. Both are fixed.

**Release.** `Scripts/release-audit.sh` checks a Release build: arm64 only, system frameworks only, the GPL notice inside, no game data anywhere. `hexentool benchmark` times the reference demos in both renderers; [`Docs/performance.md`](Docs/performance.md) has the numbers, and [`Docs/release/`](Docs/release) archives the build settings, test reports and hardware for this release.

### The C reference

Phase 0's real product is the oracle every later phase is measured against: Raven's own engine, built from the source release as a headless arm64 program. [`Reference/build.py`](Reference/build.py) copies the C files into a temporary folder, applies six small patches, and compiles them scalar (`id386` off) with `-ffp-contract=off`, so fused multiply-add cannot hide floating-point differences. Null drivers stand in for the window, sound, music and network. Time is injected and `rand()` is a seeded copy of Visual C++'s generator, so a run repeats exactly.

**Two variants from one source.** The source release is the v1.12 mission-pack engine, and it refuses the original game's program: the two programs declare slightly different system globals, and the engine checks a CRC of the header that lays them out. So the reference is built twice. `v112` is the engine as released. `v111` is the same engine compiled against a header regenerated from the original `progs.dat`.

What makes the regenerated header trustworthy is the **header CRC rule**, which `Scripts/parity.sh` checks:

1. The text of Raven's `progdefs.h` hashes to 26905, the CRC its last line claims.
2. The header regenerated from the original `progs.dat` and `progs2.dat` hashes to 38488, the CRC stored in those programs.
3. The header regenerated from the mission pack's `progs.dat` is Raven's `progdefs.h`, byte for byte.

Both variants then run `map <name>` through the first server frame of five pinned cases. Blackmarsh (`demo1`) spawns 285 edicts and precaches 331 models and 216 sounds; the mission pack's `keep1`, entered as the Demoness, spawns 306 edicts.

**What the source release does not have in C.** *Quake* shipped a C fallback for every assembly routine. *HeXen II* did not: what Raven added to the software renderer exists only as x86 assembly, about 10,900 lines in ten files. That is every alias-model routine in five draw modes, translucent world surfaces, translucent water and translucent sprites. Phase 5 translated them to scalar C in `Reference/translated/`, routine for routine from Raven's assembly alone, keeping register widths, the x87's order of operations and every quirk, so the reference stays Raven's code plus this harness and nothing else. `Reference/verify_translations.py` builds each translation beside its nearest C relative and checks the two agree on 33 routine pairs.

### Apple Silicon specifics

| Concern | Approach |
| --- | --- |
| Architecture | arm64 only. The x86 assembly (`*.asm`) is replaced by the Swift form of the `#if !id386` C paths and, where *HeXen II* has no C path, of our scalar translation of the assembly |
| Byte order | Every read goes through `BinaryReader`, so the code never depends on host byte order |
| Floating point | No x87 80-bit intermediates. The C reference is built with `-ffp-contract=off`, so fused multiply-add cannot hide differences |
| Pointer width | The 1997 source assumes 32-bit pointers and a 32-bit `long`. The reference's arm64 patch fixes the places that matter; the Swift port has no pointers to get wrong |
| Memory | Metal buffers use `.storageModeShared`: the software renderer writes straight into a shared texture |
| Audio | The original 11,025 Hz mixer paints into a ring that an `AVAudioSourceNode` reads; the render callback never waits for the game |
| Music | `AVMIDIPlayer` plays the game's `midi/*.mid` with the system sound bank; CD tracks play from files when present |
| Networking | None: single player only (D-51) |

<p align="center">
<img src="https://upload.wikimedia.org/wikipedia/commons/thumb/b/b9/KL_Intel_Pentium_P54C_200.jpg/960px-KL_Intel_Pentium_P54C_200.jpg" alt="Intel Pentium P54C 200 MHz processor" height="260">
&nbsp;&nbsp;
<img src="https://upload.wikimedia.org/wikipedia/commons/thumb/d/df/Mac_Mini_M1_chip.jpg/960px-Mac_Mini_M1_chip.jpg" alt="Apple M1 chip on a Mac mini logic board" height="260"><br>
<sub>Then and now. Left: the Intel Pentium that the engine's hand-tuned x86 assembly targeted (Konstantin Lanzet, CC BY-SA 3.0). Right: an Apple M1, SwiftHeXen2's minimum (Sonic8400, CC BY-SA 4.0).</sub>
</p>

## History of the engine

```mermaid
timeline
    title From the Serpent Riders to Apple Silicon
    1994 : Heretic, Raven's fantasy shooter on the Doom engine
    1995 : Hexen adds classes and hubs
    1996 : Quake ships on id Software's first true 3D engine
    1997 : Hexen II, on a heavily modified Quake engine (September)
    1998 : Portal of Praevus mission pack
         : HexenWorld and the Siege mod
    2000 : Raven releases the Hexen II source under the GPL (10 November)
    2000s : Source ports keep the game running, Hammer of Thyrion among them
    2020 : Apple M1 brings Apple Silicon to the Mac
    2024 : Swift 6 introduces data-race safety
    2026 : SwiftQuake closes all eleven phases
         : SwiftHeXen2 forks it. Phase 0 closed - the C reference starts the game's levels
         : Phase 1 closed - the console and the 20 Hz clock match Raven's engine
         : Phase 2 closed - every retail asset decodes, eight hulls and all
         : Phase 3 closed - the game's own programs spawn every level as Raven's engine does
         : Phase 4 closed - demos recorded by Raven's engine replay in Swift, every particle alike
         : Phase 5 closed - the software renderer draws them as Raven's assembly did, index for index
         : Phase 6 closed - the Swift server plays Blackmarsh to Barbican, tick for tick with Raven's engine
         : Phase 7 closed - the Metal renderer draws the same frames on the GPU, tint tables and all
         : Phase 8 closed - menus, status bar, sound, music and hub saves, the game playable from launch to save
         : Phase 9 withdrawn - SwiftHeXen2 becomes single player only
         : Phase 10 closed - every level and the mission pack match Raven's engine; released as 0.9.0
```

**1994–95: the Serpent Riders.** Raven Software of Madison, Wisconsin built *Heretic* and then *Hexen* on id Software's *Doom* engine. *Hexen* brought three character classes and **hubs**: groups of connected levels where a switch thrown in one opens a door in another.

**1997: a third dimension.** For *Hexen II*, Raven licensed the *Quake* engine and extended almost every part of it. Brian Raffel directed; Rick Johnson, who later signed the source release as lead programmer, and Ben Gokey programmed it. It shipped in September 1997 with four classes, experience levels, an inventory of artifacts, breakable scenery and translucent water, and it sent the player across four themed continents to reach Eidolon, the last Serpent Rider.

<p align="center">
<img src="https://upload.wikimedia.org/wikipedia/commons/thumb/d/d6/20220821_Raven_Software.jpg/960px-20220821_Raven_Software.jpg" alt="Raven Software's building in 2022" height="230">
&nbsp;
<img src="https://upload.wikimedia.org/wikipedia/commons/thumb/0/02/Brian_Raffel%2C_2009.jpg/960px-Brian_Raffel%2C_2009.jpg" alt="Brian Raffel in 2009" height="230"><br>
<sub>Raven Software in 2022 (ArthurPants, CC0) · Brian Raffel, Raven's co-founder and <em>Hexen II</em>'s director, in 2009 (Jordan McBride, CC BY-SA 3.0).</sub>
</p>

**1998: one more class.** The mission pack *Portal of Praevus* added a fifth continent, a fifth class (the Demoness), objectives, rain and snow. Its engine, version 1.12, is the one this port follows. The same year Raven released *HexenWorld*, built on *QuakeWorld*'s networking, and the *Siege* mod for it.

**2000: the source goes free.** On 10 November 2000 Raven released the *Hexen II* and *HexenWorld* source under the GNU GPL. That release is the `hexen2/` folder this project reads from, and it is why SwiftHeXen2 is GPL as well. Community ports have kept the game running on modern systems ever since.

<p align="center">
<img src="https://upload.wikimedia.org/wikipedia/commons/thumb/6/63/Quake_-_family_tree.svg/960px-Quake_-_family_tree.svg.png" alt="The Quake engine family tree" width="420"><br>
<sub>The <em>Quake</em> engine family tree, with <em>Hexen II</em> among its first branches. Tei and Bayo, CC BY 2.0.</sub>
</p>

**Today: Swift on Apple Silicon.** SwiftHeXen2 treats the 2000 release as a specification, as SwiftQuake treated id's. The aim is the engine's behaviour exactly, down to the palette index, in modern Swift that the compiler checks for data races.

## The project in numbers

<p align="center"><img src="Docs/images/chart-source.svg" alt="Bar chart of total lines: HeXen II C and headers 95,748; x86 assembly 19,854; SwiftHeXen2 42,016" width="760"></p>

<p align="center"><img src="Docs/images/chart-modules.svg" alt="Bar chart of Swift code lines per engine module" width="760"></p>

<p align="center"><img src="Docs/images/chart-tests.svg" alt="Bar chart of Swift Testing functions per test target, with the number parked in each: 486 functions in all, none parked" width="760"></p>

<p align="center"><img src="Docs/images/chart-retail.svg" alt="Bar chart of what the retail packs hold: 431 sounds, 367 alias models, 297 pictures, 50 sprites, 42 maps, 16 MIDI files" width="760"></p>

All five charts on this page are generated from the repository by [`Docs/images/make_images.py`](Docs/images/make_images.py), and they follow GitHub's light or dark theme.

### Facts the tests pin

| Fact | Value | Checked by |
| --- | ---: | --- |
| Retail packs | `pak0`, `pak1` and `pak3` match their SHA-256 digests; a wrong pack is rejected | T0.2 |
| Test suites | 486 test functions: all pass, none parked; the deferred-test ledger is empty | `Scripts/verify.sh` |
| Header CRC rule | 26905 for the source header, 38488 regenerated from `progs.dat` and `progs2.dat` | T0.4 |
| Host clock | 15 frames of the C clock trace, adaptive ticks included, match exactly | T1.1 |
| Console | 25 frames of console output, buttons and variables match the C trace line for line | T1.2 |
| Catalogue | 170 variables and 146 commands, in C's order, with C's defaults and flags | A1.1 |
| Message limits | 20,000-byte reliable messages and demo records, a 16,384-byte transport buffer, 1,024-byte datagrams | T1.4 |
| `pak0` / `pak1` entries | 696 / 523 (520 distinct names), 1,207 unique names in all | T2.7 |
| `demo1.bsp` (Blackmarsh) | 4,802 faces, 1,473 leaves, 100 models, 670 entities | T2.7 |
| Retail scan | 42 BSP, 367 MDL, 50 SPR, 431 WAV, 297 LMP, 16 MIDI and `gfx.wad` decode, and every file of `pak3` | T2.8 |
| Maps past 32,767 clip nodes | `demo2` 42,747, `egypt2` 36,084, `keep5` 33,772, `tibet7` 37,125 | T2.7 |
| `maplist.txt` | 10 maps run `progs2.dat` | T2.9 |
| `progs.dat` / `progs2.dat` | v6, CRC 38488; 61,718 / 58,202 statements, 1,634 / 1,477 functions, 49,080 / 47,069 globals, 392 words an edict | T3.4 |
| Program per map | `rider1a` runs `progs2.dat`, `demo1` runs `progs.dat` | T3.6 |
| Blackmarsh (`demo1`) spawn, each of the four classes | 592 spawn functions, 330 models, 215 sounds, MIDI `casa1`, CD track 2; the full trace matches C byte for byte | T3.7, `Scripts/parity.sh` |
| Spawn parity | `demo1` (four classes), `village1`, `rider1a` and `keep1`: 63,567 to 218,713 trace lines each, identical to C | `Scripts/parity.sh` |
| Blackmarsh (`demo1`), first server frame in C | 285 edicts, 331 models, 216 sounds, a 4,657-byte sign-on | `Scripts/parity.sh` |
| `keep1` as the Demoness, first server frame in C | 306 edicts, 268 models, 183 sounds | `Scripts/parity.sh` |
| Reference demos | `paladin-demo1` 498 records, `crusader-village1` 744, `paladin-rider1a` 603; the same bytes each time C records them | T4.8 |
| Demo parity | 16,488 message boundaries and 264 checkpoints, at both paces, identical to C | T4.9, `Scripts/parity.sh` |
| Frame parity | 12 checkpoint screens and 72 stage images of the three reference demos, every one of 64,000 indices identical to C; C draws each twice alike | T5.5, T5.6, T5.8, `Scripts/parity.sh` |
| Translated assembly | 33 routines from Raven's x86 assembly match their nearest C relative index for index | T5.7, `Scripts/parity.sh` |
| Surface cache | 768 KB, least recently used surfaces evicted, emptied on a new level | A5.2 |
| Hull traces | 96: eight moves through `demo1` for each of the six hulls, chosen by field and by size, bit for bit with C | T6.1, `Scripts/parity.sh` |
| Scripted play | 1,578 ticks over four scripts (157, 443, 677 and 301), every player value identical to C, the weapon's light included | T6.4, T6.6, `Scripts/parity.sh` |
| Monster sight | Blackmarsh's spiders see the Paladin and bite him nine times, on the same ticks as in C | 6.8, `Scripts/parity.sh` |
| Blackmarsh route | `trigger_once`, `trigger_multiple`, then the `trigger_changelevel` to Barbican at host frame 641, as in C | T6.5 |
| Metal against software | 11 checkpoints of the three reference demos: 1,671 flat-region probes identical, 94% to 99% of each view the same index, every status bar pixel the 2D layer draws identical | T7.4, T7.5 |
| Tint tables on the GPU | All 131,072 entries of `tinttab.lmp` and `tinttab2.lmp` read back through the shader's own lookup; all 256 palette entries from the drawable | T7.3 |
| Live switch | Software to Metal and back during live `demo1`, paused and resumed, with a `.gputrace` for Xcode | T7.6 |
| Sound mix | 94,998 stereo frames over 512 host frames of a scripted `demo1` scene, byte for byte with C's `SND_DMA.C` and `SND_MIX.C` | T8.1, `Scripts/parity.sh` |
| Menus | 22 screens driven by the same key presses, every index and palette byte identical to C; the reference's main menu is patched to drop MULTIPLAYER as the port does (D-51) | 8.5, `Scripts/parity.sh` |
| Status bar and screens | 11 screens of the bar, inventory row, information panel, a plaque and intermissions, identical to C; the 96 frame checks now draw the bar | 8.4, 8.6, `Scripts/parity.sh` |
| Saves | Both engines write the same `c1` folder (372,267 bytes); C's save, Swift's save and the retail `s0` and `quick` load to the same state and save again byte for byte | T8.2, `Scripts/parity.sh` |
| Hub round trip through a save | `demo1` → `demo2` → `demo1`, saved, loaded and crossed again: 585 ticks identical to C | T8.3, `Scripts/parity.sh` |
| Inventory | Every artifact taken, a torch and a Crystal Vial used from the row: 474 ticks identical to C | T8.4, `Scripts/parity.sh` |
| Music | All 16 retail MIDI songs load; all 27 Ogg Vorbis files in `data1/music` and `Portals/music` decode | T8.6 |
| `pak3` (mission pack) | 245 entries: 108 MDL (100 of them version 50), 63 WAV, 29 LMP, 17 BSP, 16 SPR, 10 MIDI; every one decodes | T10.3 |
| Mission pack `progs.dat` | v6, CRC 26905, 83,034 statements, 2,043 functions | 10.2 |
| Mission pack spawns | All 17 levels of `pak3`, `keep1` in all five classes: 21 traces, 3,256,743 lines, identical to C | T10.2, `Scripts/parity.sh` |
| The Demoness on `keep1` | 329 ticks, an objective trigger and a fight, identical to C | 10.3, `Scripts/parity.sh` |
| Campaign checkpoints | 47 rows over 43 levels (all 42 of `data1`, every class at `demo1`, the Demoness at `demo1` and `keep1`), 200 host frames each, identical to C and drawn by both renderers | T10.1, `Scripts/parity.sh` |
| Frame time, p99 | Under 14 ms in every renderer, resolution and demo on an M4 Pro: the 72 fps host cap always holds | 10.4, [`Docs/performance.md`](Docs/performance.md) |
| Release build | arm64 only, system frameworks only, `COPYING` and `NOTICE` inside, no game data | 10.5, `Scripts/release-audit.sh` |

## Repository layout

```text
SwiftHeXen2/
├── project.yml              XcodeGen spec (the source of truth for the Xcode project)
├── SwiftHeXen2.xcodeproj    generated and committed; its SwiftHeXen2 scheme runs app and engine tests
├── App/                     the SwiftUI app
├── AppTests/                Swift Testing suites for the app
├── Engine/                  the Swift package: Sources/<Module>, Tests/<Module>Tests
│   └── Sources/hexentool/   the headless command-line tool
├── Reference/               the scalar C reference: build and run scripts, null drivers, patches, pinned captures
├── Scripts/                 verify.sh (the phase gate), parity.sh (the C reference check), release-audit.sh
├── NOTICE                   GPL notice, source location and trademark note (shipped in the app with COPYING)
└── Docs/                    design-doc snapshot, seed record, per-phase audit records, README images
```

[`Docs/SEED.md`](Docs/SEED.md) records the SwiftQuake commit this tree was seeded from, the rename rules, and what is still *Quake*. None of Raven's files are copied into this repository: the reference reads them from the source release beside it.

Engineering standards (from the [design document](Docs/DesignDoc.html)): Swift 6 mode everywhere; `ExistentialAny`, `MemberImportVisibility`, `InferIsolatedConformances` and `NonisolatedNonsendingByDefault` enabled; warnings are errors; `swift format lint --strict` is clean; no force unwraps, `try!` or `fatalError` outside tests; files stay under about 300 lines and functions under about 40; every file carries an SPDX header.

## Image credits

Images are linked from Wikipedia and Wikimedia Commons, not copied into the repository. Each belongs to its author under the licence shown.

| Image | Author | Licence | Source |
| --- | --- | --- | --- |
| *Hexen II* box art | Raven Software / id Software | Non-free (fair use on Wikipedia) | [File:HexenIIbox.jpg](https://en.wikipedia.org/wiki/File:HexenIIbox.jpg) |
| Intel Pentium P54C 200 | Konstantin Lanzet | CC BY-SA 3.0 | [Commons](https://commons.wikimedia.org/wiki/File:KL_Intel_Pentium_P54C_200.jpg) |
| Apple M1 chip | Sonic8400 | CC BY-SA 4.0 | [Commons](https://commons.wikimedia.org/wiki/File:Mac_Mini_M1_chip.jpg) |
| Raven Software, 2022 | ArthurPants | CC0 | [Commons](https://commons.wikimedia.org/wiki/File:20220821_Raven_Software.jpg) |
| Brian Raffel, 2009 | Jordan McBride | CC BY-SA 3.0 | [Commons](https://commons.wikimedia.org/wiki/File:Brian_Raffel,_2009.jpg) |
| *Quake* engine family tree | Tei, Bayo | CC BY 2.0 | [Commons](https://commons.wikimedia.org/wiki/File:Quake_-_family_tree.svg) |
| Charts | SwiftHeXen2 (generated from this repository) | GPL-2.0-or-later | [`Docs/images`](Docs/images) |

*HeXen II* is a trademark of its owners. SwiftHeXen2 is an independent project and is not affiliated with or endorsed by Raven Software, id Software, Activision, Bethesda or ZeniMax.

## Licence

SwiftHeXen2 is free software under the **GNU General Public License, version 2 or later**. Raven's *HeXen II* source and id's *Quake* source, which it is derived from through SwiftQuake, were both released under the GPL. See [COPYING](COPYING) and [NOTICE](NOTICE). You need your own copy of *HeXen II* to play.
