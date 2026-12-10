#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Records the three reference demos in the C engine and compares their playback with `hexentool replay`.

The Phase 4 gate (design doc T4.8 and T4.9, decision D-13). Each script in `demos/` drives the C
reference through `record-demo`: demo1 as the Paladin, village1 as the Crusader, rider1a as the
Paladin. Every demo is recorded twice; both recordings must be the same bytes, and their record count,
size and SHA-256 must equal `demos/pins.tsv`. The demo is then left in `build/demos/`, where the Swift
tests (RetailDemoTests) find it.

Each demo is then played in both engines at 60 host frames a second, at normal pace and as a timedemo.
The opcode trace (every record's host frame and size, every message's byte range and command) must
match exactly. At each checkpoint frame the client state must match: entity numbers, models, frames,
skins and draw fields, stats, status fields, light styles and their values, dynamic lights, client
effects, particles, palette and the random generator state exactly, or to the printed precision;
positions within 1/32 unit, angles within 0.1 degree.

`--pin` rewrites demos/pins.tsv from this run's recordings; review the diff before keeping it.
"""
import argparse
import hashlib
import itertools
import math
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile

from build import HERE, build
from run import capture, data_directory, original_program, stage_run_directory

PROJECT = HERE.parent
DEMOS = ('paladin-demo1', 'crusader-village1', 'paladin-rider1a')
MODES = (('playdemo', {}, []), ('timedemo', {'HEXEN2_REFERENCE_TIMEDEMO': '1'}, ['--timedemo']))
# Every 20 host frames while each demo plays: the shortest runs about 1,290 frames at normal pace and 500
# as a timedemo (a frame per record).
CHECKPOINTS = {'playdemo': tuple(range(20, 1281, 20)), 'timedemo': tuple(range(20, 481, 20))}
PINS = HERE / 'demos/pins.tsv'
DEMO_FOLDER = HERE / 'build/demos'
UNIT, DEGREE = 1 / 32, 0.1


class Mismatch(Exception):
    pass


def record_count(demo):
    """Records in a demo file: the CD track line, then length, three angles and the message."""
    offset, count = demo.index(b'\n') + 1, 0
    while offset < len(demo):
        (length,) = struct.unpack_from('<i', demo, offset)
        offset += 16 + length
        count += 1
    if offset != len(demo):
        raise Mismatch('the demo ends inside a record')
    return count


def record(binary, data, workspace, name):
    run = Path(tempfile.mkdtemp(dir=workspace))
    stage_run_directory(run, 'v111', data)
    shutil.copy(HERE / 'demos' / f'{name}.txt', run / 'demo-steps.txt')
    return (capture(binary, run, 'record-demo', {'HEXEN2_REFERENCE_DEMO': name}) / f'{name}.dem').read_bytes()


def pinned():
    rows = (line.split('\t') for line in PINS.read_text().splitlines()[1:]) if PINS.exists() else ()
    return {name: (int(records), int(size), digest) for name, records, size, digest in rows}


def build_hexentool():
    subprocess.run(['swift', 'build', '--package-path', PROJECT / 'Engine', '-c', 'release', '--product', 'hexentool'],
                   check=True, stdout=subprocess.DEVNULL)
    output = subprocess.check_output(['swift', 'build', '--package-path', PROJECT / 'Engine', '-c', 'release',
                                      '--show-bin-path'], text=True)
    return Path(output.strip()) / 'hexentool'


def normalized_c_trace(path):
    """C logs each command's start offset; a command ends where the next starts or where its record ends.

    C also logs the read past the end of each message that ends its parse loop (command -1); Swift stops
    at the end without reading, so those lines are dropped.
    """
    pending, size = None, 0
    with path.open() as trace:
        for line in trace:
            fields = line.split()
            if fields[-1] == '-1':
                continue
            if fields[0] == 'P':
                if pending:
                    yield f'{pending[0]} {size} {pending[1]}'
                pending, size = None, int(fields[3])
                yield line.rstrip()
            else:
                if pending:
                    yield f'{pending[0]} {fields[0]} {pending[1]}'
                pending = fields
    if pending:
        yield f'{pending[0]} {size} {pending[1]}'


def compare_trace(captures, swift):
    records = messages = 0
    with (swift / 'opcodes.txt').open() as port:
        pairs = itertools.zip_longest(normalized_c_trace(captures / 'opcodes.txt'), port)
        for line, (c, ours) in enumerate(pairs, 1):
            ours = ours.rstrip() if ours else None
            if ours != c:
                raise Mismatch(f'opcode trace line {line}: Swift {ours!r}, C {c!r}')
            if c.startswith('P '):
                records += 1
            else:
                messages += 1
    return records, messages


# For each row kind, how each column after the kind compares: 'x' exactly, 'u' within 1/32 unit,
# 'd' within 0.1 degree, 'f' to the nine significant digits both engines print.
COLUMNS = {
    'client': 'xxfffxxx', 'camera': 'uuudddf', 'entity': 'xxxxuuudddxxxxx', 'weapon': 'xxxxuuudddxxxxx',
    'stat': 'xx', 'objectives': 'xx', 'style': 'xxx', 'light': 'xxuuufff', 'effect': 'xx',
    'particle': 'xxuuuf', 'palette': 'x', 'random': 'x',
}


def close(swift, c, tolerance):
    difference = abs(float(swift) - float(c))
    return math.isfinite(difference) and difference <= tolerance


def same_value(kind, swift, c):
    if kind == 'x':
        return swift == c
    if kind == 'u':
        return close(swift, c, UNIT)
    if kind == 'd':
        difference = abs(float(swift) - float(c)) % 360
        return min(difference, 360 - difference) <= DEGREE
    return close(swift, c, max(abs(float(c)) * 1e-7, 1e-7))


def compare_checkpoint(captures, swift, frame):
    name = f'checkpoint-{frame:06d}.tsv'
    c_rows = (captures / name).read_text().splitlines()
    swift_rows = (swift / name).read_text().splitlines()
    worst = [0.0, 0.0]
    for line, (c, ours) in enumerate(itertools.zip_longest(c_rows, swift_rows), 1):
        if c is None or ours is None:
            raise Mismatch(f'frame {frame} line {line}: Swift {ours!r}, C {c!r}')
        c_fields, our_fields = c.split('\t'), ours.split('\t')
        kind = c_fields[0]
        columns = 'f' * (len(c_fields) - 1) if kind == 'status' else COLUMNS.get(kind)
        if columns is None or our_fields[0] != kind or len(our_fields) != len(c_fields):
            raise Mismatch(f'frame {frame} line {line}: Swift {ours!r}, C {c!r}')
        for rule, s, r in zip(columns, our_fields[1:], c_fields[1:]):
            if not same_value(rule, s, r):
                raise Mismatch(f'frame {frame} line {line}: Swift {ours!r}, C {c!r}')
            if rule == 'u':
                worst[0] = max(worst[0], abs(float(s) - float(r)))
            elif rule == 'd':
                worst[1] = max(worst[1], abs(float(s) - float(r)) % 360)
    return worst


def replay(binary, tool, data, workspace, name, command, settings, flags):
    run = Path(tempfile.mkdtemp(dir=workspace))
    stage_run_directory(run, 'v111', data)
    shutil.copy(DEMO_FOLDER / f'{name}.dem', run / 'data1' / f'{name}.dem')
    checkpoints = ','.join(map(str, CHECKPOINTS[command]))
    captures = capture(binary, run, 'replay', {'HEXEN2_REFERENCE_DEMO': name,
                                              'HEXEN2_REFERENCE_CHECKPOINTS': checkpoints, **settings})
    swift = run / 'swift'
    result = subprocess.run([tool, 'replay', '--data', run / 'data1', '--demo', name, '--frames', checkpoints, '--out',
                             swift, *flags], capture_output=True, text=True)
    if result.returncode:
        raise Mismatch(f'hexentool replay failed: {result.stderr.strip()[:500]}')
    records, messages = compare_trace(captures, swift)
    worst = [0.0, 0.0]
    for frame in CHECKPOINTS[command]:
        position, angle = compare_checkpoint(captures, swift, frame)
        worst = [max(worst[0], position), max(worst[1], angle)]
    return records, messages, worst


def record_all(binary, data, workspace, pin):
    pins, fresh, failures = pinned(), {}, []
    DEMO_FOLDER.mkdir(parents=True, exist_ok=True)
    for name in DEMOS:
        first, second = record(binary, data, workspace, name), record(binary, data, workspace, name)
        facts = (record_count(first), len(first), hashlib.sha256(first).hexdigest())
        fresh[name] = facts
        if first != second:
            failures.append(name)
            print(f'DIFFERS\trecord {name}\tthe two recordings are not the same bytes')
            continue
        (DEMO_FOLDER / f'{name}.dem').write_bytes(first)
        if not pin and pins.get(name) != facts:
            failures.append(name)
            print(f'DIFFERS\trecord {name}\t{facts[0]} records, {facts[1]} bytes, {facts[2][:16]}; pinned {pins.get(name)}')
            continue
        print(f'match\trecord {name}\t{facts[0]} records, {facts[1]} bytes, recorded twice alike')
    if pin:
        lines = ['demo\trecords\tbytes\tsha256'] + [f'{n}\t{r}\t{s}\t{d}' for n, (r, s, d) in fresh.items()]
        PINS.write_text('\n'.join(lines) + '\n')
        print(f'pinned {PINS.relative_to(PROJECT)}')
    return failures


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--pin', action='store_true', help='rewrite demos/pins.tsv from this run')
    arguments = parser.parse_args()
    data = data_directory()
    binary = build(HERE / 'build', 'v111', original_program(data))
    tool = build_hexentool()
    with tempfile.TemporaryDirectory(dir=HERE / 'build') as workspace:
        failures = record_all(binary, data, workspace, arguments.pin)
        checkpoints = 0
        for command, settings, flags in MODES:
            boundaries = 0
            for name in DEMOS:
                case = f'{command} {name}'
                try:
                    records, messages, worst = replay(binary, tool, data, workspace, name, command, settings, flags)
                except Mismatch as mismatch:
                    failures.append(case)
                    print(f'DIFFERS\t{case}\t{mismatch}')
                    continue
                boundaries += messages
                checkpoints += len(CHECKPOINTS[command])
                print(f'match\t{case}\t{records} records, {messages} message boundaries; largest error '
                      f'{worst[0]:.6f} units, {worst[1]:.6f} degrees')
            print(f'{command}: {boundaries} message boundaries matched')
    if failures:
        sys.exit(f'{len(failures)} case(s) differ: {", ".join(failures)}')
    print(f'All {len(DEMOS)} demos record alike and all {len(DEMOS) * len(MODES)} replays and {checkpoints} '
          'checkpoints match the C reference.')


if __name__ == '__main__':
    main()
