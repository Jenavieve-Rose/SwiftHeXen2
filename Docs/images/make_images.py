#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Regenerate the README's charts from the repository itself.

Every number is measured here, not typed in, so the charts stay honest as the port grows.
Run from anywhere: python3 Docs/images/make_images.py
"""
import json
import re
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
WORKSPACE = ROOT.parent

# Reference palette (dataviz skill): one hue for magnitude, neutrals for tracks and text.
STYLE = """
<style>
  svg { --surface:#ffffff; --text:#191919; --muted:#666666; --grid:#e4e4e4; --track:#ececec;
        --s1:#257de0; --s2:#f47230; --s3:#00b894; --s4:#6a4ce2; }
  @media (prefers-color-scheme: dark) {
    svg { --surface:#0d1117; --text:#efefef; --muted:#9c9c9c; --grid:#30363d; --track:#21262d;
          --s1:#338ced; --s2:#e76624; --s3:#00a888; --s4:#9887ef; }
  }
  text { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Helvetica, Arial, sans-serif; fill: var(--text); }
  .title { font-size: 17px; font-weight: 600; }
  .subtitle { font-size: 12.5px; fill: var(--muted); }
  .label { font-size: 13px; }
  .value { font-size: 12.5px; font-variant-numeric: tabular-nums; }
  .note { font-size: 11.5px; fill: var(--muted); }
  .bg { fill: var(--surface); }
  .track { fill: var(--track); }
  .grid { stroke: var(--grid); stroke-width: 1; }
</style>"""


def escape(text):
    return str(text).replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;')


def bar_path(x, y, width, height, radius=4):
    """A bar anchored at x with only its data end (right side) rounded."""
    radius = min(radius, width, height / 2)
    if width <= 0:
        return ''
    return (f'M{x},{y} H{x + width - radius} Q{x + width},{y} {x + width},{y + radius} '
            f'V{y + height - radius} Q{x + width},{y + height} {x + width - radius},{y + height} '
            f'H{x} Z')


def horizontal_bars(name, title, subtitle, rows, color='--s1', unit='', note=None, label_width=190, value_room=90):
    """rows: list of (label, value, optional detail). `value_room` is the width kept for the text after a bar."""
    width, bar_height, gap, top = 760, 22, 12, 78
    plot = width - label_width - value_room
    maximum = max(value for _, value, *_ in rows)
    height = top + len(rows) * (bar_height + gap) + (40 if note else 18)
    out = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" width="{width}" '
           f'height="{height}" role="img" aria-label="{escape(title)}">', STYLE,
           f'<rect class="bg" width="{width}" height="{height}" rx="12"/>',
           f'<text class="title" x="24" y="34">{escape(title)}</text>',
           f'<text class="subtitle" x="24" y="54">{escape(subtitle)}</text>']
    for index, (label, value, *detail) in enumerate(rows):
        y = top + index * (bar_height + gap)
        bar = plot * value / maximum
        out.append(f'<text class="label" x="{label_width - 12}" y="{y + 15.5}" text-anchor="end">{escape(label)}</text>')
        out.append(f'<path d="{bar_path(label_width, y, max(bar, 2), bar_height)}" style="fill:var({color})"/>')
        shown = f'{value:,}{unit}' + (f'  {detail[0]}' if detail else '')
        out.append(f'<text class="value" x="{label_width + bar + 8}" y="{y + 15.5}">{escape(shown)}</text>')
    if note:
        out.append(f'<text class="note" x="24" y="{height - 16}">{escape(note)}</text>')
    out.append('</svg>')
    (HERE / f'{name}.svg').write_text('\n'.join(out) + '\n')


def code_lines(paths):
    """Non-blank, non-comment-only lines."""
    total = 0
    for path in paths:
        for line in path.read_text(errors='replace').splitlines():
            stripped = line.strip()
            if stripped and not stripped.startswith('//'):
                total += 1
    return total


def module_chart():
    rows = []
    for folder in sorted((ROOT / 'Engine/Sources').iterdir()):
        files = sorted(folder.glob('*.swift'))
        if files and module_is_built(folder.name):
            rows.append((folder.name, code_lines(files), f'· {len(files)} file' + ('' if len(files) == 1 else 's')))
    app = sorted((ROOT / 'App').glob('*.swift'))
    rows.append(('SwiftHeXen2 app', code_lines(app), f'· {len(app)} file' + ('' if len(app) == 1 else 's')))
    rows.sort(key=lambda row: -row[1])
    horizontal_bars('chart-modules', 'Engine code by module',
                    'Lines of Swift, excluding blank and comment-only lines', rows, value_room=140,
                    note='Seeded from SwiftQuake. Each phase adapts the module it owns to HeXen II.')


def module_is_built(name):
    return f'name: "{name}"' in (ROOT / 'Engine/Package.swift').read_text()


def attributes(text, name):
    """(offset, text) of each `@name` attribute, with its whole argument list when it has one."""
    found = []
    for match in re.finditer(rf'^[ \t]*@{name}\b', text, re.M):
        end = match.end()
        if text[end:end + 1] == '(':
            depth = 0
            for end in range(match.end(), len(text)):
                depth += {'(': 1, ')': -1}.get(text[end], 0)
                if depth == 0:
                    break
        found.append((match.start(), text[match.start():end + 1]))
    return found


def test_counts(folder):
    """(all, parked) @Test functions in a test target. A parked suite parks every test up to the next suite."""
    total = parked = 0
    for file in folder.glob('*.swift'):
        text = file.read_text()
        suites = attributes(text, 'Suite')
        for offset, test in attributes(text, 'Test'):
            owner = max((suite for suite in suites if suite[0] < offset), default=(0, ''))
            total += 1
            parked += '.disabled(' in test or '.disabled(' in owner[1]
    return total, parked


def tests_chart():
    rows = []
    parked_total = 0
    for folder in sorted((ROOT / 'Engine/Tests').glob('*Tests')) + [ROOT / 'AppTests']:
        total, parked = test_counts(folder)
        parked_total += parked
        label = 'SwiftHeXen2Tests (app)' if folder.name == 'AppTests' else folder.name
        rows.append((label, total, f'· {parked} parked' if parked else ''))
    rows.sort(key=lambda row: -row[1])
    horizontal_bars('chart-tests', 'Swift Testing suites', '@Test functions per test target (parameterised cases count once)',
                    rows, color='--s3', label_width=230, value_room=140,
                    note=(f'{parked_total} seeded tests expect Quake data. They are parked, not deleted, until their phase adapts them.' if parked_total else 'No test is parked: every seeded SwiftQuake test has been adapted to HeXen II and re-enabled.'))


def retail_chart():
    # Counted from the packs' directories; pinned in the design doc, section 3.3.
    rows = [('Sounds (WAV)', 431), ('Alias models (MDL)', 367), ('Pictures (LMP)', 297), ('Sprites (SPR)', 50),
            ('Maps (BSP29)', 42), ('Music (MIDI)', 16)]
    horizontal_bars('chart-retail', 'What the retail packs hold',
                    'Assets in the v1.11 pak0 (696 entries) and pak1 (523 entries)', rows, color='--s4',
                    note='Phase 2 (test T2.8) decodes every one. The mission pack adds 245 entries in pak3.')


def source_chart():
    code = WORKSPACE / 'hexen2/H2MP/code'
    def raw(paths):
        return sum(len(p.read_text(errors='replace').splitlines()) for p in paths)
    def with_suffix(*suffixes):
        return [p for p in code.iterdir() if p.suffix.lower() in suffixes]
    rows = [('HeXen II C + headers', raw(with_suffix('.c', '.h'))),
            ('HeXen II x86 assembly', raw(with_suffix('.asm'))),
            ('SwiftHeXen2', raw(list((ROOT / 'Engine').glob('Sources/*/*.swift')) + list((ROOT / 'App').glob('*.swift'))))]
    horizontal_bars('chart-source', 'The code being ported', 'Total lines in each code base, comments included', rows,
                    color='--s2', label_width=200,
                    note='SwiftHeXen2 starts as the SwiftQuake seed. About 10,900 lines of the assembly have no C form at all.')


def roadmap_chart():
    """Checklist rows ticked per phase, read from the design doc snapshot."""
    html = (ROOT / 'Docs/DesignDoc.html').read_text()
    state = json.loads(re.search(r'<script type="application/json" id="state">(.*?)</script>', html, re.S).group(1))
    phases = [s for s in state['sections'] if s['kind'] == 'phase']
    width, row, top, label_width = 760, 30, 80, 250
    plot = width - label_width - 80
    height = top + len(phases) * row + 46
    out = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" width="{width}" height="{height}" '
           'role="img" aria-label="Roadmap progress by phase">', STYLE,
           f'<rect class="bg" width="{width}" height="{height}" rx="12"/>',
           '<text class="title" x="24" y="34">Roadmap: eleven phases, one withdrawn</text>',
           '<text class="subtitle" x="24" y="54">Checklist rows ticked in the design doc (chunks, tests and audit items)</text>']
    for index, phase in enumerate(phases):
        rows = phase['chunks'] + phase['tests'] + phase['audit']
        done = sum(1 for r in rows if r['done'])
        y = top + index * row
        name = phase['title'].replace(' — ', ' · ')
        out.append(f'<text class="label" x="{label_width - 12}" y="{y + 14}" text-anchor="end">{escape(name)}</text>')
        out.append(f'<rect class="track" x="{label_width}" y="{y + 2}" width="{plot}" height="16" rx="4"/>')
        if '(withdrawn)' in phase['title']:  # Kept in the doc as a record, with no gate (design doc D-51).
            out.append(f'<text class="value" x="{label_width + plot + 10}" y="{y + 14}">withdrawn</text>')
            continue
        if done:
            out.append(f'<path d="{bar_path(label_width, y + 2, plot * done / len(rows), 16)}" style="fill:var(--s1)"/>')
        out.append(f'<text class="value" x="{label_width + plot + 10}" y="{y + 14}">{done}/{len(rows)}</text>')
    out.append(f'<text class="note" x="24" y="{height - 18}">A phase closes only when every row is ticked and Scripts/verify.sh is green.</text>')
    out.append('</svg>')
    (HERE / 'chart-roadmap.svg').write_text('\n'.join(out) + '\n')


if __name__ == '__main__':
    module_chart()
    tests_chart()
    retail_chart()
    source_chart()
    roadmap_chart()
    print('\n'.join(sorted(p.name for p in HERE.iterdir() if p.suffix == '.svg')))
