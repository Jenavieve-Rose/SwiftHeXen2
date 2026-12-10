#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Saves and loads HeXen II games in the C engine and in `hexentool save`, and compares the folders.

Design doc T8.2. The `save` capture is the `play` capture (verify_play.py) with the wall clock that
Host_SavegameComment stamps each comment with pinned (HEXEN2_REFERENCE_CLOCK, run with TZ=UTC), so a save
folder of one engine can be compared byte for byte with the other's. `hexentool save` plays the same
steps with the same clock.

  write   save/write-hub.txt crosses the hub to Barbican and saves as `c1`: both engines must write the
          same info.dat, demo1.gip and demo2.gip, byte for byte, and the same rows.
  load    save/load.txt loads a folder staged as `x`, plays on and saves again as `y`. Each engine loads
          the C engine's `c1`, the Swift engine's `c1`, and the retail samples `s0` and `quick` from the
          player's data1 folder (read, never written); for each, the two engines must give the same rows
          and the same `y` folder.

Known differences waiting on another chunk are listed in PENDING: they are reported but do not fail
the run, and a pending case that starts to match is reported so the entry can be removed.

The rows the C engine gives after loading the retail samples are pinned in Fixtures/save/ for the Swift
tests (SavedGameRetailTests), which load the same folders. `--pin` rewrites them; review the diff first.
"""
import argparse
import os
import shutil
import sys
import tempfile
from pathlib import Path

from build import HERE, build
from run import capture, data_directory, original_program, stage_run_directory
from verify_play import Mismatch, build_hexentool, compare_rows
import subprocess

CLOCK = '1600000000'
FIXTURES = HERE / 'Fixtures/save'
RETAIL_SAMPLES = ('s0', 'quick')
ENVIRONMENT = {'TZ': 'UTC', 'HEXEN2_REFERENCE_CLOCK': CLOCK}


def stage(folder, source):
    """Copies a save folder, its files read and nothing else, into `folder`."""
    folder.mkdir(parents=True)
    for file in source.iterdir():
        if file.is_file():
            shutil.copyfile(file, folder / file.name)


def c_save(binary, data, workspace, name, script, loaded=None):
    run = workspace / f'c-{name}'
    stage_run_directory(run, 'v111', data)
    if loaded:
        stage(run / 'portals/x', loaded)
    shutil.copy(HERE / 'save' / script, run / 'play-steps.txt')
    captures = capture(binary, run, 'save', ENVIRONMENT)
    return (captures / 'play.tsv').read_text(), run / 'portals'


def swift_save(tool, data, workspace, name, script, loaded=None):
    saves, output = workspace / f'swift-{name}-saves', workspace / f'swift-{name}'
    saves.mkdir(parents=True)
    if loaded:
        stage(saves / 'x', loaded)
    subprocess.run([tool, 'save', '--data', data, '--steps', HERE / 'save' / script, '--saves', saves,
                    '--out', output, '--clock', CLOCK], check=True, env={**os.environ, 'TZ': 'UTC'})
    return (output / 'play.tsv').read_text(), saves


def compare_folders(c_folder, swift_folder):
    c_files = sorted(path.name for path in c_folder.iterdir())
    swift_files = sorted(path.name for path in swift_folder.iterdir())
    if c_files != swift_files:
        raise Mismatch(f'{c_folder.name}: Swift wrote {swift_files}, C wrote {c_files}')
    for name in c_files:
        c_bytes, swift_bytes = (c_folder / name).read_bytes(), (swift_folder / name).read_bytes()
        if c_bytes != swift_bytes:
            line = next(index for index, (a, b) in enumerate(zip(c_bytes.split(b'\n'), swift_bytes.split(b'\n')))
                        if a != b) if c_bytes.count(b'\n') else 0
            raise Mismatch(f'{c_folder.name}/{name} differs at line {line + 1}')
    return sum((c_folder / name).stat().st_size for name in c_files), c_files


def check(label, c_result, swift_result, slot):
    rows, largest = compare_rows(c_result[0], swift_result[0])
    size, files = compare_folders(c_result[1] / slot, swift_result[1] / slot)
    print(f'{label}: {rows} rows match (largest position difference {largest["position"]:g}); '
          f'{slot}/ {", ".join(files)} ({size} bytes) identical')


# Known differences, by case, with the chunk that will close each. None are left: retail s0 matched once the
# client selected the first artifact on signing on (SB_InvChanged, Sbar.c), as Raven's does.
PENDING: dict[str, str] = {}


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--pin', action='store_true', help='rewrite Fixtures/save/ from this run')
    parser.add_argument('--keep', action='store_true', help='keep the run folders under build/ and print where')
    arguments = parser.parse_args()
    data = data_directory()
    binary = build(HERE / 'build', 'v111', original_program(data))
    tool = build_hexentool()
    failures = 0
    FIXTURES.mkdir(parents=True, exist_ok=True)
    temporary = tempfile.TemporaryDirectory(dir=HERE / 'build')
    with temporary as workspace:
        workspace = Path(workspace)
        if arguments.keep:
            workspace = Path(tempfile.mkdtemp(dir=HERE / 'build'))
            print(f'Run folders: {workspace}')
        try:
            c_written = c_save(binary, data, workspace, 'write', 'write-hub.txt')
            swift_written = swift_save(tool, data, workspace, 'write', 'write-hub.txt')
            check('write', c_written, swift_written, 'c1')
        except Mismatch as mismatch:
            failures += 1
            print(f'write: {mismatch}', file=sys.stderr)
        sources = {'C c1': c_written[1] / 'c1', 'Swift c1': swift_written[1] / 'c1'}
        sources.update({f'retail {name}': data / name for name in RETAIL_SAMPLES})
        for index, (label, source) in enumerate(sources.items()):
            try:
                if not (source / 'info.dat').exists():
                    raise Mismatch(f'{source} has no info.dat')
                c_loaded = c_save(binary, data, workspace, f'load{index}', 'load.txt', source)
                swift_loaded = swift_save(tool, data, workspace, f'load{index}', 'load.txt', source)
                if label.startswith('retail'):
                    pinned = FIXTURES / f'{source.name}.play.tsv'
                    if arguments.pin:
                        pinned.write_text(c_loaded[0])
                    if not pinned.exists() or pinned.read_text() != c_loaded[0]:
                        raise Mismatch(f'the C rows differ from {pinned.relative_to(HERE)}')
                check(f'load {label}', c_loaded, swift_loaded, 'y')
                if label in PENDING:
                    print(f'load {label}: now matches; remove it from PENDING')
            except Mismatch as mismatch:
                if label in PENDING and 'C rows differ' not in str(mismatch):
                    print(f'load {label}: known difference, needs {PENDING[label]}: {mismatch}')
                    continue
                failures += 1
                print(f'load {label}: {mismatch}', file=sys.stderr)
    if failures:
        raise SystemExit(f'{failures} save comparisons differ')


if __name__ == '__main__':
    main()
