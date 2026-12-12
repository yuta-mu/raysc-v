#!/usr/bin/env python3
"""Verify bench_fpga.sh PPM SHA-256 outputs and collect cycles into CSV."""

import argparse
import csv
import hashlib
import sys
from pathlib import Path

TOOLS_DIR = Path(__file__).resolve().parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

from check_ppm import parse_ppm_p6  # noqa: E402

EXPECTED_WIDTH = 320
EXPECTED_HEIGHT = 180
DEFAULT_SHA_PREFIX = "75aedea9a2994332"

# Exact 37-entry evaluation matrix matching hw/fpga/build_all_bits.bat.
EVAL_MATRIX = [
    ("O0_i", "-O0", "RV32I", "i_off_O0"),
    ("O1_i", "-O1", "RV32I", "i_off_O1"),
    ("O2_i", "-O2", "RV32I", "i_off_O2"),
    ("O3_i", "-O3", "RV32I", "i_off_O3"),
    ("O0_base", "-O0", "RV32IM_pipe1", "im_off_O0"),
    ("O1_base", "-O1", "RV32IM_pipe1", "im_off_O1"),
    ("O2_base", "-O2", "RV32IM_pipe1", "im_off_O2"),
    ("O3_base", "-O3", "RV32IM_pipe1", "im_off_O3"),
    ("O0_zbb", "-O0", "RV32IM_Zbb_pipe1", "zbb_off_O0"),
    ("O1_zbb", "-O1", "RV32IM_Zbb_pipe1", "zbb_off_O1"),
    ("O2_zbb", "-O2", "RV32IM_Zbb_pipe1", "zbb_off_O2"),
    ("O3_zbb", "-O3", "RV32IM_Zbb_pipe1", "zbb_off_O3"),
    ("O0_math", "-O0", "RV32IM_Zbb_MathOnly_pipe1", "zbb_math_O0"),
    ("O1_math", "-O1", "RV32IM_Zbb_MathOnly_pipe1", "zbb_math_O1"),
    ("O2_math", "-O2", "RV32IM_Zbb_MathOnly_pipe1", "zbb_math_O2"),
    ("O3_math", "-O3", "RV32IM_Zbb_MathOnly_pipe1", "zbb_math_O3"),
    ("O0_rand", "-O0", "RV32IM_Zbb_C0_pipe1", "zbb_rand_O0"),
    ("O1_rand", "-O1", "RV32IM_Zbb_C0_pipe1", "zbb_rand_O1"),
    ("O2_rand", "-O2", "RV32IM_Zbb_C0_pipe1", "zbb_rand_O2"),
    ("O3_rand", "-O3", "RV32IM_Zbb_C0_pipe1", "zbb_rand_O3"),
    ("O0_isect", "-O0", "RV32IM_Zbb_C0_Accel_pipe1", "zbb_isect_O0"),
    ("O1_isect", "-O1", "RV32IM_Zbb_C0_Accel_pipe1", "zbb_isect_O1"),
    ("O2_isect", "-O2", "RV32IM_Zbb_C0_Accel_pipe1", "zbb_isect_O2"),
    ("O3_isect", "-O3", "RV32IM_Zbb_C0_Accel_pipe1", "zbb_isect_O3"),
    ("O3_base_comb1", "-O3", "RV32IM_comb1", "im_off_O3"),
    ("O3_base_comb0", "-O3", "RV32IM_comb0", "im_off_O3"),
    ("O3_zbb_comb1", "-O3", "RV32IM_Zbb_comb1", "zbb_off_O3"),
    ("O3_zbb_comb0", "-O3", "RV32IM_Zbb_comb0", "zbb_off_O3"),
    ("O3_rand_comb1", "-O3", "RV32IM_Zbb_C0_comb1", "zbb_rand_O3"),
    ("O3_rand_comb0", "-O3", "RV32IM_Zbb_C0_comb0", "zbb_rand_O3"),
    ("O3_rand_pipe1_q0", "-O3", "RV32IM_Zbb_C0_pipe1_q0", "zbb_rand_O3"),
    ("O3_isect_comb1", "-O3", "RV32IM_Zbb_C0_Accel_comb1", "zbb_isect_O3"),
    ("O3_isect_comb0", "-O3", "RV32IM_Zbb_C0_Accel_comb0", "zbb_isect_O3"),
    ("O3_isect_pipe1_q0", "-O3", "RV32IM_Zbb_C0_Accel_pipe1_q0", "zbb_isect_O3"),
    ("O3_isect_comb1_vga", "-O3", "RV32IM_Zbb_C0_Accel_comb1_VGA", "zbb_isect_O3_vga"),
    ("O3_isect_comb0_vga", "-O3", "RV32IM_Zbb_C0_Accel_comb0_VGA", "zbb_isect_O3_vga"),
    ("O3_isect_pipe1_vga", "-O3", "RV32IM_Zbb_C0_Accel_pipe1_VGA", "zbb_isect_O3_vga"),
]


