#!/usr/bin/env python3
"""Generate crisp PNG assets and package roku-app/ into dist/roku-dlna-receiver.zip."""

import argparse
import math
from pathlib import Path
import struct
import zipfile
import zlib

ROOT = Path(__file__).resolve().parent.parent
APP_DIR = ROOT / "roku-app"
IMAGES_DIR = APP_DIR / "images"
OUT_ZIP = ROOT / "dist" / "roku-dlna-receiver.zip"


def _blend(dst: tuple[float, float, float], src: tuple[int, int, int], alpha: float) -> tuple[float, float, float]:
    return (
        dst[0] * (1.0 - alpha) + src[0] * alpha,
        dst[1] * (1.0 - alpha) + src[1] * alpha,
        dst[2] * (1.0 - alpha) + src[2] * alpha,
    )


def _rounded_rect_sdf(px: float, py: float, cx: float, cy: float, hw: float, hh: float, r: float) -> float:
    dx = abs(px - cx) - hw + r
    dy = abs(py - cy) - hh + r
    return math.hypot(max(dx, 0.0), max(dy, 0.0)) + min(max(dx, dy), 0.0) - r


def make_artwork_png(width: int, height: int, is_splash: bool) -> bytes:
    """Draw a dark navy gradient background with a stylized TV frame and DLNA/cast wave icon."""
    raw = bytearray()
    cx, cy = width * 0.5, height * 0.5
    unit = min(width, height)

    # Outer TV frame dimensions
    frame_hw = unit * (0.28 if is_splash else 0.36)
    frame_hh = unit * (0.19 if is_splash else 0.27)
    frame_r = unit * 0.035
    stroke = max(2.0, unit * 0.018)

    # Cast wave origin at bottom-left corner inside the frame
    ox = cx - frame_hw * 0.62
    oy = cy + frame_hh * 0.48
    r1 = unit * (0.04 if is_splash else 0.055)
    r2 = unit * (0.105 if is_splash else 0.145)
    r3 = unit * (0.175 if is_splash else 0.24)
    wave_w = max(2.0, unit * 0.019)

    for y in range(height):
        raw.append(0)
        fy = y / max(1, height - 1)
        for x in range(width):
            fx = x / max(1, width - 1)
            # Smooth dark slate-blue diagonal gradient
            bg_r = 11.0 + 10.0 * fx + 6.0 * (1.0 - fy)
            bg_g = 17.0 + 14.0 * fx + 8.0 * (1.0 - fy)
            bg_b = 32.0 + 26.0 * (1.0 - fy)
            col = (bg_r, bg_g, bg_b)

            # Soft radial glow behind icon
            gdist = math.hypot(x - cx, y - cy) / (unit * 0.65)
            if gdist < 1.0:
                glow = (1.0 - gdist) ** 2 * 0.28
                col = _blend(col, (56, 189, 248), glow)

            # Rounded TV frame border + subtle fill
            d_frame = _rounded_rect_sdf(x, y, cx, cy, frame_hw, frame_hh, frame_r)
            if d_frame < 0.0:
                col = _blend(col, (15, 23, 42), 0.72)
            edge_alpha = max(0.0, min(1.0, 1.0 - (abs(d_frame) - stroke * 0.5)))
            if edge_alpha > 0.0:
                t = (fx * 0.6 + (1.0 - fy) * 0.4)
                fc = (
                    int(16 + 40 * t),
                    int(185 + 4 * (1.0 - t)),
                    int(129 + 119 * t),
                )
                col = _blend(col, fc, edge_alpha)

            # Cast/DLNA quarter-circle waves in bottom-left quadrant of the frame
            dx = x - ox
            dy = oy - y
            if dx >= -wave_w and dy >= -wave_w:
                dist = math.hypot(max(0.0, dx), max(0.0, dy))
                dot_a = max(0.0, min(1.0, r1 - dist + 0.8)) if (dx >= 0.0 and dy >= 0.0) else 0.0
                if dot_a > 0.0:
                    col = _blend(col, (16, 185, 129), dot_a)
                if dx >= 0.0 and dy >= 0.0:
                    a2 = max(0.0, min(1.0, 1.0 - (abs(dist - r2) - wave_w * 0.5)))
                    a3 = max(0.0, min(1.0, 1.0 - (abs(dist - r3) - wave_w * 0.5)))
                    if a2 > 0.0:
                        col = _blend(col, (52, 211, 153), a2)
                    if a3 > 0.0:
                        col = _blend(col, (56, 189, 248), a3)

            # Play triangle on right side of the frame
            tx = cx + frame_hw * 0.48
            ty = cy
            tri_h = frame_hh * 0.30
            tri_w = tri_h * 0.90
            lx = x - (tx - tri_w * 0.45)
            ly = abs(y - ty)
            if 0.0 <= lx <= tri_w:
                max_y = tri_h * (1.0 - lx / tri_w)
                pa = max(0.0, min(1.0, max_y - ly + 0.8))
                if pa > 0.0:
                    col = _blend(col, (241, 245, 249), pa * 0.92)

            raw.append(max(0, min(255, int(round(col[0])))))
            raw.append(max(0, min(255, int(round(col[1])))))
            raw.append(max(0, min(255, int(round(col[2])))))

    def chunk(tag: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(tag + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", crc)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    idat = zlib.compress(bytes(raw), level=6)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b"")


def ensure_assets(force: bool) -> None:
    IMAGES_DIR.mkdir(parents=True, exist_ok=True)
    specs = {
        "icon_hd.png": (290, 218, False),
        "icon_sd.png": (214, 144, False),
        "splash_hd.png": (1280, 720, True),
        "splash_sd.png": (720, 480, True),
    }
    for name, (w, h, is_splash) in specs.items():
        path = IMAGES_DIR / name
        if force or not path.exists():
            path.write_bytes(make_artwork_png(w, h, is_splash))
            print(f"Generated {path.name} ({w}x{h})")


def build_zip() -> None:
    OUT_ZIP.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(OUT_ZIP, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for file_path in sorted(APP_DIR.rglob("*")):
            if file_path.is_file():
                arcname = file_path.relative_to(APP_DIR).as_posix()
                zf.write(file_path, arcname=arcname)
    print(f"Packaged {OUT_ZIP} ({OUT_ZIP.stat().st_size} bytes)")


def main() -> None:
    parser = argparse.ArgumentParser(description="Package Roku DLNA Receiver")
    parser.add_argument("--force-assets", action="store_true", help="Regenerate PNG assets")
    args = parser.parse_args()
    ensure_assets(force=args.force_assets)
    build_zip()


if __name__ == "__main__":
    main()
