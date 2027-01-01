# 六方对弈 · 强化学习训练系统

本目录说明仓库内《六方对弈：弹珠碰撞战》的强化学习（RL）系统：如何把游戏规则抽象成可高速自对弈的环境、如何设计“评分项目”、如何训练、如何实时查看胜率，以及如何把训练出的权重接回游戏里的 AI。

- 训练器代码：`Afternoon_algebra/coding/ai/rl/`
- 游戏内策略：`Afternoon_algebra/coding/ai/RLAI.gd`
- 一键入口：`Afternoon_algebra/coding/ai/rl/run_training.ps1`（Windows）/ `.sh`（Git Bash）
- 默认权重：`Afternoon_algebra/coding/ai/rl/weights/best_weights.json`
- **短版 PDF 报告**：[`RL训练报告.pdf`](RL训练报告.pdf)（LaTeX 源码 `report.tex`，图表生成 `make_figures.py`）

---

## 1. 游戏规则抽象

### 1.1 棋盘与目标

- 六边形棋盘，半径 `R = 7`，格点坐标 `(q, r)`。
- 出界判定：`D = max(|q|, |r|, |q+r|) > R - shrink_level`。
- 双方各 6 颗弹珠；先把对方全部击出棋盘（或消灭）者胜。
- 第 20 回合开始，每 6 回合缩一圈：`D = R - shrink_level` 的整环变死区，环上弹珠立即死亡。

### 1.2 回合结构

1. 选择一颗己方存活弹珠。
2. 按颜色执行专属移动。
3. 结算碰撞、出界、死亡、白球变色、黄球增益。
4. 检查胜负；触发缩圈；切换行动方。

### 1.3 六种弹珠（环境实现与游戏本体一致）

| 颜色 | 移动 | 关键规则 |
|---|---|---|
| 白球 | 方向 + 力度 1~5，整段逐格 | 被友方碰撞时剩余步数 +1；友方非白非黄弹珠死亡时变色（优先未变色白球，可覆盖） |
| 蓝球 | 方向 + 力度 1~5，自身逐格 | 移动前在 ±60° 邻格生成最多 2 个随从；随从按完整力度同步移动；任一随从出界 → 蓝球死亡（除非有随从安全增益） |
| 绿球 | 方向 + 力度 1~5，整段逐格 | 停下后把相邻 6 格的弹珠沿远离方向推 `push_range` 格 |
| 红球 | 力度 L（1~max_steps），再逐步选方向 | 每步碰撞时把“总剩余步数”交给被撞者，自身停下；可每步转向 |
| 黑球 | 不能主动移动 | 选一个敌方目标和大致方向；实际方向 = 大致方向 ±60°，步数 2/3（强化后固定 3） |
| 黄球 | 方向 + 力度 1~5（实际力度 ±1） | 死亡时选择一个己方蓝/绿/红/黑弹珠永久增益 |

> 当前规则中红球初始 `max_steps = 4`，每次黄球增益增加 1。仓库内既有训练报告和权重生成于环境默认值仍为 5 的时期；权重仍可加载，但重新训练或正式比较前应使用当前环境重跑基准。

### 1.4 与游戏本体的已知差异

为了可训练、可复现，环境做了少量明确取舍（不影响主要策略）：

1. **白球变色后**采用“新颜色原生规则”；游戏里 `WhiteMarble` 的策略对象在极少数边界情况下与原生球略有差异。
2. **黄球增益目标**由当前行动方选择（与 `GameManager` 的 AI 流程一致），而不是严格按“黄球所属方”选择。
3. **平局裁定**：达到 `max_turns` 时按存活数裁定；游戏本体依赖缩圈自然结束。
4. 蓝球随从之间只做简单占位，不追踪随从的完整碰撞链（随从不是正式弹珠）。

这些差异在 `RLGameEnv.gd` 顶部有注释。

---

## 2. 系统架构

