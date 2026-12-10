#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Draws a synthetic alias model with entity scale and absolute light in the C reference (design doc T5.3).

The model, a lumpy ball of 50 vertices and 96 triangles with a seam and two frames, is generated here
(make_model) and placed in the run directory as data1/models/t53.mdl. The reference's `alias` capture mode
(capture_alias.c) draws it in nine cases: every scale axis and anchor HeXen II has, scales from 0.4 to 2.5,
absolute light at several levels and one normally lit model, near, clipped and far placements. Its output,
captures/alias-scale.bin, and the model are the fixtures Engine/Tests/HexenSoftwareRendererTests/
AliasScaleTests.swift draws again with the Swift renderer and compares index for index.

This script checks that the committed fixtures are byte for byte what the C reference draws now; `--pin`
replaces them. It needs the retail data, for Host_Init only: nothing drawn comes from it.
"""
import argparse
import math
import random
import struct
import sys
import tempfile
from pathlib import Path

from build import HERE, build
from run import capture, data_directory, original_program, stage_run_directory

FIXTURES = HERE.parent / 'Engine/Tests/HexenSoftwareRendererTests/Fixtures'
MODEL = FIXTURES / 'alias-scale.mdl'
CAPTURE = FIXTURES / 'alias-scale.bin'
SKIN_SIZE = 32
RINGS = 6
SEGMENTS = 8
ON_SEAM = 0x20


def ball_vertices(generator, bulge):
    """The vertices of a ball in model bytes: two poles and RINGS - 1 rings of SEGMENTS, a little lumpy."""
    points = [(128, 128, 250)]
    for ring in range(1, RINGS):
        polar = math.pi * ring / RINGS
        for segment in range(SEGMENTS):
            around = 2 * math.pi * segment / SEGMENTS
            radius = 110 + generator.randint(-12, 12) + bulge
            points.append((round(128 + radius * math.sin(polar) * math.cos(around)),
                           round(128 + radius * math.sin(polar) * math.sin(around)),
                           round(128 + 120 * math.cos(polar))))
    points.append((128, 128, 6))
    return [tuple(max(0, min(255, value)) for value in point) for point in points]


def ball_triangles():
    """Triangles around the ball, each with whether it faces the front half of the skin."""
    def ring_vertex(ring, segment):
        return 1 + (ring - 1) * SEGMENTS + segment % SEGMENTS
    bottom = 1 + (RINGS - 1) * SEGMENTS
    triangles = []
    for segment in range(SEGMENTS):
        front = int(segment < SEGMENTS // 2)
        triangles.append((front, 0, ring_vertex(1, segment + 1), ring_vertex(1, segment)))
        for ring in range(1, RINGS - 1):
            a, b = ring_vertex(ring, segment), ring_vertex(ring, segment + 1)
            c, d = ring_vertex(ring + 1, segment), ring_vertex(ring + 1, segment + 1)
            triangles.append((front, a, b, d))
            triangles.append((front, a, d, c))
        triangles.append((front, bottom, ring_vertex(RINGS - 1, segment), ring_vertex(RINGS - 1, segment + 1)))
    return triangles


def texture_coordinates(count):
    """s across the front half of the skin, the seam at segments 0 and SEGMENTS / 2; t down the rings."""
    coordinates = [(0, SKIN_SIZE // 4, 0)]
    for ring in range(1, RINGS):
        for segment in range(SEGMENTS):
            column = segment % (SEGMENTS // 2)
            seam = ON_SEAM if column == 0 else 0
            coordinates.append((seam, column * (SKIN_SIZE // 2) // (SEGMENTS // 2), ring * (SKIN_SIZE - 1) // RINGS))
    coordinates.append((0, SKIN_SIZE // 4, SKIN_SIZE - 1))
    assert len(coordinates) == count
    return coordinates


def frame(generator, name, vertices):
    lows = [min(vertex[axis] for vertex in vertices) for axis in range(3)]
    highs = [max(vertex[axis] for vertex in vertices) for axis in range(3)]
    data = struct.pack('<i', 0) + bytes(lows + [0]) + bytes(highs + [0]) + name.encode().ljust(16, b'\0')
    for vertex in vertices:
        data += bytes(vertex) + bytes([generator.randint(0, 161)])
    return data


def make_model():
    """An IDPO version 6 model (HeXen II's genmodel.h): one 32 by 32 skin, the ball, two frames."""
    generator = random.Random(0x5eed0053)
    first = ball_vertices(generator, 0)
    second = ball_vertices(generator, 10)
    triangles = ball_triangles()
    header = b'IDPO' + struct.pack('<i', 6)
    header += struct.pack('<10f', 0.25, 0.25, 0.3, -32, -32, -38, 40, 0, 0, 30)
    header += struct.pack('<8i', 1, SKIN_SIZE, SKIN_SIZE, len(first), len(triangles), 2, 0, 0)
    header += struct.pack('<f', 12)
    skin = struct.pack('<i', 0) + bytes(generator.randint(0, 255) for _ in range(SKIN_SIZE * SKIN_SIZE))
    coordinates = b''.join(struct.pack('<3i', *entry) for entry in texture_coordinates(len(first)))
    faces = b''.join(struct.pack('<4i', *triangle) for triangle in triangles)
    return header + skin + coordinates + faces + frame(generator, 'round', first) + frame(generator, 'swollen', second)


def draw_in_c(model):
    data = data_directory()
    binary = build(HERE / 'build', 'v111', original_program(data))
    with tempfile.TemporaryDirectory() as folder:
        run = Path(folder) / 'run'
        stage_run_directory(run, 'v111', data)
        (run / 'data1/models').mkdir()
        (run / 'data1/models/t53.mdl').write_bytes(model)
        return (capture(binary, run, 'alias') / 'alias-scale.bin').read_bytes()


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--pin', action='store_true', help='rewrite the committed T5.3 fixtures')
    arguments = parser.parse_args()
    model = make_model()
    drawn = draw_in_c(model)
    if arguments.pin:
        MODEL.write_bytes(model)
        CAPTURE.write_bytes(drawn)
        print(f'pinned\t{MODEL.name} ({len(model)} bytes) and {CAPTURE.name} ({len(drawn)} bytes)')
        return
    failed = False
    for path, fresh in ((MODEL, model), (CAPTURE, drawn)):
        same = path.exists() and path.read_bytes() == fresh
        failed |= not same
        print(f'{"match" if same else "DIFFERS"}\t{path.name}\tthe committed T5.3 fixture against a fresh one'
              f' ({len(fresh)} bytes)')
    if failed:
        sys.exit('The T5.3 fixtures differ from what the C reference draws now: run with --pin if intended')


if __name__ == '__main__':
    main()
