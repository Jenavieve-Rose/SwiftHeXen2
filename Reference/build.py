#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Builds the scalar C reference for arm64 from Raven's source in hexen2/H2MP/code.

The source is copied (never built in place) with lower-case file names and Unix line endings,
patched for arm64 and the capture hooks, and compiled with -ffp-contract=off so fused
multiply-add cannot hide floating-point differences (design doc R1). The Windows drivers and the
MASM assembly are left out: platform/ supplies null drivers, and `id386` is off, so the engine's
own C paths stand in for the assembly.

Two variants are built from the one source (design doc 3.2):

    v112  the engine as released, for the mission pack's program (CRC 26905)
    v111  the same engine compiled against the system-variable header regenerated from the original
          game's program (CRC 38488), which is the only thing the two programs disagree on
"""
import argparse
import concurrent.futures
from pathlib import Path
import subprocess
import sys
import tempfile

import progdefs

HERE = Path(__file__).resolve().parent
SOURCE = HERE.parents[1] / 'hexen2/H2MP/code'
# QUAKE2RJ and RJNET are the two defines every configuration of Raven's project file sets.
FLAGS = ['-arch', 'arm64', '-mmacosx-version-min=14.0', '-x', 'c', '-std=gnu89', '-O1', '-g',
         '-fcommon', '-fno-strict-aliasing', '-ffp-contract=off', '-fwrapv', '-w',
         '-DQUAKE2RJ', '-DRJNET']
ENGINE_SOURCES = """chase cl_demo cl_effect cl_input cl_main cl_parse cl_tent cmd common console crc
cvar d_edge d_fill d_init d_modech d_part d_polyse d_scan d_sky d_sprite d_surf d_vars d_zpoint
draw host host_cmd keys mathlib menu model net_loop net_main net_vcr pr_cmds pr_edict pr_exec
r_aclip r_alias r_bsp r_draw r_edge r_efrag r_light r_main r_misc r_part r_sky r_sprite r_surf
r_vars sbar screen snd_dma snd_mem snd_mix sv_main sv_move sv_phys sv_user view wad world
zone""".split()
# WINQUAKE.H is replaced by shim/winquake.h; the engine includes it by name, so it must not be copied.
REPLACED_HEADERS = {'winquake.h'}
VARIANTS = ('v111', 'v112')
SOURCE_PROGRAM_CRC = 26905


def export_source(work):
    """Copies the C files and headers into `work/source` and applies the reference patches."""
    source = work / 'source'
    source.mkdir()
    for file in SOURCE.iterdir():
        name = file.name.lower()
        if file.suffix.lower() in ('.c', '.h') and name not in REPLACED_HEADERS:
            (source / name).write_bytes(file.read_bytes().replace(b'\r\n', b'\n'))
    for patch in sorted((HERE / 'patches').glob('*.patch')):
        subprocess.run(['patch', '-s', '-p1', '-i', patch], cwd=source, check=True)
    return source


def install_program_header(source, variant, program):
    """Leaves the right `progdefs.h` in `source` and returns the variant's compiler flags."""
    computed, claimed = progdefs.source_header_crc(source / 'progdefs.h')
    if (computed, claimed) != (SOURCE_PROGRAM_CRC, SOURCE_PROGRAM_CRC):
        raise SystemExit(f'progdefs.h hashes to {computed} and claims {claimed}; expected {SOURCE_PROGRAM_CRC}')
    if variant == 'v112':
        return []
    if program is None:
        raise SystemExit('The v111 variant needs --program: the original game\'s progs.dat')
    (source / 'progdefs.h').write_text(progdefs.regenerate(program), encoding='latin-1')
    return ['-DREF_PROGRAM_V111']


def build(destination, variant, program=None, extra_flags=()):
    """Builds `hexen2-reference-<variant>` into `destination` and returns its path."""
    destination.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=destination) as work:
        work = Path(work)
        source = export_source(work)
        flags = [*FLAGS, *install_program_header(source, variant, program), *extra_flags]
        compiler = subprocess.check_output(['xcrun', '--find', 'clang'], text=True).strip()
        files = [source / (name + '.c') for name in ENGINE_SOURCES]
        files += sorted((HERE / 'platform').glob('*.c')) + sorted(HERE.glob('*.c'))

        def compile_file(file):
            target = work / (file.stem + '.o')
            result = subprocess.run([compiler, *flags, '-include', HERE / 'reference.h', '-I', HERE / 'shim',
                                     '-I', source, '-c', file, '-o', target], capture_output=True, text=True)
            if result.returncode:
                raise SystemExit(f'{file.name}:\n{result.stderr}')
            sys.stderr.write(result.stderr)
            return target

        with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
            objects = list(pool.map(compile_file, files))
        binary = work / f'hexen2-reference-{variant}'
        link_flags = [flag for flag in flags if flag not in ('-x', 'c')]
        subprocess.run([compiler, *link_flags, *objects, '-o', binary], check=True)
        binary.replace(destination / binary.name)
    return destination / binary.name


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('variant', choices=VARIANTS)
    parser.add_argument('--program', type=Path, help='progs.dat to regenerate the v111 header from')
    parser.add_argument('--destination', type=Path, default=HERE / 'build')
    arguments = parser.parse_args()
    print(build(arguments.destination.resolve(), arguments.variant, arguments.program))
