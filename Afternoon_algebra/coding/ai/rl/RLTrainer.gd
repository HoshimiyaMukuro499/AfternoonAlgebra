# RLTrainer.gd
# 自对弈强化学习训练器（线性价值函数 + TD(λ)）。
#
# 训练流程（每个 episode = 一整局）：
#   1. 用当前策略 ε-greedy 自对弈（红蓝共用一套权重，零和特征）。
#   2. 记录每个决策点的 (φ(s), mover, r_shaping, φ(s'), next_mover, terminal)。
#   3. 反向 TD(λ) 更新权重。
#   4. 定期与 Random / Greedy / 历史最佳 对战，实时报告胜率。
#
# 运行方式（headless）：
#   godot --headless -s res://ai/rl/train_headless.gd -- --games 1000
#
# 输出目录（默认 res://ai/rl/runs/<run_id>/）：
#   config.json, metrics.jsonl, report.md, summary.md,
#   weights_latest.json, best_weights.json, checkpoint_*.json
extends RefCounted

const Env = preload("res://ai/rl/RLGameEnv.gd")
const Features = preload("res://ai/rl/RLFeatures.gd")
const Policy = preload("res://ai/rl/RLPolicy.gd")

const F := 24

var cfg: Dictionary
var policy
var best_policy
var greedy_policy
var rng: RandomNumberGenerator
var eval_rng: RandomNumberGenerator
var env

var out_dir: String = ""
var abs_dir: String = ""
var eval_history: Array = []
var total_games: int = 0
var total_decisions: int = 0
var total_abs_td: float = 0.0
var total_td_n: int = 0
var window_first_wins: int = 0
var window_games: int = 0
var best_score: float = -1.0e30
var start_ms: int = 0
var last_eval: Dictionary = {}


func _init(config: Dictionary = {}) -> void:
	cfg = _default_config()
	for k in config.keys():
		cfg[k] = config[k]
	rng = RandomNumberGenerator.new()
	rng.seed = int(cfg.seed)
	eval_rng = RandomNumberGenerator.new()
	eval_rng.seed = int(cfg.seed) + 7919
	policy = Policy.new(0.02)
	best_policy = Policy.new(0.0)
	best_policy.set_weights(policy.get_weights())
	greedy_policy = _make_greedy_policy()
	env = Env.new(int(cfg.seed) + 13)


func _default_config() -> Dictionary:
	return {
		"games": 1000,
		"max_turns": 200,
		"max_decisions": 600,
		"alpha": 0.02,
		"gamma": 0.99,
		"lambda": 0.70,
		"eps_start": 0.35,
		"eps_end": 0.02,
		"eps_decay_frac": 0.70,
		"shaping": 0.10,
		"lineup_mode": "mirrored",
		"seed": 42,
		"out": "res://ai/rl/runs/auto",
		"eval_every": 100,
		"eval_games": 40,
		"report_every": 20,
		"checkpoint_every": 100,
		"resume": "",
		"quiet": false,
		"teacher_mix": 0.0,
	}


func _make_greedy_policy():
	# 手工势函数对应的固定权重（与 RLFeatures.potential 一致）
	var p = Policy.new(0.0)
	var w: Array = []
	for i in range(F):
		w.append(0.0)
	w[0] = 0.60     # 兵力
	w[20] = 0.20    # 子力价值
	w[7] = 0.12     # 中心
	w[10] = 0.10    # 敌方邻接
	w[8] = -0.18    # 边缘风险
	w[21] = 0.08    # 直线威胁
	p.set_weights(w)
	return p


# ─────────────────────────────────────────────────────────────────────────
#  主循环
# ─────────────────────────────────────────────────────────────────────────

