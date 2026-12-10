#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Compares the software renderer with the C reference's (the Phase 5 gate, design doc T5.5, T5.6 and T5.8).

Each of the three reference demos (recorded by verify_replay.py into build/demos) is played by the C
reference's `frame` capture mode at 60 host frames a second, with drawing on. At frames 32, 128 and 256 the
reference saves the 3D view after each stage of R_RenderView (world, models, translucent, weapon, particles,
screen) and the finished 320 by 200 screen with the 2D layer and its palette; `hexentool render` saves the same
images. crusader-village1 adds frames 230, 700 and 900, the only demo frames where the translucent world pass
changes the view (none of the nine does; design doc D-23). Every palette index must match: 12 screens and 72
stages, 0 differing indices.

The C reference draws every demo twice and the two runs must give the same bytes (T5.8): a translated
routine that read memory it never wrote would show here. A stub left in platform/assembly_only.c stops the
run with Sys_Error, which fails it.

The depth buffer after the particles is compared too and its differences are reported, but they do not fail
the gate: no pixel depends on them once the frame is finished.

`--c-only` runs the C half alone (the two-run check), for use before the Swift renderer draws HeXen II.
"""
import argparse
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from build import HERE, build
from run import capture, data_directory, original_program, stage_run_directory
from verify_replay import DEMO_FOLDER, DEMOS, build_hexentool

CHECKPOINTS = (32, 128, 256)
# Frames where the translucent world pass draws: captures/translucent-frames.txt lists them for every demo.
TRANSLUCENCY_CHECKPOINTS = {'crusader-village1': (230, 700, 900)}


def checkpoints(name):
    return tuple(sorted(CHECKPOINTS + TRANSLUCENCY_CHECKPOINTS.get(name, ())))
STAGES = ('world', 'models', 'translucent', 'weapon', 'particles', 'screen')
WIDTH = 320


class Mismatch(Exception):
    pass


def image_names(name):
    frames = checkpoints(name)
    names = [f'frame-{frame:06d}.{stage}.idx' for frame in frames for stage in STAGES]
    return names + [f'demo-{frame:03d}.{kind}' for frame in frames for kind in ('idx', 'pal')]


def differences(c, swift):
    if len(c) != len(swift):
        raise Mismatch(f'size: Swift {len(swift)} bytes, C {len(c)} bytes')
    return [index for index, (a, b) in enumerate(zip(c, swift)) if a != b]


def describe(name, indices):
    xs = [index % WIDTH for index in indices]
    ys = [index // WIDTH for index in indices]
    return f'{name}: {len(indices)} indices differ, first at ({xs[0]}, {ys[0]}), box x {min(xs)}-{max(xs)} ' \
           f'y {min(ys)}-{max(ys)}'


def draw(binary, data, workspace, name):
    run = Path(tempfile.mkdtemp(dir=workspace))
    stage_run_directory(run, 'v111', data)
    shutil.copy(DEMO_FOLDER / f'{name}.dem', run / 'data1' / f'{name}.dem')
    captures = capture(binary, run, 'frame', {'HEXEN2_REFERENCE_DEMO': name,
                                             'HEXEN2_REFERENCE_CHECKPOINTS': ','.join(map(str, checkpoints(name)))})
    return run, captures


def compare_runs(first, second, name):
    """T5.8: the reference's two runs of one demo give the same bytes, depth included."""
    names = image_names(name) + [f'frame-{frame:06d}.z16' for frame in checkpoints(name)]
    for name in names:
        if (first / name).read_bytes() != (second / name).read_bytes():
            raise Mismatch(f'the two C runs differ in {name}')
    return len(names)


def compare_swift(tool, run, captures, name):
    """Returns the image count and the number of depth values that differ."""
    swift = run / 'swift'
    result = subprocess.run([tool, 'render', '--data', run / 'data1', '--demo', name, '--frames',
                             ','.join(map(str, checkpoints(name))), '--out', swift], capture_output=True, text=True)
    if result.returncode:
        raise Mismatch(f'hexentool render failed: {result.stderr.strip()[:500]}')
    for image in image_names(name):
        if image.endswith('.pal'):
            if (captures / image).read_bytes() != (swift / image).read_bytes():
                raise Mismatch(f'{image} differs')
            continue
        indices = differences((captures / image).read_bytes(), (swift / image).read_bytes())
        if indices:
            raise Mismatch(describe(image, indices))
    depth = 0
    for frame in checkpoints(name):
        image = f'frame-{frame:06d}.z16'
        c, ours = (captures / image).read_bytes(), (swift / image).read_bytes()
        depth += sum(1 for index in range(0, len(c), 2) if c[index:index + 2] != ours[index:index + 2])
    return len(image_names(name)), depth


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--c-only', action='store_true', help='check only that the C reference draws alike twice')
    arguments = parser.parse_args()
    missing = [name for name in DEMOS if not (DEMO_FOLDER / f'{name}.dem').exists()]
    if missing:
        sys.exit(f'No recording of {", ".join(missing)} in {DEMO_FOLDER}: run verify_replay.py first')
    data = data_directory()
    binary = build(HERE / 'build', 'v111', original_program(data))
    tool = None if arguments.c_only else build_hexentool()
    failures, images = [], 0
    with tempfile.TemporaryDirectory(dir=HERE / 'build') as workspace:
        for name in DEMOS:
            try:
                run, captures = draw(binary, data, workspace, name)
                _, again = draw(binary, data, workspace, name)
                compared = compare_runs(captures, again, name)
                if tool is None:
                    print(f'match\t{name}\tthe C reference drew {compared} images and depth buffers alike twice')
                    continue
                count, depth = compare_swift(tool, run, captures, name)
            except Mismatch as mismatch:
                failures.append(name)
                print(f'DIFFERS\t{name}\t{mismatch}')
                continue
            images += count
            print(f'match\t{name}\t{count} images, 0 differing indices; {depth} depth values differ')
    if failures:
        sys.exit(f'{len(failures)} demo(s) differ: {", ".join(failures)}')
    if tool is not None:
        print(f'All {images} software-rendered images match the C reference index for index.')


if __name__ == '__main__':
    main()
