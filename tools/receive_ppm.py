#!/usr/bin/env python3
import argparse
import base64
import os
import struct
import sys
import time
import zlib
import serial

def put_scaled_pixel(canvas, canvas_w, x, y, scale, pixel_bytes):
    """
    (x, y) の 1 ピクセルを scale x scale の正方形ブロックとしてキャンバスへ隙間なく書き込む
    """
    row_stride = canvas_w * 3
    px_span = pixel_bytes * scale
    x_start = x * scale * 3
    x_end = x_start + scale * 3
    base_y = y * scale
    for dy in range(scale):
        offset = (base_y + dy) * row_stride
        canvas[offset + x_start : offset + x_end] = px_span

def render_canvas(canvas, canvas_w, canvas_h):
    """
    キャンバス全体を zlib 圧縮 (o=z) し、4096 バイト単位でチャンク分割して Kitty に送信。
    - c=, r= を指定しないことで Kitty のバイリニア補間ボケを完全回避 (1:1 ピクセル等倍表示)
    - i=1 で同じ画像をインプレース更新し、Synchronized Update でチラつきを完全防止
    """
    compressed = zlib.compress(canvas, level=1)
    b64 = base64.b64encode(compressed).decode('ascii')

    chunk_size = 4096
    total_len = len(b64)

    out = ["\033[?2026h\033[1;1H"]  # 画面更新の同期開始 & 左上へ移動
    for i in range(0, total_len, chunk_size):
        chunk = b64[i : i + chunk_size]
        is_first = (i == 0)
        is_last = (i + chunk_size >= total_len)
        m = 0 if is_last else 1

        if is_first:
            out.append(
                f"\033_Ga=T,f=24,o=z,s={canvas_w},v={canvas_h},i=1,C=1,q=2,m={m};{chunk}\033\\"
            )
        else:
            out.append(f"\033_Gm={m};{chunk}\033\\")

    out.append("\033[?2026l")  # 画面更新の同期終了
    sys.stdout.write("".join(out))
    sys.stdout.flush()