func run() -> Dictionary:
	_setup_output()
	if str(cfg.resume) != "":
		if policy.load(str(cfg.resume)):
			best_policy.copy_from(policy)
			_log("已从 %s 恢复权重" % cfg.resume)
		else:
			_log("恢复失败，使用随机初始权重：%s" % cfg.resume)
	best_policy.save(_path("best_weights.json"))
	policy.save(_path("weights_latest.json"))
	_write_config()
	_write_summary()

	start_ms = Time.get_ticks_msec()
	var games: int = int(cfg.games)
	_log("开始训练：%d 局，seed=%d，输出=%s" % [games, int(cfg.seed), out_dir])
	_log("特征数=%d  alpha=%.3f gamma=%.2f lambda=%.2f shaping=%.2f" % [
		F, float(cfg.alpha), float(cfg.gamma), float(cfg.lambda), float(cfg.shaping)
	])

	for g in range(1, games + 1):
		var eps: float = _epsilon(g)
		var stat: Dictionary = _play_episode(eps)
		total_games += 1
		total_decisions += int(stat.get("steps", 0))
		total_abs_td += float(stat.get("abs_td", 0.0))
		total_td_n += 1
		window_games += 1
		if int(stat.get("winner", -1)) == int(stat.get("first_player", -1)):
			window_first_wins += 1

		if g % int(cfg.report_every) == 0:
			_report_train(g, eps, stat)
		if g % int(cfg.checkpoint_every) == 0:
			policy.save(_path("weights_latest.json"))

		if g % int(cfg.eval_every) == 0 or g == games:
			var ev: Dictionary = _evaluate_all(g)
			last_eval = ev
			_maybe_update_best(g, ev)
			_append_metric(g, eps, ev, stat)
			_write_report_md(g, eps)
			_write_summary_final(g, ev)
			policy.save(_path("checkpoint_%06d.json" % g))
			policy.save(_path("weights_latest.json"))
			if not bool(cfg.quiet):
				_log("评测 @%d：vs随机 %.1f%%  vs贪心 %.1f%%  vs历史最佳 %.1f%%  最佳分 %.3f" % [
					g,
					float(ev["random"]["win_rate"]) * 100.0,
					float(ev["greedy"]["win_rate"]) * 100.0,
					float(ev["best"]["win_rate"]) * 100.0,
					best_score,
				])

	# 收尾
	var final_ev: Dictionary = _evaluate_all(games)
	last_eval = final_ev
	_append_metric(games, 0.0, final_ev, {})
	_write_report_md(games, 0.0)
	_write_summary_final(games, final_ev)
	policy.save(_path("weights_latest.json"))
	best_policy.save(_path("best_weights.json"))
	var elapsed: float = float(Time.get_ticks_msec() - start_ms) / 1000.0
	_log("训练完成：%d 局，用时 %.1fs（%.2f 局/秒），最佳分 %.3f" % [
		total_games, elapsed, float(total_games) / maxf(0.001, elapsed), best_score
	])
	return {
		"games": total_games,
		"elapsed_s": elapsed,
		"best_score": best_score,
		"final_eval": final_ev,
		"out_dir": out_dir,
		"weights": policy.get_weights(),
	}


# ─────────────────────────────────────────────────────────────────────────
#  一局自对弈
# ─────────────────────────────────────────────────────────────────────────

