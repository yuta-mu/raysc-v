# RaySC-V

**A Custom RV32IM Processor with Hardware-Accelerated Ray Tracing**

専用ドメイン言語 **RayQ** と最適化コンパイラ、独自命令拡張（`Zbb` / `custom-0`）、64球＋地面の専用交差判定アクセラレータ、1080p VGA 出力までを **HW / SW 4 層横断でフルスクラッチ協調設計** した RISC-V システムです。

![1920x1080 500spp Real FPGA Render](docs/eval/raytracer_1080p_500spp.png)
*Arty A7-100T 実機 FPGA（`RV32IM_Zbb_C0_Accel_comb0` + `-O3`）で描画した `1920×1080, 500 samples/pixel` 出力（`768.1 B` cycles / 実行時間 **4時間16分02秒 @ 50 MHz**, CPI `1.45` / 初期構成 `RV32I -O0` 換算 約 **50.5 日**）。*

---

## 概要と成果

ベースラインの `RV32I` から段階的にハードウェア拡張（**HW 24 構成**）とコンパイラ最適化（`-O0`〜`-O3`）を掛け合わせ、**HW × SW 計 37 構成** を **Digilent Arty A7-100T (`xc7a100tcsg324-1`)** 実機上で定量評価しました。

* **完全一致検証**：ベンチマーク（`320×180`, `100 spp`, `64 球` モンテカルロ・レイトレーシング）の全 37 構成で、UART 出力 PPM 画像が C 言語リファレンス実装（[`ref/qmath.h`](ref/qmath.h)）と **SHA-256 (`75aedea9a2994332`) で完全一致**。
* **最大 220×（@Fmax）／ 284×（@50 MHz）の高速化**：`RV32I -O0` の `5.0 時間`（`@67.8 MHz`、`50 MHz` 固定時 `6.7 時間`）を、最速構成 `RV32IM_Zbb_C0_Accel_comb0` × `-O3` で **`81.2 秒`（`@52.6 MHz`）／ `85.4 秒`（`@50 MHz`）** まで短縮。
* **1080p VGA 同時出力**：独立 VRAM ポート化と 6 倍スケーラ＋`6×6` ディザ回路により、ライブ画面表示を有効化しても `50 MHz` 実測時間の増加はわずか **`+0.11 秒`（`+0.13%`）**。
* **面積効率も最高値**：コンパイラ最適化（面積ペナルティ 0）と専用アクセラレータの相乗効果により、パレート効率は `0.62×/kLUT` (`RV32I -O0`) → **`12.7×/kLUT`**（`220×` / `17,398 LUT`）へ到達。

### 実機ベンチマーク抜粋（`320×180, 100 spp, 64 球`）

| 構成 (`label`) | Cycles | 実行時間 @50MHz | 高速化 @50MHz | 限界 Fmax | 換算時間 @Fmax | 高速化 @Fmax | CPU LUT / DSP |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `RV32I` × `-O0` (`O0_i`) | `1,212.1 B` | `6.7h` (`24,243 s`) | `1.00×` | `67.8 MHz` | `5.0h` (`17,878 s`) | `1.00×` | `1,614` / `0` |
| `RV32I` × `-O3` (`O3_i`) | `966.6 B` | `5.4h` (`19,332 s`) | `1.25×` | `67.8 MHz` | `4.0h` (`14,257 s`) | `1.25×` | `1,614` / `0` |
| `RV32IM_pipe1` × `-O3` (`O3_base`) | `133.6 B` | `45m` (`2,671 s`) | `9.08×` | `69.0 MHz` | `32m` (`1,937 s`) | `9.23×` | `2,253` / `4` |
| `RV32IM_Zbb_MathOnly_pipe1` × `-O3` | `70.3 B` | `23m` (`1,407 s`) | `17.2×` | `58.0 MHz` | `20m` (`1,213 s`) | `14.7×` | `4,166` / `16` |
| `RV32IM_Zbb_C0_pipe1_q0` × `-O3` | `64.5 B` | `22m` (`1,290 s`) | `18.8×` | `55.6 MHz` | `19m` (`1,161 s`) | `15.4×` | `4,290` / `16` |
| `RV32IM_Zbb_C0_Accel_pipe1` × `-O3` | `4.74 B` | `94.9 s` | `256×` | `54.8 MHz` | `86.6 s` | `207×` | `17,395` / `192` |
| **`RV32IM_Zbb_C0_Accel_comb0` × `-O3`** | **`4.27 B`** | **`85.4 s`** | **`284×`** | `52.6 MHz` | **`81.2 s`** | **`220×`** | `17,398` / `192` |
| **`+ 1080p VGA` (`O3_isect_comb0_vga`)** | `4.28 B` | **`85.5 s`** | `283×` | `50.6 MHz` | **`84.5 s`** | `212×` | `17,580` / `195` |

