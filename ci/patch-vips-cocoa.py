#!/usr/bin/env python3
"""Patch vips-cocoa v8.18.0 to build a device-only, no-FFTW, no-HEIF/AVIF static vips.xcframework.

This script is intentionally strict: every expected edit is asserted so that a
future upstream change cannot silently reintroduce FFTW (GPL) into the binary.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path


def edit(path: Path, transform) -> None:
    text = path.read_text(encoding="utf-8")
    new_text = transform(text)
    if new_text == text:
        raise SystemExit(f"ERROR: no change made to {path}; upstream layout changed?")
    path.write_text(new_text, encoding="utf-8")


def must_replace(text: str, old: str, new: str, count: int = 1) -> str:
    if text.count(old) != count:
        raise SystemExit(
            f"ERROR: expected {count} occurrence(s) of {old!r}, found {text.count(old)}"
        )
    return text.replace(old, new)


def patch_env(text: str) -> str:
    old = 'export IOS_TARGETS="ios ios-sim-arm64 ios-sim-x86_64 catalyst-arm64 catalyst-x86_64"'
    new = 'export IOS_TARGETS="ios"'
    return must_replace(text, old, new)


def patch_build_sh(text: str) -> str:
    start = text.index("BUILD_ORDER=(")
    end = text.index("\n)", start)
    block = text[start:end]
    for line in ['    "fftw"', '    "dav1d"', '    "libheif"']:
        if line not in block:
            raise SystemExit(f"ERROR: BUILD_ORDER does not contain {line}")
        block = block.replace(line + "\n", "")
    return text[:start] + block + text[end:]


def patch_build_libvips(text: str) -> str:
    # Drop every reference to the optional libraries we do not build.
    lines = []
    removed = 0
    for line in text.splitlines(keepends=True):
        if any(
            token in line
            for token in (
                "${fftw_dir}",
                "${libheif_dir}",
                "${dav1d_dir}",
                'local fftw_dir=',
                'local libheif_dir=',
                'local dav1d_dir=',
            )
        ):
            removed += 1
            continue
        lines.append(line)
    if removed == 0:
        raise SystemExit("ERROR: no fftw/heif/dav1d references removed from build-libvips.sh")
    text = "".join(lines)
    text = must_replace(text, "-Dfftw=enabled", "-Dfftw=disabled")
    text = must_replace(text, "-Dheif=enabled", "-Dheif=disabled")
    return text


def patch_create_xcframework(text: str) -> str:
    # Device-only slice.
    old = """        ios)
            echo "ios-arm64:ios:arm64"
            echo "ios-arm64_x86_64-simulator:ios-sim-arm64,ios-sim-x86_64:arm64,x86_64"
            echo "ios-arm64_x86_64-maccatalyst:catalyst-arm64,catalyst-x86_64:arm64,x86_64"
            ;;"""
    new = """        ios)
            echo "ios-arm64:ios:arm64"
            ;;"""
    text = must_replace(text, old, new)

    # Remove the three libraries from both the static merge list and the dynamic link list.
    lines = []
    removed = 0
    for line in text.splitlines(keepends=True):
        if any(token in line for token in ("libfftw3.a", "libheif.a", "libdav1d.a")):
            removed += 1
            continue
        lines.append(line)
    if removed != 6:
        raise SystemExit(f"ERROR: expected to remove 6 library lines, removed {removed}")
    return "".join(lines)


def patch_download_sources(text: str) -> str:
    lines = []
    removed = 0
    for line in text.splitlines(keepends=True):
        if any(line.lstrip().startswith(f'"{name}|') for name in ("fftw", "libheif", "dav1d")):
            removed += 1
            continue
        lines.append(line)
    if removed != 3:
        raise SystemExit(f"ERROR: expected to remove 3 download entries, removed {removed}")
    return "".join(lines)


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("usage: patch-vips-cocoa.py <vips-cocoa-source-dir>")
    root = Path(sys.argv[1]).resolve()
    scripts = root / "Scripts"
    edit(scripts / "env.sh", patch_env)
    edit(root / "build.sh", patch_build_sh)
    edit(scripts / "build-libvips.sh", patch_build_libvips)
    edit(scripts / "create-xcframework.sh", patch_create_xcframework)
    edit(scripts / "download-sources.sh", patch_download_sources)
    print("Patched vips-cocoa: device-only iOS arm64, FFTW disabled, HEIF/AVIF disabled")


if __name__ == "__main__":
    main()