func _play_episode(epsilon: float) -> Dictionary:
	env.reset({
		"max_turns": int(cfg.max_turns),
		"lineup_mode": str(cfg.lineup_mode),
	})
	var first_player: int = env.current_team()
	var transitions: Array = []
	var steps: int = 0
	var shape: float = float(cfg.shaping)
	var gamma: float = float(cfg.gamma)
	var teacher_mix: float = float(cfg.get("teacher_mix", 0.0))
	var use_teacher: bool = teacher_mix > 0.0 and rng.randf() < teacher_mix
	var teacher_camp: int = rng.randi_range(0, 1)

	while not env.is_terminal() and steps < int(cfg.max_decisions):
		var mover: int = env.current_team()
		var decision: Dictionary
		if use_teacher and mover == teacher_camp:
			# 教师局：一方使用固定贪心势函数，另一方继续学习
			decision = greedy_policy.choose(env, 0.0, rng)
		else:
			decision = policy.choose(env, epsilon, rng)
		if not bool(decision.get("ok", true)) or decision.get("action", {}).is_empty():
			break
		var pre: Array = decision.get("pre_features", [])
		var pre_pot: float = Features.potential_from_features(pre) * shape
		var action: Dictionary = decision["action"]
		var ar: Dictionary = env.apply_action(action)
		var used_fallback: bool = false
		if not bool(ar.get("ok", false)):
			# 防御：策略给出的动作在真实环境中失效，改用随机合法动作
			var legal: Array = env.get_legal_actions()
			if legal.is_empty():
				break
			action = legal[rng.randi_range(0, legal.size() - 1)]
			ar = env.apply_action(action)
			if not bool(ar.get("ok", false)):
				break
			used_fallback = true
		steps += 1

		var terminal: bool = env.is_terminal()
		var tr: Dictionary = {
			"phi": pre,
			"mover": mover,
			"r": 0.0,
			"terminal": terminal,
			"winner": -1,
			"next_phi": [],
			"next_mover": mover,
		}
		if terminal:
			tr["winner"] = int(env.state["winner"])
			tr["r"] = -pre_pot
		else:
			var nm: int = int(ar.get("next_mover", env.current_team()))
			var next_phi: Array = decision.get("next_features", [])
			if used_fallback or next_phi.is_empty():
				next_phi = Features.extract(env.state, nm)
			var post_pot: float = Features.potential_from_features(next_phi)
			if nm != mover:
				post_pot = -post_pot
			post_pot *= shape
			tr["r"] = gamma * post_pot - pre_pot
			tr["next_mover"] = nm
			tr["next_phi"] = next_phi
		transitions.append(tr)

	if not env.is_terminal():
		# 达到决策上限：按存活数裁定，训练时视为平局
		env._adjudicate()

	var winner: int = int(env.state["winner"])
	var abs_td: float = _td_update(transitions)
	return {
		"steps": steps,
		"winner": winner,
		"first_player": first_player,
		"turns": int(env.state["turn"]),
		"abs_td": abs_td,
		"draw": winner == -1,
		"red_alive": env.count_alive(Env.CAMP_RED),
		"blue_alive": env.count_alive(Env.CAMP_BLUE),
	}


# 反向 TD(λ)，返回平均 |δ|
func _td_update(transitions: Array) -> float:
	var n: int = transitions.size()
	if n == 0:
		return 0.0
	var gamma: float = float(cfg.gamma)
	var lam: float = float(cfg.lambda)
	var alpha: float = float(cfg.alpha)
	var traces: Array = []
	for i in range(F):
		traces.append(0.0)
	var abs_sum: float = 0.0
	var prev_mover: int = -1
	for t in range(n):
		var tr: Dictionary = transitions[t]
		# 关键：特征是从“行动方视角”定义的，交换行动方时迹要取反
		if prev_mover != -1 and int(tr["mover"]) != prev_mover:
			for i in range(F):
				traces[i] = -traces[i]
		prev_mover = int(tr["mover"])
		var v: float = policy.dot(tr["phi"])
		var delta: float = 0.0
		if bool(tr["terminal"]):
			delta = Features.terminal_value(int(tr["winner"]), int(tr["mover"])) + float(tr["r"]) - v
		else:
			var vn: float = policy.dot(tr["next_phi"])
			var v_for: float = vn if int(tr["next_mover"]) == int(tr["mover"]) else -vn
			delta = float(tr["r"]) + gamma * v_for - v
		abs_sum += absf(delta)
		if delta > 3.0:
			delta = 3.0
		elif delta < -3.0:
			delta = -3.0
		for i in range(F):
			traces[i] = gamma * lam * traces[i] + float(tr["phi"][i])
			var g: float = delta * traces[i]
			if g > 3.0:
				g = 3.0
			elif g < -3.0:
				g = -3.0
			var w: float = policy.weights[i] + alpha * g
			if w > 8.0:
				w = 8.0
			elif w < -8.0:
				w = -8.0
			policy.weights[i] = w
	# 轻微权重衰减，抑制漂移
	var decay: float = 1.0 - 1.0e-6
	for i in range(F):
		policy.weights[i] *= decay
	return abs_sum / float(n)


func _epsilon(game: int) -> float:
	var start: float = float(cfg.eps_start)
	var end: float = float(cfg.eps_end)
	var decay_games: float = maxf(1.0, float(cfg.games) * float(cfg.eps_decay_frac))
	var t: float = clampf(float(game - 1) / decay_games, 0.0, 1.0)
	return start + (end - start) * t


# ─────────────────────────────────────────────────────────────────────────
#  评估 / 对战
# ─────────────────────────────────────────────────────────────────────────

