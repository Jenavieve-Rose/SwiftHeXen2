#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Compares HeXen II's menus in Swift with the C reference's (design doc Phase 8, chunk 8.5).

The C reference's `menu` capture drives Menu.c with Key_Event, as a player's keys would, through the script in
menus/menu-steps.txt: the main menu sliding in and settled, single player, the empty load and save slots, the
class and difficulty menus, options, the keys menu scrolled, three help pages and the quit menu's credits: 22
screens. SwiftHeXen2 has no network play (design doc D-51), so its main menu has no MULTIPLAYER line, and
patches/87-no-multiplayer.patch takes the line out of Menu.c's main menu too. It writes each named screen (320 by
200 palette indices) and its palette;
`hexentool menus` plays the same script through the Swift host and software renderer. Every index and every
palette byte must match.

With the mission pack beside data1 the v112 engine runs data1 and portals, as the mission pack's players run
it. Without it the v111 engine runs data1 alone; its class menu still lists the Demoness, whose portrait only
the mission pack has (C stops with Sys_Error on reaching it), while Swift leaves her out (design doc
D-34), so the class screens are skipped and the run says so.
"""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from build import HERE, build
from run import capture, data_directory, mission_pack_directory, original_program, stage_run_directory
from verify_replay import build_hexentool

STEPS = HERE / 'menus' / 'menu-steps.txt'
WIDTH = 320
# Screens that show the class list, which differs by design without the mission pack.
CLASS_SCREENS = ('class', 'class-necromancer')


def screen_names():
    names = []
    for line in STEPS.read_text().splitlines():
        if line.startswith('#') or not line.strip():
            continue
        name = line.split('\t')[2]
        if name != '-':
            names.append(name)
    return names


def describe(name, c, swift):
    indices = [index for index, (a, b) in enumerate(zip(c, swift)) if a != b]
    xs = [index % WIDTH for index in indices]
    ys = [index // WIDTH for index in indices]
    return f'{name}: {len(indices)} indices differ, first at ({xs[0]}, {ys[0]}), box x {min(xs)}-{max(xs)} ' \
           f'y {min(ys)}-{max(ys)}'


def main():
    data = data_directory()
    has_pack = mission_pack_directory(data) is not None
    variant = 'v112' if has_pack else 'v111'
    binary = build(HERE / 'build', variant, None if has_pack else original_program(data))
    tool = build_hexentool()
    names = screen_names()
    skipped = () if has_pack else CLASS_SCREENS
    if skipped:
        print(f'skipped\t{", ".join(skipped)}\tno portals folder beside data1: the class menus differ by design')
    (HERE / 'build').mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=HERE / 'build') as workspace:
        run = Path(workspace)
        stage_run_directory(run, variant, data)
        shutil.copy(STEPS, run / 'menu-steps.txt')
        # -simsound registers the sound and music variables the options menu shows, as the game does.
        captures = capture(binary, run, 'menu', arguments=('-simsound',))
        swift = run / 'swift'
        # The player's folders, as the other checks pass them; hexentool reads only what the run folder holds.
        command = [tool, 'menus', '--data', data, '--steps', STEPS, '--out', swift]
        if has_pack:
            command += ['--game', mission_pack_directory(data).name]
        result = subprocess.run(command, capture_output=True, text=True)
        if result.returncode:
            sys.exit(f'hexentool menus failed: {result.stderr.strip()[:500]}')
        # Kept for inspection: build/menus-last/{c,swift}.
        last = HERE / 'build' / 'menus-last'
        shutil.rmtree(last, ignore_errors=True)
        shutil.copytree(captures, last / 'c')
        shutil.copytree(swift, last / 'swift')
        failures = 0
        for name in names:
            if name in skipped:
                continue
            c_screen, swift_screen = (captures / f'{name}.idx').read_bytes(), (swift / f'{name}.idx').read_bytes()
            c_palette, swift_palette = (captures / f'{name}.pal').read_bytes(), (swift / f'{name}.pal').read_bytes()
            if len(c_screen) != len(swift_screen):
                print(f'DIFFERS\t{name}\tsize: Swift {len(swift_screen)} bytes, C {len(c_screen)}')
            elif c_screen != swift_screen:
                print(f'DIFFERS\t{describe(name, c_screen, swift_screen)}')
            elif c_palette != swift_palette:
                print(f'DIFFERS\t{name}\tthe palettes differ')
            else:
                print(f'match\t{name}')
                continue
            failures += 1
    compared = len(names) - len(skipped)
    if failures:
        sys.exit(f'{failures} of {compared} menu screens differ ({variant})')
    print(f'All {compared} menu screens match the C reference index for index ({variant}).')


if __name__ == '__main__':
    main()
