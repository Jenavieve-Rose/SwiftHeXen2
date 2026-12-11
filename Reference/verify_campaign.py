#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Checks the campaign checkpoints: every level of data1 starts in the C engine and in Swift alike (design doc 10.1).

The C reference's `campaign` capture (capture_campaign.c) starts each level with `playerclass <n>; map <level>`
through its own server and client and plays 200 host frames, a server tick each, with nobody at the keys. It
writes one row: the level, the class, the skill, the program the level runs (named here from its statement
count: maplist.txt gives ten of the original levels progs2.dat), the edicts allocated, the model and sound
precaches, the sign-on size, the frame the player signed on in, and the player's position, view, health,
experience, level, weapon and flags after the last frame.

Every level in data1's packs is started as the Paladin, and the start level, demo1, in all four classes; with
the mission pack beside data1, demo1 and keep1 also run as the Demoness on the mission pack's engine (v112).
The rows must equal the versioned checkpoint file Engine/Tests/HexenHostTests/Fixtures/campaign-checkpoints-v1.tsv,
which the Swift tests read (CampaignTests, CampaignRenderTests), and `hexentool campaign` must give the same rows:
positions within 1/32 unit, angles within 0.1 degree, everything else exactly.

`--pin` rewrites the checkpoint file from this run's C captures; review the diff before keeping it.
"""
import argparse
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

from build import HERE, build
import run

PROJECT = HERE.parent
CHECKPOINTS = PROJECT / 'Engine/Tests/HexenHostTests/Fixtures/campaign-checkpoints-v1.tsv'
FRAMES = 200
START_LEVEL = 'demo1'
HEADER = ('variant\tmap\tclass\tskill\tprogram\tedicts\tmodels\tsounds\tsignon\tsignedon\tframes\ttime\tx\ty\tz'
          '\tpitch\tyaw\troll\thealth\texperience\tlevel\tweapon\tflags')
PREAMBLE = f"""# SwiftHeXen2 campaign checkpoints, version 1 (design doc 10.1, T10.1).
# Written by Reference/verify_campaign.py --pin from the C reference's `campaign` capture; never edit by hand.
# One row per level and class: started with `playerclass <class>; map <level>`, then {FRAMES} host frames of 0.05 s.
# v111 rows run data1 alone (the original game's programs); v112 rows run data1 and the mission pack.
# Swift must match each row: x, y, z within 1/32 unit, pitch, yaw, roll within 0.1 degree, the rest exactly.
"""
UNIT, DEGREE = 1 / 32, 0.1
POSITIONS, ANGLES = {'x', 'y', 'z'}, {'pitch', 'yaw', 'roll'}


def pack_levels(folder, packs):
    """The maps/*.bsp names in the packs, in pack order."""
    files = run.files_by_lowercase_name(folder)
    levels = []
    for name in packs:
        with files[name].open('rb') as pack:
            _, offset, length = struct.unpack('<4sii', pack.read(12))
            pack.seek(offset)
            for _ in range(length // 64):
                path = pack.read(64)[:56].split(b'\0')[0].decode('latin-1').lower()
                if path.startswith('maps/') and path.endswith('.bsp'):
                    levels.append(path[5:-4])
    return levels


def cases(data):
    """(variant, level, class): every data1 level as the Paladin, demo1 in every class, the Demoness with the pack."""
    levels = pack_levels(data, ('pak0.pak', 'pak1.pak'))
    found = [('v111', level, 1) for level in levels]
    found[levels.index(START_LEVEL) + 1:levels.index(START_LEVEL) + 1] = [
        ('v111', START_LEVEL, player_class) for player_class in (2, 3, 4)]
    if run.mission_pack_directory(data):
        found += [('v112', START_LEVEL, 5), ('v112', 'keep1', 5)]
    return found


def program_names(data):
    """Statement count to program file, read from each program's header (dprograms_t)."""
    names = {}
    folders = [(data, ('progs.dat', 'progs2.dat'))]
    if run.mission_pack_directory(data):
        folders.append((run.mission_pack_directory(data), ('progs.dat',)))
    for folder, programs in folders:
        files = run.files_by_lowercase_name(folder)
        for program in programs:
            names[struct.unpack('<4i', files[program].read_bytes()[:16])[3]] = program
    return names


def c_row(binaries, data, workspace, case, programs):
    variant, level, player_class = case
    folder = workspace / f'{variant}-{level}-{player_class}'
    run.stage_run_directory(folder, variant, data)
    if variant == 'v111':
        (folder / 'portals').mkdir()  # The engine writes into the mission pack's folder even in v111.
    settings = {'HEXEN2_REFERENCE_MAP': level, 'HEXEN2_REFERENCE_CLASS': str(player_class),
                'HEXEN2_REFERENCE_FRAMES': str(FRAMES)}
    columns = (run.capture(binaries[variant], folder, 'campaign', settings) / 'campaign.tsv').read_text().split('\t')
    columns[3] = programs[int(columns[3])]
    return (variant + '\t' + '\t'.join(columns)).rstrip('\n')


def swift_tool():
    subprocess.run(['swift', 'build', '--package-path', PROJECT / 'Engine', '-c', 'release', '--product', 'hexentool'],
                   check=True, stdout=subprocess.DEVNULL)
    output = subprocess.check_output(['swift', 'build', '--package-path', PROJECT / 'Engine', '-c', 'release',
                                      '--show-bin-path'], text=True)
    return Path(output.strip()) / 'hexentool'


def swift_row(tool, data, case):
    variant, level, player_class = case
    game = ['--game', run.mission_pack_directory(data).name] if variant == 'v112' else []
    result = subprocess.run([tool, 'campaign', '--data', data, *game, '--map', level, '--class', str(player_class),
                             '--frames', str(FRAMES)], capture_output=True, text=True)
    if result.returncode:
        return None, result.stderr.strip().splitlines()[0]
    return (variant + '\t' + result.stdout).rstrip('\n'), None


def difference(c_line, swift_line):
    """The first column Swift gets wrong, or None."""
    for column, c_value, swift_value in zip(HEADER.split('\t'), c_line.split('\t'), swift_line.split('\t')):
        if column in POSITIONS | ANGLES:
            gap = abs(float(c_value) - float(swift_value))
            if column in ANGLES:
                gap = min(gap % 360, 360 - gap % 360)
            if gap > (UNIT if column in POSITIONS else DEGREE):
                return f'{column}: Swift {swift_value}, C {c_value}'
        elif c_value != swift_value:
            return f'{column}: Swift {swift_value}, C {c_value}'
    return None


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--pin', action='store_true', help='rewrite the checkpoint file from this run')
    arguments = parser.parse_args()
    data = run.data_directory()
    all_cases = cases(data)
    variants = sorted({variant for variant, _, _ in all_cases})
    binaries = {variant: build(HERE / 'build', variant, run.original_program(data)) for variant in variants}
    programs = program_names(data)
    tool = swift_tool()
    rows, failures = [], []
    with tempfile.TemporaryDirectory(dir=HERE / 'build') as workspace:
        for case in all_cases:
            rows.append(c_row(binaries, data, Path(workspace), case, programs))
    if not run.mission_pack_directory(data):
        print('skipped\tv112 demo1 and keep1 as the Demoness\tno portals folder beside data1')
    pinned_rows = [line for line in CHECKPOINTS.read_text().splitlines()
                   if not line.startswith(('#', 'variant\t'))] if CHECKPOINTS.exists() else []
    if arguments.pin:
        CHECKPOINTS.write_text(PREAMBLE + HEADER + '\n' + ''.join(row + '\n' for row in rows))
        pinned_rows = rows
    for case, row in zip(all_cases, rows):
        name = ' '.join(map(str, case))
        expected = next((line for line in pinned_rows if line.split('\t')[:3] == row.split('\t')[:3]), None)
        swift, error = swift_row(tool, data, case)
        if expected != row:
            failures.append(name)
            print(f'DIFFERS\t{name}\tthe C capture differs from {CHECKPOINTS.name}')
        elif error or difference(row, swift):
            failures.append(name)
            print(f'DIFFERS\t{name}\t{error or difference(row, swift)}')
        else:
            columns = dict(zip(HEADER.split('\t'), row.split('\t')))
            print(f'match\t{name}\t{columns["program"]}, {columns["edicts"]} edicts, signed on at frame '
                  f'{columns["signedon"]}, health {columns["health"]}')
    if failures:
        sys.exit(f'{len(failures)} of {len(all_cases)} campaign checkpoints differ: {", ".join(failures)}')
    print(f'Every campaign checkpoint matches C: {len(all_cases)} rows, '
          f'{len({level for _, level, _ in all_cases})} levels.')


if __name__ == '__main__':
    main()
