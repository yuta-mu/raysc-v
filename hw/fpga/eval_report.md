# RaySC-V 最終評価レポート（HW 24 構成 × コンパイラ最適化 全 37 構成）

**評価条件**：`320×180`, `100 spp`, `64 球`（ベンチマーク：`off`/`math` 系 [programs/raytracer/main.rq](../../programs/raytracer/main.rq)、`rand` 分離 [programs/raytracer/main_rand.rq](../../programs/raytracer/main_rand.rq)、アクセラレータ版 [programs/raytracer/main_ar.rq](../../programs/raytracer/main_ar.rq) / コンパイラ：`main` `433679b` PR #66）  
**FPGA**：Digilent Arty A7-100T (`xc7a100tcsg324-1`) / Vivado `search,explore` / 実機測定 `@50 MHz`  
**正当性**：全 37 実測構成および `1920×1080, 500 spp` 描画のすべてにおいて、UART 出力 PPM が C 言語リファレンス実装（[`ref/qmath.h`](../../ref/qmath.h)）と完全一致（`320×180` PPM 画素ボディ `172,800 B`: SHA-256 `75aedea9a2994332`）。

---

## 1. ヘッドライン成果

### ベンチマーク：`320×180, 100 spp, 64 球`（基準：`O0_i` `RV32I` × `-O0`）

| 評価指標 | ベースライン (`O0_i`) | 最速 / 代表構成 | 倍率・改善幅 |
| --- | --- | --- | --- |
| **実機 50 MHz 実行時間** | `24,242.56 s` (`6.7h` / `1,212.13 B` cyc) | **`O3_isect_comb0`** / `O3_isect_pipe1_q0`：**`85.43 s`** (`4.271 B` cyc) | **`283.78x`** (`-99.65%`) |
| **実機 1080p VGA 同時出力** | — | **`O3_isect_comb0_vga`**：**`85.54 s`** (`4.277 B` cyc, `50.63 MHz`) | **`283.42x`**（VGA 差わずか **+0.11 s / +0.13%**） |
| **限界 $F_{\max}$ 換算実時間** | `17,878.00 s` (`5.0h` @ `67.80 MHz`) | **`O3_isect_comb0`** / `_pipe1_q0`：**`81.16 s`** (@ `52.63 MHz`) | **`220.29x`**（VGA 版：`84.47 s`, `211.65x`） |
| **HW 変更ゼロでの `-O3` 効果** | `O0_i`: `5.0h` / `O0_base`: `1.6h` / `O0_isect`: `309.4 s` | `O3_i`: `1.25x` / `O3_base`: `9.23x` / `O3_isect`: `206.54x` (`86.56 s`) | `+Accel` 併用時でも `-O3` が **3.57 倍** 加速 |
| **面積効率 (`Spd/kLUT`)** | `0.620` (`O0_i`) | **`O3_isect_comb0`**：**`12.662`** (`17,398 LUT`) | 小規模最良 `O3_base` (`4.098`) の **3.09 倍** |

### 実機フル HD ショーケース：`1920×1080, 500 spp`（`RV32IM_Zbb_C0_Accel_comb0` × `-O3`）

* **出力画像**：[`docs/eval/raytracer_1080p_500spp.png`](../../docs/eval/raytracer_1080p_500spp.png)
* **実測性能 (`@50 MHz`)**：`768,082,877,755` cycles / `531,231,653,028` instret（**CPI `1.4459`**）/ 実行時間 **`15,361.66 s`（4 時間 16 分 02 秒）**
* **初期構成換算**：`RV32I -O0 @50 MHz` 比（`283.78x`）換算で **約 50.5 日** 相当（`RV32I -O0 @67.8 MHz` 比 `220.29x` 換算で約 `37.2 日`）。

---

## 2. ハードウェア単体リソース・限界 $F_{\max}$ 一覧（24 構成）

出典：[vivado_summary.csv](vivado_summary.csv)（`python3 tools/eval_table.py --hw-csv hw/fpga/vivado_summary.csv` で自動生成）

