#!/usr/bin/env python3
"""Generate clean, objective matplotlib + seaborn charts (1920x1080)."""

import argparse
import csv
import os
import sys

# Ensure matplotlib uses a writable config/cache directory inside sandboxes.
if "MPLCONFIGDIR" not in os.environ:
    _default_mpl = os.path.join(os.path.expanduser("~"), ".config", "matplotlib")
    if not (os.path.isdir(_default_mpl) and os.access(_default_mpl, os.W_OK)):
        os.environ["MPLCONFIGDIR"] = "/tmp/mplconfig"
        os.makedirs(os.environ["MPLCONFIGDIR"], exist_ok=True)

import matplotlib

matplotlib.use("Agg")

import matplotlib.font_manager as fm
import matplotlib.pyplot as plt
import numpy as np
import seaborn as sns
from matplotlib.lines import Line2D
from matplotlib.patches import Patch

NOTO_JP_PATHS = [
    "/usr/share/fonts/google-noto-sans-jp-fonts/NotoSansJP-Regular.otf",
    "/usr/share/fonts/google-noto-sans-jp-fonts/NotoSansJP-Medium.otf",
    "/usr/share/fonts/google-noto-sans-jp-fonts/NotoSansJP-Bold.otf",
]


def load_csv(path):
    with open(path, newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def setup_style():
    for path in NOTO_JP_PATHS:
        if os.path.isfile(path):
            fm.fontManager.addfont(path)

    sns.set_theme(style="whitegrid")
    plt.rcParams.update(
        {
            "font.family": "sans-serif",
            "font.sans-serif": ["Noto Sans JP", "Harano Aji Gothic", "DejaVu Sans"],
            "axes.unicode_minus": False,
            "patch.edgecolor": "none",
            "patch.linewidth": 0.0,
            "patch.force_edgecolor": False,
            "axes.edgecolor": "#94a3b8",
            "axes.linewidth": 1.0,
            "grid.color": "#e2e8f0",
            "grid.linewidth": 0.8,
            "axes.titlesize": 17,
            "axes.titleweight": "bold",
            "axes.titlepad": 12,
            "axes.titlecolor": "#0f172a",
            "axes.labelsize": 13.5,
            "axes.labelweight": "bold",
            "axes.labelcolor": "#1e293b",
            "xtick.labelsize": 11.5,
            "ytick.labelsize": 11.5,
            "legend.frameon": False,
            "legend.fontsize": 11.5,
            "figure.facecolor": "white",
            "axes.facecolor": "white",
            "savefig.dpi": 150,
        }
    )


def save_figure(fig, out_dir, stem, dpi, save_svg):
    os.makedirs(out_dir, exist_ok=True)
    png_path = os.path.join(out_dir, f"{stem}.png")
    fig.savefig(png_path, dpi=dpi)
    paths = [png_path]
    if save_svg:
        svg_path = os.path.join(out_dir, f"{stem}.svg")
        fig.savefig(svg_path)
        paths.append(svg_path)
    plt.close(fig)
    return paths


def fmt_spd(spd):
    """Format speedup ratio cleanly with adaptive precision."""
    if spd >= 100.0:
        return f"{spd:.0f}×"
    if spd >= 10.0:
        return f"{spd:.1f}×"
    return f"{spd:.2f}×"


def fmt_time(sec):
    """Format execution duration compactly to avoid adjacent-bar collisions."""
    if sec >= 3600.0:
        return f"{sec / 3600.0:.1f}h"
    if sec >= 600.0:
        return f"{sec / 60.0:.0f}m"
    if sec >= 120.0:
        return f"{sec / 60.0:.1f}m"
    if sec >= 100.0:
        return f"{sec:.0f}s"
    return f"{sec:.1f}s"


# ---------------------------------------------------------------------------
# Chart 1 / 1b: Speedup (50 MHz Fixed or at Fmax)
# ---------------------------------------------------------------------------
def chart_opt_x_hw(by_lbl, mode="sim"):
    """Plot log-scale speedup across 7 HW tiers and 4 compiler optimization levels."""
    fig, ax = plt.subplots(figsize=(12.8, 7.2))
    sns.despine(ax=ax, top=True, right=True)

    is_fmax = mode == "fmax"
    spd_key = "spd_fmax" if is_fmax else "spd_sim"
    time_key = "t_fmax_s" if is_fmax else "t_sim_s"
    base_fmax = float(by_lbl["O0_i"]["fmax_mhz"])

    title = (
        "Speedup at Fmax (HW Configuration × Compiler Optimization)"
        if is_fmax
        else "Speedup at Fixed 50 MHz (HW Configuration × Compiler Optimization)"
    )
    ylabel = (
        f"Speedup (vs. RV32I -O0 @{base_fmax:.1f} MHz, log scale)"
        if is_fmax
        else "Speedup (vs. RV32I -O0, log scale)"
    )
    groups = [
        ("RV32I", ["O0_i", "O1_i", "O2_i", "O3_i"], False),
        ("RV32IM\n(3-Stage Mul)", ["O0_base", "O1_base", "O2_base", "O3_base"], False),
        ("RV32IM\n+ Zbb\n(3-Stage Mul)", ["O0_zbb", "O1_zbb", "O2_zbb", "O3_zbb"], False),
        ("RV32IM + Zbb\n+ Math\n(3-Stage Mul)", ["O0_math", "O1_math", "O2_math", "O3_math"], False),
        ("RV32IM + Zbb\n+ Math + Rand\n(3-Stage Mul)", ["O0_rand", "O1_rand", "O2_rand", "O3_rand"], False),
        ("RV32IM + Zbb\n+ Math + Rand\n+ Accel (3-Stage Mul)", ["O0_isect", "O1_isect", "O2_isect", "O3_isect"], False),
        ("RV32IM + Zbb\n+ Math + Rand\n+ Accel (0-Stall Mul)", ["O3_isect_comb0", "O3_isect_comb0_vga"], True),
    ]

    opt_palette = {
        "-O0": "#94a3b8",
        "-O1": "#60a5fa",
        "-O2": "#2563eb",
        "-O3": "#1e3a8a",
    }
    group_centers = [0.0, 1.15, 2.30, 3.45, 4.60, 5.75, 6.72]
    bar_w = 0.168
    step = 0.236

    if is_fmax:
        ax.axhline(1.0, color="#475569", ls="--", lw=1.0, zorder=2)
    ax.axvline(6.27, color="#cbd5e1", ls="--", lw=1.2, zorder=1)

    for gx, (_, labels, is_final) in zip(group_centers, groups):
        n = len(labels)
        offsets = (np.arange(n) - (n - 1) / 2.0) * (0.29 if is_final else step)
        for idx, (dx, lbl) in enumerate(zip(offsets, labels)):
            row = by_lbl[lbl]
            spd = float(row[spd_key])
            opt = row["opt"]
            if is_final:
                color = "#dc2626" if idx == 0 else "#7c3aed"
            else:
                color = opt_palette[opt]

            x = gx + dx
            ax.bar(x, spd, width=bar_w, color=color, edgecolor="none", linewidth=0.0, zorder=3)
            is_neg = is_fmax and spd < 1.0
            is_bold = is_final or opt == "-O3" or is_neg
            lbl_col = "#dc2626" if is_neg else (color if (is_final or opt == "-O3") else "#334155")
            dur = fmt_time(float(row[time_key]))
            ax.annotate(
                fmt_spd(spd),
                xy=(x, spd),
                xytext=(0, 11.8),
                textcoords="offset points",
                ha="center",
                va="bottom",
                fontsize=7.8,
                fontweight="bold" if is_bold else "normal",
                color=lbl_col,
            )
            ax.annotate(
                f"({dur})",
                xy=(x, spd),
                xytext=(0, 2.5),
                textcoords="offset points",
                ha="center",
                va="bottom",
                fontsize=6.8,
                color="#475569" if is_final else "#64748b",
            )

    ax.set_yscale("log")
    ax.set_ylim(0.78, 420 if is_fmax else 560)
    yticks = [1, 2, 5, 10, 20, 50, 100, 200] if is_fmax else [1, 2, 5, 10, 20, 50, 100, 200, 300]
    ax.set_yticks(yticks)
    ax.set_yticklabels([f"{y}×" for y in yticks])
    ax.yaxis.set_minor_locator(plt.NullLocator())
    ax.yaxis.set_minor_formatter(plt.NullFormatter())
    ax.yaxis.grid(True, which="major", zorder=0)
    ax.xaxis.grid(False)

    ax.set_xlim(-0.55, 7.18)
    ax.set_xticks(group_centers)
    ax.set_xticklabels([g[0] for g in groups], fontsize=9.3)
    ax.set_ylabel(ylabel)

    fig.suptitle(title, fontsize=17, fontweight="bold", color="#0f172a", y=0.955)
    handles = [
        Patch(facecolor=opt_palette["-O0"], edgecolor="none", label="-O0"),
        Patch(facecolor=opt_palette["-O1"], edgecolor="none", label="-O1"),
        Patch(facecolor=opt_palette["-O2"], edgecolor="none", label="-O2"),
        Patch(facecolor=opt_palette["-O3"], edgecolor="none", label="-O3"),
        Patch(facecolor="#dc2626", edgecolor="none", label="-O3 (0-Stall Mul)"),
        Patch(facecolor="#7c3aed", edgecolor="none", label="-O3 (0-Stall Mul +VGA)"),
    ]
    fig.legend(
        handles=handles,
        loc="upper center",
        bbox_to_anchor=(0.5, 0.90),
        ncol=6,
        handlelength=1.2,
        columnspacing=1.4,
    )
    fig.subplots_adjust(left=0.072, right=0.988, top=0.82, bottom=0.16)
    return fig


# ---------------------------------------------------------------------------
# Chart 2: Relative Speed Change from ISA Extensions (Fixed 50 MHz vs. At Fmax)
# ---------------------------------------------------------------------------
def chart_counterexamples(by_lbl):
    """Plot speed changes from Zbb (vs RV32IM) and Rand (vs Math) at 50 MHz vs Fmax."""
    fig, (ax_l, ax_r) = plt.subplots(
        1,
        2,
        figsize=(12.8, 7.2),
        gridspec_kw={"width_ratios": [1, 1], "wspace": 0.20},
    )

    c_50m = "#2563eb"
    c_fmax = "#0d9488"
    c_neg_lbl = "#dc2626"
    opts = ["-O0", "-O1", "-O2", "-O3"]

    def draw_div_panel(ax, title, ref_suffix, tgt_suffix, ylim):
        sns.despine(ax=ax, top=True, right=True)
        w = 0.31
        gap = 0.03
        xs = np.arange(len(opts))
        ax.axhline(0.0, color="#334155", lw=1.2, zorder=2)

        for x, opt in zip(xs, opts):
            prefix = opt.replace("-", "")
            ref_r = by_lbl[f"{prefix}_{ref_suffix}"]
            tgt_r = by_lbl[f"{prefix}_{tgt_suffix}"]
            p50 = (float(ref_r["t_sim_s"]) / float(tgt_r["t_sim_s"]) - 1.0) * 100.0
            pfm = (float(ref_r["t_fmax_s"]) / float(tgt_r["t_fmax_s"]) - 1.0) * 100.0

            x1 = x - w / 2 - gap / 2
            x2 = x + w / 2 + gap / 2
            ax.bar(x1, p50, width=w, color=c_50m, edgecolor="none", linewidth=0.0, zorder=3)
            ax.bar(x2, pfm, width=w, color=c_fmax, edgecolor="none", linewidth=0.0, zorder=3)

            ax.annotate(
                f"{p50:+.1f}%",
                xy=(x1, p50),
                xytext=(0, 4.0),
                textcoords="offset points",
                ha="center",
                va="bottom",
                fontsize=9.8,
                fontweight="bold",
                color="#1d4ed8",
            )
            lbl_col = c_neg_lbl if pfm < 0.0 else c_fmax
            ax.annotate(
                f"{pfm:+.1f}%",
                xy=(x2, pfm),
                xytext=(0.0, -4.5 if pfm < 0 else 4.0),
                textcoords="offset points",
                ha="center",
                va="top" if pfm < 0 else "bottom",
                fontsize=9.8,
                fontweight="bold",
                color=lbl_col,
            )

        ax.set_ylim(*ylim)
        ax.set_xlim(-0.55, len(opts) - 0.45)
        ax.set_xticks(xs)
        ax.set_xticklabels(opts)
        ax.xaxis.grid(False)
        ax.yaxis.grid(True, zorder=0)
        ax.set_title(title, fontsize=14, pad=10)

    draw_div_panel(ax_l, "RV32IM + Zbb (vs. RV32IM)", "base", "zbb", (-2.8, 5.8))
    ax_l.set_ylabel("Speed Change vs. Prior Tier (%)")
    draw_div_panel(ax_r, "+ Rand (vs. RV32IM + Zbb + Math)", "math", "rand", (-2.8, 5.8))

    fig.suptitle(
        "Relative Speed Change from ISA Extensions (Fixed 50 MHz vs. At Fmax)",
        fontsize=17,
        fontweight="bold",
        color="#0f172a",
        y=0.955,
    )
    handles = [
        Patch(facecolor=c_50m, edgecolor="none", label="Fixed 50 MHz"),
        Patch(facecolor=c_fmax, edgecolor="none", label="At Fmax"),
    ]
    fig.legend(
        handles=handles,
        loc="upper center",
        bbox_to_anchor=(0.5, 0.90),
        ncol=2,
        handlelength=1.2,
        columnspacing=2.0,
    )
    fig.subplots_adjust(left=0.08, right=0.97, top=0.79, bottom=0.10, wspace=0.20)
    return fig


# ---------------------------------------------------------------------------
# Chart 3: Fmax and Relative Execution Time by Multiplier Design (-O3)
# ---------------------------------------------------------------------------
def chart_mul_tradeoff(by_lbl):
    fig, (ax_top, ax_bot) = plt.subplots(
        2,
        1,
        figsize=(12.8, 7.2),
        sharex=True,
        gridspec_kw={"height_ratios": [0.95, 1.15], "hspace": 0.15},
    )
    sns.despine(ax=ax_top, top=True, right=True)
    sns.despine(ax=ax_bot, top=True, right=True)

    variants = [
        ("comb0", "#0d9488", "0-Stall"),
        ("comb1", "#94a3b8", "1-Stall (Ref.)"),
        ("pipe1", "#2563eb", "3-Stage Pipe"),
    ]
    groups = [
        ("RV32IM", "base"),
        ("RV32IM + Zbb", "zbb"),
        ("RV32IM + Zbb\n+ Math + Rand", "rand"),
        ("RV32IM + Zbb\n+ Math + Rand\n+ Accel", "isect"),
        ("RV32IM + Zbb\n+ Math + Rand\n+ Accel + VGA", "isect_vga"),
    ]

    def lbl_for(tier_key, var_key):
        if tier_key == "isect_vga":
            return "O3_isect_pipe1_vga" if var_key == "pipe1" else f"O3_isect_{var_key}_vga"
        return f"O3_{tier_key}" if var_key == "pipe1" else f"O3_{tier_key}_{var_key}"

    xs = np.arange(len(groups))
    bar_w = 0.22
    step = 0.25
    offsets = [-step, 0.0, step]

    ax_top.axhline(50.0, color="#dc2626", ls="--", lw=1.2, zorder=1)
    ax_top.text(-0.72, 50.6, "50 MHz", fontsize=9.5, fontweight="bold", color="#dc2626", va="bottom", ha="left")
    ax_top.axvline(1.5, color="#cbd5e1", ls="--", lw=1.2, zorder=1)

    ax_bot.axhline(100.0, color="#475569", ls="--", lw=1.2, zorder=1)
    ax_bot.axvline(1.5, color="#cbd5e1", ls="--", lw=1.2, zorder=1)

    for gx, (_, tier_key) in zip(xs, groups):
        c1_t = float(by_lbl[lbl_for(tier_key, "comb1")]["t_fmax_s"])
        pcts = [float(by_lbl[lbl_for(tier_key, vk)]["t_fmax_s"]) / c1_t * 100.0 for vk, _, _ in variants]
        min_pct = min(pcts)

        for dx, (vk, col, _), pct in zip(offsets, variants, pcts):
            row = by_lbl[lbl_for(tier_key, vk)]
            fmax = float(row["fmax_mhz"])
            x = gx + dx

            ax_top.bar(x, fmax, width=bar_w, color=col, edgecolor="none", linewidth=0.0, zorder=3)
            ax_top.annotate(
                f"{fmax:.1f}",
                xy=(x, fmax),
                xytext=(0, 3.5),
                textcoords="offset points",
                ha="center",
                va="bottom",
                fontsize=9.2,
                fontweight="bold" if vk == "pipe1" else "normal",
                color="#1e3a8a" if vk == "pipe1" else "#334155",
            )

            is_min = abs(pct - min_pct) < 0.05
            ax_bot.bar(x, pct, width=bar_w, color=col, edgecolor="none", linewidth=0.0, zorder=3)
            ax_bot.annotate(
                f"{pct:.1f}%",
                xy=(x, pct),
                xytext=(0, 4.0),
                textcoords="offset points",
                ha="center",
                va="bottom",
                fontsize=9.4,
                fontweight="bold" if is_min else "normal",
                color="#0f172a" if is_min else "#334155",
            )

    ax_top.set_ylim(46.0, 74.5)
    ax_top.set_yticks([50, 55, 60, 65, 70])
    ax_top.set_ylabel("Fmax (MHz)")
    ax_top.xaxis.grid(False)
    ax_top.yaxis.grid(True, zorder=0)
    ax_top.tick_params(axis="x", bottom=False)

    ax_bot.set_ylim(88.5, 105.8)
    yticks_b = [90, 94, 98, 102]
    ax_bot.set_yticks(yticks_b)
    ax_bot.set_yticklabels([f"{y}%" for y in yticks_b])
    ax_bot.set_xlim(-0.76, len(xs) - 0.44)
    ax_bot.set_xticks(xs)
    ax_bot.set_xticklabels([g[0] for g in groups], fontsize=10.0)
    ax_bot.set_ylabel("Relative Time @ Fmax (1-Stall = 100%)")
    ax_bot.xaxis.grid(False)
    ax_bot.yaxis.grid(True, zorder=0)

    fig.suptitle(
        "Fmax and Relative Execution Time by Multiplier Design (-O3)",
        fontsize=17,
        fontweight="bold",
        color="#0f172a",
        y=0.955,
    )
    handles = [Patch(facecolor=col, edgecolor="none", label=label) for _, col, label in variants]
    fig.legend(
        handles=handles,
        loc="upper center",
        bbox_to_anchor=(0.5, 0.90),
        ncol=3,
        handlelength=1.2,
        columnspacing=1.8,
    )
    fig.subplots_adjust(left=0.09, right=0.97, top=0.84, bottom=0.155, hspace=0.15)
    return fig


# ---------------------------------------------------------------------------
# Chart 4: Hardware Ablation (Fmax and CPU LUT Count)
# ---------------------------------------------------------------------------
def chart_hw_ladder(hw_by_cfg):
    """Plot Fmax and CPU LUT/DSP/BRAM counts across 8 cumulative 3-stage mul configs."""
    fig, (ax_top, ax_bot) = plt.subplots(
        2,
        1,
        figsize=(12.8, 7.2),
        sharex=True,
        gridspec_kw={"height_ratios": [0.95, 1.15], "hspace": 0.12},
    )
    sns.despine(ax=ax_top, top=True, right=True)
    sns.despine(ax=ax_bot, top=True, right=True)

    cfgs = [
        ("RV32I", "RV32I"),
        ("RV32IM_pipe1", "RV32IM"),
        ("RV32IM_Zbb_pipe1", "+ Zbb"),
        ("RV32IM_Zbb_QmulSqrt_pipe1", "+ qmul\n+ qsqrt"),
        ("RV32IM_Zbb_MathOnly_pipe1", "+ Math\n(+rcp/rsqrt)"),
        ("RV32IM_Zbb_C0_pipe1", "+ Rand\n(qrand)"),
        ("RV32IM_Zbb_C0_Accel_pipe1", "+ Accel\n(Intersection)"),
        ("RV32IM_Zbb_C0_Accel_pipe1_VGA", "+ VGA\n(1080p)"),
    ]

    xs = np.arange(len(cfgs))
    fmaxs = [float(hw_by_cfg[c]["fmax_pass_mhz"]) for c, _ in cfgs]
    luts = [int(hw_by_cfg[c]["cpu_lut_50m"]) for c, _ in cfgs]
    dsps = [int(hw_by_cfg[c]["dsp_50m"]) for c, _ in cfgs]
    brams = [float(hw_by_cfg[c]["bram_50m"]) for c, _ in cfgs]

    ax_top.axhline(50.0, color="#dc2626", ls="--", lw=1.4, zorder=1)
    ax_top.text(-0.48, 50.6, "50 MHz", fontsize=11.5, fontweight="bold", color="#dc2626", va="bottom", ha="left")
    ax_top.plot(xs, fmaxs, color="#1d4ed8", lw=2.6, zorder=2)

    for i, fmax in enumerate(fmaxs):
        ax_top.scatter([i], [fmax], s=72, color="#1d4ed8", edgecolors="white", linewidths=1.3, zorder=4)
        dx = 5 if i == 4 else 0
        ax_top.annotate(
            f"{fmax:.1f}",
            xy=(i, fmax),
            xytext=(dx, 10),
            textcoords="offset points",
            ha="center",
            va="bottom",
            fontsize=12.5,
            fontweight="bold",
            color="#1d4ed8",
        )

    ax_top.set_ylim(46.5, 76.5)
    ax_top.set_yticks([50, 55, 60, 65, 70])
    ax_top.set_ylabel("Fmax (MHz)", fontsize=14.5, fontweight="bold")
    ax_top.tick_params(axis="y", labelsize=12.5)
    ax_top.xaxis.grid(False)
    ax_top.yaxis.grid(True, zorder=0)
    ax_top.tick_params(axis="x", bottom=False)

    bar_colors = ["#94a3b8", "#7dd3fc", "#60a5fa", "#3b82f6", "#2563eb", "#1d4ed8", "#1e40af", "#1e3a8a"]

    ax_bot.bar(xs, luts, width=0.52, color=bar_colors, edgecolor="none", linewidth=0.0, zorder=3)
    for i, (lut, dsp, bram) in enumerate(zip(luts, dsps, brams)):
        bram_str = f"{bram:.0f}" if abs(bram - round(bram)) < 1e-6 else f"{bram:.1f}"
        ax_bot.annotate(
            f"{lut:,}",
            xy=(i, lut),
            xytext=(0, 31.5),
            textcoords="offset points",
            ha="center",
            va="bottom",
            fontsize=12.5,
            fontweight="bold",
            color="#0f172a",
        )
        ax_bot.annotate(
            f"{dsp} DSP",
            xy=(i, lut),
            xytext=(0, 16.5),
            textcoords="offset points",
            ha="center",
            va="bottom",
            fontsize=10.5,
            color="#475569",
        )
        ax_bot.annotate(
            f"{bram_str} BRAM",
            xy=(i, lut),
            xytext=(0, 3.0),
            textcoords="offset points",
            ha="center",
            va="bottom",
            fontsize=10.5,
            color="#64748b",
        )

    ax_bot.set_ylim(0, 25500)
    ax_bot.set_yticks([0, 5000, 10000, 15000, 20000])
    ax_bot.set_yticklabels(["0", "5k", "10k", "15k", "20k"])
    ax_bot.set_ylabel("CPU LUTs", fontsize=14.5, fontweight="bold")
    ax_bot.tick_params(axis="y", labelsize=12.5)
    ax_bot.set_xlim(-0.55, len(cfgs) - 0.45)
    ax_bot.set_xticks(xs)
    ax_bot.set_xticklabels([c[1] for c in cfgs], fontsize=11.5)
    ax_bot.xaxis.grid(False)
    ax_bot.yaxis.grid(True, zorder=0)

    fig.suptitle(
        "Fmax and CPU LUT Count across HW Configurations (3-Stage Mul)",
        fontsize=17,
        fontweight="bold",
        color="#0f172a",
        y=0.955,
    )
    fig.subplots_adjust(left=0.09, right=0.97, top=0.90, bottom=0.145, hspace=0.12)
    return fig


# ---------------------------------------------------------------------------
# Chart 5: CPU LUT Count vs Speedup at Fmax (1920x1080)
# ---------------------------------------------------------------------------
def chart_pareto(by_lbl, square=False):
    """Plot CPU LUT count vs speedup at Fmax across all 37 configs."""
    fig, ax = plt.subplots(figsize=(7.6, 6.8) if square else (12.8, 7.2))
    sns.despine(ax=ax, top=True, right=True)

    s = lambda k: fmt_spd(float(by_lbl[k]["spd_fmax"]))
    e_base = float(by_lbl["O3_base"]["spd_per_klut"])
    e_rand = float(by_lbl["O3_rand_pipe1_q0"]["spd_per_klut"])
    e_best = float(by_lbl["O3_isect_comb0"]["spd_per_klut"])

    labels_txt = {
        "O0_i": f"RV32I (-O0) {s('O0_i')}",
        "O3_i": f"RV32I (-O3) {s('O3_i')}",
        "O3_base": f"RV32IM (-O3)\n{s('O3_base')} ({e_base:.1f}×/kLUT)",
        "O3_rand_pipe1_q0": f"+Math +Rand (-O3)\n{s('O3_rand_pipe1_q0')} ({e_rand:.1f}×/kLUT)",
        "O0_isect": f"+Accel (-O0)\n{s('O0_isect')}",
        "O3_isect_comb0": f"+Accel (0-Stall, -O3)\n{s('O3_isect_comb0')} ({e_best:.1f}×/kLUT)",
        "O3_isect_comb0_vga": f"+VGA\n{s('O3_isect_comb0_vga')}",
    }

    xlim_hi = 34000 if square else 36000
    ylim_hi = 460.0 if square else 440.0
    ax.set_xscale("log")
    ax.set_yscale("log")
    ax.set_xlim(1050, xlim_hi)
    ax.set_ylim(0.70, ylim_hi)

    xticks = [1500, 2000, 3000, 5000, 10000, 20000]
    ax.set_xticks(xticks)
    ax.set_xticklabels(["1.5k", "2k", "3k", "5k", "10k", "20k"])
    yticks = [1, 2, 5, 10, 20, 50, 100, 200]
    ax.set_yticks(yticks)
    ax.set_yticklabels(["1×", "2×", "5×", "10×", "20×", "50×", "100×", "200×"])
    ax.minorticks_off()
    ax.grid(True, which="major", zorder=0)
    if square:
        ax.tick_params(axis="both", labelsize=12.0)

    # 3 subtle iso-efficiency reference curves
    lut_grid = np.geomspace(1050, xlim_hi, 100)
    lx = 32500.0 if square else 33000.0
    iso_fs = 10.5 if square else 9.5
    for eff in [1.0, 3.0, 10.0]:
        s_grid = eff * (lut_grid / 1000.0)
        ax.plot(lut_grid, s_grid, color="#cbd5e1", ls="--", lw=1.1, zorder=1)
        sy = eff * (lx / 1000.0)
        ax.annotate(
            f"{eff:.0f}×/kLUT",
            xy=(lx, sy),
            xytext=(0, 3.5),
            textcoords="offset points",
            ha="right",
            va="bottom",
            fontsize=iso_fs,
            color="#94a3b8",
        )

    sorted_rows = sorted(
        by_lbl.values(),
        key=lambda r: (int(r["cpu_lut"]), -float(r["spd_fmax"])),
    )

    opt_colors = {
        "-O0": "#94a3b8",
        "-O1": "#60a5fa",
        "-O2": "#2563eb",
        "-O3": "#1e3a8a",
    }
    for r in sorted_rows:
        lbl = r["label"].strip()
        cx = int(r["cpu_lut"])
        cy = float(r["spd_fmax"])
        opt = r["opt"].strip()
        if lbl == "O3_isect_comb0":
            continue
        if lbl == "O3_isect_comb0_vga":
            ax.scatter([cx], [cy], s=110 if square else 90, marker="D", color="#7c3aed", edgecolors="#0f172a", linewidths=0.9, zorder=6)
        elif lbl.endswith("_vga"):
            ax.scatter([cx], [cy], s=66 if square else 54, marker="D", color="#7c3aed", edgecolors="white", linewidths=0.8, alpha=0.80, zorder=5)
        else:
            sz = (78 if square else 64) if opt == "-O3" else (60 if square else 48)
            ax.scatter([cx], [cy], s=sz, marker="o", color=opt_colors[opt], edgecolors="white", linewidths=0.8, alpha=0.92 if opt == "-O3" else 0.88, zorder=5 if opt == "-O3" else 4)

    r_best = by_lbl["O3_isect_comb0"]
    ax.scatter([int(r_best["cpu_lut"])], [float(r_best["spd_fmax"])], s=300 if square else 250, marker="*", color="#dc2626", edgecolors="#0f172a", linewidths=0.9, zorder=7)

    if square:
        placements = [
            ("O0_i", "#475569", (8, -5), "left", "top", False),
            ("O3_i", "#475569", (-10, 12), "left", "bottom", False),
            ("O3_base", "#1e3a8a", (-10, 14), "right", "bottom", True),
            ("O3_rand_pipe1_q0", "#1e3a8a", (10, 10), "left", "bottom", True),
            ("O0_isect", "#64748b", (-12, 0), "right", "center", False),
            ("O3_isect_comb0", "#dc2626", (-16, 18), "right", "bottom", True),
            ("O3_isect_comb0_vga", "#7c3aed", (14, 0), "left", "center", True),
        ]
    else:
        placements = [
            ("O0_i", "#475569", (8, -6), "left", "top", False),
            ("O3_i", "#475569", (-8, 8), "right", "bottom", False),
            ("O3_base", "#1e3a8a", (-14, 16), "right", "bottom", True),
            ("O3_rand_pipe1_q0", "#1e3a8a", (12, 10), "left", "bottom", True),
            ("O0_isect", "#64748b", (-12, 0), "right", "center", False),
            ("O3_isect_comb0", "#dc2626", (-18, 18), "right", "bottom", True),
            ("O3_isect_comb0_vga", "#7c3aed", (16, 2), "left", "center", True),
        ]

    halo = dict(boxstyle="square,pad=0.08", facecolor="white", edgecolor="none", alpha=0.88)
    annot_fs = 10.8 if square else 9.8
    for lbl, col, offset, ha, va, use_leader in placements:
        r = by_lbl[lbl]
        cx = int(r["cpu_lut"])
        cy = float(r["spd_fmax"])
        arrow = dict(arrowstyle="-", color=col, lw=1.0) if use_leader else None
        is_bold = lbl != "O0_i" and lbl != "O0_isect"
        ax.annotate(
            labels_txt[lbl],
            xy=(cx, cy),
            xytext=offset,
            textcoords="offset points",
            ha=ha,
            va=va,
            fontsize=annot_fs,
            fontweight="bold" if is_bold else "normal",
            color=col,
            arrowprops=arrow,
            bbox=halo,
            zorder=8,
        )

    if square:
        ax.set_xlabel("CPU LUTs (log scale)", fontsize=13.5, fontweight="bold")
        ax.set_ylabel("Speedup at Fmax (log scale)", fontsize=13.5, fontweight="bold")
    else:
        ax.set_xlabel("CPU LUTs (log scale)")
        ax.set_ylabel("Speedup at Fmax (log scale)")

    fig.suptitle(
        "CPU LUTs vs. Speedup (All 37 Configs)" if square else "CPU LUTs vs. Speedup at Fmax (All 37 Configs)",
        fontsize=15.5 if square else 17,
        fontweight="bold",
        color="#0f172a",
        y=0.962 if square else 0.955,
    )
    handles = [
        Line2D([0], [0], marker="o", color="none", markerfacecolor=opt_colors["-O0"], markeredgecolor="white", markersize=7.5, label="-O0"),
        Line2D([0], [0], marker="o", color="none", markerfacecolor=opt_colors["-O1"], markeredgecolor="white", markersize=7.5, label="-O1"),
        Line2D([0], [0], marker="o", color="none", markerfacecolor=opt_colors["-O2"], markeredgecolor="white", markersize=7.8, label="-O2"),
        Line2D([0], [0], marker="o", color="none", markerfacecolor=opt_colors["-O3"], markeredgecolor="white", markersize=8.5, label="-O3"),
        Line2D([0], [0], marker="*", color="none", markerfacecolor="#dc2626", markeredgecolor="#0f172a", markersize=12.5, label="0-Stall Best" if square else "-O3 (0-Stall Best)"),
        Line2D([0], [0], marker="D", color="none", markerfacecolor="#7c3aed", markeredgecolor="#0f172a", markersize=8.0, label="+VGA"),
    ]
    fig.legend(
        handles=handles,
        loc="upper center",
        bbox_to_anchor=(0.5, 0.918 if square else 0.902),
        ncol=3 if square else 6,
        fontsize=10.8 if square else 11.2,
        handletextpad=0.30,
        columnspacing=1.2 if square else 1.4,
    )
    if square:
        fig.subplots_adjust(left=0.135, right=0.975, top=0.795, bottom=0.115)
    else:
        fig.subplots_adjust(left=0.09, right=0.97, top=0.83, bottom=0.12)
    return fig


def main():
    ap = argparse.ArgumentParser(description="Generate RaySC-V English evaluation charts (1920x1080).")
    ap.add_argument("--summary", default="build/eval_summary.csv", help="Combined CSV generated by tools/eval_table.py --out-csv")
    ap.add_argument("--hw-csv", default="hw/fpga/vivado_summary.csv", help="Vivado hardware sweep summary CSV")
    ap.add_argument("--out-dir", default="docs/eval/charts", help="Output directory")
    ap.add_argument("--dpi", type=int, default=150, help="PNG output DPI (default: 150 -> 1920x1080)")
    ap.add_argument("--svg", action="store_true", help="Also export vector SVG files")
    ap.add_argument("--include-square", action="store_true", help="Also generate near-square Pareto variant (05b)")
    args = ap.parse_args()

    setup_style()

    hw_csv = args.hw_csv
    if not os.path.isfile(hw_csv) and os.path.isfile("build/vivado_sweep/summary.csv"):
        hw_csv = "build/vivado_sweep/summary.csv"

    sum_rows = load_csv(args.summary)
    by_lbl = {r["label"].strip(): r for r in sum_rows}
    hw_rows = load_csv(hw_csv)
    hw_by_cfg = {r["config"].strip(): r for r in hw_rows}

    builders = [
        ("01_opt_x_hw_speedup", lambda d: chart_opt_x_hw(d, mode="sim"), by_lbl),
        ("01b_opt_x_hw_speedup_fmax", lambda d: chart_opt_x_hw(d, mode="fmax"), by_lbl),
        ("02_counterexamples_fmax", chart_counterexamples, by_lbl),
        ("03_mul_tradeoff_reversal", chart_mul_tradeoff, by_lbl),
        ("04_hw_fmax_and_area_ladder", chart_hw_ladder, hw_by_cfg),
        ("05_pareto_lut_vs_speedup", chart_pareto, by_lbl),
    ]
    if args.include_square:
        builders.append(("05b_pareto_lut_vs_speedup_square", lambda d: chart_pareto(d, square=True), by_lbl))

    for stem, fn, data in builders:
        fig = fn(data)
        paths = save_figure(fig, args.out_dir, stem, args.dpi, args.svg)
        print("Generated " + " & ".join(paths))
    return 0


if __name__ == "__main__":
    sys.exit(main())
