#!/usr/bin/env python3
"""Stage and validate App Store Connect metadata and screenshots for Fastlane deliver.

Reads Ephyrio's single sources of truth (`docs/release/METADATA.draft.json` and
`build/release-materials/marketing-screenshots/`) and writes platform-scoped folders under
`build/fastlane/` in the exact layout expected by `fastlane deliver`.
"""
import argparse
import json
import shutil
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"

# Matches Fastlane's Deliver::Languages::ALL_LANGUAGES allowlist.
ALLOWED_ASC_LOCALES = {
    "ar-SA", "ca", "cs", "da", "de-DE", "el", "en-AU", "en-CA", "en-GB", "en-US",
    "es-ES", "es-MX", "fi", "fr-CA", "fr-FR", "he", "hi", "hr", "hu", "id", "it",
    "ja", "ko", "ms", "nl-NL", "no", "pl", "pt-BR", "pt-PT", "ro", "ru", "sk", "sv",
    "th", "tr", "uk", "vi", "zh-Hans", "zh-Hant",
}

PLATFORM_CONFIG = {
    "ios": {
        "json_key": "iOS",
        "screenshots": [
            ("iPhone", "iphone", (1206, 2622)),
            # Keep `ipadPro129` in the filename to make the 13-inch target unambiguous.
            ("iPad", "ipadPro129", (2064, 2752)),
            ("Watch", "watch", (416, 496)),
        ],
    },
    "macos": {
        "json_key": "macOS",
        "screenshots": [
            ("Mac", "mac", (1280, 800)),
        ],
    },
    "tvos": {
        "json_key": "tvOS",
        "screenshots": [
            ("TV", "tv", (1920, 1080)),
        ],
    },
}

MAX_NAME_LEN = 30
MAX_SUBTITLE_LEN = 30
MAX_PROMO_LEN = 170
MAX_KEYWORDS_LEN = 100
MAX_DESCRIPTION_LEN = 4000
MAX_RELEASE_NOTES_LEN = 4000

CREATIVE_PLACEMENT_GROUP = "DEFAULT_PROFILE"
CREATIVE_SPECS = {
    "dedicated": [
        ("header.png", "PRODUCT_PAGE_HEADER_ASSET", (3840, 1646)),
        ("search-results.png", "APP_STORE_SEARCH_RESULTS_ASSET", (3840, 2560)),
    ],
    "universal": [
        ("universal.png", "PRODUCT_PAGE_HEADER_ASSET", (5244, 2950)),
        ("universal.png", "APP_STORE_SEARCH_RESULTS_ASSET", (5244, 2950)),
    ],
}