![Speedup at Fmax](docs/eval/charts/01b_opt_x_hw_speedup_fmax.png)
![CPU LUTs vs. Speedup at Fmax](docs/eval/charts/05_pareto_lut_vs_speedup.png)

全 24 HW 構成・全 37 実測構成の表およびグラフ 6 種・トレードオフ逆転の考察は **[`hw/fpga/eval_report.md`](hw/fpga/eval_report.md)** を参照してください。

---

## 評価軸（ハードウェア拡張 × コンパイラ最適化）

### ハードウェア拡張階層（5段パイプライン CPU）

1. **`RV32I`**：基本整数命令のみ（ソフト乗除算、`DSP = 0`）
2. **`RV32IM`**：ハードウェア乗除算器 M 拡張を追加
3. **`+ Zbb`**：ビット操作拡張（`min` / `max` / `clz` 等）
4. **`+ custom-0 (Math)`**：Q16.16 固定小数点演算命令（`qmul` / `qsqrt` / `qrsqrt` / `qrcp`）
5. **`+ custom-0 (Rand)`**：ハードウェア乱数生成命令（`qseed` / `qrand` / `qrands`）
6. **`+ Accel (Intersection)`**：64 球＋地面 交差判定エンジン（4 レーン並列 19 段球パイプライン＋17 段地面パイプライン、`36 clocks` で最近接交点を算出）
7. **`+ VGA (1080p)`**：`320×180` 24bit VRAM ＋ 6 倍スケーラ ＋ `6×6` ディザ回路

* **乗算器バリエーション**（[`hw/fpga/configs.tcl`](hw/fpga/configs.tcl)）：`_comb1`（組合せ 1 ストール）、`_comb0`（組合せ 0 ストール）、`_pipe1`（3 段パイプライン乗算）、`_pipe1_q0`（3 段パイプライン乗算 ＋ `qmul` 0 ストール）

### コンパイラ最適化階層（[`compiler/`](compiler/)）

* **`-O0`**：基準（全仮想レジスタをスタック配置）
* **`-O1`**：全ユーザ関数のインライン展開 ＋ 定数畳み込み / 伝播 ＋ デッドコード削除
* **`-O2`**：線形スキャンによるレジスタ割り当て ＋ コアレッシング（`s0`–`s11`, `t0`–`t6`）
* **`-O3`**：強度削減 ＋ 局所 CSE ＋ 即値命令化 ＋ 依存 DAG 命令スケジューリング（ハザード回避）

---

## アーキテクチャ・システム仕様

* **専用言語 RayQ (`.rq`)**：
  * 仕様詳細は [`docs/RayQ-language.md`](docs/RayQ-language.md) を参照。
  * 静的型付け（`bool`, `i32`, `q16` [Q16.16 固定小数点], `vec3`, 構造体, 固定長配列）。
  * ポインタ・動的確保・再帰・可変グローバル変数を排除し、算術系は [`ref/qmath.h`](ref/qmath.h) とビット単位で完全互換。
* **メモリマップ**：
  * **Dual-Port BRAM**：`0x0000_0000` – `0x0003_FFFF`（256 KiB、命令・データ・スタック共用）
  * リセットベクタ：`0x0000_0000` / 初期スタックポインタ：`0x0004_0000`
* **MMIO アドレスマップ**：
  * `0x1000_0000`：UART TX ＋ 512B Distributed RAM FIFO（`sb` / `115200 bps`）
  * `0x2000_0000` – `0x2000_000C`：64-bit ハードウェア性能カウンタ（`cycle` / `cycleh` / `instret` / `instreth`、`lw`）
  * `0x3000_0000` – `0x3000_0FFF`：64 球＋地面 交差判定アクセラレータ（`0x01C` `t_max` 書込で起動、結果読出時は演算中自動ストール）
  * `0x4000_0000` – ：VGA ビデオサブシステム VRAM（`320×180` RGB888、6 倍スケーラ＋6×6 ディザで `1920×1080 @ 60Hz` 出力）
* **独自拡張命令 `custom-0`**（R-type, opcode: `0x0B`）：
  * `qmul` (`funct3=0x0`), `qsqrt` (`0x2`), `qrsqrt` (`0x3`), `qrcp` (`0x4`), `qseed` (`0x5`), `qrand` (`0x6`), `qrands` (`0x7`)
* **実行制御・停止**：
  * 終了時は `ebreak` を実行。テストベンチはこれを検知してシミュレーションを終了し、実行サイクル数および命令数（`ebreak` 自体は除外）を表示。
