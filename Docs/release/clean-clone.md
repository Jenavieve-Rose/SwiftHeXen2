<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Build and install from a fresh clone (design doc 10.6, T10.5)

Recorded 10 December 2026 on the machine in [hardware.txt](hardware.txt). The clone is of `main` at
`4178190` (Phase 9 withdrawn), so it proves the clean-clone path without this phase's changes; the Phase 10
changes are proved by `Scripts/verify.sh` in their own worktree (see [verify-summary.txt](verify-summary.txt)).

## Steps, as the README tells a player

```bash
mkdir clean && cd clean
git clone https://github.com/Jenavieve-Rose/SwiftHeXen2.git      # 1.6 s
ln -s <the player's HeXen II data folder> GameData               # GameData/data1 and GameData/Portals
cd SwiftHeXen2 && Scripts/verify.sh
```

`GameData` sits beside the clone, as the README's Test section draws it; the tests find `GameData/data1`
by walking up from the checkout, and the mission pack as `Portals` beside `data1`. Raven's source (`hexen2`) is
not needed: it is for `Scripts/parity.sh` only.

## Result

```text
Skipped package tests: 45
verify.sh: all steps passed.
exit 0 elapsed 403s
```

Every step passed in 6 minutes 43 seconds from a cold clone (no DerivedData, no SwiftPM cache in the clone):
lint, the project check (`xcodegen generate` against the committed project), Engine debug and release builds,
app Debug and Release builds with `xcodebuild`, 432 package tests in 11 test targets, and the app and package
tests through the `SwiftHeXen2` scheme. The 45 skips are the suites and tests parked for Phase 10 on `main`
and the tests that replay the C-recorded reference demos (`ReferenceDemos.isAvailable`), which need
`Scripts/parity.sh` to have recorded them into `Reference/build/demos`; a fresh clone has not run it.

## The built app, with and without data

The clone's Release app (`build/verify/DerivedData/Build/Products/Release/SwiftHeXen2.app`) was started from
its executable twice, with `SWIFTHEXEN2_DATA` naming an empty folder and then the data folder; both times it
was still running, launcher open, after 6 seconds, and was then stopped. What the launcher shows:

- **Without data:** the launcher opens with the prompt "Choose your HeXen II folder to play", says which
  folder to pick, and keeps Play disabled until a folder with `pak0.pak` is chosen (T10.4, pinned in this phase's worktree by
  `GameDataLibraryTests` "First launch without data asks for the HeXen II folder (T10.4)" and "A remembered
  folder that lost its data asks again (T10.4)").
- **With data:** `GameDataLibraryTests` "The retail folder mounts both packs" mounts `GameData` as the
  launcher does, and `GameLoopTests` (T8.7) runs the app's own frame loop from a launcher choice through
  `demo1` and `demo2` in both renderers, inside the scheme's app tests above.

## README fixes found on the way

- XcodeGen was listed as needed "only to change `project.yml`", but `Scripts/verify.sh` runs
  `xcodegen generate` in its project check, so a clean clone without XcodeGen fails the gate at step 2. The
  README now lists XcodeGen for running `verify.sh` too.
- The README did not say that the reference-demo tests are skipped until `Scripts/parity.sh` has recorded the
  demos; it does now.
- The README now says the gate takes about seven minutes from a fresh clone with `GameData` beside it, that
  `parity.sh` needs `hexen2` beside the clone, and how to run `Scripts/release-audit.sh`.

The machine runs macOS 27.2.1 and Xcode 27.2, newer than the README's minimum (macOS 26, Xcode 26); no
macOS 26 machine was available, so the minimum itself is not re-proved here.
