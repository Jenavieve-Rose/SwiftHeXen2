#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Finds the retail data and runs a capture mode of the C reference in a private run directory.

The engine reads its game folders from the current directory and writes saves and configuration
there, so every run gets a fresh directory holding read-only links to the player's files. Nothing
is ever written into the player's installation, and the player's own config.cfg and autoexec.cfg
are left out so a run does not depend on them.
"""
import hashlib
import os
from pathlib import Path
import subprocess

from build import HERE

PROJECT = HERE.parent
DATA_ENVIRONMENT_KEY = 'SWIFTHEXEN2_DATA'
# Where the data may sit beside the project, as RetailData.searchedLocations in the Swift tests.
SEARCHED_LOCATIONS = ('GameData/data1', 'data1')
SOURCE_RELEASE_STRINGS = PROJECT.parent / 'hexen2/H2MP/Portals/Strings.txt'
PACK_DIGESTS = {
    'pak0.pak': '57936acc4cd9abed7acb480dd9c6d59c7c98e96e4eca4e2d04f390d2dfa5ffde',
    'pak1.pak': '6940cc03dc731f9c19f4e8a21259d7f191bd60a7487b50ceed3f8268e0d32a56',
    'pak3.pak': 'f5f53e360d49af9d7f8bd3b136a0ebab70e9ddcace13cf8aa5e182d986a0a48c',
}
# Loose files the engine opens by name. Packs are listed in PACK_DIGESTS.
ORIGINAL_GAME_FILES = ('progs.dat', 'progs2.dat', 'hexen.rc', 'strings.txt')
MISSION_PACK_FILES = ('progs.dat', 'hexen.rc', 'strings.txt', 'infolist.txt', 'puzzles.txt')
FAILURE_MARKERS = (b'Sys_Error:', b'Host_Error:')
# The null sound device cannot start, and S_Init reads the device it failed to open. -nosound skips it.
SILENT = ('-nosound',)


def files_by_lowercase_name(folder):
    return {path.name.lower(): path for path in folder.iterdir()}


def data_directory():
    """The `data1` folder: `SWIFTHEXEN2_DATA`, or the first searched location beside the project."""
    configured = os.environ.get(DATA_ENVIRONMENT_KEY)
    candidates = [Path(configured)] if configured else [PROJECT.parent / place for place in SEARCHED_LOCATIONS]
    for candidate in candidates:
        if candidate.is_dir() and 'pak0.pak' in files_by_lowercase_name(candidate):
            return candidate.resolve()
    raise SystemExit(f'No retail data found; set {DATA_ENVIRONMENT_KEY} to a data1 folder')


def mission_pack_directory(data):
    """The `portals` folder beside `data`, or None when it holds no pak3.pak."""
    folder = files_by_lowercase_name(data.parent).get('portals')
    return folder if folder and 'pak3.pak' in files_by_lowercase_name(folder) else None


def original_program(data):
    """The original game's progs.dat, which the v111 variant is compiled against."""
    return files_by_lowercase_name(data)['progs.dat']


def link_pack(source_files, name, destination):
    path = source_files.get(name)
    if path is None or hashlib.sha256(path.read_bytes()).hexdigest() != PACK_DIGESTS[name]:
        raise SystemExit(f'{name} is missing or is not the retail release')
    (destination / name).symlink_to(path.resolve())


def stage_game_folder(source, destination, packs, loose_files):
    source_files = files_by_lowercase_name(source)
    destination.mkdir()
    for name in packs:
        link_pack(source_files, name, destination)
    for name in loose_files:
        if name in source_files:
            (destination / name).symlink_to(source_files[name].resolve())


def stage_run_directory(run, variant, data):
    """Lays out `run` for one variant: v111 gets data1 only, v112 gets data1 and portals."""
    (run / 'captures').mkdir(parents=True)
    (run / 'temp').mkdir()
    stage_game_folder(data, run / 'data1', ('pak0.pak', 'pak1.pak'), ORIGINAL_GAME_FILES)
    if not (run / 'data1/strings.txt').exists():
        # Design doc D-3: without the player's own string table, use the source release's.
        (run / 'data1/strings.txt').symlink_to(SOURCE_RELEASE_STRINGS)
    if variant == 'v112':
        portals = mission_pack_directory(data)
        if portals is None:
            raise SystemExit('The v112 variant needs the mission pack: a portals folder beside data1')
        stage_game_folder(portals, run / 'portals', ('pak3.pak',), MISSION_PACK_FILES)


def capture(binary, run, mode, settings=None, arguments=SILENT):
    """Runs one capture mode. Fails when the engine reports an error or exits with one."""
    log_path = run / f'{mode}.log'
    environment = {**os.environ, 'HEXEN2_REFERENCE_MODE': mode, **(settings or {})}
    with log_path.open('wb') as log:
        result = subprocess.run([binary.name, *arguments], executable=binary, cwd=run, env=environment,
                                stdout=log, stderr=subprocess.STDOUT, timeout=120)
    text = log_path.read_bytes()
    if result.returncode or any(marker in text for marker in FAILURE_MARKERS):
        tail = text.decode('latin-1')[-2000:]
        raise SystemExit(f'The reference engine failed in {mode} mode (exit {result.returncode}):\n{tail}')
    return run / 'captures'
