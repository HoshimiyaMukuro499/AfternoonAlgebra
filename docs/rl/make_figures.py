# -*- coding: utf-8 -*-
"""Export standalone figures + LaTeX tables for report.tex."""
from __future__ import annotations

import json
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

ROOT = Path(__file__).resolve().parents[2]
COD = ROOT / "Afternoon_algebra" / "coding"
RUN = COD / "ai" / "rl" / "runs" / "main1"
WEIGHTS = COD / "ai" / "rl" / "weights" / "best_weights.json"
FIG = ROOT / "docs" / "rl" / "figures"
FIG.mkdir(parents=True, exist_ok=True)

plt.rcParams.update({
    "font.sans-serif": ["Microsoft YaHei", "SimHei", "SimSun"],
    "font.family": "sans-serif",
    "axes.unicode_minus": False,
    "pdf.fonttype": 42,
})

INK = "#1F2A37"
MUTED = "#6B7280"
ROBIN = "#5FB7C9"
ROBIN_D = "#2E8B9E"
ROBIN_L = "#E8F5F8"
CORAL = "#E07A5F"
GOLD = "#D9A441"
GRID = "#E5E7EB"
WHITE = "#FFFFFF"


def load_jsonl(path: Path) -> list[dict]:
    rows = []
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line:
            rows.append(json.loads(line))
    return rows


def clean_name(name: str) -> str:
    return name.split(" (")[0].strip()


def style(ax):
    ax.grid(color=GRID, lw=0.8)
    ax.set_axisbelow(True)
    for s in ("top", "right"):
        ax.spines[s].set_visible(False)
    ax.tick_params(colors=INK, labelsize=9)


def make_winrate(eval_rows: list[dict]) -> None:
    eg = [r["game"] for r in eval_rows]
    rr = [100.0 * r["random_win_rate"] for r in eval_rows]
    gr = [100.0 * r["greedy_win_rate"] for r in eval_rows]
    br = [100.0 * r["best_win_rate"] for r in eval_rows]
    comp = [100.0 * r["composite"] for r in eval_rows]

    fig, ax = plt.subplots(figsize=(7.4, 3.35))
    fig.patch.set_facecolor(WHITE)
    ax.plot(eg, rr, color=ROBIN, lw=2.2, marker="o", ms=5, label="vs 随机 AI")
    ax.plot(eg, gr, color=CORAL, lw=2.2, marker="o", ms=5, label="vs 贪心 AI")
    ax.plot(eg, br, color=GOLD, lw=1.7, marker="o", ms=4, label="vs 历史最佳")
    ax.plot(eg, comp, color=MUTED, lw=1.4, ls="--", label="综合分")
    ax.axhline(50, color=MUTED, lw=1, ls=":", alpha=0.7)
    ax.set_ylim(0, 108)
    ax.set_xlim(0, 420)
    ax.set_xlabel("自对弈局数", fontsize=9.5, color=INK)
    ax.set_ylabel("胜率 (%)", fontsize=9.5, color=INK)
    ax.legend(loc="lower right", ncol=4, frameon=False, fontsize=8.2)
    ax.axhline(64.0, color=CORAL, lw=1.1, ls="--", alpha=0.55)
    ax.text(205, 66.0, "100 局复测 64.0%", fontsize=8.4, color=CORAL)
    style(ax)
    fig.tight_layout(pad=0.4)
    fig.savefig(FIG / "winrate.png", dpi=230, facecolor=WHITE)
    plt.close(fig)


def make_td_weights(train_rows: list[dict]) -> None:
    tg = [r["game"] for r in train_rows]
    td = [float(r["abs_td"]) for r in train_rows]
    wn = [float(r["weight_norm"]) for r in train_rows]
    eps = [float(r["epsilon"]) for r in train_rows]
    win = 5
    td_s = np.convolve(td, np.ones(win) / win, mode="valid")
    tg_s = tg[win - 1:]

    fig, (a1, a2) = plt.subplots(1, 2, figsize=(7.4, 2.85))
    fig.patch.set_facecolor(WHITE)
    a1.plot(tg, td, color=ROBIN, lw=1.0, alpha=0.30)
    a1.plot(tg_s, td_s, color=ROBIN_D, lw=2.2, label="滑动平均")
    a1.set_title("TD 误差 |δ|", fontsize=10, color=INK, loc="left", pad=7)
    a1.set_xlabel("自对弈局数", fontsize=8.5, color=INK)
    a1.set_ylabel("|δ|", fontsize=8.5, color=INK)
    style(a1)

    a2.plot(tg, wn, color=GOLD, lw=2.1, label="权重范数 |w|")
    a2.set_title("权重范数与探索率", fontsize=10, color=INK, loc="left", pad=7)
    a2.set_xlabel("自对弈局数", fontsize=8.5, color=INK)
    a2.set_ylabel("|w|", fontsize=8.5, color=GOLD)
    a2.tick_params(axis="y", labelcolor=GOLD)
    style(a2)
    a2b = a2.twinx()
    a2b.plot(tg, eps, color=MUTED, lw=1.5, ls="--", label="ε")
    a2b.set_ylabel("ε", fontsize=8.5, color=MUTED)
    a2b.tick_params(axis="y", labelcolor=MUTED, labelsize=9)
    for s in ("top", "left"):
        a2b.spines[s].set_visible(False)
    fig.tight_layout(pad=0.5)
    fig.savefig(FIG / "td_weights.png", dpi=230, facecolor=WHITE)
    plt.close(fig)


