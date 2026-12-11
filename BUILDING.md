<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Building SwiftHeXen2

## 1. What you need

- An Apple Silicon Mac (M1 or newer) on macOS 26 or later
- Xcode 26 or later
- [XcodeGen](https://github.com/yonaskolb/XcodeGen), only for running the tests: `brew install xcodegen`
- Your own *HeXen II*, patched to v1.11. *Portal of Praevus* is optional.

## 2. Get the source

```bash
git clone https://github.com/Jenavieve-Rose/SwiftHeXen2.git
```

## 3. Build and run

In Xcode: open `SwiftHeXen2.xcodeproj` and press **⌘R**.

Or from Terminal, inside the `SwiftHeXen2` folder:

```bash
xcodebuild -project SwiftHeXen2.xcodeproj -scheme SwiftHeXen2 -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath build build
```

```bash
open build/Build/Products/Release/SwiftHeXen2.app
```

## 4. Point it at your game

The first launch asks for your *HeXen II* folder: the one that holds `data1`, which in turn holds `pak0.pak`, `pak1.pak`, `progs.dat`, `progs2.dat` and `strings.txt`. If the mission pack is installed, its `portals` folder sits next to `data1`. Pick a renderer, then press Play; you choose your class in the game, when you start a new mission.

The app never copies or changes your game files.

## 5. Run the tests (optional)

Put your data beside the clone, laid out like this:

```text
any-folder/
├── GameData/data1/      your HeXen II data1
├── GameData/Portals/    the mission pack (optional)
├── hexen2/              Raven's GPL source (only for Scripts/parity.sh)
└── SwiftHeXen2/         this repository
```

Or point `SWIFTHEXEN2_DATA` at your `data1` folder. Then, inside `SwiftHeXen2`:

```bash
Scripts/verify.sh
```

`verify.sh` lints, builds Debug and Release, and runs every test; it takes about 10 minutes on an M4 Pro. Tests that need game data are skipped when the data is missing; they never pass silently.

Two more checks:

- `Scripts/parity.sh` compares the port with Raven's C engine.
- `Scripts/release-audit.sh` checks a release build.

[README.md](README.md#building) has the details.
