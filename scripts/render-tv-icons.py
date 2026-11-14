#!/usr/bin/env python3
"""Render tvOS layered icons from the project's SVG artwork (requires rsvg-convert).

Run from any directory: python3 scripts/render-tv-icons.py
The foreground retains transparency; only the background layer is opaque.
"""
import copy
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parent.parent
DESTINATION = ROOT / "tvOS/Assets.xcassets/AppIcon.brandassets"
SVG = "http://www.w3.org/2000/svg"
ET.register_namespace("", SVG)
INFO = {"author": "xcode", "version": 1}


def metadata(path, **values):
    path.mkdir(parents=True, exist_ok=True)
    (path / "Contents.json").write_text(json.dumps({**values, "info": INFO}, indent=2) + "\n")


def render(path, width, height, layer):
    source = ET.parse(ROOT / "docs/design/logo/jellybeat-icon.svg").getroot()
    canvas = 1024 * width / height
    picture = ET.Element(f"{{{SVG}}}svg", {"viewBox": f"0 0 {canvas} 1024", "width": str(width), "height": str(height)})
    if layer != "front":
        picture.append(copy.deepcopy(source[0]))
        ET.SubElement(picture, f"{{{SVG}}}rect", {"width": str(canvas), "height": "1024", "fill": "url(#bg)"})
    if layer != "back":
        group = ET.SubElement(picture, f"{{{SVG}}}g", {"transform": f"translate({(canvas - 1024) / 2} 0)"})
        group.append(copy.deepcopy(source[2]))
    with tempfile.NamedTemporaryFile(suffix=".svg") as intermediate:
        ET.ElementTree(picture).write(intermediate.name, encoding="utf-8", xml_declaration=True)
        subprocess.run(["rsvg-convert", "-o", str(path), intermediate.name], check=True)


def main():
    if not shutil.which("rsvg-convert"):
        raise SystemExit("Install the optional SVG rendering tool librsvg (rsvg-convert) before regenerating these assets.")
    assets = []
    for name, width, height, scales in [("App Icon", 400, 240, [1, 2]), ("App Store Icon", 1280, 768, [1])]:
        stack = DESTINATION / f"{name}.imagestack"
        assets.append({"idiom": "tv", "size": f"{width}x{height}", "filename": stack.name, "role": "primary-app-icon"})
        metadata(stack, layers=[{"filename": "Foreground.imagestacklayer"}, {"filename": "Background.imagestacklayer"}])
        for title, layer in [("Foreground", "front"), ("Background", "back")]:
            directory = stack / f"{title}.imagestacklayer"
            metadata(directory)
            images = directory / "Content.imageset"
            records = []
            images.mkdir(parents=True, exist_ok=True)
            for scale in scales:
                filename = f"{layer}{'@2x' if scale == 2 else ''}.png"
                render(images / filename, width * scale, height * scale, layer)
                records.append({"idiom": "tv", "scale": f"{scale}x", "filename": filename})
            metadata(images, images=records)
    # Static branding required by the brand asset. This does not add the optional dynamic Top Shelf extension.
    for name, width, role in [("Top Shelf", 1920, "top-shelf-image"), ("Top Shelf Wide", 2320, "top-shelf-image-wide")]:
        images = DESTINATION / f"{name}.imageset"
        images.mkdir(parents=True, exist_ok=True)
        records = []
        for scale in [1, 2]:
            filename = f"shelf{'@2x' if scale == 2 else ''}.png"
            render(images / filename, width * scale, 720 * scale, "composite")
            records.append({"idiom": "tv", "scale": f"{scale}x", "filename": filename})
        metadata(images, images=records)
        assets.append({"idiom": "tv", "size": f"{width}x720", "filename": images.name, "role": role})
    metadata(DESTINATION, assets=assets)


if __name__ == "__main__":
    main()
