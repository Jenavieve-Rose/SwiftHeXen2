#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Rewrites a WinQuake BSP so its model records have HeXen II's eight head nodes (BSPFILE.H, MAX_MAP_HULLS 8).

The seed's synthetic `room.bsp` fixture was compiled for WinQuake: 64-byte `dmodel_t` records with four head
nodes. HeXen II reads 80-byte records. Head nodes 4 to 7 are written as 0, the first clip node, which is what
HeXen II's compiler stores for hulls the map does not build. Every other lump is copied unchanged; lumps keep
their order in the file and their offsets are recomputed.

Usage: widen_bsp_models.py <in.bsp> <out.bsp>
"""
import struct
import sys

LUMP_COUNT = 15
MODELS = 14
QUAKE_MODEL = struct.Struct("<9f4i3i")
HEXEN_MODEL = struct.Struct("<9f8i3i")


def widen(data: bytes) -> bytes:
    version = struct.unpack_from("<i", data, 0)[0]
    lumps = [struct.unpack_from("<ii", data, 4 + 8 * index) for index in range(LUMP_COUNT)]
    contents = [data[offset:offset + length] for offset, length in lumps]
    offset, length = lumps[MODELS]
    assert length % QUAKE_MODEL.size == 0, "models lump is not 64-byte records"
    models = bytearray()
    for record in QUAKE_MODEL.iter_unpack(contents[MODELS]):
        floats, heads, tail = record[:9], record[9:13], record[13:]
        models += HEXEN_MODEL.pack(*floats, *heads, 0, 0, 0, 0, *tail)
    contents[MODELS] = bytes(models)

    header_size = 4 + 8 * LUMP_COUNT
    order = sorted(range(LUMP_COUNT), key=lambda index: (lumps[index][0], index))
    body = bytearray()
    placed = [(0, 0)] * LUMP_COUNT
    for index in order:
        if not contents[index]:
            placed[index] = (header_size + len(body), 0)
            continue
        placed[index] = (header_size + len(body), len(contents[index]))
        body += contents[index]
        body += bytes(-len(body) % 4)
    header = struct.pack("<i", version) + b"".join(struct.pack("<ii", *entry) for entry in placed)
    return header + bytes(body)


if __name__ == "__main__":
    source, destination = sys.argv[1:3]
    with open(source, "rb") as file:
        widened = widen(file.read())
    with open(destination, "wb") as file:
        file.write(widened)