def parse_perf_txt(path: Path) -> tuple[int, int]:
    """Parse cycles and instret from a receive_ppm.py .perf.txt file."""
    vals = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        if ":" in line:
            k, v = line.split(":", 1)
            vals[k.strip()] = v.strip()
    if "cycles" not in vals or "instret" not in vals:
        raise ValueError(f"missing cycles/instret in {path}")
    return int(vals["cycles"]), int(vals["instret"])


def evaluate_entry(bench_dir: Path, entry: tuple[str, str, str, str], expected_sha: str) -> dict:
    """Validate one matrix entry's .ppm and .perf.txt in bench_dir."""
    label, opt, hw_cfg, hex_stem = entry
    stem = f"{hw_cfg}__{hex_stem}"
    ppm_path = bench_dir / f"{stem}.ppm"
    perf_path = bench_dir / f"{stem}.perf.txt"

    result = {
        "label": label,
        "opt": opt,
        "hw_config": hw_cfg,
        "cycles": None,
        "instret": None,
        "sha16": "-",
        "status": "MISSING",
    }
    if not ppm_path.is_file() or not perf_path.is_file():
        return result

    try:
        w, h, _, pixels = parse_ppm_p6(ppm_path)
    except Exception as exc:
        result["status"] = f"PPM_ERR({exc})"
        return result

    if (w, h) != (EXPECTED_WIDTH, EXPECTED_HEIGHT):
        result["status"] = f"DIM_ERR({w}x{h})"
        return result

    sha_full = hashlib.sha256(pixels).hexdigest()
    result["sha16"] = sha_full[:16]

    try:
        cycles, instret = parse_perf_txt(perf_path)
    except Exception as exc:
        result["status"] = f"PERF_ERR({exc})"
        return result

    result["cycles"] = cycles
    result["instret"] = instret
    if expected_sha and not sha_full.startswith(expected_sha):
        result["status"] = "HASH_DIFF"
    else:
        result["status"] = "OK"
    return result


def main() -> int:
    """CLI entry point for validating and collecting FPGA benchmark results."""
    parser = argparse.ArgumentParser(
        description="Verify bench_fpga.sh PPM/perf outputs and write cycles_template.csv."
    )
    parser.add_argument("bench_dir", type=Path, help="Directory with <cfg>__<hex>.ppm/.perf.txt")
    parser.add_argument(
        "--expected-sha",
        default=DEFAULT_SHA_PREFIX,
        help=f"Expected SHA-256 hex prefix of raw pixels (default: {DEFAULT_SHA_PREFIX})",
    )
    parser.add_argument(
        "--out",
        type=Path,
        default=Path("hw/fpga/cycles_template.csv"),
        help="Destination CSV path when --write is set (default: hw/fpga/cycles_template.csv)",
    )
    parser.add_argument("--write", action="store_true", help="Write verified rows to --out")
    parser.add_argument(
        "--allow-partial",
        action="store_true",
        help="Allow --write even if some of the 37 entries are missing",
    )
    args = parser.parse_args()

    if not args.bench_dir.is_dir():
        print(f"[ERROR] Directory not found: {args.bench_dir}", file=sys.stderr)
        return 1

    expected_sha = args.expected_sha.strip().lower()
    rows = [evaluate_entry(args.bench_dir, entry, expected_sha) for entry in EVAL_MATRIX]

    ok_rows = [r for r in rows if r["status"] == "OK"]
    missing = [r for r in rows if r["status"] == "MISSING"]
    errors = [r for r in rows if r["status"] not in ("OK", "MISSING")]

    print(
        f"{'Label':20s} {'HW Config':30s} {'Cycles':>15s} {'Instret':>15s} "
        f"{'t@50M(s)':>10s} {'SHA256[0:16]':16s} Status"
    )
    print("-" * 116)
    for r in rows:
        cyc_s = f"{r['cycles']:,}" if r["cycles"] is not None else "-"
        ins_s = f"{r['instret']:,}" if r["instret"] is not None else "-"
        t_s = f"{r['cycles'] / 50e6:,.2f}" if r["cycles"] is not None else "-"
        print(
            f"{r['label']:20s} {r['hw_config']:30s} {cyc_s:>15s} {ins_s:>15s} "
            f"{t_s:>10s} {r['sha16']:16s} {r['status']}"
        )

    print("-" * 116)
    print(
        f"Summary: total={len(rows)}, ok={len(ok_rows)}, "
        f"missing={len(missing)}, errors={len(errors)}"
    )

    if errors:
        print("[ERROR] Validation errors/hash mismatches detected; refusing to write CSV.", file=sys.stderr)
        return 1

    if args.write:
        if missing and not args.allow_partial:
            print(
                f"[ERROR] {len(missing)} entries missing. Re-run with --allow-partial to write {len(ok_rows)} rows.",
                file=sys.stderr,
            )
            return 1
        args.out.parent.mkdir(parents=True, exist_ok=True)
        with args.out.open("w", newline="", encoding="utf-8") as f:
            writer = csv.writer(f)
            writer.writerow(["label", "opt", "hw_config", "cycles", "instret"])
            for r in ok_rows:
                writer.writerow([r["label"], r["opt"], r["hw_config"], r["cycles"], r["instret"]])
        print(f"Wrote {len(ok_rows)} verified rows to {args.out}.")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