func _evaluate_all(game: int) -> Dictionary:
	var n: int = int(cfg.eval_games)
	var r1: Dictionary = _duel("random", n)
	var r2: Dictionary = _duel("greedy", n)
	var r3: Dictionary = _duel("best", n)
	var composite: float = 0.5 * float(r1["win_rate"]) + 0.5 * float(r2["win_rate"])
	return {
		"at_game": game,
		"random": r1,
		"greedy": r2,
		"best": r3,
		"composite": composite,
	}


func _duel(kind: String, games: int) -> Dictionary:
	var wins: int = 0
	var losses: int = 0
	var draws: int = 0
	for i in range(games):
		var trained_camp: int = (i / 2) % 2
		var first_player: int = i % 2
		env.reset({
			"max_turns": int(cfg.max_turns),
			"lineup_mode": str(cfg.lineup_mode),
			"first_player": first_player,
		})
		var steps: int = 0
		while not env.is_terminal() and steps < int(cfg.max_decisions):
			var acting: int = env.current_team()
			var action: Dictionary = {}
			if acting == trained_camp:
				var d: Dictionary = policy.choose(env, 0.0, eval_rng)
				action = d.get("action", {})
			else:
				match kind:
					"random":
						action = _random_action(env)
					"greedy":
						var gd: Dictionary = greedy_policy.choose(env, 0.0, eval_rng)
						action = gd.get("action", {})
					"best":
						var bd: Dictionary = best_policy.choose(env, 0.0, eval_rng)
						action = bd.get("action", {})
			if action.is_empty():
				break
			var ar: Dictionary = env.apply_action(action)
			if not bool(ar.get("ok", false)):
				var legal: Array = env.get_legal_actions()
				if legal.is_empty():
					break
				env.apply_action(legal[eval_rng.randi_range(0, legal.size() - 1)])
			steps += 1
		if not env.is_terminal():
			env._adjudicate()
		var w: int = int(env.state["winner"])
		if w == -1:
			draws += 1
		elif w == trained_camp:
			wins += 1
		else:
			losses += 1
	var total: int = maxi(1, games)
	var wr: float = (float(wins) + 0.5 * float(draws)) / float(total)
	return {
		"kind": kind,
		"games": games,
		"wins": wins,
		"losses": losses,
		"draws": draws,
		"win_rate": wr,
		"ci95": _wilson(wr, games),
	}


func _random_action(e) -> Dictionary:
	var legal: Array = e.get_legal_actions()
	if legal.is_empty():
		return {}
	return legal[eval_rng.randi_range(0, legal.size() - 1)]


# 95% Wilson 置信区间半宽
func _wilson(p: float, n: int) -> float:
	if n <= 0:
		return 0.0
	var z: float = 1.96
	var denom: float = 1.0 + z * z / float(n)
	var center: float = (p + z * z / (2.0 * float(n))) / denom
	var half: float = z * sqrt((p * (1.0 - p) + z * z / (4.0 * float(n))) / float(n)) / denom
	return half


func _maybe_update_best(game: int, ev: Dictionary) -> void:
	var score: float = float(ev["composite"])
	# 综合分提升，或当前策略对历史最佳胜率 > 55%，即刷新最佳
	var vs_best: float = float(ev["best"]["win_rate"])
	if score > best_score + 0.005 or (vs_best > 0.55 and score > best_score - 0.08):
		best_score = maxf(best_score, score)
		best_policy.copy_from(policy)
		best_policy.meta = {
			"updated_at_game": game,
			"composite": score,
			"vs_random": float(ev["random"]["win_rate"]),
			"vs_greedy": float(ev["greedy"]["win_rate"]),
		}
		best_policy.save(_path("best_weights.json"))


# ─────────────────────────────────────────────────────────────────────────
#  日志与报告
# ─────────────────────────────────────────────────────────────────────────

func _setup_output() -> void:
	out_dir = str(cfg.out)
	abs_dir = ProjectSettings.globalize_path(out_dir)
	if not DirAccess.dir_exists_absolute(abs_dir):
		DirAccess.make_dir_recursive_absolute(abs_dir)
	_log("输出目录：%s" % abs_dir)


func _path(name: String) -> String:
	return out_dir.path_join(name)


func _abs_path(name: String) -> String:
	return abs_dir.path_join(name)


func _log(msg: String) -> void:
	if bool(cfg.quiet):
		return
	print("[RL] " + msg)


