# RaySC-V HW × コンパイラ最適化 評価チェックリスト

目的:
1. **HW 機能追加のトレードオフ**（「命令・回路を足せば常に速くなる」わけではないことの実証）
2. **コンパイラ最適化 (`-O0`〜`-O3`) の効果**（LUT/DSP/$F_{\max}$ ペナルティ 0 でどれだけ削れるか）
3. **ソフト最適化 vs ハードアクセラレーションの比較**（`Cycles / Fmax` の実時間、および `Speedup / kLUT`・`Speedup / DSP`）

---

## 1. 評価対象ハードウェア構成（`hw/fpga/configs.tcl`）

| 構成名 (`hw_config`) | 役割・主張ポイント |
| --- | --- |
| `RV32I` | **最終ベースライン**：DSP=0・最小回路面積（ソフト乗除算で `-O0〜-O3` 全4構成を実機計測） |
| `RV32I_MulOnly_pipe1` | **M拡張の内訳切り分け**: `MUL` だけ（`DIV=0`）にして LUT の大半が除算器であることを示す（SW計測なし） |
| `RV32IM_comb1` / `_comb0` / `_pipe1` | **乗算パイプライン化の効用と代償**: 組合せ (`_comb1`: 1ストール / `_comb0`: 0ストール) vs 3サイクル (`_pipe1`) |
| `RV32IM_Zbb_comb1` / `_comb0` / `_pipe1` | **反例①**: Zbb 追加で命令数は微減するが $F_{\max}$ が低下し、限界周波数実時間が悪化し得ることを示す（`PIPE=0/1` 両方比較） |
| `RV32IM_Zbb_Rand_comb1` / `_pipe1` | **コスパ最強**: `custom-0` のうち `QRAND`（約数十LUT・0 DSP・0ストール）だけの面積/$F_{\max}$/速度効果 |
| `RV32IM_Zbb_QmulSqrt_pipe1` | **犯人特定**: `qrsqrt`/`qrcp` を抜いた `qmul+qsqrt` だけの $F_{\max}$ を測り、55MHz 低下の主因を切り分け |
| `RV32IM_Zbb_MathOnly_pipe1` | `custom-0` 算術4種のみ（`QRAND=0`）の面積・$F_{\max}$ ＆ `-O0〜-O3` 実機計測 |
| `RV32IM_Zbb_C0_comb1` / `_comb0` / `_pipe1` / `_pipe1_q0` | **反例②**: `custom-0` 全部入り（`qrsqrt` 律速で $F_{\max}$ が下がるため、`_pipe1` がむしろ逆効果になり得る検証） |
| `RV32IM_Zbb_Rand_Accel_pipe1` | **アクセラレータ単体の $F_{\max}$ 検証**: `qrcp`/`qrsqrt` なしで `Accel + QRAND` のみの限界周波数 |
| `RV32IM_Zbb_C0_Accel_comb1` / `_comb0` / `_pipe1` / (`_pipe1_q0`) | **本命**: DSP 192 個 (80%)・LUT 増・配線混雑下での `_comb1` / `_comb0` vs `_pipe1` の直接対決 |

---

## 2. 測定ワークフロー

### Step A: ハードウェア単体の面積・限界 $F_{\max}$ 計測（`ENABLE_VGA=0` で計測）

```bat
hw\fpga\run_sweep.bat
```

※ `.hex`（`-O0`〜`-O3`）を変えても LUT / DSP / $F_{\max}$ は変わらないため、**RTL や XDC を変更しない限り再実行は不要** です。
※ `feat/video_sub`（1080p 6倍スケーラ + ディザ VGA 出力）統合済み。`ENABLE_VGA=1` 構成（`RV32IM_Zbb_C0_Accel_comb1_VGA` / `RV32IM_Zbb_C0_Accel_comb0_VGA` / `RV32IM_Zbb_C0_Accel_pipe1_VGA`）で最終 SoC 規模・$F_{\max}$ を確認するため以下を実行します（独立 VRAM なので同一 `.hex` で CPU サイクル数は原則不変）。

```bat
hw\fpga\run_sweep.bat search RV32IM_Zbb_C0_Accel_comb1_VGA explore
hw\fpga\run_sweep.bat search RV32IM_Zbb_C0_Accel_comb0_VGA explore
hw\fpga\run_sweep.bat search RV32IM_Zbb_C0_Accel_pipe1_VGA explore
```

### Step B: `.hex` 生成（コンパイラ最適化 × アクセラレータ組合せ）