| Config | CPU LUT | CPU FF | Total LUT | Total FF | BRAM | DSP | WNS@50M (ns) | Fmax (MHz) | Critical Path (Start -> End) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| `RV32I` | 1,614 | 765 | 1,838 | 898 | 64 | 0 | 3.175 | **67.80** | `u_bram/mem_reg_0_0_7/CLKARDCLK` -> `u_cpu/u_datapath/ex_rs2_data_reg[24]/CE` |
| `RV32I_MulOnly_pipe1` | 1,769 | 772 | 2,019 | 905 | 64 | 4 | 2.524 | **67.80** | `u_bram/mem_reg_2_0_1/CLKARDCLK` -> `u_cpu/u_datapath/mem_exec_result_reg[5]/D` |
| `RV32IM_comb1` | 2,120 | 907 | 2,336 | 1,040 | 64 | 4 | 1.131 | **58.82** | `u_bram/mem_reg_2_0_4/CLKARDCLK` -> `u_cpu/u_datapath/gen_m.gen_mul_comb.gen_mul_comb_stall.ex_mul_q_reg[29]/D` |
| `RV32IM_comb0` | 2,202 | 875 | 2,453 | 1,008 | 64 | 4 | 0.497 | **54.79** | `u_bram/mem_reg_3_0_4/CLKARDCLK` -> `u_cpu/u_datapath/mem_exec_result_reg[13]_rep__4/D` |
| `RV32IM_pipe1` | 2,253 | 879 | 2,503 | 1,012 | 64 | 4 | 2.478 | **68.97** | `u_bram/mem_reg_1_0_3/CLKARDCLK` -> `u_cpu/u_datapath/pc_reg[4]_rep__0/D` |
| `RV32IM_Zbb_comb1` | 2,262 | 917 | 2,483 | 1,050 | 64 | 4 | 0.740 | **56.34** | `u_bram/mem_reg_1_0_6/CLKARDCLK` -> `u_cpu/u_datapath/gen_m.gen_mul_comb.gen_mul_comb_stall.ex_mul_q_reg[29]/D` |
| `RV32IM_Zbb_comb0` | 2,260 | 875 | 2,502 | 1,008 | 64 | 4 | 0.563 | **53.33** | `u_bram/mem_reg_1_0_3/CLKARDCLK` -> `u_cpu/u_datapath/mem_exec_result_reg[15]/D` |
| `RV32IM_Zbb_pipe1` | 2,315 | 879 | 2,557 | 1,012 | 64 | 4 | 1.640 | **66.67** | `u_bram/mem_reg_0_0_5/CLKARDCLK` -> `u_cpu/u_datapath/pc_reg[10]_rep__0/D` |
| `RV32IM_Zbb_Rand_comb1` | 2,353 | 949 | 2,572 | 1,082 | 64 | 4 | 0.710 | **57.14** | `u_bram/mem_reg_3_0_7/CLKARDCLK` -> `u_cpu/u_datapath/gen_m.gen_mul_comb.gen_mul_comb_stall.ex_mul_q_reg[29]/D` |
| `RV32IM_Zbb_Rand_pipe1` | 2,402 | 916 | 2,622 | 1,049 | 64 | 4 | 1.046 | **65.57** | `u_bram/mem_reg_2_0_0/CLKARDCLK` -> `u_cpu/u_datapath/pc_reg[29]/D` |
| `RV32IM_Zbb_QmulSqrt_pipe1` | 2,626 | 1,008 | 2,843 | 1,142 | 64 | 8 | 1.270 | **65.57** | `u_cpu/u_datapath/gen_custom0.u_custom0/gen_qsqrt.u_qsqrt/rem_reg[0]/C` -> `u_cpu/u_datapath/gen_custom0.u_custom0/gen_qsqrt.u_qsqrt/root_reg[0]/D` |
| `RV32IM_Zbb_MathOnly_pipe1` | 4,166 | 1,475 | 4,384 | 1,610 | 64.5 | 16 | 0.988 | **57.97** | `u_bram/mem_reg_1_0_0/CLKARDCLK` -> `u_cpu/u_datapath/gen_custom0.u_custom0/gen_qrcp.u_qrcp/z0_q_reg/ADDRARDADDR[8]` |
| `RV32IM_Zbb_C0_comb1` | 4,222 | 1,526 | 4,447 | 1,661 | 64.5 | 16 | 0.698 | **55.56** | `u_cpu/u_datapath/gen_custom0.u_custom0/gen_qrsqrt.u_qrsqrt/state_reg[0]/C` -> `u_cpu/u_datapath/gen_custom0.u_custom0/gen_qrsqrt.u_qrsqrt/q_final_reg[25]/D` |
| `RV32IM_Zbb_C0_comb0` | 4,214 | 1,464 | 4,439 | 1,598 | 64.5 | 16 | 0.052 | **54.05** | `u_cpu/u_datapath/gen_custom0.u_custom0/gen_qrsqrt.u_qrsqrt/state_reg[0]/C` -> `u_cpu/u_datapath/gen_custom0.u_custom0/gen_qrsqrt.u_qrsqrt/q_final_reg[25]/D` |
| `RV32IM_Zbb_C0_pipe1` | 4,264 | 1,507 | 4,481 | 1,642 | 64.5 | 16 | 0.917 | **56.34** | `u_bram/mem_reg_1_0_3/CLKARDCLK` -> `u_cpu/u_datapath/gen_custom0.u_custom0/gen_qrcp.u_qrcp/z0_q_reg/ADDRARDADDR[8]` |
| `RV32IM_Zbb_C0_pipe1_q0` | 4,290 | 1,488 | 4,516 | 1,622 | 64.5 | 16 | 0.598 | **55.56** | `u_cpu/u_datapath/gen_custom0.u_custom0/gen_qrsqrt.u_qrsqrt/a_q_reg[7]/C` -> `u_cpu/u_datapath/gen_custom0.u_custom0/gen_qrsqrt.u_qrsqrt/q_final_reg[25]/D` |
| `RV32IM_Zbb_Rand_Accel_pipe1` | 15,480 | 17,089 | 15,689 | 17,222 | 64 | 180 | 0.052 | **54.79** | `u_cpu/u_datapath/gen_sphere_accel.u_sphere_accel/gen_lane[0].gen_sqrt[11].sq_neg_b_reg[12][1]__0/C` -> `u_cpu/u_datapath/gen_sphere_accel.u_sphere_accel/closest_reg_reg[1]/D` |
| `RV32IM_Zbb_C0_Accel_comb1` | 17,367 | 17,695 | 17,576 | 17,830 | 64.5 | 192 | 0.155 | **54.05** | `u_cpu/u_datapath/gen_sphere_accel.u_sphere_accel/gen_lane[3].gen_sqrt[11].sq_q_reg[12][1]/C` -> `u_cpu/u_datapath/gen_sphere_accel.u_sphere_accel/best_idx_reg_reg[1]/CE` |
| `RV32IM_Zbb_C0_Accel_comb0` | 17,398 | 17,639 | 17,609 | 17,773 | 64.5 | 192 | 0.054 | **52.63** | `u_bram/mem_reg_1_0_0/CLKARDCLK` -> `u_cpu/u_datapath/mem_exec_result_reg[5]_rep__1/D` |
| `RV32IM_Zbb_C0_Accel_pipe1` | 17,395 | 17,659 | 17,604 | 17,794 | 64.5 | 192 | 0.602 | **54.79** | `u_cpu/u_datapath/gen_sphere_accel.u_sphere_accel/gen_lane[3].gen_sqrt[11].sq_q_reg[12][1]/C` -> `u_cpu/u_datapath/gen_sphere_accel.u_sphere_accel/closest_reg_reg[25]/CE` |
| `RV32IM_Zbb_C0_Accel_pipe1_q0` | 17,405 | 17,641 | 17,614 | 17,775 | 64.5 | 192 | 0.388 | **52.63** | `u_cpu/u_datapath/gen_sphere_accel.u_sphere_accel/gen_lane[2].gen_sqrt[11].sq_q_reg[12][1]/C` -> `u_cpu/u_datapath/gen_sphere_accel.u_sphere_accel/best_idx_reg_reg[2]/CE` |
| `RV32IM_Zbb_C0_Accel_comb1_VGA` | 17,465 | 17,698 | 17,882 | 18,016 | 113.5 | 195 | 0.161 | **54.05** | `u_cpu/u_datapath/gen_sphere_accel.u_sphere_accel/gen_lane[3].gen_sqrt[11].sq_q_reg[12][1]/C` -> `u_cpu/u_datapath/gen_sphere_accel.u_sphere_accel/closest_reg_reg[13]/CE` |
| `RV32IM_Zbb_C0_Accel_comb0_VGA` | 17,580 | 17,652 | 17,992 | 17,969 | 113.5 | 195 | 0.255 | **50.63** | `u_cpu/u_datapath/gen_sphere_accel.u_sphere_accel/gen_lane[2].gen_sqrt[11].sq_q_reg[12][1]/C` -> `u_cpu/u_datapath/gen_sphere_accel.u_sphere_accel/best_idx_reg_reg[2]/CE` |
| `RV32IM_Zbb_C0_Accel_pipe1_VGA` | 17,511 | 17,673 | 17,916 | 18,001 | 113.5 | 195 | 0.222 | **52.63** | `u_cpu/u_datapath/gen_sphere_accel.u_sphere_accel/gen_lane[2].gen_sqrt[11].sq_q_reg[12][0]/C` -> `u_cpu/u_datapath/gen_sphere_accel.u_sphere_accel/best_idx_reg_reg[2]/CE` |

