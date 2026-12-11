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
# (`swift test`, T7.1 to T7.5). Phase 8 draws HeXen II's status bar in the frame checks above (design doc
# D-24 undone), adds a fifth play run that takes every artifact and uses a torch and a Crystal Vial from the
# inventory (T8.4), and adds the hud screens: the C engine plays crusader-village1 with artifacts, the inventory
# row, the information panel, a plaque and two intermission screens injected, and `hexentool hud` draws the
# same script; every screen is compared index for index (8.4, 8.6).
# It adds the menus: the C engine's Menu.c, driven by key presses from
# Reference/menus/menu-steps.txt over the console background, draws 22 screens (main menu sliding in and
# settled, single player, load and save slots, class, difficulty, options, keys, help and the quit credits)
# and `hexentool menus` draws them too; every index and palette byte is compared (chunk 8.5). The main menu
# has no MULTIPLAYER line in either engine: the port has no network play (design doc D-51, patch 87).
# It adds the sound mix: a scripted scene on demo1 with static, entity, stopped, moving and local sounds under
# a moving listener, mixed by the C engine's SND_DMA.C and SND_MIX.C into a capture buffer and by
# `hexentool mix`, compared byte for byte (T8.1).
# It adds the screenshot: the C engine's `screenshot` of a known screen, pinned by hash for the app's PCX
# writer (chunk 8.9).
# It adds saved games: with the wall clock pinned, the C engine and
# `hexentool save` cross the hub and save it, and must write the same save folder byte for byte; each then
# loads its own save, the other engine's and the player's retail `s0` and `quick` samples, plays on and saves
# again, and must give the same rows and the same folder (T8.2). `demo1-hub` above also saves the hub, loads it
# and crosses it again from the save (T8.3).
# Phase 10 adds the mission pack: every level of portals/pak3.pak spawned on the v112 reference and by
# `hexentool spawn --game portals`, compared byte for byte, keep1 in all five classes (T10.2). verify_play.py
# above also plays keep1-demoness on v112: the Demoness drops onto keep1's first objective trigger and fights.
# Phase 10 adds the campaign checkpoints: every level of data1 started by the C engine as the Paladin, and demo1
# in all four classes (with the mission pack, demo1 and keep1 as the Demoness), 200 host frames each, pinned in the
# versioned Engine/Tests/HexenHostTests/Fixtures/campaign-checkpoints-v1.tsv and played by `hexentool campaign`
# too; the program, edicts, precaches, sign-on size and the player after the last frame are compared (10.1, T10.1).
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
python3 "$root/Reference/verify_hud.py"
python3 "$root/Reference/verify_menus.py"
python3 "$root/Reference/verify_mix.py"
python3 "$root/Reference/verify_screenshot.py"
python3 "$root/Reference/verify_save.py"
python3 "$root/Reference/verify_mission_pack.py"
python3 "$root/Reference/verify_campaign.py"