最終コンパイラ（`main` `433679b` / PR #66：`--march=rv32i|rv32im|rv32im_zbb`、`--accel=off|math|rand|isect`、`--stdlib=rq|asm|hybrid` 対応）で生成した評価用 `.hex` **26本**（`RV32I` / `RV32IM` / `RV32IM_Zbb` / `MathOnly` / `Rand分離` × `-O0〜-O3` ＋ VGA ミラー版＋`1080p 500spp` 版）を `build/eval_hex/` に配置・検証しました。
`-O0`: なし / `-O1`: inline + fold（既定 `--stdlib=asm`）/ `-O2`: + regalloc / `-O3`: ロード使用ハザード回避・CSE・強度削減・分岐融合・依存 DAG スケジューリング。

#### 実測対象ビットストリーム一覧（計 37 本 = opt 20 + mul 10 + VGA 3 + RV32I 4）

1. **最適化効果 (`-O0` / `-O1` / `-O2` / `-O3`) × 代表 HW 5段階**（各 4本 = 20本）
   - `RV32IM_pipe1` : `programs/raytracer/main.rq` × `--march=rv32im --accel=off` -> `build/eval_hex/im_off_O{0..3}.hex`
   - `RV32IM_Zbb_pipe1` : `programs/raytracer/main.rq` × `--march=rv32im_zbb --accel=off` -> `build/eval_hex/zbb_off_O{0..3}.hex`
   - `RV32IM_Zbb_MathOnly_pipe1` : `programs/raytracer/main_rand.rq` × `--march=rv32im_zbb --accel=math` -> `build/eval_hex/zbb_math_O{0..3}.hex`
   - `RV32IM_Zbb_C0_pipe1` : `programs/raytracer/main_rand.rq` × `--march=rv32im_zbb --accel=rand` -> `build/eval_hex/zbb_rand_O{0..3}.hex`
   - `RV32IM_Zbb_C0_Accel_pipe1` : `programs/raytracer/main_ar.rq` × `--march=rv32im_zbb --accel=isect` -> `build/eval_hex/zbb_isect_O{0..3}.hex`
2. **乗算/ストール方式 (`_comb1` / `_comb0` / `_pipe1_q0`) の横比較**（`-O3` 固定、計 10本）
   - `RV32IM_comb1` / `RV32IM_comb0` (`build/eval_hex/im_off_O3.hex`)
   - `RV32IM_Zbb_comb1` / `RV32IM_Zbb_comb0` (`build/eval_hex/zbb_off_O3.hex`)
   - `RV32IM_Zbb_C0_comb1` / `RV32IM_Zbb_C0_comb0` / `RV32IM_Zbb_C0_pipe1_q0` (`build/eval_hex/zbb_rand_O3.hex`)
   - `RV32IM_Zbb_C0_Accel_comb1` / `RV32IM_Zbb_C0_Accel_comb0` / `RV32IM_Zbb_C0_Accel_pipe1_q0` (`build/eval_hex/zbb_isect_O3.hex`)
3. **VGA 実機デモ用（`-O3` + UART/VRAM 同時出力、計 3本）**
   - `RV32IM_Zbb_C0_Accel_comb1_VGA` / `_comb0_VGA` / `_pipe1_VGA` (`build/eval_hex/zbb_isect_O3_vga.hex`)
4. **RV32I ベースライン（ソフト乗除算、計 4本）**
   - `RV32I` : `programs/raytracer/main.rq` × `--march=rv32i --accel=off` -> `build/eval_hex/i_off_O{0..3}.hex`