```
ai/rl/
├── RLGameEnv.gd        纯逻辑、可克隆的游戏环境（无场景树）
├── RLFeatures.gd       24 项评分特征 + 势函数
├── RLPolicy.gd         线性价值函数 + 1-ply 前瞻 + 候选剪枝
├── RLTrainer.gd        自对弈 / TD(λ) / 评测 / 实时报告
├── train_headless.gd   godot --headless -s 入口
├── run_training.ps1    Windows 一键训练
├── run_training.sh     Git Bash 一键训练
├── integration/        无头 AI vs AI 整局冒烟测试
├── runs/               每次运行的 config/metrics/report/weights
└── weights/            部署权重（RLAI 默认加载）
```

数据流：

```
GameManager ──capture──> RLGameEnv.state
                              │
                     RLFeatures.extract
                              │
                    V(s,camp)=w·φ(s,camp)
                              │
                   1-ply 前瞻选动作
                              │
                    RLGameEnv.apply_action
                              │
                      TD(λ) 更新 w
```

`RLAI.gd` 在游戏里做同样的映射：把 `GameManager` 的弹珠、选中状态、红球剩余步数、黄球增益目标等捕获成环境状态，调用 `RLPolicy.choose`，再把环境动作翻译回 `select_marble / select_direction / select_power / red_power / red_direction / select_enemy / select_approx_direction / yellow_gain`。

---

## 3. 评分项目（24 项特征）

价值函数是线性的：

```
V(s, camp) = Σ w_i · φ_i(s, camp)
```

所有特征都按“我方 − 敌方”构造，因此 `φ(s, BLUE) = −φ(s, RED)`，一套权重同时服务红蓝双方，并且天然零和。

| # | 评分项目 | 计算 | 直觉 |
|---:|---|---|---|
| 0 | 兵力差 | (我方存活 − 敌方存活)/6 | 最直接的胜负指标 |
| 1 | 白球数差 | 白球数量差/6 | 白球是变色潜力 |
| 2 | 蓝球数差 | 蓝球数量差/6 | 召唤/协同 |
| 3 | 绿球数差 | 绿球数量差/6 | 推挤控制 |
| 4 | 红球数差 | 红球数量差/6 | 多段机动 |
| 5 | 黑球数差 | 黑球数量差/6 | 强制位移 |
| 6 | 黄球数差 | 黄球数量差/6 | 牺牲资源 |
| 7 | 中心控制差 | Σ(R−d)/R 的差/6 | 占中心更安全、更主动 |
| 8 | 边缘风险差 | 外环 1 分、次外环 0.5 分的差/6 | 越靠边越容易被推出 |
| 9 | 友方邻接差 | 相邻友方对数差/12 | 阵型紧凑度 |
| 10 | 敌方邻接差 | 相邻敌方对数差/12 | 贴身压迫/接触 |
| 11 | 阵型展开度差 | 我方两两平均距离差/(2R) | 展开 vs 抱团 |
| 12 | 安全方向差 | 每颗球相邻格在界内的方向数差/6 | 即时机动性 |
| 13 | 黄球增益总量差 | 增益层数、推距、步数、强化、随从安全的加权差/24 | 永久强化积累 |
| 14 | 未变色白球潜力差 | 未变色白球数差/6 | 未来变色的选择权 |
| 15 | 红球总步数差 | 红球 max_steps 之和差/30 | 红球爆发力 |
| 16 | 绿球总推距差 | 绿球 push_range 之和差/18 | 推挤控制力 |
| 17 | 黑球强化差 | 强化黑球数差/6 | 强制位移稳定性 |
| 18 | 蓝球随从安全差 | 随从安全蓝球数差/6 | 蓝球生存 |
| 19 | 中心区占位差 | d≤2 的弹珠数差/6 | 核心区控制 |
| 20 | 子力价值差 | 白5/蓝4/绿3/红3/黄2/黑1 的加权差/30 | 不同颜色的相对价值 |
| 21 | 直线威胁差 | 沿 6 方向第一条敌方线的 1/距离 之和差/6 | 进攻走廊 |
| 22 | 直线击杀机会差 | 目标沿同方向 1~2 格内出界的次数差/6 | 近似必杀机会 |
| 23 | 行棋节奏 | 上一手是我方 +1，否则 −1 | tempo / 先手感 |

### 3.1 奖励设计

- **终局奖励**：胜 `+1`，负 `−1`，平 `0`。
- **势函数奖励塑形**（potential-based，默认系数 0.10，可关）：

