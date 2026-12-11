<!-- SPDX-License-Identifier: GPL-2.0-or-later -->
# Release record (design doc A10.1)

These records belong to **SwiftHeXen2 0.9.0**, the Phase 10 commit tagged `v0.9.0`: source revision `4178190`
(`main`, "Phase 9 withdrawn: single player only") with every Phase 10 change merged, on 10 December 2026, on the
machine in [hardware.txt](hardware.txt). The verify and test summaries come from the gate run on the merged tree;
the performance, release-audit and clean-clone records were taken by the release builder before the merge, from
`4178190` with its own Phase 10 changes, as each record says.

| Record | What it holds |
| --- | --- |
| [hardware.txt](hardware.txt) | Mac model, chip, memory, macOS, Xcode, Swift, swift-format and XcodeGen versions |
| [build-settings.txt](build-settings.txt) | The Release configuration's build settings that decide what ships (`xcodebuild -showBuildSettings`, filtered) |
| [verify-summary.txt](verify-summary.txt) | `Scripts/verify.sh`'s summary lines: every package test target, skips, the final line |
| [test-summary.txt](test-summary.txt) | The scheme test run's `xcresult` as text: 486 tests, 486 passed, none parked, 0 failed |
| [clean-clone.md](clean-clone.md) | A fresh clone of `main` built and tested with `Scripts/verify.sh`, the app started with and without data (10.6, T10.5) |
| [../performance.md](../performance.md) | `timedemo` p50, p95 and p99 in both renderers for six demos, the Instruments top cost, and what was done (10.4) |
| [../release-audit.md](../release-audit.md) | `Scripts/release-audit.sh`'s checks and full output: arm64 only, system libraries only, GPL notices, no retail data (10.5) |

`Scripts/parity.sh` also passed in the same worktree after the alias fix (98 s, every step: the first frames,
spawn traces, 16,488 demo message boundaries in each of playdemo and timedemo, 96 software-rendered images,
33 translated routines, five play runs, 11 hud and 22 menu screens, the sound mix, screenshots and saves).
