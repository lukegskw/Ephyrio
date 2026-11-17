#!/usr/bin/env python3
"""Render versioned Ephyrio artwork for Apple's header/search placements."""
import argparse
import hashlib
import html
import json
import re
import shutil
import struct
import subprocess
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'docs/design/store/creative'
SPECS = {
    'header': ((3840, 1646), (1097, 493, 1646, 661)),
    'search-results': ((3840, 2560), (836, 765, 2168, 1030)),
    'universal': ((5244, 2950), (1921, 660, 1402, 962)),
}


def run(args):
    return subprocess.run(args, check=True, capture_output=True, timeout=90)


def check_png(path, size):
    data = path.read_bytes()
    if data[:8] != b'\x89PNG\r\n\x1a\n':
        raise ValueError(f'Not PNG: {path}')
    width, height, depth, color = struct.unpack('>IIBB', data[16:26])
    if (width, height) != size or depth != 8 or color != 2:
        raise ValueError(f'Incorrect dimensions or opaque RGB format: {path}')
    return hashlib.sha256(data).hexdigest()


def layout(name):
    source = SOURCE / f'{name}.svg'
    tree = ET.fromstring(source.read_text())
    entry = tree.find('{http://www.w3.org/2000/svg}metadata')
    data = json.loads(entry.text)
    size, safe = SPECS[name]
    if tuple(data['size']) != size or tuple(data['safe_area']) != safe:
        raise ValueError(f'Layout does not match Apple specifications: {name}')
    if (int(tree.attrib['width']), int(tree.attrib['height'])) != size:
        raise ValueError(f'Incorrect source canvas: {name}')
    x, y, width, height = data['essential_bounds']
    sx, sy, sw, sh = safe
    if not (width > 0 and height > 0 and sx <= x and sy <= y
            and x + width <= sx + sw and y + height <= sy + sh):
        raise ValueError(f'Essential artwork escapes the safe area: {name}')
    if tree.findall('.//{http://www.w3.org/2000/svg}text'):
        raise ValueError(f'Use outlined brand text, not a machine-local font: {name}')
    return source, data


def rendered_bounds(source, safe):
    # Check rendered pixels as well as the documented rectangle; a stale layout annotation must not hide clipping.
    tree = ET.fromstring(source.read_text())
    for child in list(tree):
        if child.tag != '{http://www.w3.org/2000/svg}defs' and child.attrib.get('id') != 'essential-artwork':
            tree.remove(child)
    with tempfile.TemporaryDirectory(prefix='ephyrio-safe-area-') as folder:
        svg, png = Path(folder) / 'essential.svg', Path(folder) / 'essential.png'
        svg.write_text(ET.tostring(tree, encoding='unicode'))
        run(['rsvg-convert', '-o', str(png), str(svg)])
        geometry = run(['magick', str(png), '-format', '%@', 'info:']).stdout.decode().strip()
    match = re.fullmatch(r'(\d+)x(\d+)\+(-?\d+)\+(-?\d+)', geometry)
    if not match:
        raise ValueError(f'Cannot measure essential artwork: {source.name}: {geometry}')
    width, height, x, y = map(int, match.groups())
    sx, sy, sw, sh = safe
    if not (width > 0 and height > 0 and sx <= x and sy <= y
            and x + width <= sx + sw and y + height <= sy + sh):
        raise ValueError(f'Rendered essential artwork escapes the safe area: {source.name}: {geometry}')
    return [x, y, width, height]


def verify(output):
    manifest = json.loads((output / 'manifest.json').read_text())
    if {row['placement'] for row in manifest['files']} != set(SPECS):
        raise ValueError('Incomplete creative asset set')
    for row in manifest['files']:
        source, data = layout(row['placement'])
        if hashlib.sha256(source.read_bytes()).hexdigest() != row['source_sha256']:
            raise ValueError(f'Creative source changed: {source.name}')
        if check_png(output / row['path'], tuple(data['size'])) != row['sha256']:
            raise ValueError(f'Creative export changed: {row["path"]}')
        if rendered_bounds(source, data['safe_area']) != row['rendered_essential_bounds']:
            raise ValueError(f'Essential artwork bounds changed: {source.name}')
    print('Validated 3 opaque RGB creative assets and their source/safe-area checks.', flush=True)


def build(output):
    for command in ['rsvg-convert', 'magick']:
        if not shutil.which(command):
            raise SystemExit(f'Missing {command}; see docs/release/REGENERATING.md')
    output.mkdir(parents=True, exist_ok=True)
    review = output / 'review'
    review.mkdir(exist_ok=True)
    records, cards = [], []
    for name, (size, safe) in SPECS.items():
        source, data = layout(name)
        measured = rendered_bounds(source, safe)
        svg, png = output / source.name, output / f'{name}.png'
        shutil.copyfile(source, svg)
        run(['rsvg-convert', '-o', str(png), str(svg)])
        run(['magick', str(png), '-colorspace', 'sRGB', '-alpha', 'off', '-depth', '8',
             '-define', 'png:color-type=2', str(png)])
        digest = check_png(png, size)
        sx, sy, sw, sh = safe
        run(['magick', str(png), '-crop', f'{sw}x{sh}+{sx}+{sy}', '+repage',
             '-resize', '1000x', str(review / f'{name}-safe-area.png')])
        records.append({'placement': name, 'path': png.name, 'size': list(size),
                        'safe_area': list(safe), 'essential_bounds': data['essential_bounds'],
                        'rendered_essential_bounds': measured,
                        'sha256': digest, 'source_sha256': hashlib.sha256(source.read_bytes()).hexdigest()})
        cards.append(f'<article><h2>{html.escape(name)}</h2><a href="{png.name}">'
                     f'<img src="{png.name}"></a><p>{size[0]} × {size[1]} · '
                     f'<a href="{png.name}">Upload PNG</a> · <a href="{svg.name}">Editable SVG</a></p>'
                     f'<p>Apple safe-area crop (review only)</p><img src="review/{name}-safe-area.png"></article>')
    (output / 'manifest.json').write_text(json.dumps({
        'specifications': 'https://developer.apple.com/help/app-store-connect/reference/app-information/creative-assets-specifications/',
        'locale': 'Language-independent: Ephyrio brand name only. Reuse across all six localizations.',
        'files': records,
    }, indent=2) + '\n')
    (output / 'index.html').write_text(
        '<!doctype html><meta charset="utf-8"><title>Ephyrio — App Store creative assets</title>'
        '<style>body{font:16px system-ui;background:#0d100e;color:#f3f5f3;margin:32px;max-width:1400px}'
        'a{color:#9edbbe}article{margin:36px 0;padding:24px;background:#18201c;border-radius:20px}'
        'img{display:block;max-width:100%;max-height:560px;margin:16px 0;object-fit:contain}</style>'
        '<h1>Ephyrio — header and search artwork</h1><p>Upload header.png to Header and search-results.png '
        'to Search results, or use universal.png in both placements. The same artwork serves every locale. '
        'Review the actual device/orientation previews in App Store Connect before submission. '
        'Files under review/ are crop checks, not upload assets.</p>' + ''.join(cards))
    verify(output)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, default=ROOT / 'build/release-materials/creative')
    parser.add_argument('--verify', action='store_true')
    args = parser.parse_args()
    verify(args.output) if args.verify else build(args.output)
