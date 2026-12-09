#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Builds the C reference and checks that it still starts each pinned level (design doc chunk 0.7).

Each case runs `map <name>` as one class until the server's first frame of physics, then compares
the facts the engine reports (edicts spawned, models and sounds precached, sign-on size, random
numbers drawn) with the pinned copy in Fixtures/. The v111 cases run the original game's program;
the v112 cases need the mission pack and are skipped without it.
"""
import argparse
import sys
import tempfile

from build import HERE, build
import run

FIXTURES = HERE / 'Fixtures'
# (variant, map, player class). Each case covers something the others do not.
CASES = [
    ('v111', 'demo1', 1),     # the original game's opening level
    ('v111', 'village1', 2),  # a level whose entity list depends on the class
    ('v111', 'rider1a', 1),   # a level that maplist.txt gives to progs2.dat
    ('v112', 'keep1', 5),     # the mission pack's opening level as its fifth class
    ('v112', 'demo1', 1),     # an original level under the mission pack's program
]


def fixture_name(variant, level, player_class):
    return f'first-frame.{variant}.{level}.class{player_class}.tsv'


def first_frame(binary, variant, level, player_class, data, workspace):
    run_directory = workspace / f'{variant}-{level}-{player_class}'
    run.stage_run_directory(run_directory, variant, data)
    settings = {'HEXEN2_REFERENCE_MAP': level, 'HEXEN2_REFERENCE_CLASS': str(player_class)}
    return (run.capture(binary, run_directory, 'first-frame', settings) / 'first-frame.tsv').read_bytes()


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--pin-new', action='store_true',
                        help='write captures that have no pinned copy yet, instead of failing on them')
    arguments = parser.parse_args()

    data = run.data_directory()
    variants = ['v111'] + (['v112'] if run.mission_pack_directory(data) else [])
    binaries = {variant: build(HERE / 'build', variant, run.original_program(data)) for variant in variants}
    failures = []
    with tempfile.TemporaryDirectory(dir=HERE / 'build') as workspace:
        for variant, level, player_class in CASES:
            name = fixture_name(variant, level, player_class)
            if variant not in binaries:
                print(f'skipped\t{name}\tno portals folder beside data1')
                continue
            captured = first_frame(binaries[variant], variant, level, player_class, data, run.Path(workspace))
            pinned = FIXTURES / name
            if arguments.pin_new and not pinned.exists():
                pinned.write_bytes(captured)
                print(f'pinned\t{name}')
            matches = pinned.exists() and pinned.read_bytes() == captured
            print(f'{"match" if matches else "DIFFERS"}\t{name}')
            if not matches:
                failures.append(name)
    if failures:
        sys.exit(f'{len(failures)} first-frame capture(s) differ: {", ".join(failures)}')
    print('Every pinned first frame reproduced.')


if __name__ == '__main__':
    main()
