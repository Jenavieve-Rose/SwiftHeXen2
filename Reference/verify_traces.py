#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Traces moves through every clipping hull of retail demo1 in the C engine and checks them against the pin.

Design doc T6.1. The `traces` capture (capture_traces.c) starts demo1, then traces eight moves with SV_Move for a
box of each of the six hulls' sizes, once naming the hull in the moving entity's `hull` field and once leaving
SV_HullForEntity to choose by size. The capture must equal Fixtures/traces.demo1.tsv, which the Swift test
(HexenServerTests/RetailTraceTests.swift) traces again through the Swift collision world and compares exactly.

`--pin` rewrites the fixture from this run; review the diff before keeping it.
"""
import argparse
import tempfile
from pathlib import Path

from build import HERE, build
from run import capture, data_directory, original_program, stage_run_directory

FIXTURE = HERE / 'Fixtures/traces.demo1.tsv'


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--pin', action='store_true', help='rewrite the fixture from this run')
    arguments = parser.parse_args()
    data = data_directory()
    binary = build(HERE / 'build', 'v111', original_program(data))
    with tempfile.TemporaryDirectory(dir=HERE / 'build') as workspace:
        run = Path(workspace) / 'traces'
        stage_run_directory(run, 'v111', data)
        traces = (capture(binary, run, 'traces') / 'traces.tsv').read_text()
    if arguments.pin:
        FIXTURE.write_text(traces)
    if not FIXTURE.exists() or FIXTURE.read_text() != traces:
        raise SystemExit(f'the traces capture differs from {FIXTURE.relative_to(HERE)}')
    print(f'traces: {len(traces.splitlines()) - 1} traces through six hulls match {FIXTURE.relative_to(HERE)}')


if __name__ == '__main__':
    main()
