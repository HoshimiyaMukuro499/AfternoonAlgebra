# train_headless.gd
# 强化学习训练 / 评估 / 基准测试的无界面入口。
#
# 用法（在项目根目录 Afternoon_algebra/coding 下）：
#   godot --headless -s res://ai/rl/train_headless.gd -- --games 1000
#   godot --headless -s res://ai/rl/train_headless.gd -- --games 200 --eval-every 50 --out res://ai/rl/runs/demo
#   godot --headless -s res://ai/rl/train_headless.gd -- --eval-only --weights res://ai/rl/runs/demo/best_weights.json
#   godot --headless -s res://ai/rl/train_headless.gd -- --benchmark 20
#
# 所有参数都可省略，默认值见 RLTrainer._default_config()。
extends SceneTree

const Trainer = preload("res://ai/rl/RLTrainer.gd")
const Policy = preload("res://ai/rl/RLPolicy.gd")
const Env = preload("res://ai/rl/RLGameEnv.gd")


func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var opts: Dictionary = _parse_args(args)
	if bool(opts.get("help", false)):
		_print_help()
		quit(0)
		return

	if opts.has("benchmark"):
		_run_benchmark(int(opts["benchmark"]))
		quit(0)
		return

	if bool(opts.get("eval-only", false)):
		_run_eval_only(opts)
		quit(0)
		return

	var cfg: Dictionary = {
		"games": int(opts.get("games", 1000)),
		"eval_every": int(opts.get("eval-every", 100)),
		"eval_games": int(opts.get("eval-games", 40)),
		"report_every": int(opts.get("report-every", 20)),
		"checkpoint_every": int(opts.get("checkpoint-every", 100)),
		"alpha": float(opts.get("alpha", 0.02)),
		"gamma": float(opts.get("gamma", 0.99)),
		"lambda": float(opts.get("lambda", 0.70)),
		"eps_start": float(opts.get("eps-start", 0.35)),
		"eps_end": float(opts.get("eps-end", 0.02)),
		"shaping": float(opts.get("shaping", 0.10)),
		"max_turns": int(opts.get("max-turns", 200)),
		"seed": int(opts.get("seed", 42)),
		"out": str(opts.get("out", "res://ai/rl/runs/auto")),
		"lineup_mode": str(opts.get("lineups", "mirrored")),
		"resume": str(opts.get("resume", "")),
		"quiet": bool(opts.get("quiet", false)),
		"teacher_mix": float(opts.get("teacher-mix", 0.0)),
	}
	if opts.has("out"):
		cfg["out"] = str(opts["out"])
	var trainer = Trainer.new(cfg)
	var result: Dictionary = trainer.run()
	print("[RL] 结果：best_score=%.4f  out=%s" % [float(result["best_score"]), str(result["out_dir"])])
	quit(0)


func _run_eval_only(opts: Dictionary) -> void:
	var weights_path: String = str(opts.get("weights", "res://ai/rl/runs/auto/best_weights.json"))
	var policy = Policy.new(0.0)
	if not policy.load(weights_path):
		push_error("[RL] 无法加载权重：%s" % weights_path)
		quit(1)
		return
	var cfg: Dictionary = {
		"games": 1,
		"eval_games": int(opts.get("eval-games", 100)),
		"eval_every": 1,
		"report_every": 1,
		"checkpoint_every": 1,
		"max_turns": int(opts.get("max-turns", 200)),
		"seed": int(opts.get("seed", 42)),
		"out": str(opts.get("out", "res://ai/rl/runs/eval_only")),
		"quiet": bool(opts.get("quiet", false)),
		"teacher_mix": float(opts.get("teacher-mix", 0.0)),
	}
	var t = Trainer.new(cfg)
	t.policy = policy
	t.best_policy.copy_from(policy)
	t._setup_output()
	var ev: Dictionary = t._evaluate_all(0)
	print("[RL] 纯评测：%s" % weights_path)
	for key in ["random", "greedy", "best"]:
		var d: Dictionary = ev[key]
		print("  vs %-7s 胜率 %.1f%%  (胜 %d 负 %d 平 %d, n=%d, ±%.1f%%)" % [
			key, float(d["win_rate"]) * 100.0, int(d["wins"]), int(d["losses"]),
			int(d["draws"]), int(d["games"]), float(d["ci95"]) * 100.0,
		])
	quit(0)


func _run_benchmark(games: int) -> void:
	var env = Env.new(2026)
	var rng = RandomNumberGenerator.new()
	rng.seed = 99
	var t0: int = Time.get_ticks_msec()
	var steps_total: int = 0
	for i in range(games):
		env.reset({"lineup_mode": "mirrored"})
		var steps: int = 0
		while not env.is_terminal() and steps < 600:
			var legal: Array = env.get_legal_actions()
			if legal.is_empty():
				break
			env.apply_action(legal[rng.randi_range(0, legal.size() - 1)])
			steps += 1
		steps_total += steps
	var dt: float = float(Time.get_ticks_msec() - t0) / 1000.0
	print("[bench] 随机策略：%d 局 / %.2fs = %.1f 局/秒，平均 %d 决策/局" % [
		games, dt, float(games) / maxf(0.001, dt), steps_total / maxi(1, games)
	])


func _parse_args(args: PackedStringArray) -> Dictionary:
	var opts: Dictionary = {}
	var i: int = 0
	while i < args.size():
		var a: String = args[i]
		if a.begins_with("--"):
			var key: String = a.substr(2)
			if key == "help":
				opts["help"] = true
				i += 1
				continue
			if key == "eval-only":
				opts["eval-only"] = true
				i += 1
				continue
			if key == "quiet":
				opts["quiet"] = true
				i += 1
				continue
			if i + 1 < args.size() and not args[i + 1].begins_with("--"):
				opts[key] = args[i + 1]
				i += 2
			else:
				opts[key] = true
				i += 1
		else:
			i += 1
	return opts


func _print_help() -> void:
	print("""
AfternoonAlgebra RL 训练器

  --games N            自对弈局数（默认 1000）
  --eval-every N       每 N 局评测一次（默认 100）
  --eval-games N       每次评测对每个对手打 N 局（默认 40）
  --report-every N     每 N 局打印一次训练日志（默认 20）
  --checkpoint-every N 每 N 局保存一次权重（默认 100）
  --alpha F            学习率（默认 0.02）
  --gamma F            折扣（默认 0.99）
  --lambda F           TD(λ) 的 λ（默认 0.70）
  --eps-start/--eps-end 探索率（默认 0.35 -> 0.02）
  --shaping F          势函数奖励塑形系数（默认 0.10，0 关闭）
  --max-turns N        单局最大回合（默认 200）
  --lineups MODE       mirrored | random | fixed（默认 mirrored）
  --seed N             随机种子（默认 42）
  --out PATH           输出目录（默认 res://ai/rl/runs/auto）
  --resume PATH        从已有权重继续训练
  --eval-only          只评测
  --weights PATH       配合 --eval-only 的权重路径
  --benchmark N        测速：随机策略跑 N 局
  --quiet              减少输出
  --teacher-mix F      与固定贪心教师对练的比例（0~1，默认 0）
""")