def make_weights(weight_data: dict) -> list[tuple[int, str, float]]:
    names = [clean_name(n) for n in weight_data["feature_names"]]
    weights = [float(x) for x in weight_data["weights"]]
    order = sorted(range(len(weights)), key=lambda i: weights[i])
    vals = [weights[i] for i in order]
    labels = [f"{i:02d} {names[i]}" for i in order]
    colors = [ROBIN if v >= 0 else CORAL for v in vals]

    fig, ax = plt.subplots(figsize=(7.1, 6.4))
    fig.patch.set_facecolor(WHITE)
    y = np.arange(len(order))
    ax.barh(y, vals, color=colors, height=0.66, edgecolor="none")
    ax.set_yticks(y)
    ax.set_yticklabels(labels, fontsize=8.1, color=INK)
    ax.axvline(0, color=INK, lw=0.9)
    ax.set_xlabel("权重", fontsize=8.8, color=INK)
    ax.set_title("24 项评分权重（按数值排序）", fontsize=10.5, color=INK, loc="left", pad=9)
    style(ax)
    ax.grid(axis="x", color=GRID, lw=0.7)
    ax.grid(axis="y", visible=False)
    fig.tight_layout(pad=0.4)
    fig.savefig(FIG / "weights.png", dpi=230, facecolor=WHITE)
    plt.close(fig)
    return [(i, names[i], weights[i]) for i in range(len(weights))]


GROUP_HEADERS = {
    0: "A 兵力",
    7: "B 空间",
    9: "C 阵型",
    12: "D 机动",
    13: "E 特性 / 增益",
    20: "F 战术",
}


GROUP_OF = [0, 0, 0, 0, 0, 0, 0, 1, 1, 2, 2, 2, 3, 4, 4, 4, 4, 4, 4, 4, 5, 5, 5, 5]


def write_tables(items: list[tuple[int, str, float]]) -> None:
    lines = [
        r"\begin{tabular*}{0.86\linewidth}{@{\extracolsep{\fill}}cclr@{}}",
        r"\toprule",
        r"组 & \# & 评分项目 & 权重 \\",
        r"\midrule",
    ]
    for i, name, w in items:
        if i in (7, 9, 12, 13, 20):
            lines.append(r"\midrule")
        letter = "ABCDEF"[GROUP_OF[i]]
        color = "robind" if w >= 0 else "coral"
        lines.append(f"\\textcolor{{muted}}{{{letter}}} & {i} & {name} & \\textcolor{{{color}}}{{{w:+.3f}}} \\\\")
    lines += [r"\bottomrule", r"\end{tabular*}"]
    (FIG.parent / "weights_table.tex").write_text("\n".join(lines), encoding="utf-8")

    results = r"""\begin{tabular}{@{}lrrrr@{}}
\toprule
对手 & 局数 & 胜--负 & 胜率 & 95\% CI \\
\midrule
随机 AI & 40 & 40--0 & \textbf{100\%} & --- \\
贪心 AI & 100 & 64--36 & \textbf{64.0\%} & $\pm$9.2\% \\
历史最佳（350 局） & 60 & 34--26 & 56.7\% & $\pm$12.5\% \\
检查点 50 局 & 60 & 29--31 & 48.3\% & $\pm$12.6\% \\
检查点 300 局 & 60 & 36--24 & 60.0\% & $\pm$12.4\% \\
第 400 局（latest） & 60 & 38--22 & 63.3\% & $\pm$12.2\% \\
\bottomrule
\end{tabular}
"""
    (FIG.parent / "results_table.tex").write_text(results, encoding="utf-8")


def main() -> None:
    train_rows = [r for r in load_jsonl(RUN / "metrics.jsonl") if r.get("type") == "train"]
    eval_rows = [r for r in load_jsonl(RUN / "metrics.jsonl") if r.get("type") == "eval"]
    weight_data = json.loads(WEIGHTS.read_text(encoding="utf-8"))
    make_winrate(eval_rows)
    make_td_weights(train_rows)
    items = make_weights(weight_data)
    write_tables(items)
    print("figures + tables written to", FIG)


if __name__ == "__main__":
    main()
