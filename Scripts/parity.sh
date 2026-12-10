#!/bin/zsh
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Checks SwiftHeXen2's behavioural oracle: a scalar arm64 build of Raven's C source
# (hexen2/H2MP/code beside the project), described in Reference/README.md.
#
# It checks the header CRC rule (design doc T0.4), then builds the reference and checks that it
# still starts each pinned level through its first server frame (chunk 0.7). Phase 1 adds the host
# capture: the clock trace, the console and command traces, and the variable and command catalogues
# the Swift tests compare with (T1.1, T1.2, A1.1). Phase 3 adds the spawn traces: every level in
# Reference/verify_spawn.py spawned by the C engine and by `hexentool spawn`, compared byte for byte
# (the phase's exit gate is demo1 in all four classes). Phase 4 adds the demos: three recorded by the
# C engine from scripted input and pinned, then played by both engines at normal pace and as a timedemo
# and compared at every message boundary and every 20 host frames (T4.8, T4.9). Each later phase that proves parity adds its
# comparison here, in phase order.
#
# Needs the retail data (SWIFTHEXEN2_DATA, or GameData/data1 beside the project): the original
# Host_Init reads its palette, pictures and default.cfg from the packs. The data is hash-checked
# and linked read-only into a private run directory, never modified. The mission pack cases are
# skipped, and say so, when there is no portals folder beside data1.
set -euo pipefail
root=${0:A:h:h}
python3 "$root/Reference/verify_progdefs.py" "$@"
python3 "$root/Reference/verify_first_frame.py" "$@"
python3 "$root/Reference/verify_host.py" "$@"
python3 "$root/Reference/verify_spawn.py" "$@"
python3 "$root/Reference/verify_replay.py"
