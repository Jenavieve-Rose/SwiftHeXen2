#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Takes two screenshots of a known screen in the C engine and checks them against the pin.

Design doc chunk 8.9. The `screenshot` capture (capture_screenshot.c) fills the 320 by 200 screen with
(3x + 5y) mod 256 and runs `screenshot` twice. The engine must print "Wrote shots/hexen00.pcx" and then
"Wrote shots/hexen01.pcx", and the first file's SHA-256 must equal AppTests/Fixtures/screenshot.sha256, which
the Swift test (AppTests/ScreenshotTests.swift) compares with its own PCXImage of the same screen.

`--pin` rewrites the fixture from this run; review the diff before keeping it.
"""
import argparse
import hashlib
import tempfile
from pathlib import Path

from build import HERE, build
from run import capture, data_directory, original_program, stage_run_directory

FIXTURE = HERE.parent / 'AppTests/Fixtures/screenshot.sha256'


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--pin', action='store_true', help='rewrite the fixture from this run')
    arguments = parser.parse_args()
    data = data_directory()
    binary = build(HERE / 'build', 'v111', original_program(data))
    with tempfile.TemporaryDirectory(dir=HERE / 'build') as workspace:
        run = Path(workspace) / 'screenshot'
        stage_run_directory(run, 'v111', data)
        capture(binary, run, 'screenshot')
        log = (run / 'screenshot.log').read_text(errors='replace')
        # v1.12 writes into `portals`, its game folder even without the mission pack.
        for name in ('shots/hexen00.pcx', 'shots/hexen01.pcx'):
            if f'Wrote {name}' not in log or not (run / 'portals' / name).exists():
                raise SystemExit(f'the screenshot capture did not write {name}')
        shot = (run / 'portals/shots/hexen00.pcx').read_bytes()
    digest = hashlib.sha256(shot).hexdigest() + '\n'
    if arguments.pin:
        FIXTURE.parent.mkdir(exist_ok=True)
        FIXTURE.write_text(digest)
    if not FIXTURE.exists() or FIXTURE.read_text() != digest:
        raise SystemExit(f'the screenshot differs from {FIXTURE.relative_to(HERE.parent)}')
    print(f'screenshot: hexen00.pcx and hexen01.pcx written; {len(shot)} bytes match '
          f'{FIXTURE.relative_to(HERE.parent)}')


if __name__ == '__main__':
    main()