---

## 3. HW × SW 実機ベンチマーク全 37 構成一覧

出典：[cycles_template.csv](cycles_template.csv) × [vivado_summary.csv](vivado_summary.csv) → `build/eval_summary.csv`

<!-- Baseline: O0_i, Fixed Clock: 50 MHz -->
| Label | Opt | HW Config | Cycles | CPI | Time@50M (s) | Spd@50M | Fmax (MHz) | Time@Fmax (s) | Spd@Fmax | CPU LUT | DSP | Spd/kLUT | Spd/DSP |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| O0_i | -O0 | `RV32I` | 1,212,128,232,873 | 1.446 | 24242.56 | 1.00x | 67.80 | 17878.00 | **1.00x** | 1,614 | 0 | 0.620 | - |
| O1_i | -O1 | `RV32I` | 1,138,084,058,770 | 1.455 | 22761.68 | 1.07x | 67.80 | 16785.90 | **1.07x** | 1,614 | 0 | 0.660 | - |
| O2_i | -O2 | `RV32I` | 1,007,747,483,843 | 1.459 | 20154.95 | 1.20x | 67.80 | 14863.53 | **1.20x** | 1,614 | 0 | 0.745 | - |
| O3_i | -O3 | `RV32I` | 966,622,364,926 | 1.449 | 19332.45 | 1.25x | 67.80 | 14256.97 | **1.25x** | 1,614 | 0 | 0.777 | - |
| O0_base | -O0 | `RV32IM_pipe1` | 396,553,056,648 | 1.473 | 7931.06 | 3.06x | 68.97 | 5749.65 | **3.11x** | 2,253 | 4 | 1.380 | 0.777 |
| O1_base | -O1 | `RV32IM_pipe1` | 325,699,780,582 | 1.510 | 6514.00 | 3.72x | 68.97 | 4722.34 | **3.79x** | 2,253 | 4 | 1.680 | 0.946 |
| O2_base | -O2 | `RV32IM_pipe1` | 177,820,189,130 | 1.526 | 3556.40 | 6.82x | 68.97 | 2578.23 | **6.93x** | 2,253 | 4 | 3.078 | 1.734 |
| O3_base | -O3 | `RV32IM_pipe1` | 133,562,936,704 | 1.466 | 2671.26 | 9.08x | 68.97 | 1936.54 | **9.23x** | 2,253 | 4 | 4.098 | 2.308 |
| O0_zbb | -O0 | `RV32IM_Zbb_pipe1` | 390,191,008,339 | 1.463 | 7803.82 | 3.11x | 66.67 | 5852.57 | **3.05x** | 2,315 | 4 | 1.320 | 0.764 |
| O1_zbb | -O1 | `RV32IM_Zbb_pipe1` | 319,337,732,327 | 1.498 | 6386.75 | 3.80x | 66.67 | 4789.83 | **3.73x** | 2,315 | 4 | 1.612 | 0.933 |
| O2_zbb | -O2 | `RV32IM_Zbb_pipe1` | 171,359,792,182 | 1.508 | 3427.20 | 7.07x | 66.67 | 2570.27 | **6.96x** | 2,315 | 4 | 3.005 | 1.739 |
| O3_zbb | -O3 | `RV32IM_Zbb_pipe1` | 128,547,740,604 | 1.449 | 2570.95 | 9.43x | 66.67 | 1928.12 | **9.27x** | 2,315 | 4 | 4.005 | 2.318 |
| O0_math | -O0 | `RV32IM_Zbb_MathOnly_pipe1` | 315,539,663,048 | 1.379 | 6310.79 | 3.84x | 57.97 | 5443.15 | **3.28x** | 4,166 | 16 | 0.788 | 0.205 |
| O1_math | -O1 | `RV32IM_Zbb_MathOnly_pipe1` | 245,224,298,270 | 1.396 | 4904.49 | 4.94x | 57.97 | 4230.19 | **4.23x** | 4,166 | 16 | 1.014 | 0.264 |
| O2_math | -O2 | `RV32IM_Zbb_MathOnly_pipe1` | 94,053,196,005 | 1.392 | 1881.06 | 12.89x | 57.97 | 1622.45 | **11.02x** | 4,166 | 16 | 2.645 | 0.689 |
| O3_math | -O3 | `RV32IM_Zbb_MathOnly_pipe1` | 70,332,544,678 | 1.278 | 1406.65 | 17.23x | 57.97 | 1213.26 | **14.74x** | 4,166 | 16 | 3.537 | 0.921 |
| O0_rand | -O0 | `RV32IM_Zbb_C0_pipe1` | 301,774,901,969 | 1.382 | 6035.50 | 4.02x | 56.34 | 5356.32 | **3.34x** | 4,264 | 16 | 0.783 | 0.209 |
| O1_rand | -O1 | `RV32IM_Zbb_C0_pipe1` | 239,781,293,101 | 1.401 | 4795.63 | 5.06x | 56.34 | 4255.97 | **4.20x** | 4,264 | 16 | 0.985 | 0.263 |
| O2_rand | -O2 | `RV32IM_Zbb_C0_pipe1` | 92,317,600,229 | 1.400 | 1846.35 | 13.13x | 56.34 | 1638.58 | **10.91x** | 4,264 | 16 | 2.559 | 0.682 |
| O3_rand | -O3 | `RV32IM_Zbb_C0_pipe1` | 68,962,235,220 | 1.283 | 1379.24 | 17.58x | 56.34 | 1224.04 | **14.61x** | 4,264 | 16 | 3.425 | 0.913 |
| O0_isect | -O0 | `RV32IM_Zbb_C0_Accel_pipe1` | 16,951,787,204 | 1.444 | 339.04 | 71.50x | 54.79 | 309.40 | **57.78x** | 17,395 | 192 | 3.322 | 0.301 |
| O1_isect | -O1 | `RV32IM_Zbb_C0_Accel_pipe1` | 12,617,047,910 | 1.502 | 252.34 | 96.07x | 54.79 | 230.28 | **77.64x** | 17,395 | 192 | 4.463 | 0.404 |
| O2_isect | -O2 | `RV32IM_Zbb_C0_Accel_pipe1` | 5,591,196,790 | 1.648 | 111.82 | 216.79x | 54.79 | 102.05 | **175.19x** | 17,395 | 192 | 10.071 | 0.912 |
| O3_isect | -O3 | `RV32IM_Zbb_C0_Accel_pipe1` | 4,742,611,977 | 1.606 | 94.85 | 255.58x | 54.79 | 86.56 | **206.54x** | 17,395 | 192 | 11.873 | 1.076 |
| O3_base_comb1 | -O3 | `RV32IM_comb1` | 121,165,039,920 | 1.329 | 2423.30 | 10.00x | 58.82 | 2059.93 | **8.68x** | 2,120 | 4 | 4.094 | 2.170 |
| O3_base_comb0 | -O3 | `RV32IM_comb0` | 108,767,143,136 | 1.193 | 2175.34 | 11.14x | 54.79 | 1985.16 | **9.01x** | 2,202 | 4 | 4.090 | 2.251 |
| O3_zbb_comb1 | -O3 | `RV32IM_Zbb_comb1` | 116,508,528,196 | 1.313 | 2330.17 | 10.40x | 56.34 | 2067.95 | **8.65x** | 2,262 | 4 | 3.822 | 2.161 |
| O3_zbb_comb0 | -O3 | `RV32IM_Zbb_comb0` | 104,469,315,788 | 1.177 | 2089.39 | 11.60x | 53.33 | 1958.92 | **9.13x** | 2,260 | 4 | 4.038 | 2.282 |
| O3_rand_comb1 | -O3 | `RV32IM_Zbb_C0_comb1` | 68,962,235,220 | 1.283 | 1379.24 | 17.58x | 55.56 | 1241.22 | **14.40x** | 4,222 | 16 | 3.412 | 0.900 |
| O3_rand_comb0 | -O3 | `RV32IM_Zbb_C0_comb0` | 64,508,088,191 | 1.200 | 1290.16 | 18.79x | 54.05 | 1193.49 | **14.98x** | 4,214 | 16 | 3.555 | 0.936 |
| O3_rand_pipe1_q0 | -O3 | `RV32IM_Zbb_C0_pipe1_q0` | 64,508,088,191 | 1.200 | 1290.16 | 18.79x | 55.56 | 1161.05 | **15.40x** | 4,290 | 16 | 3.589 | 0.962 |
| O3_isect_comb1 | -O3 | `RV32IM_Zbb_C0_Accel_comb1` | 4,742,611,977 | 1.606 | 94.85 | 255.58x | 54.05 | 87.74 | **203.75x** | 17,367 | 192 | 11.732 | 1.061 |
| O3_isect_comb0 | -O3 | `RV32IM_Zbb_C0_Accel_comb0` | 4,271,361,503 | 1.446 | 85.43 | 283.78x | 52.63 | 81.16 | **220.29x** | 17,398 | 192 | 12.662 | 1.147 |
| O3_isect_pipe1_q0 | -O3 | `RV32IM_Zbb_C0_Accel_pipe1_q0` | 4,271,361,503 | 1.446 | 85.43 | 283.78x | 52.63 | 81.16 | **220.29x** | 17,405 | 192 | 12.656 | 1.147 |
| O3_isect_comb1_vga | -O3 | `RV32IM_Zbb_C0_Accel_comb1_VGA` | 4,748,026,647 | 1.605 | 94.96 | 255.29x | 54.05 | 87.85 | **203.52x** | 17,465 | 195 | 11.653 | 1.044 |
| O3_isect_comb0_vga | -O3 | `RV32IM_Zbb_C0_Accel_comb0_VGA` | 4,276,776,173 | 1.446 | 85.54 | 283.42x | 50.63 | 84.47 | **211.65x** | 17,580 | 195 | 12.039 | 1.085 |
| O3_isect_pipe1_vga | -O3 | `RV32IM_Zbb_C0_Accel_pipe1_VGA` | 4,748,026,647 | 1.605 | 94.96 | 255.29x | 52.63 | 90.22 | **198.17x** | 17,511 | 195 | 11.317 | 1.016 |

