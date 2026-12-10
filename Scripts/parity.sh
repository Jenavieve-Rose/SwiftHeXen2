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
# and compared at every message boundary and every 20 host frames (T4.8, T4.9). Phase 5 adds the frames:
# the C engine, with Reference/translated/ standing in for the assembly, draws the 12 checkpoint frames
# of those demos twice, and `hexentool render` draws them too; every stage of the 3D view and every
# finished screen is compared index for index (T5.6, T5.8). Each routine of Reference/translated/ is then
# drawn against its nearest C relative (d_polyse.c's and d_part.c's C forms, renamed in a separate program, and
# the opaque forms of the translucent writers) on seeded synthetic inputs, every index compared (T5.7); the
# same program re-writes the translucent-writer fixture the Swift tests draw again (T5.2). A synthetic alias
# model under entity scale and absolute light is then drawn by the C engine and compared with its fixture
# (T5.3). Phase 6 adds hull traces: eight moves through each of demo1's six clipping hulls, by `hull` field
# and by size, pinned for the Swift test (T6.1); and local play: the C engine plays four scripted Blackmarsh
# runs with its own server (the 120-tick opening; a run that fights, dies, restarts and leaves for Barbican;
# a trip to Barbican and back through the hub with changelevel2; and a walk up to spiders that see the lit
# player and bite) and `hexentool play` plays them too; every host frame's player state, view-model light
# and every trigger contact is compared (T6.4 to T6.6, chunk 6.7). Phase 7 adds no C comparison: the C engine
# has no GPU path, so the Metal renderer is compared with the Swift software renderer that these checks prove
# (`swift test`, T7.1 to T7.5).
# Each later phase that proves parity adds its comparison here, in phase order.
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
python3 "$root/Reference/verify_frames.py"
python3 "$root/Reference/verify_translations.py"
python3 "$root/Reference/verify_alias_scale.py"
python3 "$root/Reference/verify_traces.py"
python3 "$root/Reference/verify_play.py"
