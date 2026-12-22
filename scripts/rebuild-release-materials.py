#!/usr/bin/env python3
"""Rebuild the store kit from tracked sources without Xcode, a server or recapturing UI."""
import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
_default_captures = ROOT / 'docs/design/store/captures'
CAPTURES = Path(os.environ['EPHYRIO_CAPTURES_DIR']) if os.environ.get('EPHYRIO_CAPTURES_DIR') else (
    _default_captures if _default_captures.exists() else ROOT / 'build/store-captures-backup'
)


def run(args, timeout=180):
    subprocess.run([str(arg) for arg in args], check=True, timeout=timeout)


def rebuild(output, with_demo):
    for command in ['rsvg-convert', 'magick'] + (['ffmpeg', 'ffprobe'] if with_demo else []):
        if not shutil.which(command):
            raise SystemExit(f'Missing {command}; see docs/RELEASING.md')
    # Verify all inputs before writing exports. These are public fictional-fixture captures, never owner data.
    manifest = json.loads((CAPTURES / 'manifest.json').read_text())
    rows = manifest['files']
    paths = {row['path'] for row in rows}
    if len(rows) != 120 or len(paths) != 120:
        raise ValueError('Expected the complete 120-image source snapshot')
    for row in rows:
        source = (CAPTURES / row['path']).resolve()
        if not source.is_relative_to(CAPTURES.resolve()) or source.suffix != '.png':
            raise ValueError('Invalid capture source path')
        if hashlib.sha256(source.read_bytes()).hexdigest() != row['sha256']:
            raise ValueError(f'Capture source checksum mismatch: {row["path"]}')
    for row in rows:
        target = output / 'screenshots' / row['path']
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(CAPTURES / row['path'], target)
    run([sys.executable, ROOT / 'scripts/capture-store.py', '--verify', '--output', output / 'screenshots'])
    for family in ['iPhone', 'iPad', 'Mac', 'TV']:
        images = [output / 'screenshots' / row['path'] for row in rows if row['path'].startswith(family + '/')]
        run(['magick', 'montage', *images, '-thumbnail', '240x200', '-tile', '5x6', '-geometry', '+8+8',
             '-background', '#0d100e', output / 'screenshots' / f'contact-{family}.jpg'])
    run([sys.executable, ROOT / 'scripts/create-store-creative.py', '--output', output / 'creative'])
    run([sys.executable, ROOT / 'scripts/create-release-materials.py', '--output', output, '--graphics', '--package'])
    if with_demo:
        run([sys.executable, ROOT / 'scripts/create-demo-catalog.py', '--output', output / 'demo-catalog',
             '--covers', ROOT / 'docs/release/media/covers'], timeout=600)
        run([sys.executable, ROOT / 'scripts/create-demo-catalog.py', '--output', output / 'demo-catalog', '--verify'])
    print(f'Rebuilt from tracked sources: {output}', flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, default=ROOT / 'build/release-materials')
    parser.add_argument('--with-demo', action='store_true', help='Also resynthesize the twelve original recordings/demo ZIP')
    args = parser.parse_args()
    rebuild(args.output.resolve(), args.with_demo)