* **アライメント・ABI 規約**：
  * 非整列メモリアクセス非対応（コンパイラが全変数を 4 バイト境界配置）。引数は 32-bit ワードへ平坦化し先頭 8 ワードを `a0`–`a7`、超過分をスタック渡し。戻り値は最大 8 ワード（詳細は仕様書 §7）。

---

## ディレクトリ構成

```text
raysc-v/
├── Makefile                    # ビルド・シミュレーション自動化
├── bsp/                        # スタートアップ・リンカスクリプト (crt0.S, linker.ld)
├── compiler/                   # OCaml 製 RayQ コンパイラ rayqc (.rq -> RV32I/IM/Zbb .s)
├── docs/
│   ├── RayQ-language.md        # RayQ 言語仕様・ABI・MMIO 仕様書
│   └── eval/                   # 1080p 500 spp 描画画像・英語評価グラフ 6 種
├── hw/
│   ├── constraints/            # Arty A7-100T XDC 制約 (arty_a7.xdc)
│   ├── rtl/                    # SystemVerilog コア・custom-0・交差判定アクセラレータ・VGA
│   ├── tb/                     # Icarus Verilog テストベンチ (tb_cpu.sv ほか)
│   └── fpga/                   # Vivado 評価スクリプト・24構成CSV・37構成実測値・詳細レポート
├── programs/
│   ├── mandelbrot/             # マンデルブロ集合ベンチマーク
│   └── raytracer/              # レイトレーシング実装 (main.c / main.rq / main_rand.rq / main_ar.rq)
├── ref/                        # C リファレンス実装 (qmath.h, mandelbrot.c)
├── tests/                      # ISA 単体テスト / check スイート / smoke・VRAM 初期 hex
└── tools/                      # アセンブラ・FPGA ベンチマーク回収・集計・グラフ生成スクリプト
```

---

## ビルドと実行

### RTL シミュレーション・検証

```sh
# 1. コンパイラ・C リファレンスのビルド
make compiler
make ref

# 2. 単体テスト・一致検証
make smoke                         # tests/hex/smoke.hex 最小回帰テスト
make test                          # hw/tb/tb_*.sv RTL 単体テスト一式
make check                         # tests/check/ 内全件の QEMU / 自作コア出力一致検証

# 3. プログラムのコンパイル・実行
make run  SRC=programs/mandelbrot/mandelbrot.rq
make qemu SRC=programs/mandelbrot/mandelbrot.rq
```

* **`rayqc` 主なコンパイルオプション**（[`compiler/main.ml`](compiler/main.ml)）：
  * `RAYQ_FLAGS="-O3 --march=rv32im_zbb --accel=isect"`
  * `--march`: `rv32i` / `rv32im` / `rv32im_zbb`
  * `--accel`: `off` / `math` / `rand` / `isect`
  * `--stdlib`: `rq` / `asm` / `hybrid`
  * ※ QEMU は `custom-0` に非対応のため、`make check` / `make qemu` 時は `--accel=off` を使用。

### FPGA ビルド・評価グラフの再生成

Vivado ビルド・実機書き込み手順は [`hw/fpga/README.md`](hw/fpga/README.md) を参照してください。また追跡済みの実測データから評価表・英語版グラフ一式を再生成できます：

```sh
# 24構成 HW 表 / 37構成 HW×SW 結合 CSV の再生成
python3 tools/eval_table.py --hw-csv hw/fpga/vivado_summary.csv --cycles hw/fpga/cycles_template.csv --baseline O0_i --out-csv build/eval_summary.csv

# 英語版評価グラフ 6 種の再生成 (docs/eval/charts/)
.venv/bin/python tools/plot_eval.py --summary build/eval_summary.csv --hw-csv hw/fpga/vivado_summary.csv --out-dir docs/eval/charts
```

---

## 検証規約と開発環境

1. **Golden 基準の遵守**：算術仕様および ABI 改定時は `ref/qmath.h`・コンパイラ・RTL を同時に更新し、`make test` / `make check` および PPM 参照一致を通過させる。
2. **最適化の透過性**：コンパイラ最適化は算術結果・UART 出力順・MMIO アクセス順を変更しない。
3. **ISA 網羅性**：[`tests/isa/`](tests/isa/) の `rv32ui-p-*` / `rv32um-p-*`（非整列アクセス `ma_data` を除く）の全件パスをベースライン要件とする。

* **シミュレータ / ツールチェーン**：Icarus Verilog (`iverilog`), `qemu-system-riscv32`, `riscv64-unknown-elf-gcc`, OCaml 4.14+, Python 3.10+ (`matplotlib`, `seaborn` for chart generation)
* **FPGA 環境**：AMD Vivado / Digilent Arty A7-100T (`xc7a100tcsg324-1`)
* コンテナ再現環境は [`Dockerfile`](Dockerfile) および [`compose.yaml`](compose.yaml) を参照。