func _write_config() -> void:
	var f := FileAccess.open(_abs_path("config.json"), FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(cfg, "  "))
	f.close()


func _report_train(game: int, eps: float, stat: Dictionary) -> void:
	var elapsed: float = float(Time.get_ticks_msec() - start_ms) / 1000.0
	var gps: float = float(game) / maxf(0.001, elapsed)
	var avg_td: float = total_abs_td / maxf(1.0, float(total_td_n))
	var first_rate: float = float(window_first_wins) / maxf(1.0, float(window_games))
	var wnorm: float = 0.0
	for w in policy.weights:
		wnorm += float(w) * float(w)
	wnorm = sqrt(wnorm)
	var line: String = "[%d/%d] %.1fs %.2f局/s eps=%.3f | 步数=%d 回合=%d | |δ|=%.4f |w|=%.3f | 先手胜率=%.1f%%" % [
		game, int(cfg.games), elapsed, gps, eps,
		int(stat.get("steps", 0)), int(stat.get("turns", 0)),
		avg_td, wnorm, first_rate * 100.0,
	]
	print(line)
	# 每条训练日志追加到 metrics.jsonl 的 train 记录
	var rec: Dictionary = {
		"type": "train",
		"game": game,
		"elapsed_s": elapsed,
		"games_per_s": gps,
		"epsilon": eps,
		"steps": int(stat.get("steps", 0)),
		"turns": int(stat.get("turns", 0)),
		"abs_td": avg_td,
		"weight_norm": wnorm,
		"first_player_win_rate": first_rate,
	}
	_append_jsonl("metrics.jsonl", rec)


func _append_metric(game: int, eps: float, ev: Dictionary, stat: Dictionary) -> void:
	var rec: Dictionary = {
		"type": "eval",
		"game": game,
		"elapsed_s": float(Time.get_ticks_msec() - start_ms) / 1000.0,
		"epsilon": eps,
		"random_win_rate": float(ev["random"]["win_rate"]),
		"random_ci95": float(ev["random"]["ci95"]),
		"greedy_win_rate": float(ev["greedy"]["win_rate"]),
		"greedy_ci95": float(ev["greedy"]["ci95"]),
		"best_win_rate": float(ev["best"]["win_rate"]),
		"best_ci95": float(ev["best"]["ci95"]),
		"composite": float(ev["composite"]),
		"best_score": best_score,
		"weights": policy.get_weights(),
	}
	_append_jsonl("metrics.jsonl", rec)
	eval_history.append(rec)


func _append_jsonl(name: String, rec: Dictionary) -> void:
	var p: String = _abs_path(name)
	var f := FileAccess.open(p, FileAccess.READ_WRITE)
	if f == null:
		f = FileAccess.open(p, FileAccess.WRITE)
	if f == null:
		return
	if f.get_length() > 0:
		f.seek_end()
	f.store_line(JSON.stringify(rec))
	f.close()


func _write_report_md(game: int, eps: float) -> void:
	var lines: Array = []
	lines.append("# RL 训练实时报告")
	lines.append("")
	lines.append("- 运行目录：`%s`" % out_dir)
	lines.append("- 已训练：**%d / %d** 局" % [game, int(cfg.games)])
	lines.append("- 当前 ε：%.3f" % eps)
	lines.append("- 历史最佳综合分：**%.4f**" % best_score)
	if not last_eval.is_empty():
		lines.append("- 最近一次评测：第 %d 局" % int(last_eval.get("at_game", 0)))
	lines.append("")
	lines.append("## 胜率")
	lines.append("")
	lines.append("| 对手 | 胜 | 负 | 平 | 胜率 | 95% CI |")
	lines.append("|---|---:|---:|---:|---:|---:|")
	for key in ["random", "greedy", "best"]:
		if last_eval.has(key):
			var d: Dictionary = last_eval[key]
			lines.append("| %s | %d | %d | %d | **%.1f%%** | ±%.1f%% |" % [
				_opponent_name(key), int(d["wins"]), int(d["losses"]), int(d["draws"]),
				float(d["win_rate"]) * 100.0, float(d["ci95"]) * 100.0,
			])
	lines.append("")
	lines.append("## 历次评测")
	lines.append("")
	lines.append("| 局数 | vs随机 | vs贪心 | vs历史最佳 | 综合分 | 最佳分 |")
	lines.append("|---:|---:|---:|---:|---:|---:|")
	var start_i: int = maxi(0, eval_history.size() - 30)
	for i in range(start_i, eval_history.size()):
		var r: Dictionary = eval_history[i]
		lines.append("| %d | %.1f%% | %.1f%% | %.1f%% | %.4f | %.4f |" % [
			int(r["game"]),
			float(r["random_win_rate"]) * 100.0,
			float(r["greedy_win_rate"]) * 100.0,
			float(r["best_win_rate"]) * 100.0,
			float(r["composite"]),
			float(r["best_score"]),
		])
	lines.append("")
	lines.append("## 当前权重（按绝对值排序）")
	lines.append("")
	lines.append("| # | 评分项目 | 权重 |")
	lines.append("|---:|---|---:|")
	var order: Array = []
	for i in range(F):
		order.append(i)
	order.sort_custom(func(a, b): return absf(float(policy.weights[a])) > absf(float(policy.weights[b])))
	for i in order:
		lines.append("| %d | %s | %+.4f |" % [i, Features.FEATURE_NAMES[i], float(policy.weights[i])])
	lines.append("")
	var f := FileAccess.open(_abs_path("report.md"), FileAccess.WRITE)
	if f:
		f.store_string("\n".join(lines))
		f.close()


