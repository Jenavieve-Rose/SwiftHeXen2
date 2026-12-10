#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Compares HeXen II's status bar, plaques and intermission screens with the Swift renderer's (design doc
8.4, 8.6).

The C reference's `hud` capture (capture_hud.c) plays a reference demo (recorded by verify_replay.py into
build/demos) at 60 host frames a second with drawing on, as the frame capture does, and follows a script in
hud/: console text (invright, +showinfo) and server messages of its own (svc_update_inv, svc_plaque,
svc_intermission) before given host frames, and the finished 320 by 200 screen saved after others.
`hexentool hud` plays the same script through the software renderer. Every palette index must match.

The C reference draws each script twice and the two runs must give the same bytes.
"""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from build import HERE, build
from run import capture, data_directory, original_program, stage_run_directory
from verify_frames import Mismatch, describe, differences
from verify_replay import DEMO_FOLDER, build_hexentool

SCRIPTS = ('crusader-village1',)


def captured_frames(script):
    lines = (line.split('\t') for line in script.read_text().splitlines() if not line.startswith('#'))
    return [int(parts[0]) for parts in lines if len(parts) == 2 and parts[1] == 'capture']


def draw(binary, data, workspace, name):
    run = Path(tempfile.mkdtemp(dir=workspace))
    stage_run_directory(run, 'v111', data)
    shutil.copy(DEMO_FOLDER / f'{name}.dem', run / 'data1' / f'{name}.dem')
    # The plaques and intermission screens read strings.txt; hexentool reads no loose file through a link that
    # leads out of the folder (GameFileSystem), so the run gets its own copy.
    strings = run / 'data1' / 'strings.txt'
    if strings.is_symlink():
        target = strings.resolve()
        strings.unlink()
        shutil.copy(target, strings)
    captures = capture(binary, run, 'hud', {'HEXEN2_REFERENCE_DEMO': name,
                                           'HEXEN2_REFERENCE_HUD': str(HERE / 'hud' / f'{name}.txt')})
    return run, captures


def compare(tool, run, first, second, name):
    script = HERE / 'hud' / f'{name}.txt'
    images = [f'hud-{frame:06d}.idx' for frame in captured_frames(script)]
    for image in images:
        if (first / image).read_bytes() != (second / image).read_bytes():
            raise Mismatch(f'the two C runs differ in {image}')
    swift = run / 'swift'
    result = subprocess.run([tool, 'hud', '--data', run / 'data1', '--demo', name, '--script', script,
                             '--out', swift], capture_output=True, text=True)
    if result.returncode:
        raise Mismatch(f'hexentool hud failed: {result.stderr.strip()[:500]}')
    for image in images:
        indices = differences((first / image).read_bytes(), (swift / image).read_bytes())
        if indices:
            raise Mismatch(describe(image, indices))
    return len(images)


def main():
    missing = [name for name in SCRIPTS if not (DEMO_FOLDER / f'{name}.dem').exists()]
    if missing:
        sys.exit(f'No recording of {", ".join(missing)} in {DEMO_FOLDER}: run verify_replay.py first')
    data = data_directory()
    binary = build(HERE / 'build', 'v111', original_program(data))
    tool = build_hexentool()
    failures, screens = [], 0
    with tempfile.TemporaryDirectory(dir=HERE / 'build') as workspace:
        for name in SCRIPTS:
            try:
                run, captures = draw(binary, data, workspace, name)
                _, again = draw(binary, data, workspace, name)
                count = compare(tool, run, captures, again, name)
            except Mismatch as mismatch:
                failures.append(name)
                print(f'DIFFERS\t{name}\t{mismatch}')
                continue
            screens += count
            print(f'match\t{name}\t{count} screens, 0 differing indices')
    if failures:
        sys.exit(f'{len(failures)} script(s) differ: {", ".join(failures)}')
    print(f'All {screens} hud screens match the C reference index for index.')


if __name__ == '__main__':
    main()