def main():
    parser = argparse.ArgumentParser(description="Gapless 2560px Block-Scaled PPM & Perf Receiver for Kitty")
    parser.add_argument("-p", "--port", default="/dev/ttyUSB1", help="Serial port (default: /dev/ttyUSB1)")
    parser.add_argument("-b", "--baud", type=int, default=115200, help="Baud rate (default: 115200)")
    parser.add_argument("-o", "--output", default="output.ppm", help="Output PPM file (default: output.ppm)")
    parser.add_argument("-w", "--target-width", type=int, default=2560,
                        help="Target display width in pixels (default: 2560)")
    parser.add_argument("-m", "--mode", choices=["row", "pixel", "time"], default="row",
                        help="Update mode: 'row' (per row, default), 'pixel' (per pixel), or 'time' (interval)")
    parser.add_argument("-i", "--interval", type=float, default=2.0,
                        help="Update interval in seconds for --mode time (default: 2.0s)")
    parser.add_argument("--freq", type=float, default=50.0,
                        help="CPU clock frequency in MHz for execution time calculation (default: 50.0)")
    args = parser.parse_args()

    print(f"Connecting to {args.port} at {args.baud} baud...")
    try:
        ser = serial.Serial(args.port, args.baud, timeout=2.0)
    except Exception as e:
        sys.exit(f"Failed to open port: {e}")

    time.sleep(0.05)
    ser.reset_input_buffer()
    print("Waiting for P6 header sync (press RESET on FPGA board if needed)...")

    # --- P6 マジックナンバーの同期検出 ---
    sync_window = bytearray()
    while True:
        b = ser.read(1)
        if not b:
            continue
        sync_window.append(b[0])
        if len(sync_window) >= 2 and sync_window[-2:] == b"P6":
            break
        if len(sync_window) >= 2 and sync_window[-1] == ord('6') and (sync_window[-2] in (0x50, 0xA8, 0x28, 0xD0)):
            break

    def read_header_token():
        tok = []
        in_comment = False
        while True:
            ch = ser.read(1)
            if not ch:
                continue
            c = chr(ch[0])
            if in_comment:
                if c == '\n':
                    in_comment = False
                continue
            if c == '#':
                in_comment = True
                continue
            if c.isspace():
                if tok:
                    return "".join(tok)
            else:
                tok.append(c)

    width = int(read_header_token())
    height = int(read_header_token())
    max_val = int(read_header_token())

    # --- PPM ヘッダから隙間ゼロのブロック拡大倍率を算出 ---
    scale = max(1, args.target_width // width)
    canvas_w = width * scale
    canvas_h = height * scale

    _, term_lines = os.get_terminal_size()

    # 画面クリア、過去画像消去、カーソル非表示
    sys.stdout.write("\033[2J\033_Ga=d,d=a\033\\\033[?25l")
    sys.stdout.flush()

    total_pixels = width * height
    canvas = bytearray(canvas_w * canvas_h * 3)
    raw_ppm_pixels = bytearray()

    last_update_time = time.time()
    t_start = time.time()

    try:
        for idx in range(total_pixels):
            pixel = bytearray()
            while len(pixel) < 3:
                chunk = ser.read(3 - len(pixel))
                if chunk:
                    pixel.extend(chunk)

            raw_ppm_pixels.extend(pixel)
            x = idx % width
            y = idx // width

            # キャンバス上の (x, y) に scale x scale の四角形を隙間なく塗る
            put_scaled_pixel(canvas, canvas_w, x, y, scale, pixel)

            now = time.time()
            is_row_end = (x == width - 1)
            is_last = (idx + 1 == total_pixels)

            should_render = False
            if is_last:
                should_render = True
            elif args.mode == "row" and is_row_end:
                should_render = True
            elif args.mode == "pixel" and (ser.in_waiting < 3 or is_row_end):
                should_render = True
            elif args.mode == "time" and (now - last_update_time >= args.interval):
                should_render = True

            if should_render:
                render_canvas(canvas, canvas_w, canvas_h)
                last_update_time = now

    except KeyboardInterrupt:
        sys.stdout.write(f"\033[{term_lines};1H\033[?25h\nAborted by user.\n")
        ser.close()
        sys.exit(1)

    # --- パフォーマンスカウンタの受信 (16 バイト: 64-bit cycles + 64-bit instret) ---
    perf_raw = bytearray()
    ser.timeout = 3.0
    while len(perf_raw) < 16:
        chunk = ser.read(16 - len(perf_raw))
        if not chunk:
            break
        perf_raw.extend(chunk)

    ser.close()

    # カーソル再表示
    sys.stdout.write(f"\033[{term_lines};1H\033[?25h\n")
    sys.stdout.flush()

    cycles = None
    instret = None
    cpi = None
    calc_time_sec = None

    if len(perf_raw) == 16:
        cycles, instret = struct.unpack("<QQ", perf_raw)
        cpi = (cycles / instret) if instret > 0 else 0.0
        calc_time_sec = cycles / (args.freq * 1_000_000.0)

        print("=" * 55)
        print(" [RaySC-V Hardware Benchmark Report]")
        print("=" * 55)
        print(f" Image Size    : {width} x {height} (Rendered at {canvas_w} x {canvas_h}, {scale}x block)")
        print(f" Total Cycles  : {cycles:>15,}")
        print(f" Total Instret : {instret:>15,}")
        print(f" Average CPI   : {cpi:>15.3f}")
        print(f" Clock Freq    : {args.freq:>12.1f} MHz")
        print(f" Execution Time: {calc_time_sec:>14.3f} s  (Hardware Cycles)")
        print(f" UART Wall Time: {time.time() - t_start:>14.3f} s  (Transfer Included)")
        print("=" * 55)
    else:
        print(f"\n[WARN] Failed to receive full 16-byte counter data (got {len(perf_raw)} bytes).")

    # --- PPM ファイル保存 (元の解像度で保存し、ヘッダにサイクル数を記録) ---
    perf_comment = ""
    if cycles is not None:
        perf_comment = f"# Hardware-Cycles: {cycles}\n# Hardware-Instret: {instret}\n# Hardware-CPI: {cpi:.3f}\n"

    with open(args.output, "wb") as f:
        header = f"P6\n# RaySC-V Renderer\n{perf_comment}{width} {height}\n{max_val}\n".encode('ascii')
        f.write(header)
        f.write(raw_ppm_pixels)

    print(f"Original PPM saved to '{args.output}' ({width}x{height}).")

    # --- パフォーマンスカウンタのテキストファイル保存 ---
    if cycles is not None:
        base_name, _ = os.path.splitext(args.output)
        perf_txt_path = f"{base_name}.perf.txt"
        with open(perf_txt_path, "w") as f:
            f.write(f"width: {width}\n")
            f.write(f"height: {height}\n")
            f.write(f"scale: {scale}\n")
            f.write(f"canvas_width: {canvas_w}\n")
            f.write(f"canvas_height: {canvas_h}\n")
            f.write(f"cycles: {cycles}\n")
            f.write(f"instret: {instret}\n")
            f.write(f"cpi: {cpi:.4f}\n")
            f.write(f"clock_mhz: {args.freq}\n")
            f.write(f"hardware_time_sec: {calc_time_sec:.6f}\n")
        print(f"Performance metrics saved to '{perf_txt_path}'.")

if __name__ == "__main__":
    main()