```
Φ(s,camp) = 0.60·兵力差 + 0.20·子力价值差 + 0.12·中心差
          + 0.10·敌方邻接差 − 0.18·边缘风险差 + 0.08·直线威胁差
F_t = γ·Φ(s_{t+1}, mover) − Φ(s_t, mover)
```

势函数只用于加速早期学习；把 `--shaping 0` 可得到纯终局奖励。

### 3.2 动作空间与剪枝

- 非红球：6 方向 ×（关键力度）。无阻挡时只评估 `{1,2,3,最远安全步}`；有阻挡时评估 1~5。
- 红球：先按 6 条直线 rollout 选力度，再逐格做 6 方向 1-ply 决策。
- 黑球：所有敌方目标 × 6 个大致方向。
- 候选先用 `extract_fast` 初筛，前 16 名再用完整 24 维特征复评。

---

## 4. 训练算法

### 4.1 自对弈 + TD(λ)

每个决策点记录：

```
(φ(s_t), mover_t, r_t, φ(s_{t+1}), next_mover_t, terminal, winner)
```

TD 误差（始终从 `mover_t` 视角）：

```
δ_t = r_t + γ·V(s_{t+1}, mover_t) − V(s_t, mover_t)
```

其中 `V(s_{t+1}, mover_t)` 在下一步换人时取 `−V(s_{t+1}, next_mover)`（零和）。

**关键细节：迹的视角翻转。** 因为特征定义在“行动方视角”，当行动方切换时，资格迹必须取反：

```
if mover_t != mover_{t-1}: e ← −e
e ← γλ·e + φ(s_t, mover_t)
w ← w + α·δ_t·e
```

否则两方的梯度会互相抵消，训练会退化。这是本系统调试中确认并修复的一个关键点。

默认超参：`α=0.02, γ=0.99, λ=0.70`，探索率 `ε: 0.35 → 0.02`。

### 4.2 对手与评测

- 训练：红蓝共用一套权重自对弈，随机先后手、随机镜像阵容。
- 评测（每 `eval_every` 局）：
  - **随机 AI**：均匀随机合法动作。
  - **贪心 AI**：同一套 1-ply 前瞻，但价值函数固定为手写势函数（相当于 HeuristicAI-lite）。
  - **历史最佳**：上一次刷新 `best_weights.json` 的冻结权重。
- 评测交替“被评测方执红/执蓝”和“先手/后手”，报告 Wilson 95% 置信区间。

### 4.3 实时胜率报告

控制台每 `report_every` 局打印：

```
[100/400] 56.8s 1.76局/s eps=0.233 | 步数=34 回合=33 | |δ|=0.0624 |w|=0.848 | 先手胜率=46.0%
[RL] 评测 @100：vs随机 100.0%  vs贪心 55.0%  vs历史最佳 80.0%  最佳分 0.825
```

输出目录（每次运行一个）：

```
ai/rl/runs/<run>/
├── config.json            本次超参
├── metrics.jsonl          每条训练/评测记录（含权重）
├── report.md              实时报告（胜率表 + 权重表）
├── summary.md             总结（最终胜率 + 评分权重解释）
├── weights_latest.json    最近权重
├── checkpoint_XXXXXX.json 定期检查点
└── best_weights.json      历史最佳（综合分最高）
```

`best_weights.json` 可复制到 `ai/rl/weights/best_weights.json` 供游戏内 `RLAI` 加载。

---

## 5. 运行方式

### 5.1 Windows PowerShell

```powershell
cd Afternoon_algebra\coding
$env:GODOT_BIN = "C:\path\to\Godot_v4.6.2-stable_win64_console.exe"
.\ai\rl\run_training.ps1 -Games 1000 -EvalEvery 100 -EvalGames 40
```

或直接：

```powershell
& $env:GODOT_BIN --headless -s res://ai/rl/train_headless.gd -- --games 1000 --out res://ai/rl/runs/exp1
```

### 5.2 Git Bash

```bash
cd Afternoon_algebra/coding
export GODOT_BIN="/c/Users/.../Godot_v4.6.2-stable_win64_console.exe"
./ai/rl/run_training.sh --games 1000 --eval-every 100 --eval-games 40 --out res://ai/rl/runs/exp1
```

