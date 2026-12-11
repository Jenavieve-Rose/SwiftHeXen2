#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Plays the scripted Blackmarsh runs in the C engine and in `hexentool play` and compares them.

The Phase 6 gate (design doc T6.4 to T6.6, decision D-25). Each script in `play/` drives the C reference
through its `play` capture: a step is console text followed by host frames, and a `route <file>` step walks
the waypoints of a `play/*.route` table. The C engine writes a row per host frame once the player is signed
on (captures/play.tsv) and the first touch of each trigger, button, door and exit (captures/contacts.tsv).

  demo1-opening  the Paladin's first 120 ticks of Blackmarsh: running, strafing and firing (T6.4)
  demo1-route    the Paladin fights, dies, restarts the level and leaves for Barbican (T6.5, T6.6)
  demo1-hub      the Crusader goes to Barbican and back with changelevel2, the levels held in the hub (6.7),
                 then saves the hub, plays on, loads it and crosses to Barbican again from the save (T8.3)
  demo1-inventory  the Paladin takes every artifact and uses a Crystal Vial and a torch from the inventory (T8.4)
  keep1-demoness   the mission pack (design doc 10.3): the Demoness drops into Keep's first hall, where a trigger
                 sets the first objective, takes an artifact and fights; played on the v112 reference over data1
                 and portals, and by `hexentool play --game portals`. Skipped without a portals folder

The C captures must equal the pinned copies in Fixtures/play/, which the Swift tests (ScriptedPlayTests)
compare with. `hexentool play` then plays each script and must give the same rows: positions and
velocities within 1/32 unit, view angles within 0.1 degree, everything else exactly; and the same contacts.

`--pin` rewrites Fixtures/play/ from this run's C captures; review the diff before keeping it.
"""
import argparse
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from build import HERE, build
from run import capture, data_directory, mission_pack_directory, original_program, stage_run_directory

PROJECT = HERE.parent
CASES = ('demo1-opening', 'demo1-route', 'demo1-hub', 'demo1-fight', 'demo1-inventory', 'keep1-demoness')
# Cases that play the mission pack, on the v112 reference with `portals` mounted over data1.
MISSION_PACK_CASES = {'keep1-demoness'}
FIXTURES = HERE / 'Fixtures/play'
UNIT, DEGREE = 1 / 32, 0.1
# Columns of play.tsv compared with a tolerance; the rest must be the same text.
POSITIONS = {'x', 'y', 'z', 'vx', 'vy', 'vz'}
ANGLES = {'pitch', 'yaw', 'roll'}


class Mismatch(Exception):
    pass


def build_hexentool():
    subprocess.run(['swift', 'build', '--package-path', PROJECT / 'Engine', '-c', 'release', '--product', 'hexentool'],
                   check=True, stdout=subprocess.DEVNULL)
    output = subprocess.check_output(['swift', 'build', '--package-path', PROJECT / 'Engine', '-c', 'release',
                                      '--show-bin-path'], text=True)
    return Path(output.strip()) / 'hexentool'


def variant(name):
    return 'v112' if name in MISSION_PACK_CASES else 'v111'


def c_capture(binary, data, workspace, name):
    run = workspace / f'c-{name}'
    stage_run_directory(run, variant(name), data)
    if variant(name) == 'v111':
        # The engine saves into the mission pack's folder (com_savedir), even in v111; demo1-hub saves and loads.
        (run / 'portals').mkdir()
    shutil.copy(HERE / 'play' / f'{name}.txt', run / 'play-steps.txt')
    for route in (HERE / 'play').glob('*.route'):
        shutil.copy(route, run)
    captures = capture(binary, run, 'play')
    return (captures / 'play.tsv').read_text(), (captures / 'contacts.tsv').read_text()


def swift_capture(tool, data, workspace, name):
    output = workspace / f'swift-{name}'
    game = ['--game', mission_pack_directory(data).name] if variant(name) == 'v112' else []
    subprocess.run([tool, 'play', '--data', data, *game, '--steps', HERE / 'play' / f'{name}.txt', '--out', output],
                   check=True)
    return (output / 'play.tsv').read_text(), (output / 'contacts.tsv').read_text()


def angle_difference(first, second):
    difference = abs(first - second) % 360
    return min(difference, 360 - difference)


def compare_rows(c_table, swift_table):
    c_rows, swift_rows = c_table.splitlines(), swift_table.splitlines()
    if len(c_rows) != len(swift_rows):
        raise Mismatch(f'{len(swift_rows) - 1} Swift rows, {len(c_rows) - 1} C rows')
    header = c_rows[0].split('\t')
    if swift_rows[0] != c_rows[0]:
        raise Mismatch(f'header: Swift {swift_rows[0]!r}, C {c_rows[0]!r}')
    largest = {'position': 0.0, 'angle': 0.0}
    for c_row, swift_row in zip(c_rows[1:], swift_rows[1:]):
        for column, c_value, swift_value in zip(header, c_row.split('\t'), swift_row.split('\t')):
            if column in POSITIONS:
                difference, limit, kind = abs(float(c_value) - float(swift_value)), UNIT, 'position'
            elif column in ANGLES:
                difference, limit, kind = angle_difference(float(c_value), float(swift_value)), DEGREE, 'angle'
            elif c_value != swift_value:
                raise Mismatch(f'frame {c_row.split()[0]} {column}: Swift {swift_value}, C {c_value}')
            else:
                continue
            if difference > limit:
                raise Mismatch(f'frame {c_row.split()[0]} {column}: Swift {swift_value}, C {c_value}')
            largest[kind] = max(largest[kind], difference)
    return len(c_rows) - 1, largest


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--pin', action='store_true', help='rewrite Fixtures/play/ from this run')
    arguments = parser.parse_args()
    data = data_directory()
    variants = ['v111'] + (['v112'] if mission_pack_directory(data) else [])
    binaries = {name: build(HERE / 'build', name, original_program(data)) for name in variants}
    tool = build_hexentool()
    failures = 0
    FIXTURES.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=HERE / 'build') as workspace:
        workspace = Path(workspace)
        for name in CASES:
            if variant(name) not in binaries:
                print(f'{name}: skipped, no portals folder beside data1')
                continue
            table, contacts = c_capture(binaries[variant(name)], data, workspace, name)
            pinned_table, pinned_contacts = FIXTURES / f'{name}.play.tsv', FIXTURES / f'{name}.contacts.tsv'
            if arguments.pin:
                pinned_table.write_text(table)
                pinned_contacts.write_text(contacts)
            try:
                if not pinned_table.exists() or pinned_table.read_text() != table:
                    raise Mismatch(f'the C capture differs from {pinned_table.relative_to(HERE)}')
                if pinned_contacts.read_text() != contacts:
                    raise Mismatch(f'the C contacts differ from {pinned_contacts.relative_to(HERE)}')
                swift_table, swift_contacts = swift_capture(tool, data, workspace, name)
                rows, largest = compare_rows(table, swift_table)
                if swift_contacts != contacts:
                    raise Mismatch(f'contacts: Swift {swift_contacts!r}, C {contacts!r}')
                levels = sorted({row.split('\t')[1] for row in table.splitlines()[1:]})
                print(f'{name}: {rows} rows on {", ".join(levels)}, {len(contacts.splitlines())} contacts match; '
                      f'largest position difference {largest["position"]:g}, angle {largest["angle"]:g}')
            except Mismatch as mismatch:
                failures += 1
                print(f'{name}: {mismatch}', file=sys.stderr)
    if failures:
        raise SystemExit(f'{failures} of {len(CASES)} play captures differ')


if __name__ == '__main__':
    main()
