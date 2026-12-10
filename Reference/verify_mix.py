#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Mixes a scripted sound scene in the C engine and in `hexentool mix` and compares the bytes (design doc T8.1).

Both engines load demo1 (Blackmarsh) for its ambient sound levels and play the scene in
HexenClientTests/Fixtures/demo1-mix.tsv for 512 host frames at 60 a second: looped and unlooped static sounds,
entity sounds, stops, sounds that move with their entity (S_UpdateSoundPos, which HeXen II added), local sounds
and a moving listener. The C mix comes from Raven's own SND_DMA.C and SND_MIX.C painting into the capture DMA
buffer (platform/sound_reference.c). It must match the pinned SHA-256 digest, and the Swift mix must be the same
bytes. Only the digest is pinned: the mix is made of retail sounds.

`--pin` rewrites the digest from this run; review why it changed before keeping it.
"""
import argparse
import hashlib
import shutil
import subprocess
import tempfile
from pathlib import Path

from build import HERE, build
from run import capture, data_directory, original_program, stage_run_directory
from verify_play import build_hexentool

FIXTURES = HERE.parent / 'Engine/Tests/HexenClientTests/Fixtures'
SCRIPT = FIXTURES / 'demo1-mix.tsv'
DIGEST = FIXTURES / 'demo1-mix.sha256'
BYTES_PER_SAMPLE_FRAME = 4
HOST_FRAMES_PER_SECOND = 60
SAMPLE_RATE = 11025


def first_difference(ours, theirs):
    for index, (mine, reference) in enumerate(zip(ours, theirs)):
        if mine != reference:
            frame = index // BYTES_PER_SAMPLE_FRAME
            return f'byte {index} (sample frame {frame}, host frame {frame * HOST_FRAMES_PER_SECOND // SAMPLE_RATE})'
    return f'the lengths: Swift {len(ours)} bytes, C {len(theirs)}'


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--pin', action='store_true', help='rewrite the digest from this run')
    arguments = parser.parse_args()
    data = data_directory()
    binary = build(HERE / 'build', 'v111', original_program(data))
    tool = build_hexentool()
    with tempfile.TemporaryDirectory(dir=HERE / 'build') as workspace:
        run = Path(workspace) / 'mix'
        stage_run_directory(run, 'v111', data)
        shutil.copy(SCRIPT, run / SCRIPT.name)
        reference = (capture(binary, run, 'mix', arguments=()) / 'mix.raw').read_bytes()
        output = Path(workspace) / 'swift-mix.raw'
        subprocess.run([tool, 'mix', '--data', data, '--script', SCRIPT, '--output', output],
                       check=True)
        ours = output.read_bytes()
    digest = hashlib.sha256(reference).hexdigest()
    if arguments.pin:
        DIGEST.write_text(f'{digest}  {len(reference)} bytes\n')
    pinned = DIGEST.read_text().split()[0] if DIGEST.exists() else None
    if digest != pinned:
        raise SystemExit(f'T8.1: the C mix ({digest}) does not match the pinned digest {pinned}')
    if ours != reference:
        raise SystemExit(f'T8.1: the Swift mix differs from C first at {first_difference(ours, reference)}')
    frames = len(reference) // BYTES_PER_SAMPLE_FRAME
    print(f'T8.1: {frames} stereo sample frames over 512 host frames match byte for byte')


if __name__ == '__main__':
    main()