---

## 4. 主要な評価結果と考察

### (1) HW 機能追加の切り分け：面積と $F_{\max}$ のボトルネック特定
* **M 拡張の内訳 (`RV32I` → `RV32I_MulOnly_pipe1` → `RV32IM_pipe1`)**：乗算器のみの追加は **+155 LUT / +4 DSP** で $F_{\max}$ (`67.80 MHz`) を維持し、残る **+484 LUT** は除算器 (`DIV`) 由来。`3段パイプライン乗算` により `RV32IM_pipe1` (`68.97 MHz`) は `RV32I` (`67.80 MHz`) と同等の `68–69 MHz` 帯（256 KB BRAM 読出し→フォワーディング→分岐経路が律速）を維持する。
* **`custom-0` の律速要因**：`qmul + qsqrt` まで（`2,626 LUT`, `8 DSP`）は `65.57 MHz` を維持する一方、**`qrcp` / `qrsqrt` を追加した `+Math` 段で `65.57 → 57.97 MHz`（−7.6 MHz）へ急落**する（LUT テーブル参照 `z0_q` と反復状態遷移パスが律速）。
* **専用アクセラレータ (`+Accel`) と `+VGA`**：`64` 球並列交差判定のため LUT は `RV32IM` の約 **7.7 倍**（`17,395` LUT）、DSP は **192 個**へ増加するが、19 段の深いパイプライン化によりクリティカルパスが `sphere_accel` 内部へ移っても **$F_{\max}$ 低下をわずか `−1.55 MHz`（`56.34 → 54.79 MHz`）** に抑制。`+VGA` ではフレームバッファ用に BRAM が `64.5 → 113.5`（**+49 BRAM**）へ増え、配線混雑でさらに `−2.2 MHz` 下がる。

