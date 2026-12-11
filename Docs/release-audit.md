<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Release audit (design doc chunk 10.5)

Source revision: `4178190` with Phase 10 changes (branch `phase10-release`, uncommitted, hence `-dirty`
below). Run on 10 December 2026 on the machine in [release/hardware.txt](release/hardware.txt) with
`Scripts/release-audit.sh`, which builds the Release app with `xcodebuild` (arm64, into
`build/release-audit/DerivedData`) and exits non-zero if any check fails.

| Check | Result |
| --- | --- |
| `lipo -archs` on every Mach-O file in the app | Pass: one file, `Contents/MacOS/SwiftHeXen2`, `arm64` only |
| `otool -L`: system libraries only, nothing embedded | Pass: 10 system frameworks and 24 system libraries, all under `/System/Library` or `/usr/lib` (the Swift runtime is the OS's); no `Frameworks` folder, no other Mach-O file, no C library: the engine is Swift, linked statically from the package |
| GPL notices and source | Pass: `COPYING` (GPL version 2) is in the repository; the app's `Contents/Resources` carries `COPYING` and `NOTICE` byte for byte (already in `project.yml` since Phase 0); `NOTICE` names the source repository; the Info.plist copyright names GPL-2.0-or-later |
| No retail data in the repository | Pass: the only tracked files with a game-data extension (`pak`, `dat`, `bsp`, `mdl`, `spr`, `lmp`, `wad`, `wav`, `ogg`, `mp3`, `mid`, `gip`, `dem`, `sav`) are five synthetic test fixtures under `Engine/Tests/*/Fixtures/`, 3 to 5 KB each; no tracked or new file is over 1 MB |
| No retail data in the app | Pass: no game-data file; the only file over 1 MB is the executable (5.9 MB) |
| `.gitignore` | Pass: `GameData/`, `data1/`, `portals/`, `Portals/` and every game-data extension are ignored, checked with `git check-ignore`; no game folder is tracked |

The script was also run against a hand-made bundle holding an x86_64 binary, a 2 MB `pak0.pak` and no
notices, and failed it on six checks, so each check can fail.

## Output

```text

==> Source revision
  4178190d1cba61f9b7962c52c9616dd3c245501f (4178190-dirty)

==> Release build (arm64)
  app: build/release-audit/DerivedData/Build/Products/Release/SwiftHeXen2.app

==> 1. Architectures (lipo -archs)
  ok    Contents/MacOS/SwiftHeXen2: arm64

==> 2. Linked libraries (otool -L)
  ok    one Mach-O file in the bundle: no embedded dylibs or frameworks
  ok    no Frameworks folder
  ok    /System/Library/Frameworks/Foundation.framework/Versions/C/Foundation
  ok    /usr/lib/libobjc.A.dylib
  ok    /usr/lib/libSystem.B.dylib
  ok    /System/Library/Frameworks/AVFAudio.framework/Versions/A/AVFAudio
  ok    /System/Library/Frameworks/AppKit.framework/Versions/C/AppKit
  ok    /System/Library/Frameworks/CoreFoundation.framework/Versions/A/CoreFoundation
  ok    /System/Library/Frameworks/CoreGraphics.framework/Versions/A/CoreGraphics
  ok    /System/Library/Frameworks/CryptoKit.framework/Versions/A/CryptoKit
  ok    /System/Library/Frameworks/GameController.framework/Versions/A/GameController
  ok    /System/Library/Frameworks/Metal.framework/Versions/A/Metal
  ok    /System/Library/Frameworks/QuartzCore.framework/Versions/A/QuartzCore
  ok    /System/Library/Frameworks/SwiftUI.framework/Versions/A/SwiftUI
  ok    /usr/lib/swift/libswiftAVFoundation.dylib
  ok    /usr/lib/swift/libswiftCore.dylib
  ok    /usr/lib/swift/libswiftCoreAudio.dylib
  ok    /usr/lib/swift/libswiftCoreFoundation.dylib
  ok    /usr/lib/swift/libswiftCoreImage.dylib
  ok    /usr/lib/swift/libswiftCoreMIDI.dylib
  ok    /usr/lib/swift/libswiftDispatch.dylib
  ok    /usr/lib/swift/libswiftIOKit.dylib
  ok    /usr/lib/swift/libswiftMetal.dylib
  ok    /usr/lib/swift/libswiftOSLog.dylib
  ok    /usr/lib/swift/libswiftObjectiveC.dylib
  ok    /usr/lib/swift/libswiftObservation.dylib
  ok    /usr/lib/swift/libswiftQuartzCore.dylib
  ok    /usr/lib/swift/libswiftSpatial.dylib
  ok    /usr/lib/swift/libswiftSynchronization.dylib
  ok    /usr/lib/swift/libswiftUniformTypeIdentifiers.dylib
  ok    /usr/lib/swift/libswiftXPC.dylib
  ok    /usr/lib/swift/libswift_Builtin_float.dylib
  ok    /usr/lib/swift/libswift_Concurrency.dylib
  ok    /usr/lib/swift/libswift_StringProcessing.dylib
  ok    /usr/lib/swift/libswiftos.dylib
  ok    /usr/lib/swift/libswiftsimd.dylib

==> 3. GPL notices and source
  ok    COPYING (GPL version 2) is in the repository
  ok    the app carries COPYING, identical to the repository's
  ok    the app carries NOTICE, identical to the repository's
  ok    NOTICE names where the source is
  ok    Info.plist copyright: Based on HeXen II by Raven Software. GPL-2.0-or-later; see COPYING and NOTICE.

==> 4. No retail data
  ok    synthetic test fixture: Engine/Tests/HexenAssetsTests/Fixtures/room.bsp (5104 bytes)
  ok    synthetic test fixture: Engine/Tests/HexenClientTests/Fixtures/room.bsp (5104 bytes)
  ok    synthetic test fixture: Engine/Tests/HexenServerTests/Fixtures/room.bsp (5104 bytes)
  ok    synthetic test fixture: Engine/Tests/HexenSoftwareRendererTests/Fixtures/alias-scale.mdl (3288 bytes)
  ok    synthetic test fixture: Engine/Tests/HexenSoftwareRendererTests/Fixtures/room.bsp (5104 bytes)
  ok    no other pak, progs, map, model, sound, picture or music file is tracked
  ok    no tracked file is over 1 MB
  ok    no retail-like file in the app
  ok    Contents/MacOS/SwiftHeXen2 is 5949952 bytes: the app's own code
  ok    .gitignore covers GameData/data1/pak0.pak
  ok    .gitignore covers GameData/Portals/pak3.pak
  ok    .gitignore covers data1/pak0.pak
  ok    .gitignore covers portals/progs.dat
  ok    .gitignore covers maps/demo1.bsp
  ok    no game folder is tracked

==> Summary
release-audit.sh: all checks passed.
```
