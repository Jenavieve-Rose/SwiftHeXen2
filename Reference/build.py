#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Builds the scalar C reference for arm64 from Raven's source in hexen2/H2MP/code.

The source is copied (never built in place) with lower-case file names and Unix line endings,
patched for arm64 and the capture hooks, and compiled with -ffp-contract=off so fused
multiply-add cannot hide floating-point differences (design doc R1). The Windows drivers and the
MASM assembly are left out: platform/ supplies null drivers, and `id386` is off, so the engine's
own C paths stand in for the assembly. The routines HeXen II has only in assembly are compiled from our
scalar translation in translated/ (design doc D-10).

Two variants are built from the one source (design doc 3.2):

    v112  the engine as released, for the mission pack's program (CRC 26905)
    v111  the same engine compiled against the system-variable header regenerated from the original
          game's program (CRC 38488), which is the only thing the two programs disagree on

`relatives=True` builds a third program, `hexen2-reference-<variant>-relatives`, for verify_translations.py:
the same objects plus d_polyse.c's and d_part.c's C forms of the routines translated/ replaces, compiled a
second time with -DREF_C_RELATIVES and every symbol those files define renamed `Cref_<name>`, and the checks
in relatives/, whose own main() replaces capture.c's. The two ordinary programs are built as before.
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
RELATIVES = HERE / 'relatives'
# The files whose C forms of translated routines compile only with -DREF_C_RELATIVES (patches/60, patches/70).
RELATIVE_SOURCES = ('d_polyse', 'd_part')
RENAMED_PREFIX = 'Cref_'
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


def defined_symbols(object_file):
    """The external symbols `object_file` defines (code, data and common), without the leading underscore."""
    listing = subprocess.check_output(['xcrun', 'nm', '-g', object_file], text=True)
    fields = (line.split() for line in listing.splitlines())
    return sorted(field[-1][1:] for field in fields if len(field) == 3 and field[1] != 'U')


def build(destination, variant, program=None, extra_flags=(), relatives=False):
    """Builds `hexen2-reference-<variant>` (or its `-relatives` program) into `destination` and returns its path."""
    destination.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=destination) as work:
        work = Path(work)
        source = export_source(work)
        flags = [*FLAGS, *install_program_header(source, variant, program), *extra_flags]
        flags += ['-I', HERE / 'translated']
        compiler = subprocess.check_output(['xcrun', '--find', 'clang'], text=True).strip()
        files = [source / (name + '.c') for name in ENGINE_SOURCES]
        files += sorted((HERE / 'platform').glob('*.c')) + sorted((HERE / 'translated').glob('*.c'))
        files += sorted(HERE.glob('*.c'))

        def compile_file(file, more_flags=(), name=None):
            target = work / ((name or file.stem) + '.o')
            result = subprocess.run([compiler, *flags, *more_flags, '-include', HERE / 'reference.h', '-I',
                                     HERE / 'shim', '-I', source, '-c', file, '-o', target],
                                    capture_output=True, text=True)
            if result.returncode:
                raise SystemExit(f'{file.name}:\n{result.stderr}')
            sys.stderr.write(result.stderr)
            return target

        def compile_any(file):
            if relatives and file.name == 'capture.c':
                return compile_file(file, ('-Dmain=Ref_CaptureMain',))
            return compile_file(file)

        with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
            objects = list(pool.map(compile_any, files))
            if relatives:
                objects += list(pool.map(lambda name: compile_relative(compile_file, work, source / (name + '.c')),
                                         RELATIVE_SOURCES))
                objects += list(pool.map(lambda file: compile_file(file, ('-I', RELATIVES)),
                                         sorted(RELATIVES.glob('*.c'))))
        suffix = '-relatives' if relatives else ''
        binary = work / f'hexen2-reference-{variant}{suffix}'
        link_flags = [flag for flag in flags if flag not in ('-x', 'c')]
        subprocess.run([compiler, *link_flags, *objects, '-o', binary], check=True)
        binary.replace(destination / binary.name)
    return destination / binary.name


def compile_relative(compile_file, work, file):
    """Compiles `file` with -DREF_C_RELATIVES twice: once to list what it defines, then with each name renamed."""
    probe = compile_file(file, ('-DREF_C_RELATIVES',), f'{file.stem}.probe')
    renames = work / f'{file.stem}.renames.h'
    renames.write_text(''.join(f'#define {name} {RENAMED_PREFIX}{name}\n' for name in defined_symbols(probe)))
    return compile_file(file, ('-DREF_C_RELATIVES', '-include', renames), f'{file.stem}.relative')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('variant', choices=VARIANTS)
    parser.add_argument('--program', type=Path, help='progs.dat to regenerate the v111 header from')
    parser.add_argument('--destination', type=Path, default=HERE / 'build')
    parser.add_argument('--relatives', action='store_true', help='build the translation comparison program')
    arguments = parser.parse_args()
    print(build(arguments.destination.resolve(), arguments.variant, arguments.program, relatives=arguments.relatives))