### (2) 対照的な 2 つの逆転反例：`+Zbb` と `+Rand`（50 MHz 固定 vs 限界 $F_{\max}$）
* **`+Zbb`（対 `RV32IM`）— 最適化で「敗北 → 逆転勝利」**：50 MHz 固定では `-O0`〜`-O3` すべてで `+1.6%`〜`+3.9%` 高速だが、$F_{\max}$ が `68.97 → 66.67 MHz`（**−3.3%**）下がるため、`-O0`（**−1.8%**, `3.11x → 3.05x`）と `-O1`（**−1.4%**）では限界 $F_{\max}$ 実効性能が低下する。しかし `-O2`・`-O3` でレジスタ割り当てが効くとメモリアクセスが減って `Zbb` 命令比率が上がり、**`+0.3%` / `+0.4%` へ逆転勝利**する。
* **`+Rand`（対 `+Math`）— 最適化で「勝利 → 逆に敗北」**：50 MHz 固定では一貫して `+1.9%`〜`+4.6%` 高速だが、$F_{\max}$ が `57.97 → 56.34 MHz`（**−2.8%**）低下する。`-O0` では `+1.6%` 勝つものの、コンパイラのインライン展開＋レジスタ割り当てがソフト乱数コストを約 9 割削減（`13.76 B → 1.37 B` cycles = 全体 `70.3 B` の **約 2%**）するため、`-O1`〜`-O3` では $F_{\max}$ 低下を補えず **−0.6%〜−1.0% へ転落**する。
* **統合後の再逆転**：同じ乱数削減量（`1.37 B` cycles）でも、`+Accel` 導入で全体が `4.27 B` cycles まで縮むと **乱数処理の比重は約 24%** となり、さらに最長パスもアクセラレータ側へ移っているため、最終構成では HW `qrand` が再び必須となる（部分最適 ≠ 全体最適）。

