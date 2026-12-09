#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Checks the header CRC rule (design doc T0.4).

1. The text of Raven's progdefs.h hashes to the CRC its last line claims, 26905.
2. The header regenerated from the original game's programs hashes to their CRC, 38488.
3. With the mission pack present, the header regenerated from its program is Raven's progdefs.h,
   byte for byte: proof that regeneration writes exactly what the HexenC compiler wrote.
"""
import sys

import progdefs
from build import SOURCE, SOURCE_PROGRAM_CRC
import run

ORIGINAL_GAME_CRC = 38488
ORIGINAL_GAME_PROGRAMS = ('progs.dat', 'progs2.dat')


def main():
    failures = []

    def check(passed, description):
        print(f'{"match" if passed else "DIFFERS"}\t{description}')
        if not passed:
            failures.append(description)

    source_header = SOURCE / 'progdefs.h'
    computed, claimed = progdefs.source_header_crc(source_header)
    check((computed, claimed) == (SOURCE_PROGRAM_CRC, SOURCE_PROGRAM_CRC),
          f'source progdefs.h hashes to {computed} and claims {claimed} (expected {SOURCE_PROGRAM_CRC})')

    data = run.data_directory()
    files = run.files_by_lowercase_name(data)
    for name in ORIGINAL_GAME_PROGRAMS:
        program = progdefs.ProgramDefinitions(files[name].read_bytes())
        regenerated = progdefs.crc16(progdefs.header_text(program).encode('latin-1'))
        check(regenerated == program.crc == ORIGINAL_GAME_CRC,
              f'{name}: regenerated header hashes to {regenerated}, the program says {program.crc} '
              f'(expected {ORIGINAL_GAME_CRC})')

    portals = run.mission_pack_directory(data)
    if portals is None:
        print('skipped\tmission pack program: no portals folder beside data1')
    else:
        regenerated = progdefs.regenerate(run.files_by_lowercase_name(portals)['progs.dat'])
        source_text = source_header.read_bytes().replace(b'\r\n', b'\n').decode('latin-1')
        check(regenerated == source_text, 'mission pack progs.dat: regenerated header is the source progdefs.h')

    if failures:
        sys.exit(f'{len(failures)} header check(s) failed')
    print('The header CRC rule holds.')


if __name__ == '__main__':
    main()