### 5.3 常用命令

```bash
# 小规模冒烟
godot --headless -s res://ai/rl/train_headless.gd -- --games 20 --eval-every 20 --eval-games 10

# 继续训练
godot --headless -s res://ai/rl/train_headless.gd -- --games 500 --resume res://ai/rl/runs/main1/best_weights.json --out res://ai/rl/runs/main1b

# 只评测（不训练）
godot --headless -s res://ai/rl/train_headless.gd -- --eval-only --weights res://ai/rl/runs/main1/best_weights.json --eval-games 100

# 测速
godot --headless -s res://ai/rl/train_headless.gd -- --benchmark 20
```

### 5.4 参数表

| 参数 | 默认 | 说明 |
|---|---:|---|
| `--games` | 1000 | 自对弈局数 |
| `--eval-every` | 100 | 每多少局评测 |
| `--eval-games` | 40 | 每个对手打多少局 |
| `--report-every` | 20 | 每多少局打印训练行 |
| `--checkpoint-every` | 100 | 每多少局存权重 |
| `--alpha` | 0.02 | 学习率 |
| `--gamma` | 0.99 | 折扣 |
| `--lambda` | 0.70 | TD(λ) |
| `--eps-start/--eps-end` | 0.35/0.02 | 探索率 |
| `--shaping` | 0.10 | 势函数塑形；0 关闭 |
| `--max-turns` | 200 | 单局最大回合 |
| `--lineups` | mirrored | mirrored / random / fixed |
| `--seed` | 42 | 随机种子 |
| `--out` | res://ai/rl/runs/auto | 输出目录 |
| `--resume` | 空 | 从权重继续 |
| `--eval-only` | — | 只评测 |
| `--weights` | — | 配合 eval-only |
| `--benchmark N` | — | 随机策略测速 |
| `--quiet` | — | 减少输出 |

---

## 6. 游戏内使用

1. 训练完成后，把最佳权重复制到部署位置：

```powershell
Copy-Item Afternoon_algebra\coding\ai\rl\runs\main1\best_weights.json `
          Afternoon_algebra\coding\ai\rl\weights\best_weights.json
