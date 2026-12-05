#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORT="${PORT:-/dev/ttyUSB1}"
BAUD="${BAUD:-115200}"
OUT_DIR="${OUT_DIR:-.}"
FORCE="${FORCE:-0}"

usage() {
    cat >&2 <<EOF
Usage: $0 [options] <path_to_bitfile1> [path_to_bitfile2 ...]

Options:
  -p, --port PORT      Serial port (default: ${PORT})
  -b, --baud BAUD      Baud rate (default: ${BAUD})
  -o, --out-dir DIR    Output directory for .ppm/.perf.txt (default: ${OUT_DIR})
      --force          Re-run even if output .ppm and .perf.txt already exist
  -h, --help           Show this help message

Example:
  $0 -o build/bench_out build/vivado_bit/*/*.bit
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -p|--port)
            [[ $# -ge 2 ]] || { echo "[ERROR] Missing argument for $1" >&2; exit 1; }
            PORT="$2"; shift 2 ;;
        -b|--baud)
            [[ $# -ge 2 ]] || { echo "[ERROR] Missing argument for $1" >&2; exit 1; }
            BAUD="$2"; shift 2 ;;
        -o|--out-dir)
            [[ $# -ge 2 ]] || { echo "[ERROR] Missing argument for $1" >&2; exit 1; }
            OUT_DIR="$2"; shift 2 ;;
        --force)
            FORCE=1; shift ;;
        -h|--help)
            usage; exit 0 ;;
        --)
            shift; break ;;
        -*)
            echo "[ERROR] Unknown option: $1" >&2; usage; exit 1 ;;
        *)
            break ;;
    esac
done

# 引数チェックはロック取得前に行う
if [[ $# -eq 0 ]]; then
    usage
    exit 1
fi

if [[ -f "${SCRIPT_DIR}/receive_ppm.py" ]]; then
    RECV_PY="${SCRIPT_DIR}/receive_ppm.py"
elif [[ -f "./receive_ppm.py" ]]; then
    RECV_PY="./receive_ppm.py"
else
    echo "[ERROR] receive_ppm.py not found near ${SCRIPT_DIR} or cwd" >&2
    exit 1
fi

LOCKFILE="/tmp/$(basename "$0").lock"
RECV_PID=""

# 異常終了・Ctrl+C・通常終了のすべてで受信プロセスを確実に掃除する
cleanup() {
    local rc=$?
    if [[ -n "$RECV_PID" ]] && kill -0 "$RECV_PID" 2>/dev/null; then
        kill "$RECV_PID" 2>/dev/null || true
        wait "$RECV_PID" 2>/dev/null || true
    fi
    exit "$rc"
}
trap cleanup EXIT

# 既存ファイルの中身やタイムスタンプを壊さないよう追記モードで開く
exec 9>>"$LOCKFILE"

if ! flock -n 9; then
    read -r holder_pid holder_since < "$LOCKFILE" || true
    echo "Already executing (PID: ${holder_pid:-unknown}, since: ${holder_since:-unknown})" >&2
    exit 1
fi

# ロック取得に成功したプロセスのみが、ロック中ファイルの内容を書き換える
truncate -s 0 "$LOCKFILE"
printf '%s %s\n' "$$" "$(date '+%Y-%m-%d %H:%M:%S')" >&9

mkdir -p "$OUT_DIR"

for bit_path in "$@"; do
    if [[ ! -f "$bit_path" ]]; then
        echo "[ERROR] File not found: $bit_path" >&2
        continue
    fi

    parent_dir=$(basename "$(dirname "$bit_path")")
    filename=$(basename "$bit_path")
    stem="${filename%.*}"
    if [[ -n "$parent_dir" && "$parent_dir" != "." && "$parent_dir" != "/" ]]; then
        base="${parent_dir}__${stem}"
    else
        base="${stem}"
    fi
    ppm_out="${OUT_DIR}/${base}.ppm"
    perf_out="${OUT_DIR}/${base}.perf.txt"

    if [[ "$FORCE" != "1" && -f "$ppm_out" && -f "$perf_out" ]]; then
        echo "[SKIP] Already benchmarked: ${base} (${ppm_out})"
        continue
    fi

    echo "=========================================================="
    echo " [Target] ${base}"
    echo " Bitstream : ${bit_path}"
    echo " Output    : ${ppm_out} & ${perf_out}"
    echo "=========================================================="

    # 9>&- で子プロセスにロック用 FD を継承させない
    python3 "$RECV_PY" -p "$PORT" -b "$BAUD" -o "$ppm_out" 9>&- &
    RECV_PID=$!

    sleep 0.8

    echo ">> Programming FPGA via JTAG..."
    openFPGALoader -b arty_a7_100t "$bit_path" 9>&-

    echo ">> Waiting for rendering and metrics logging to complete..."
    wait "$RECV_PID"
    RECV_PID=""

    echo ">> Finished: ${base}"
    echo ""
    sleep 1.0
done

echo "All bitstreams have been benchmarked and saved successfully!"
