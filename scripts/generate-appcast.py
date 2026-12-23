#!/usr/bin/env python3
import argparse
import email.utils
import html
import json
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
METADATA_PATH = ROOT / "docs/release/METADATA.draft.json"

APPCAST_LOCALES = [
    ("en-US", "en"),
    ("pt-BR", "pt-BR"),
    ("es-ES", "es"),
    ("de-DE", "de"),
    ("fr-FR", "fr"),
    ("it", "it"),
]


def load_release_notes() -> list[tuple[str, str]]:
    if not METADATA_PATH.exists():
        return []
    data = json.loads(METADATA_PATH.read_text(encoding="utf-8"))
    localizations = data.get("localizations", {})
    notes: list[tuple[str, str]] = []
    for meta_locale, xml_lang in APPCAST_LOCALES:
        text = localizations.get(meta_locale, {}).get("release_notes", {}).get("macOS", "").strip()
        if text:
            notes.append((xml_lang, text))
    return notes


def build_appcast(
    version: str,
    build_version: str,
    dmg_path: Path,
    signature: str,
    repo: str,
    min_system: str,
) -> str:
    dmg_name = dmg_path.name
    dmg_size = dmg_path.stat().st_size
    download_url = f"https://github.com/{repo}/releases/download/v{version}/{dmg_name}"
    release_url = f"https://github.com/{repo}/releases/tag/v{version}"
    pub_date = email.utils.format_datetime(datetime.now(timezone.utc))

    descriptions = []
    for xml_lang, text in load_release_notes():
        escaped = html.escape(text)
        descriptions.append(
            f'      <description xml:lang="{xml_lang}"><![CDATA[<p>{escaped}</p>]]></description>'
        )
    descriptions_xml = "\n".join(descriptions)

    return f"""<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>Ephyrio Updates</title>
    <link>https://github.com/{repo}/releases</link>
    <description>Most recent updates to Ephyrio for macOS.</description>
    <language>en</language>
    <item>
      <title>Ephyrio {html.escape(version)}</title>
      <link>{html.escape(release_url)}</link>
      <pubDate>{pub_date}</pubDate>
      <sparkle:version>{html.escape(build_version)}</sparkle:version>
      <sparkle:shortVersionString>{html.escape(version)}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>{html.escape(min_system)}</sparkle:minimumSystemVersion>
{descriptions_xml}
      <enclosure
        url="{html.escape(download_url)}"
        length="{dmg_size}"
        type="application/octet-stream"
        sparkle:edSignature="{html.escape(signature)}" />
    </item>
  </channel>
</rss>
"""


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--version", required=True)
    parser.add_argument("--build", required=True)
    parser.add_argument("--dmg", required=True, type=Path)
    parser.add_argument("--signature", required=True)
    parser.add_argument("--repo", default="lukegskw/Ephyrio")
    parser.add_argument("--min-system", default="15.0")
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()

    xml = build_appcast(
        version=args.version,
        build_version=args.build,
        dmg_path=args.dmg,
        signature=args.signature,
        repo=args.repo,
        min_system=args.min_system,
    )
    args.output.write_text(xml, encoding="utf-8")
    print(f"Wrote appcast to {args.output}")


if __name__ == "__main__":
    main()