```

2. 启动游戏，菜单选择 **AI vs AI**。`GameManager` 现在会让红蓝双方都使用 `RLAI`。
3. `RLAI` 会依次尝试：

```
res://ai/rl/weights/best_weights.json
res://ai/rl/runs/main1/best_weights.json
res://ai/rl/runs/auto/best_weights.json
```

找不到时回退到手工贪心权重（不会自杀，但强度有限）。

4. **玩家 vs AI 模式也已接入同一个 `RLAI`**：`PVAI_BLUE`（玩家执红、AI 执蓝）和 `PVAI_RED`（玩家执蓝、AI 执红）都加载 `ai/rl/weights/best_weights.json`。想换回随机 AI，只需把对应分支的 `RLAIScript.new()` 换成 `preload("res://ai/RandomAI.gd").new()`。

### 6.1 黄球增益的 AI 支持

原 `GameManager` 在 AI 对局中进入 `YELLOW_GAIN_PICKING` 后没有触发 AI，也没有 AI 动作分支，会导致卡住。本系统补齐了：

- `_continue_finish_turn()` 进入黄球增益时触发 AI；
- `_execute_ai_action()` 支持 `{"action":"yellow_gain","marble":...}`；
- `RLAI`、`RandomAI`、`HeuristicAI`、`MCTS_AI` 都实现了黄球增益决策。
- 菜单中的「玩家 vs AI」和「AI vs AI」都会使用训练好的 RL 权重；PvP 不受影响。

---

## 7. 一次实际训练的结果（main1）

配置：400 局，`eval-every=50`，`eval-games=20`，seed=42，mirrored 阵容，shaping=0.10。

| 局数 | vs 随机 | vs 贪心 | vs 历史最佳 | 综合分 |
|---:|---:|---:|---:|---:|
| 50 | 100% | 65% | 100% | 0.825 |
| 100 | 100% | 55% | 80% | 0.775 |
| 150 | 100% | 65% | 55% | 0.825 |
| 200 | 100% | 60% | 55% | 0.800 |
| 250 | 100% | 45% | 55% | 0.725 |
| 300 | 100% | 65% | 35% | 0.825 |
| 350 | 100% | 65% | 60% | 0.825 |
| 400 | 100% | 45% | 25% | 0.725 |

**最终 100 局复测（第 400 局权重）**：

| 对手 | 局数 | 胜-负 | 胜率 | 95% CI |
|---|---:|---:|---:|---:|
| 随机 AI | 40 | 40-0 | **100%** | — |
| 贪心 AI | 100 | 64-36 | **64.0%** | ±9.2% |
| 历史最佳（350 局） | 60 | 34-26 | 56.7% | ±12.5% |
| 检查点 50 局 | 60 | 29-31 | 48.3% | ±12.6% |
| 检查点 300 局 | 60 | 36-24 | 60.0% | ±12.4% |

学到的权重呈现清晰的策略偏好：

- **正权重**：兵力差（+0.523）、中心控制（+0.507）、红球总步数（+0.449）、红球数量（+0.391）、绿球数量（+0.270）、阵型展开（+0.239）；
- **负权重**：白球数量（−0.295）、未变色白球潜力（−0.294）、边缘风险（−0.174）、蓝球随从安全依赖（−0.113）；
- 说明模型确实学到了“占中心、保兵力、保留红球机动、主动远离外环”的策略，而不是随机波动。

> 注：单次评测 `eval-games=20` 时 95% CI 约为 ±20%，所以曲线上的 45%~65% 波动主要来自样本量；最终用 100 局复测得到 64.0% ± 9.2%，显著高于 50%。第 400 局权重已部署为 `ai/rl/weights/best_weights.json`。

### 7.1 短版 PDF 报告

- [`RL训练报告.pdf`](RL训练报告.pdf)：4 页，XeLaTeX 生成，含最终指标、规则速览、24 项评分表、训练曲线与部署命令。
- 源码：`report.tex`；图表：`figures/winrate.png`、`figures/td_weights.png`、`figures/weights.png`。
- 表格由 `make_figures.py` 从 `metrics.jsonl` 与 `best_weights.json` 自动生成；重新生成：

```bash
python docs/rl/make_figures.py
cd docs/rl && xelatex report.tex && xelatex report.tex
```

---

## 8. 局限与下一步

1. **线性价值函数**：表达力有限，约等于“自动调参的启发式 AI”。当前版本已能以 64% 战胜手写贪心，但若想继续拉开差距，可换小型 MLP（GDScript 训练会变慢）或把环境导出给 Python/PyTorch。
2. **1-ply 前瞻**：没有显式 minimax 深度。可对前 K 个动作做 2-ply 对手最佳回应，或复用仓库里的 MCTS。
3. **样本效率**：纯 GDScript 单线程约 2~5 局/秒（取决于局面长度与评测频率）。多进程不同 seed 训练后再合并权重是低成本的加速方式。
4. **规则边界**：白球变色后的策略差异、蓝球随从互撞、平局裁定是已知简化；如需完全逐帧一致，可让环境直接驱动 `GameManager`（会慢很多）。
5. **推荐继续训练**：

```bash
godot --headless -s res://ai/rl/train_headless.gd -- \
  --games 3000 --eval-every 100 --eval-games 100 \
  --alpha 0.015 --eps-end 0.01 --shaping 0.05 \
  --resume res://ai/rl/runs/main1/best_weights.json \
  --out res://ai/rl/runs/main2
```

训练是**可断点续训**的：`--resume` 只加载权重，不恢复优化器状态（线性 TD 没有动量，影响很小）。

---

## 9. 测试

```bash
godot --headless -s res://addons/gut/gut_cmdln.gd \
  -gconfig= -gtest=res://tests/test_rl_env.gd,res://tests/test_rl_ai.gd,res://tests/test_rl_trainer.gd -gexit
```

覆盖：

- 环境初始化、合法动作、白球碰撞、友方白球 +1、红球逐格碰撞、黑球强制移动、黄球增益、缩圈、终局、克隆独立；
- 特征反对称性、策略动作合法性；
- `GameManager -> RLAI` 的各状态动作映射；
- 训练器短跑、权重更新、产物落盘、胜率范围。