def write_text_file(path: Path, value: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(value.strip() + "\n", encoding="utf-8")


def validate_length(label: str, value: str, max_chars: int, *, check_utf8_bytes: bool = False) -> None:
    if len(value) > max_chars:
        raise ValueError(f"{label} exceeds {max_chars} chars ({len(value)}): {value!r}")
    if check_utf8_bytes:
        byte_len = len(value.encode("utf-8"))
        if byte_len > max_chars:
            raise ValueError(f"{label} exceeds {max_chars} UTF-8 bytes ({byte_len}): {value!r}")


def resolve_release_notes(values: dict, platform: str, platform_key: str) -> str | None:
    raw = values.get("release_notes")
    if raw is None:
        return None
    if isinstance(raw, str):
        text = raw.strip()
        return text if text else None
    if isinstance(raw, dict):
        candidate = raw.get(platform_key)
        if candidate is None:
            candidate = raw.get(platform)
        if candidate is None:
            return None
        if not isinstance(candidate, str):
            raise ValueError(f"release_notes for {platform_key} must be a string")
        text = candidate.strip()
        return text if text else None
    raise ValueError("release_notes must be a string or a platform-keyed object")


def validate_png(path: Path, expected_size: tuple[int, int]) -> None:
    data = path.read_bytes()
    if len(data) < 26 or data[:8] != PNG_SIGNATURE:
        raise ValueError(f"Not a valid PNG file: {path}")
    chunk_type = data[12:16]
    if chunk_type != b"IHDR":
        raise ValueError(f"PNG missing IHDR header: {path}")
    width, height, bit_depth, color_type = struct.unpack(">IIBB", data[16:26])
    if (width, height) != expected_size:
        raise ValueError(
            f"{path} has dimensions {width}x{height}; expected {expected_size[0]}x{expected_size[1]}"
        )
    if bit_depth != 8 or color_type != 2:
        raise ValueError(
            f"{path} must be 8-bit RGB without alpha (bit_depth=8, color_type=2); "
            f"got bit_depth={bit_depth}, color_type={color_type}"
        )


def reset_dir(directory: Path) -> None:
    if directory.exists():
        shutil.rmtree(directory)
    directory.mkdir(parents=True, exist_ok=True)


def stage_metadata(
    data: dict,
    output_root: Path,
    platforms: list[str],
    locales: list[str],
) -> dict[str, int]:
    default_name = data.get("current_display_name", "").strip()
    support_url = data.get("support_url", "").strip()
    privacy_url = data.get("privacy_policy_url", "").strip()
    default_marketing_url = (data.get("marketing_url") or "").strip()

    if not support_url or not privacy_url:
        raise ValueError("METADATA.draft.json must define non-empty support_url and privacy_policy_url")

    all_localizations = data["localizations"]
    counts: dict[str, int] = {}

    for platform in platforms:
        platform_key = PLATFORM_CONFIG[platform]["json_key"]
        platform_dir = output_root / "metadata" / platform
        reset_dir(platform_dir)
        staged = 0

        for locale in locales:
            if locale not in ALLOWED_ASC_LOCALES:
                raise ValueError(f"Unsupported App Store Connect locale: {locale}")
            values = all_localizations[locale]

            name = (values.get("name") or default_name).strip()
            subtitle = values["subtitle"].strip()
            promotional_text = values["promotional_text"].strip()
            keywords = values["keywords"].strip()
            common_desc = values["description_common"].strip()
            platform_desc = values["platform_details"][platform_key].strip()
            description = f"{common_desc}\n\n{platform_desc}"
            marketing_url = (values.get("marketing_url") or default_marketing_url).strip()
            release_notes = resolve_release_notes(values, platform, platform_key)

            prefix = f"{platform}/{locale}"
            validate_length(f"{prefix} name", name, MAX_NAME_LEN)
            validate_length(f"{prefix} subtitle", subtitle, MAX_SUBTITLE_LEN)
            validate_length(f"{prefix} promotional_text", promotional_text, MAX_PROMO_LEN)
            validate_length(f"{prefix} keywords", keywords, MAX_KEYWORDS_LEN, check_utf8_bytes=True)
            validate_length(f"{prefix} description", description, MAX_DESCRIPTION_LEN)

            locale_dir = platform_dir / locale
            write_text_file(locale_dir / "name.txt", name)
            write_text_file(locale_dir / "subtitle.txt", subtitle)
            write_text_file(locale_dir / "promotional_text.txt", promotional_text)
            write_text_file(locale_dir / "keywords.txt", keywords)
            write_text_file(locale_dir / "description.txt", description)
            write_text_file(locale_dir / "support_url.txt", support_url)
            write_text_file(locale_dir / "privacy_url.txt", privacy_url)

            if marketing_url:
                write_text_file(locale_dir / "marketing_url.txt", marketing_url)
            if release_notes:
                validate_length(f"{prefix} release_notes", release_notes, MAX_RELEASE_NOTES_LEN)
                write_text_file(locale_dir / "release_notes.txt", release_notes)

            staged += 1

        counts[platform] = staged

    return counts


def stage_screenshots(
    screenshots_source: Path,
    output_root: Path,
    platforms: list[str],
    locales: list[str],
) -> dict[str, dict[str, int]]:
    counts: dict[str, dict[str, int]] = {}

    for platform in platforms:
        platform_dir = output_root / "screenshots" / platform
        reset_dir(platform_dir)
        family_counts: dict[str, int] = {}

        for locale in locales:
            if locale not in ALLOWED_ASC_LOCALES:
                raise ValueError(f"Unsupported App Store Connect locale: {locale}")
            locale_out = platform_dir / locale
            locale_out.mkdir(parents=True, exist_ok=True)
            for existing_png in locale_out.glob("*.png"):
                existing_png.unlink()

            for family_dir, device_token, expected_size in PLATFORM_CONFIG[platform]["screenshots"]:
                source_dir = screenshots_source / family_dir / locale
                sources = sorted(source_dir.glob("*.png")) if source_dir.is_dir() else []
                if not sources:
                    raise FileNotFoundError(
                        f"Missing {family_dir} screenshots for {locale} at {source_dir}. "
                        "Run `python3 scripts/render-marketing-screenshots.py` first."
                    )

                for index, src_path in enumerate(sources, start=1):
                    validate_png(src_path, expected_size)
                    dest_path = locale_out / f"{index:02d}_{device_token}.png"
                    shutil.copy2(src_path, dest_path)

                family_counts[family_dir] = family_counts.get(family_dir, 0) + len(sources)

        counts[platform] = family_counts

    return counts


def stage_creative_assets(
    creative_source: Path,
    output_root: Path,
    locales: list[str],
    mode: str,
) -> list[dict]:
    creative_out = output_root / "creative"
    reset_dir(creative_out)

    specs = CREATIVE_SPECS[mode]
    copied_paths: dict[str, Path] = {}

    for filename, _placement_type, expected_size in specs:
        if filename in copied_paths:
            continue
        src_path = creative_source / filename
        if not src_path.is_file():
            raise FileNotFoundError(
                f"Missing creative asset {filename} at {src_path}. "
                "Run `python3 scripts/create-store-creative.py` first."
            )
        validate_png(src_path, expected_size)
        dest_path = (creative_out / filename).resolve()
        shutil.copy2(src_path, dest_path)
        copied_paths[filename] = dest_path

    placements: list[dict] = []
    for locale in locales:
        if locale not in ALLOWED_ASC_LOCALES:
            raise ValueError(f"Unsupported App Store Connect locale: {locale}")
        for filename, placement_type, _expected_size in specs:
            placements.append(
                {
                    "locale": locale,
                    "path": str(copied_paths[filename]),
                    "placement_type": placement_type,
                    "placement_group": CREATIVE_PLACEMENT_GROUP,
                }
            )

    manifest_path = creative_out / "placements.json"
    manifest_path.write_text(json.dumps(placements, indent=2) + "\n", encoding="utf-8")
    return placements


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--metadata-source",
        type=Path,
        default=ROOT / "docs/release/METADATA.draft.json",
        help="Path to the master metadata JSON file.",
    )
    parser.add_argument(
        "--screenshots-source",
        type=Path,
        default=ROOT / "build/release-materials/marketing-screenshots",
        help="Directory containing rendered <Family>/<locale>/*.png marketing screenshots.",
    )
    parser.add_argument(
        "--creative-source",
        type=Path,
        default=ROOT / "build/release-materials/creative",
        help="Directory containing rendered header.png, search-results.png, or universal.png.",
    )
    parser.add_argument(
        "--creative-mode",
        choices=list(CREATIVE_SPECS.keys()),
        default="dedicated",
        help="Use dedicated header/search assets or the single universal image (default: dedicated).",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=ROOT / "build/fastlane",
        help="Destination root directory for staged Fastlane files.",
    )
    parser.add_argument(
        "--platforms",
        nargs="+",
        choices=list(PLATFORM_CONFIG.keys()),
        default=list(PLATFORM_CONFIG.keys()),
        help="Platforms to stage (default: ios macos tvos).",
    )
    parser.add_argument(
        "--locales",
        nargs="+",
        default=None,
        help="Subset of locales to stage (default: all locales in metadata JSON).",
    )
    parser.add_argument(
        "--skip-metadata",
        action="store_true",
        help="Do not stage metadata text files.",
    )
    parser.add_argument(
        "--skip-screenshots",
        action="store_true",
        help="Do not stage screenshot PNG files.",
    )
    parser.add_argument(
        "--skip-creative-assets",
        action="store_true",
        help="Do not stage iOS App Store Header and Search results creative assets.",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    if args.skip_metadata and args.skip_screenshots and args.skip_creative_assets:
        print("Nothing to stage: metadata, screenshots, and creative assets were all skipped.")
        return 0

    data = json.loads(args.metadata_source.read_text(encoding="utf-8"))
    available_locales = list(data["localizations"].keys())
    locales = args.locales if args.locales else available_locales

    unknown_locales = [loc for loc in locales if loc not in data["localizations"]]
    if unknown_locales:
        raise ValueError(
            f"Unknown locale(s) not present in {args.metadata_source}: {', '.join(unknown_locales)}"
        )

    output_root = args.output.resolve()
    output_root.mkdir(parents=True, exist_ok=True)

    print(f"Staging Fastlane assets into {output_root} for platforms={', '.join(args.platforms)} locales={len(locales)}")

    if not args.skip_metadata:
        meta_counts = stage_metadata(data, output_root, args.platforms, locales)
        for platform, count in meta_counts.items():
            print(f"  metadata/{platform}: {count} locale sets")

    if not args.skip_screenshots:
        shot_counts = stage_screenshots(args.screenshots_source, output_root, args.platforms, locales)
        for platform, families in shot_counts.items():
            total = sum(families.values())
            breakdown = ", ".join(f"{name}={n}" for name, n in families.items())
            print(f"  screenshots/{platform}: {total} PNGs ({breakdown})")

    if not args.skip_creative_assets and "ios" in args.platforms:
        placements = stage_creative_assets(args.creative_source, output_root, locales, args.creative_mode)
        unique_files = len({entry["path"] for entry in placements})
        print(
            f"  creative/ios: {len(placements)} placements "
            f"({unique_files} asset(s) across {len(locales)} locales, mode={args.creative_mode})"
        )

    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as error:
        print(f"ERROR: {error}", file=sys.stderr)
        raise SystemExit(1)
