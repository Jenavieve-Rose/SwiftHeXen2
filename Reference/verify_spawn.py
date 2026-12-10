#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Checks that the Swift spawner builds each level exactly as the C engine does (design doc Phase 3).

For each case the C reference runs `playerclass`, `skill 1` and `map` and writes its spawn trace
(capture_spawn.c) when ED_LoadFromFile returns; `hexentool spawn` writes the same trace from
Engine/Sources/HexenVM/SpawnTrace.swift. The full trace holds every spawn function run, every
builtin call and pointer store in order, the globals, every field of every edict, the precaches,
the music, the sign-on bytes and the light styles, so a match is byte for byte on all of them.

The v111 cases run the original game's programs (rider1a is one maplist.txt gives to progs2.dat);
the v112 case needs the mission pack and is skipped without it.
"""
import subprocess
import sys
import tempfile

from build import HERE, build
import run

ENGINE = HERE.parent / 'Engine'
# (variant, map, player class). demo1 in every class is the phase's exit gate.
CASES = [
    ('v111', 'demo1', 1),
    ('v111', 'demo1', 2),
    ('v111', 'demo1', 3),
    ('v111', 'demo1', 4),
    ('v111', 'village1', 2),  # a level whose entity list depends on the class
    ('v111', 'rider1a', 1),   # a level that maplist.txt gives to progs2.dat
    ('v112', 'keep1', 5),     # the mission pack's opening level as its fifth class
]
SKILL = '1'


def reference_trace(binary, variant, level, player_class, data, workspace):
    run_directory = workspace / f'{variant}-{level}-{player_class}'
    run.stage_run_directory(run_directory, variant, data)
    settings = {'HEXEN2_REFERENCE_MAP': level, 'HEXEN2_REFERENCE_CLASS': str(player_class),
                'HEXEN2_REFERENCE_SKILL': SKILL, 'HEXEN2_SPAWN_FIELDS': '1'}
    return (run.capture(binary, run_directory, 'spawn', settings) / 'spawn.txt').read_bytes()


def swift_tool():
    subprocess.run(['swift', 'build', '--product', 'hexentool'], cwd=ENGINE, check=True,
                   stdout=subprocess.DEVNULL)
    path = subprocess.check_output(['swift', 'build', '--show-bin-path'], cwd=ENGINE, text=True).strip()
    return run.Path(path) / 'hexentool'


def swift_trace(tool, variant, level, player_class, data):
    game = ['--game', run.mission_pack_directory(data).name] if variant == 'v112' else []
    result = subprocess.run([tool, 'spawn', '--data', data, *game, '--map', level, '--class', str(player_class),
                             '--skill', SKILL, '--fields'], capture_output=True)
    if result.returncode:
        return 'Swift failed: ' + result.stderr.decode('latin-1').splitlines()[0]
    return result.stdout


def first_difference(expected, actual):
    for number, (left, right) in enumerate(zip(expected.splitlines(), actual.splitlines()), 1):
        if left != right:
            return f'line {number}: C {left[:120]!r}, Swift {right[:120]!r}'
    return f'C has {len(expected.splitlines())} lines, Swift {len(actual.splitlines())}'


def main():
    data = run.data_directory()
    variants = ['v111'] + (['v112'] if run.mission_pack_directory(data) else [])
    binaries = {variant: build(HERE / 'build', variant, run.original_program(data)) for variant in variants}
    tool = swift_tool()
    failures = []
    with tempfile.TemporaryDirectory(dir=HERE / 'build') as workspace:
        for variant, level, player_class in CASES:
            name = f'{variant} {level} class {player_class}'
            if variant not in binaries:
                print(f'skipped\t{name}\tno portals folder beside data1')
                continue
            expected = reference_trace(binaries[variant], variant, level, player_class, data, run.Path(workspace))
            actual = swift_trace(tool, variant, level, player_class, data)
            if isinstance(actual, str):
                print(f'DIFFERS\t{name}\t{actual}')
                failures.append(name)
            elif expected == actual:
                print(f'match\t{name}\t{len(expected.splitlines())} lines')
            else:
                print(f'DIFFERS\t{name}\t{first_difference(expected, actual)}')
                failures.append(name)
    if failures:
        sys.exit(f'{len(failures)} spawn trace(s) differ: {", ".join(failures)}')
    print('Every level spawned as the C engine spawns it.')


if __name__ == '__main__':
    main()