### (3) 乗算器 3 方式のトレードオフ逆転（`-O3`, 限界 $F_{\max}$ 実時間）
* **乗算器律速の領域（`RV32IM`, `+Zbb`）**：乗算回路が最長パスのため、`3-Stage Pipe` 化により $F_{\max}$ が **+13〜14 MHz** 伸び（`54.8→69.0 MHz`, `53.3→66.7 MHz`）、2 サイクルのストール増を上回って **`3-Stage Mul` が最速**（1-Stall 比 `94.0%`, `93.2%`）。
* **他演算器律速の領域（`+Math+Rand`, `+Accel`, `+VGA`）**：最長パスが `qrcp/qrsqrt` や `sphere_accel` 側へ移動して $F_{\max}$ が `52〜56 MHz` で頭打ちになるため、乗算器パイプライン化の周波数利点が消滅し、ストールのない **`0-Stall Mul`（`_comb0`）が逆転最速**（1-Stall 比 **`96.2%`**, **`92.5%`**, **`96.2%`**；また `+Math+Rand` では `RV32M mul` を使わず `qmul` のみ 0 ストール化した `_pipe1_q0` が `1,161.05 s` で最速）。

### (4) 全 37 構成のパレート面積効率と相乗効果
* 全 37 構成を `CPU LUT 数 × 限界 Fmax 高速化倍率` 空間へプロットすると、左上のパレート最適境界はすべて **`-O3`** 構成が占める。
* 小規模構成では `RV32IM (-O3)` が **`4.1×/kLUT`** と高効率で、`+Math/+Rand (-O3)` では一旦 **`3.6×/kLUT`** へ下がるが、`+Accel (0-Stall, -O3)` により **`220×`（`12.7×/kLUT`）** で性能・面積効率ともに全構成中トップへ到達する。

