#!/usr/bin/env python3
"""Verify P6 PPM images by comparing raw pixel payloads (ignoring header comments)."""

import argparse
import hashlib
import sys
from pathlib import Path


def parse_ppm_p6(path: Path):
    """Parse P6 PPM header with optional # comments and return (w, h, maxval, pixels)."""
    data = path.read_bytes()
    n = len(data)
    i = 0

    def next_token(stop_on_single_ws: bool = False) -> str:
        nonlocal i
        while i < n:
            b = data[i]
            if b in (9, 10, 11, 12, 13, 32):
                i += 1
                continue
            if b == 35:  # '#'
                while i < n and data[i] != 10:
                    i += 1
                continue
            break
        start = i
        while i < n and data[i] not in (9, 10, 11, 12, 13, 32, 35):
            i += 1
        if i == start:
            raise ValueError("unexpected end of PPM header")
        tok = data[start:i].decode("ascii")
        if stop_on_single_ws:
            if i >= n or data[i] not in (9, 10, 11, 12, 13, 32):
                raise ValueError("missing single whitespace after maxval in P6 header")
            i += 1
        return tok

    magic = next_token()
    if magic != "P6":
        raise ValueError(f"expected magic P6, got {magic!r}")
    width = int(next_token())
    height = int(next_token())
    maxval = int(next_token(stop_on_single_ws=True))
    if width <= 0 or height <= 0 or maxval <= 0 or maxval > 255:
        raise ValueError(f"invalid P6 geometry/maxval: {width}x{height} maxval={maxval}")

    pixels = data[i:]
    expected = width * height * 3
    if len(pixels) != expected:
        raise ValueError(f"pixel payload size {len(pixels)}B != expected {expected}B ({width}x{height}x3)")
    return width, height, maxval, pixels


def collect_ppm_files(inputs: list[str]) -> list[Path]:
    """Expand files and directories into an ordered deduplicated list of PPM paths."""
    seen: set[Path] = set()
    files: list[Path] = []
    for item in inputs:
        p = Path(item)
        if p.is_dir():
            for child in sorted(p.glob("*.ppm")):
                rc = child.resolve()
                if rc not in seen:
                    seen.add(rc)
                    files.append(child)
        else:
            rp = p.resolve()
            if rp not in seen:
                seen.add(rp)
                files.append(p)
    return files


def compare_pixels(ref_pix: bytes, cur_pix: bytes) -> tuple[int, int]:
    """Return (differing_pixel_count, max_channel_diff)."""
    diff_px = 0
    max_ch = 0
    for k in range(0, min(len(ref_pix), len(cur_pix)), 3):
        p0 = ref_pix[k : k + 3]
        p1 = cur_pix[k : k + 3]
        if p0 != p1:
            diff_px += 1
            for a, b in zip(p0, p1):
                d = abs(a - b)
                if d > max_ch:
                    max_ch = d
    return diff_px, max_ch


def main() -> int:
    ap = argparse.ArgumentParser(
        description="Compare P6 PPM pixel payloads (ignores # Hardware-Cycles header comments)."
    )
    ap.add_argument("--ref", help="Optional reference PPM file (default: first valid input PPM)")
    ap.add_argument("inputs", nargs="+", help="PPM files or directories containing *.ppm")
    args = ap.parse_args()

    paths = collect_ppm_files(args.inputs)
    ref_path = Path(args.ref) if args.ref else None
    if ref_path is not None:
        paths = [ref_path] + [p for p in paths if p.resolve() != ref_path.resolve()]

    ref_info = None
    n_valid = 0
    n_match = 0
    n_diff = 0
    n_err = 0

    for p in paths:
        if not p.is_file():
            print(f"ERROR  {'-':16s}  {'-':9s}  {p} (file not found)")
            n_err += 1
            continue
        try:
            w, h, mv, pix = parse_ppm_p6(p)
        except Exception as e:
            print(f"ERROR  {'-':16s}  {'-':9s}  {p} ({e})")
            n_err += 1
            continue

        digest = hashlib.sha256(pix).hexdigest()[:16]
        size_str = f"{w}x{h}"
        n_valid += 1

        if ref_info is None:
            ref_info = (p, w, h, mv, pix, digest)
            print(f"REF    {digest}  {size_str:9s}  {p}")
            n_match += 1
            continue

        _, rw, rh, _, rpix, rdig = ref_info
        if digest == rdig and (w, h) == (rw, rh):
            print(f"EXACT  {digest}  {size_str:9s}  {p}")
            n_match += 1
        elif (w, h) != (rw, rh):
            print(f"DIFF   {digest}  {size_str:9s}  {p} (size mismatch vs {rw}x{rh})")
            n_diff += 1
        else:
            diff_px, max_ch = compare_pixels(rpix, pix)
            print(f"DIFF   {digest}  {size_str:9s}  {p} ({diff_px} px differ, max_ch_diff={max_ch})")
            n_diff += 1

    print(f"Summary: valid={n_valid}, exact={n_match}, diff={n_diff}, errors={n_err}")
    return 0 if (n_valid > 0 and n_diff == 0 and n_err == 0 and ref_info is not None) else 1


if __name__ == "__main__":
    sys.exit(main())
