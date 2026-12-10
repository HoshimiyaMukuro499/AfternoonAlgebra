# RL 训练器（快速入口）

完整设计、评分项目、结果与规则说明见仓库根目录：`docs/rl/README.md`。

短版 PDF 报告：`docs/rl/RL训练报告.pdf`（LaTeX 源码 `docs/rl/report.tex`）。

## 一条命令开始训练

Windows PowerShell（推荐，自动找 Godot）：

```powershell
cd Afternoon_algebra\coding
.\ai\rl\run_training.ps1 -Games 1000 -EvalEvery 100 -EvalGames 40
```

Git Bash：

```bash
cd Afternoon_algebra/coding
./ai/rl/run_training.sh --games 1000 --eval-every 100 --eval-games 40
```

或者直接调用 Godot：

```bash
godot --headless -s res://ai/rl/train_headless.gd -- --games 1000 --out res://ai/rl/runs/exp1
```

## 实时报告

训练过程中控制台会打印：

```
[100/400] 56.8s 1.76局/s eps=0.233 | 步数=34 回合=33 | |δ|=0.0624 |w|=0.848 | 先手胜率=46.0%
[RL] 评测 @100：vs随机 100.0%  vs贪心 55.0%  vs历史最佳 80.0%  最佳分 0.825
```

同时写入 `ai/rl/runs/<run>/`：

- `report.md`：胜率表 + 当前评分权重（实时覆盖）
- `metrics.jsonl`：逐条训练/评测指标
- `best_weights.json`：历史最佳权重
- `summary.md`：最终总结

## 部署到游戏

```powershell
Copy-Item ai\rl\runs\<run>\best_weights.json ai\rl\weights\best_weights.json
```

游戏菜单选择 **AI vs AI**（红蓝双方）或 **玩家 vs AI**（玩家挑战 RL AI），都会使用 `ai/RLAI.gd` 加载该权重。

## 只评测

```bash
godot --headless -s res://ai/rl/train_headless.gd -- \
  --eval-only --weights res://ai/rl/runs/main1/best_weights.json --eval-games 100
```

## 测试

```bash
godot --headless -s res://addons/gut/gut_cmdln.gd \
  -gconfig= -gtest=res://tests/test_rl_env.gd,res://tests/test_rl_ai.gd,res://tests/test_rl_trainer.gd -gexit
```
