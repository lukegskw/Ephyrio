#!/usr/bin/env python3
"""Bundle the pinned dependencies' original licenses, notices and source locations."""
import argparse
import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "Shared/Resources/ThirdPartyNotices.txt"


def checkout_path(package: Path, name: str) -> Path:
    dir_name = {"get": "Get", "sparkle": "Sparkle"}.get(name, name)
    local = package / ".build/checkouts" / dir_name
    if local.exists():
        return local
    derived = sorted(
        (Path.home() / "Library/Developer/Xcode/DerivedData").glob(f"Ephyrio-*/SourcePackages/checkouts/{dir_name}"),
        key=lambda p: p.stat().st_mtime,
        reverse=True,
    )
    if derived:
        return derived[0]
    return local


def resolved_pins(package: Path) -> list[dict]:
    pins_by_id = {}
    for resolved in [
        package / "Package.resolved",
        ROOT / "Ephyrio.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved",
    ]:
        if resolved.exists():
            for pin in json.loads(resolved.read_text()).get("pins", []):
                pins_by_id[pin["identity"]] = pin
    if len(pins_by_id) <= len(json.loads((package / "Package.resolved").read_text()).get("pins", [])):
        state_files = sorted(
            (Path.home() / "Library/Developer/Xcode/DerivedData").glob("Ephyrio-*/SourcePackages/workspace-state.json"),
            key=lambda p: p.stat().st_mtime,
            reverse=True,
        )
        for state_file in state_files:
            data = json.loads(state_file.read_text())
            for dep in data.get("object", {}).get("dependencies", []):
                ref = dep.get("packageRef", {})
                checkout = dep.get("state", {}).get("checkoutState") or {}
                identity = ref.get("identity")
                if ref.get("kind") == "remoteSourceControl" and identity and checkout.get("revision") and identity not in pins_by_id:
                    pins_by_id[identity] = {
                        "identity": identity,
                        "location": ref.get("location", ""),
                        "state": {
                            "revision": checkout["revision"],
                            "version": checkout.get("version", ""),
                        },
                    }
            break
    return sorted(pins_by_id.values(), key=lambda p: p["identity"])


def generated():
    package = ROOT / "Packages/JellyCore"
    pins = resolved_pins(package)
    parts = ["Ephyrio — Third-party software\n\n"
             "The following third-party components retain their original licenses and notices.\n"
             "Source code is available at the exact revision URLs below. The Jellyfin Swift SDK\n"
             "is distributed unmodified under the Mozilla Public License 2.0, reproduced below.\n"
             "These notices do not set the license of Ephyrio itself.\n"]
    for pin in pins:
        name, state = pin["identity"], pin["state"]
        checkout = checkout_path(package, name)
        revision = subprocess.check_output(["git", "-C", str(checkout), "rev-parse", "HEAD"], text=True).strip()
        if revision != state["revision"]:
            raise SystemExit(f"Resolve the pinned {name} revision first")
        subprocess.run(["git", "-C", str(checkout), "diff", "--quiet", "HEAD"], check=True)
        source = pin["location"].removesuffix(".git") + "/tree/" + revision
        parts.append(f"\n{'=' * 72}\n{name} {state.get('version', '')}\nSource: {source}\n")
        files = sorted(set(checkout.glob("LICENSE*")) | set(checkout.glob("NOTICE*")))
        if not files:
            raise SystemExit(f"No license for {name}")
        if name == "swift-nio":
            files += [checkout / "Sources/CNIOLLHTTP/LICENSE"]
            # The BSD license is embedded in this vendored source's original header.
            header = (checkout / "Sources/CNIOSHA1/c_nio_sha1.c").read_text()
            start = header.index("/*-\n")
            end = header.index("*/", start) + 2
            parts.append("\nSwiftNIO vendored SHA-1 notice:\n" + header[start:end] + "\n")
        for path in files:
            parts.append("\n" + str(path.relative_to(checkout)) + "\n\n" + path.read_text().rstrip() + "\n")
    parts.append("\nSwiftNIO vendored cpp_magic.h (uSHET)\n"
                 "Source: https://github.com/18sg/uSHET/tree/c09e0acafd86720efe42dc15c63e0cc228244c32\n\n"
                 + (ROOT / "docs/release/licenses/uSHET-LICENSE.txt").read_text())
    return "".join(parts)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    text = generated()
    if args.check:
        if not OUTPUT.exists() or OUTPUT.read_text() != text:
            raise SystemExit("ThirdPartyNotices.txt differs from the resolved dependency licenses")
        print("Pinned dependency notices match the bundled resource.")
    else:
        OUTPUT.write_text(text)
        print("Generated ThirdPartyNotices.txt from pinned source checkouts.")