func _opponent_name(key: String) -> String:
	match key:
		"random": return "随机 AI"
		"greedy": return "贪心 AI"
		"best": return "历史最佳"
	return key


func _write_summary() -> void:
	_write_summary_final(0, {})


func _write_summary_final(game: int, ev: Dictionary) -> void:
	var lines: Array = []
	lines.append("# RL 训练总结")
	lines.append("")
	lines.append("运行目录：`%s`" % out_dir)
	lines.append("")
	lines.append("## 配置")
	lines.append("")
	lines.append("```json")
	lines.append(JSON.stringify(cfg, "  "))
	lines.append("```")
	lines.append("")
	lines.append("## 最终胜率")
	lines.append("")
	if ev.is_empty():
		lines.append("（尚未评测）")
	else:
		lines.append("| 对手 | 胜 | 负 | 平 | 胜率 | 95% CI |")
		lines.append("|---|---:|---:|---:|---:|---:|")
		for key in ["random", "greedy", "best"]:
			var d: Dictionary = ev[key]
			lines.append("| %s | %d | %d | %d | **%.1f%%** | ±%.1f%% |" % [
				_opponent_name(key), int(d["wins"]), int(d["losses"]), int(d["draws"]),
				float(d["win_rate"]) * 100.0, float(d["ci95"]) * 100.0,
			])
	lines.append("")
	lines.append("## 学到的评分权重（当前策略）")
	lines.append("")
	lines.append("| # | 评分项目 | 权重 | 含义 |")
	lines.append("|---:|---|---:|---|")
	var order: Array = []
	for i in range(F):
		order.append(i)
	order.sort_custom(func(a, b): return absf(float(policy.weights[a])) > absf(float(policy.weights[b])))
	for i in order:
		var w: float = float(policy.weights[i])
		lines.append("| %d | %s | %+.4f | %s |" % [i, Features.FEATURE_NAMES[i], w, _weight_hint(i, w)])
	lines.append("")
	lines.append("## 文件")
	lines.append("")
	lines.append("- `best_weights.json`：历史最佳权重（游戏内 RLAI 默认加载）")
	lines.append("- `weights_latest.json`：最近一次权重")
	lines.append("- `metrics.jsonl`：逐条训练/评测指标")
	lines.append("- `report.md`：实时报告")
	var f := FileAccess.open(_abs_path("summary.md"), FileAccess.WRITE)
	if f:
		f.store_string("\n".join(lines))
		f.close()


func _weight_hint(i: int, w: float) -> String:
	if absf(w) < 0.01:
		return "几乎不使用"
	match i:
		0: return "越重视保存活"
		8: return "负值=主动远离边缘" if w < 0.0 else "正值=愿意冒险"
		7: return "越重视占中心"
		10: return "越重视贴身压迫"
		20: return "越重视高价值子力"
		21: return "越重视直线进攻"
		23: return "先手/后手节奏"
	return "正向越大越偏好" if w > 0.0 else "负向越大越回避"
