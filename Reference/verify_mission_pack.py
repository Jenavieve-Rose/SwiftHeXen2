#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Spawns every level of the mission pack in the C engine and in `hexentool spawn` (design doc T10.2).

The levels are read from the pack's own directory (every `maps/*.bsp` in `portals/pak3.pak`), so a level is
never left out by a list kept here. Each is spawned on the `v112` reference, the engine that shipped with the
pack, running the pack's `progs.dat` over `data1`; the full spawn trace (capture_spawn.c, every spawn function,
builtin call, pointer store, global and field, the precaches, the sign-on and the light styles) must equal
`hexentool spawn --game portals --fields` byte for byte, as Reference/verify_spawn.py compares Phase 3's levels.

The opening level, keep1, is spawned in all five classes, since its entities depend on the class; each other
level is spawned in one class, taken in turn so that every class spawns several levels, the Demoness first.

Skipped, with a line saying so, when there is no `portals` folder beside `data1`.
"""
import struct
import sys
import tempfile

from build import HERE, build
import run
from verify_spawn import first_difference, reference_trace, swift_tool, swift_trace

OPENING_LEVEL = 'keep1'
# The Demoness first: she is the class the mission pack adds.
CLASS_ORDER = (5, 1, 2, 3, 4)
PACK_HEADER = struct.Struct('<4sii')
PACK_ENTRY = struct.Struct('<56sii')


def pack_levels(portals):
    """The `maps/*.bsp` names in pak3.pak's directory, in the pack's order."""
    path = run.files_by_lowercase_name(portals)['pak3.pak']
    with path.open('rb') as pack:
        _, offset, length = PACK_HEADER.unpack(pack.read(PACK_HEADER.size))
        pack.seek(offset)
        directory = pack.read(length)
    names = [PACK_ENTRY.unpack_from(directory, start)[0].split(b'\0')[0].decode('latin-1').lower()
             for start in range(0, length, PACK_ENTRY.size)]
    return [name[len('maps/'):-len('.bsp')] for name in names if name.startswith('maps/') and name.endswith('.bsp')]


def cases(levels):
    result = [(OPENING_LEVEL, player_class) for player_class in CLASS_ORDER]
    others = [level for level in levels if level != OPENING_LEVEL]
    result += [(level, CLASS_ORDER[index % len(CLASS_ORDER)]) for index, level in enumerate(others)]
    return result


def main():
    data = run.data_directory()
    portals = run.mission_pack_directory(data)
    if portals is None:
        print('skipped\tmission pack spawn traces\tno portals folder beside data1')
        return
    levels = pack_levels(portals)
    binary = build(HERE / 'build', 'v112')
    tool = swift_tool()
    failures = []
    total_lines = 0
    with tempfile.TemporaryDirectory(dir=HERE / 'build') as workspace:
        for level, player_class in cases(levels):
            name = f'v112 {level} class {player_class}'
            expected = reference_trace(binary, 'v112', level, player_class, data, run.Path(workspace))
            actual = swift_trace(tool, 'v112', level, player_class, data)
            if isinstance(actual, str):
                print(f'DIFFERS\t{name}\t{actual}')
                failures.append(name)
            elif expected == actual:
                total_lines += len(expected.splitlines())
                print(f'match\t{name}\t{len(expected.splitlines())} lines')
            else:
                print(f'DIFFERS\t{name}\t{first_difference(expected, actual)}')
                failures.append(name)
    if failures:
        sys.exit(f'{len(failures)} mission pack spawn trace(s) differ: {", ".join(failures)}')
    print(f'Every one of the mission pack\'s {len(levels)} levels spawned as the C engine spawns it '
          f'({len(cases(levels))} traces, {total_lines} lines).')


if __name__ == '__main__':
    main()