| ラベル (`cycles_template.csv`) | `.hex` (`build/eval_hex/`) | `RAYQ_FLAGS` | 対応 HW 構成 (`hw_config`) |
| --- | --- | --- | --- |
| `O0_i`..`O3_i` | `i_off_O{0..3}.hex` | `-O{0..3} --march=rv32i --accel=off` | `RV32I` |
| `O0_base`..`O3_base` | `im_off_O{0..3}.hex` | `-O{0..3} --march=rv32im --accel=off` | `RV32IM_pipe1` |
| `O0_zbb`..`O3_zbb` | `zbb_off_O{0..3}.hex` | `-O{0..3} --march=rv32im_zbb --accel=off` | `RV32IM_Zbb_pipe1` |
| `O0_math`..`O3_math` | `zbb_math_O{0..3}.hex` | `-O{0..3} --march=rv32im_zbb --accel=math` | `RV32IM_Zbb_MathOnly_pipe1` |
| `O0_rand`..`O3_rand` | `zbb_rand_O{0..3}.hex` | `-O{0..3} --march=rv32im_zbb --accel=rand` | `RV32IM_Zbb_C0_pipe1` |
| `O0_isect`..`O3_isect` | `zbb_isect_O{0..3}.hex` | `-O{0..3} --march=rv32im_zbb --accel=isect` | `RV32IM_Zbb_C0_Accel_pipe1` |
| `O3_base_comb1` / `O3_base_comb0` | `im_off_O3.hex` | `-O3 --march=rv32im --accel=off` | `RV32IM_comb1` / `RV32IM_comb0` |
| `O3_zbb_comb1` / `O3_zbb_comb0` | `zbb_off_O3.hex` | `-O3 --march=rv32im_zbb --accel=off` | `RV32IM_Zbb_comb1` / `RV32IM_Zbb_comb0` |
| `O3_rand_comb1` / `_comb0` / `_pipe1_q0` | `zbb_rand_O3.hex` | `-O3 --march=rv32im_zbb --accel=rand` | `RV32IM_Zbb_C0_{comb1,comb0,pipe1_q0}` |
| `O3_isect_comb1` / `_comb0` / `_pipe1_q0` | `zbb_isect_O3.hex` | `-O3 --march=rv32im_zbb --accel=isect` | `RV32IM_Zbb_C0_Accel_{comb1,comb0,pipe1_q0}` |
| `O3_isect_{comb1,comb0,pipe1}_vga` | `zbb_isect_O3_vga.hex` | `-O3 --march=rv32im_zbb --accel=isect` (+VGA mirror) | `RV32IM_Zbb_C0_Accel_{comb1,comb0,pipe1}_VGA` |

### Step C: 実機書き込みと `.hex` 差し替えビルド

```bat
:: 1a. まずは高速に回る Accel + VGA の 10 本を一括生成 (再開可能・既存はスキップ)
hw\fpga\build_all_bits.bat fast

:: 1b. 全 37 本 (VGA 3 + opt 20 + mul 10 + rv32i 4) を一括生成する場合
hw\fpga\build_all_bits.bat all

:: 1c. 単発生成する場合
hw\fpga\build_bit.bat RV32IM_Zbb_C0_Accel_comb1_VGA build\eval_hex\zbb_isect_O3_vga.hex

:: 2. FPGA へ書き込み (50 MHz 動作で PPM 完全一致と cycles / instret を記録)
hw\fpga\program_fpga.bat
```

### Step D: 計測結果を CSV にまとめて比較表を自動生成

[tools/collect_bench.py](../../tools/collect_bench.py) で実機 PPM の SHA-256 (`75aedea9a2994332`) を検証して [cycles_template.csv](cycles_template.csv) へ集約し、`tools/eval_table.py` および `tools/plot_eval.py` で比較表・英語グラフ一式を生成します。

```sh
# HW 単体サマリ表のみ確認
python3 tools/eval_table.py --hw-csv hw/fpga/vivado_summary.csv

# HW × SW 結合表（50MHz実時間・限界Fmax実時間・LUT/DSP効率）を生成
python3 tools/eval_table.py --hw-csv hw/fpga/vivado_summary.csv --cycles hw/fpga/cycles_template.csv --baseline O0_i --out-csv build/eval_summary.csv
```

---

## 3. 進捗チェックリスト

- [x] HW パラメータ化・評価スクリプト整備 (`hw/fpga/configs.tcl` 命名規則統一済み)
- [x] `uart_tx_fifo.sv` の Distributed RAM 分離（VGA 合流前の回路規模最適化）
- [x] 全24構成の面積・Post-Route $F_{\max}$ 計測 (`hw\fpga\run_sweep.bat`, `search/explore` → [vivado_summary.csv](vivado_summary.csv))
- [x] `main` (`433679b`) コンパイラでの評価用 `.hex` 生成 (`build/eval_hex/` 26本)・RTL シミュレーション検証・一括ビルドスクリプト整備 (`build_all_bits.bat`, `cycles_template.csv`)
- [x] 全37構成（`RV32I` 含む）＋ `1920×1080 500 spp` 実機計測完了・SHA-256 完全一致確認 ([cycles_template.csv](cycles_template.csv))
- [x] [tools/eval_table.py](../../tools/eval_table.py)・[tools/plot_eval.py](../../tools/plot_eval.py) で結合 CSV・英語グラフ 6 種 ([`docs/eval/charts/`](../../docs/eval/charts/))・[eval_report.md](eval_report.md) を出力
- [x] `feat/video_sub`（VGA 出力）合流・`ENABLE_VGA` パラメータ化完了（`RV32IM_Zbb_C0_Accel_comb1_VGA` / `_comb0_VGA` / `_pipe1_VGA` で最終 SoC リソース・$F_{\max}$・実機画面表示を確認）
