#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Compares each routine of translated/ with its nearest C relative (design doc T5.7).

The C reference stands in Raven's own C for the x86 assembly HeXen II shipped (design doc D-10). This check
builds `hexen2-reference-v112-relatives` (build.py, relatives=True): the reference's objects plus d_polyse.c's
and d_part.c's C forms of the translated routines, compiled again with every symbol renamed Cref_<name>, and
the checks in relatives/. It draws seeded synthetic triangles, spans, sprites, particles and scan lines through
each translation and its relative into separate copies of one screen and depth buffer and compares every
index, colour and depth:

- the opaque alias routines (translated/d_polysa.c) against d_polyse.c's C forms;
- each alias draw mode (d_polysa2.c to d_polysa5.c), D_DrawSpans16T, the translucent turbulent spans and
  Turbulent8, D_SpriteDrawSpansT and T2, D_DrawSingleZSpans, translucent particles and R_GenerateTSpans
  against their opaque or C forms, on inputs where the two must agree (tables that return the source texel,
  skins without colour 0, a cleared depth buffer).

Where a translation keeps a documented QUIRK that makes its relative differ, the inputs avoid it; the comment
at the top of each relatives/ file says which and why. It prints one line per routine pair and exits non-zero
on any difference. It reads no game data.

The same program writes the translucent-writer fixture of design doc T5.2 (relatives/relatives_fixture.c),
which Engine/Tests/HexenSoftwareRendererTests/TranslucentWriterTests.swift draws again in Swift. This script
writes a fresh copy and checks that the committed one is byte for byte the same; `--pin` replaces the
committed copy instead.
"""
import argparse
import subprocess
import sys
import tempfile
from pathlib import Path

from build import HERE, build

FIXTURE = HERE.parent / 'Engine/Tests/HexenSoftwareRendererTests/Fixtures/translucent-writers.bin'


def check_fixture(binary, pin):
    """Writes the T5.2 fixture and pins it, or compares it with the committed copy."""
    with tempfile.TemporaryDirectory() as folder:
        fresh = Path(folder) / FIXTURE.name
        subprocess.run([binary, '--fixture', fresh], check=True, timeout=600)
        data = fresh.read_bytes()
    if pin:
        FIXTURE.write_bytes(data)
        print(f'pinned\t{FIXTURE.name}\t{len(data)} bytes')
        return True
    same = FIXTURE.exists() and FIXTURE.read_bytes() == data
    print(f'{"match" if same else "DIFFERS"}\t{FIXTURE.name}\tthe committed T5.2 fixture against a fresh one'
          f' ({len(data)} bytes)')
    return same


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--pin', action='store_true', help='rewrite the committed T5.2 fixture')
    arguments = parser.parse_args()
    binary = build(HERE / 'build', 'v112', relatives=True)
    fixture_ok = check_fixture(binary, arguments.pin)
    result = subprocess.run([binary], capture_output=True, text=True, timeout=600)
    sys.stdout.write(result.stdout)
    lines = [line for line in result.stdout.splitlines() if line.startswith(('match', 'DIFFERS'))]
    failed = [line for line in lines if line.startswith('DIFFERS')]
    if result.returncode or failed or not lines:
        sys.stderr.write(result.stderr[-2000:])
        sys.exit(f'{len(failed)} of {len(lines)} routine pairs differ (exit {result.returncode})')
    if not fixture_ok:
        sys.exit(f'{FIXTURE.name} differs from a fresh copy: run with --pin if the change is intended')
    print(f'All {len(lines)} translated routines match their C relatives index for index.')


if __name__ == '__main__':
    main()