---

## 5. 生成済みグラフ & 再生成コマンド

[`docs/eval/charts/`](../../docs/eval/charts/) 配下に全 6 種（英語表記・`1920×1080` PNG）を収録しています：

1. [`01_opt_x_hw_speedup.png`](../../docs/eval/charts/01_opt_x_hw_speedup.png) — 50 MHz 固定動作時の高速化倍率（HW 構成 × `-O0〜-O3`）
2. [`01b_opt_x_hw_speedup_fmax.png`](../../docs/eval/charts/01b_opt_x_hw_speedup_fmax.png) — 限界 $F_{\max}$ 換算時の高速化倍率（HW 構成 × `-O0〜-O3`）
3. [`02_counterexamples_fmax.png`](../../docs/eval/charts/02_counterexamples_fmax.png) — 反例①・②：`+Zbb` / `+Rand` における 50 MHz 固定 vs 限界 $F_{\max}$ の速度変化率逆転
4. [`03_mul_tradeoff_reversal.png`](../../docs/eval/charts/03_mul_tradeoff_reversal.png) — `-O3` 乗算器 3 方式（`0-Stall` / `1-Stall` / `3-Stage Pipe`）の限界 $F_{\max}$ と相対実行時間逆転
5. [`04_hw_fmax_and_area_ladder.png`](../../docs/eval/charts/04_hw_fmax_and_area_ladder.png) — 厳密累積 8 構成の限界 $F_{\max}$ および LUT / DSP / BRAM 推移
6. [`05_pareto_lut_vs_speedup.png`](../../docs/eval/charts/05_pareto_lut_vs_speedup.png) — 全 37 構成の CPU LUT 数 vs 限界 $F_{\max}$ 高速化倍率

| | |
| :---: | :---: |
| ![Speedup at Fixed 50MHz](../../docs/eval/charts/01_opt_x_hw_speedup.png) | ![Speedup at Fmax](../../docs/eval/charts/01b_opt_x_hw_speedup_fmax.png) |
| ![Counterexamples](../../docs/eval/charts/02_counterexamples_fmax.png) | ![Multiplier Tradeoff](../../docs/eval/charts/03_mul_tradeoff_reversal.png) |
| ![HW Fmax and Area](../../docs/eval/charts/04_hw_fmax_and_area_ladder.png) | ![Pareto All 37](../../docs/eval/charts/05_pareto_lut_vs_speedup.png) |

### 再集計・グラフ一括再生成コマンド

```sh
python3 tools/eval_table.py --hw-csv hw/fpga/vivado_summary.csv --cycles hw/fpga/cycles_template.csv --baseline O0_i --out-csv build/eval_summary.csv
.venv/bin/python tools/plot_eval.py --summary build/eval_summary.csv --hw-csv hw/fpga/vivado_summary.csv --out-dir docs/eval/charts
```
