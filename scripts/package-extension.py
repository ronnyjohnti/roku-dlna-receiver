#!/usr/bin/env python3
"""Generate extension icons and build Chrome/Firefox WebExtension zip packages."""

import importlib.util
import json
from pathlib import Path
import zipfile

ROOT = Path(__file__).resolve().parent.parent
EXT_DIR = ROOT / "extension"
ICONS_DIR = EXT_DIR / "icons"
DIST_DIR = ROOT / "dist"


def load_artwork_fn():
    spec = importlib.util.spec_from_file_location("pkg_roku", ROOT / "scripts" / "package-roku.py")
    module = importlib.util.module_from_spec(spec)
    assert spec and spec.loader
    spec.loader.exec_module(module)
    return module.make_artwork_png


def ensure_icons() -> None:
    make_artwork_png = load_artwork_fn()
    ICONS_DIR.mkdir(parents=True, exist_ok=True)
    for size in (16, 48, 128):
        path = ICONS_DIR / f"icon{size}.png"
        path.write_bytes(make_artwork_png(size, size, False))
        print(f"Generated {path.name} ({size}x{size})")


def build_zip(out_name: str, firefox: bool) -> None:
    DIST_DIR.mkdir(parents=True, exist_ok=True)
    out_zip = DIST_DIR / out_name
    manifest = json.loads((EXT_DIR / "manifest.json").read_text(encoding="utf-8"))
    if firefox:
        manifest["background"] = {"scripts": ["background.js"]}
        manifest["browser_specific_settings"] = {
            "gecko": {
                "id": "roku-dlna-cast@local.example",
                "strict_min_version": "109.0",
            }
        }
    with zipfile.ZipFile(out_zip, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for file_path in sorted(EXT_DIR.rglob("*")):
            if not file_path.is_file():
                continue
            arcname = file_path.relative_to(EXT_DIR).as_posix()
            if arcname == "manifest.json":
                zf.writestr(arcname, json.dumps(manifest, indent=2) + "\n")
            else:
                zf.write(file_path, arcname=arcname)
    print(f"Packaged {out_zip} ({out_zip.stat().st_size} bytes)")


def main() -> None:
    ensure_icons()
    build_zip("roku-dlna-extension-chrome.zip", firefox=False)
    build_zip("roku-dlna-extension-firefox.zip", firefox=True)


if __name__ == "__main__":
    main()
