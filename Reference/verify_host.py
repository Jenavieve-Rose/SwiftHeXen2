#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Runs the C reference's host capture mode and checks it against the Swift tests' fixtures (Phase 1).

The capture holds what Phase 1 proves parity on: every variable and command the engine registers
(chunk 1.3), how HOST.C turns wall time into frames and sub-steps (T1.1), how CMD.C runs aliases,
quoted semicolons and wait (T1.2), and the console, key and button trace (T1.2, T1.5). The Swift
tests read the same files, so a fixture that matches here is one the Swift port must reproduce.

Only the v111 variant runs: nothing here depends on the game program.
"""
import argparse
import sys
import tempfile

from build import HERE, build
import run

ENGINE_TESTS = HERE.parent / 'Engine/Tests'
HOST_FIXTURES = ENGINE_TESTS / 'HexenHostTests/Fixtures'
COMMAND_FIXTURES = ENGINE_TESTS / 'HexenCommandsTests/Fixtures'
# Capture file -> the fixture the Swift tests read.
FIXTURES = {
    'host-time.tsv': HOST_FIXTURES / 'host-time.tsv',
    'console.txt': HOST_FIXTURES / 'console.txt',
    'commands.txt': COMMAND_FIXTURES / 'commands.txt',
    'variables.tsv': COMMAND_FIXTURES / 'variables.tsv',
    'command-list.txt': COMMAND_FIXTURES / 'command-list.txt',
}
# Inputs the console trace reads from its run directory and its game folder.
STEPS = HOST_FIXTURES / 'console-steps.txt'
SCRIPT = HOST_FIXTURES / 'reftrace.cfg'
# S_Init registers its variables and commands under -simsound without opening a device.
ARGUMENTS = ('-simsound',)


def capture(binary, data, workspace):
    run_directory = workspace / 'host'
    run.stage_run_directory(run_directory, 'v111', data)
    (run_directory / 'console-steps.txt').symlink_to(STEPS)
    (run_directory / 'data1' / 'reftrace.cfg').symlink_to(SCRIPT)
    return run.capture(binary, run_directory, 'host', arguments=ARGUMENTS)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--pin', action='store_true',
                        help='overwrite the fixtures with this capture (after a deliberate change to the steps)')
    arguments = parser.parse_args()

    data = run.data_directory()
    binary = build(HERE / 'build', 'v111', run.original_program(data))
    failures = []
    with tempfile.TemporaryDirectory(dir=HERE / 'build') as workspace:
        captures = capture(binary, data, run.Path(workspace))
        for name, fixture in FIXTURES.items():
            captured = (captures / name).read_bytes()
            if arguments.pin:
                fixture.write_bytes(captured)
                print(f'pinned\t{fixture.relative_to(HERE.parent)}')
                continue
            matches = fixture.exists() and fixture.read_bytes() == captured
            print(f'{"match" if matches else "DIFFERS"}\t{fixture.relative_to(HERE.parent)}')
            if not matches:
                failures.append(name)
    if failures:
        sys.exit(f'{len(failures)} host capture(s) differ: {", ".join(failures)}')
    if not arguments.pin:
        print('Every host fixture reproduced.')


if __name__ == '__main__':
    main()
