# RLPolicy.gd
# 线性价值函数 + 1-ply 前瞻策略。
#
# 价值函数：
#   V(s, camp) = w · φ(s, camp)
# 其中 φ 来自 RLFeatures.extract（24 个反对称特征）。
#
# 动作评分（从行动方 mover 视角）：
#   执行动作 a 得到后状态 s'：
#     - 终局：score = +1（mover 胜）/ -1（mover 负）
#     - 未终局：若 s' 仍轮到 mover（红球逐格、黄球增益），score = +V(s', mover)
#              否则 score = -V(s', opponent) = +V(s', mover)（零和）
#
# 性能优化：
#   - 候选动作初筛用 extract_fast（跳过展开度/直线扫描），前 K 个再用完整特征复评；
#   - 非红球动作按“方向 × 关键力度”剪枝；
#   - 红球先选力度（6 方向直线 rollout 的启发式评分），之后逐格决策，6 个方向全量复评。
extends RefCounted

const Env = preload("res://ai/rl/RLGameEnv.gd")
const Features = preload("res://ai/rl/RLFeatures.gd")

const FEATURE_COUNT := 24
const INF_NEG := -1.0e30
const TOP_K := 16

var weights: Array = []
var meta: Dictionary = {}


func _init(random_scale: float = 0.02) -> void:
	randomize_weights(random_scale)


# ─────────────────────────────────────────────────────────────────────────
#  权重
# ─────────────────────────────────────────────────────────────────────────

func randomize_weights(scale: float = 0.02) -> void:
	weights.clear()
	for i in range(FEATURE_COUNT):
		weights.append(randf_range(-scale, scale))


func zero_weights() -> void:
	weights.clear()
	for i in range(FEATURE_COUNT):
		weights.append(0.0)


func set_weights(arr: Array) -> bool:
	if arr.size() != FEATURE_COUNT:
		push_error("RLPolicy.set_weights: 期望 %d 个权重，收到 %d" % [FEATURE_COUNT, arr.size()])
		return false
	weights.clear()
	for v in arr:
		weights.append(float(v))
	return true


func get_weights() -> Array:
	return weights.duplicate()


func copy_from(other) -> void:
	set_weights(other.weights)
	meta = other.meta.duplicate(true)


func to_dict() -> Dictionary:
	return {
		"feature_count": FEATURE_COUNT,
		"feature_names": Features.FEATURE_NAMES,
		"weights": weights,
		"meta": meta,
	}


func save(path: String) -> bool:
	var abs_path: String = path
	if path.begins_with("res://") or path.begins_with("user://"):
		abs_path = ProjectSettings.globalize_path(path)
	var dir: String = abs_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(abs_path, FileAccess.WRITE)
	if f == null:
		push_error("RLPolicy.save: 无法写入 %s" % abs_path)
		return false
	f.store_string(JSON.stringify(to_dict(), "  "))
	f.close()
	return true


func load(path: String) -> bool:
	var abs_path: String = path
	if path.begins_with("res://") or path.begins_with("user://"):
		abs_path = ProjectSettings.globalize_path(path)
	if not FileAccess.file_exists(abs_path):
		return false
	var f := FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return false
	var text: String = f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_error("RLPolicy.load: JSON 解析失败 %s" % abs_path)
		return false
	var loaded: Array = parsed.get("weights", [])
	if not set_weights(loaded):
		return false
	meta = parsed.get("meta", {})
	return true


# ─────────────────────────────────────────────────────────────────────────
#  价值
# ─────────────────────────────────────────────────────────────────────────

func dot(features: Array) -> float:
	var v: float = 0.0
	var n: int = mini(features.size(), weights.size())
	for i in range(n):
		v += float(features[i]) * float(weights[i])
	return v


func value(state: Dictionary, camp: int) -> float:
	return dot(Features.extract(state, camp))


func evaluate_env(env) -> float:
	return value(env.state, env.current_team())


# ─────────────────────────────────────────────────────────────────────────
#  单动作 / 后状态评估
# ─────────────────────────────────────────────────────────────────────────

func _score_sim(sim, mover: int, full: bool) -> Dictionary:
	if bool(sim.is_terminal()):
		var w: int = int(sim.state.get("winner", -1))
		return {
			"ok": true,
			"score": Features.terminal_value(w, mover),
			"terminal": true,
			"winner": w,
			"next_mover": mover,
			"next_value": 0.0,
			"next_features": [],
			"same_turn": false,
		}
	var nm: int = int(sim.current_team())
	var nf: Array = Features.extract(sim.state, nm) if full else Features.extract_fast(sim.state, nm)
	var nv: float = dot(nf)
	var score: float = nv if nm == mover else -nv
	return {
		"ok": true,
		"score": score,
		"terminal": false,
		"winner": -1,
		"next_mover": nm,
		"next_value": nv,
		"next_features": nf,
		"same_turn": nm == mover,
	}


func _eval_action(env, action: Dictionary, mover: int, full: bool = true) -> Dictionary:
	var sim = env.clone()
	var res: Dictionary = sim.apply_action(action)
	if not bool(res.get("ok", false)):
		return {"ok": false, "score": INF_NEG}
	var out: Dictionary = _score_sim(sim, mover, full)
	out["sim"] = sim
	return out


# ─────────────────────────────────────────────────────────────────────────
#  候选生成（剪枝）
# ─────────────────────────────────────────────────────────────────────────

func _actions_for_marble(env, m: Dictionary) -> Array:
	var color: int = int(m["color"])
	var mid: int = int(m["id"])
	var team: int = int(m["camp"])
	var out: Array = []
	if color == Env.BLACK:
		for t in env.state["marbles"]:
			if bool(t["alive"]) and int(t["camp"]) != team:
				for d in range(6):
					out.append({"kind": "black", "marble_id": mid, "target_id": int(t["id"]), "dir": d})
		return out
	if color == Env.RED:
		return out  # 红球力度单独处理

	var q: int = int(m["q"])
	var r: int = int(m["r"])
	for d in range(6):
		var max_safe: int = 0
		var blocker: int = 0
		var cq: int = q
		var cr: int = r
		for s in range(1, Env.MAX_POWER + 1):
			cq += int(Env.DQ[d])
			cr += int(Env.DR[d])
			if not env.in_bounds(cq, cr):
				break
			max_safe = s
			if blocker == 0 and not env.marble_at(cq, cr).is_empty():
				blocker = s
		if max_safe == 0:
			continue  # 第一步即出界：排除自杀方向
		var powers: Array = []
		if blocker > 0:
			powers = [1, 2, 3, 4, 5]
		else:
			powers = [1]
			if max_safe >= 2:
				powers.append(2)
			if max_safe >= 3:
				powers.append(3)
			if max_safe >= 4:
				powers.append(max_safe)
		for p in powers:
			out.append({"kind": "move", "marble_id": mid, "dir": d, "power": p})
	return out


# 红球力度：对每个力度用 6 条直线 rollout 的快速价值取最优
func _red_power_action(env, m: Dictionary, mover: int, pre_features: Array) -> Dictionary:
	var mid: int = int(m["id"])
	var max_power: int = int(m.get("max_steps", 5))
	var best_power: int = 1
	var best_score: float = INF_NEG
	for power in range(1, max_power + 1):
		var power_best: float = INF_NEG
		for d in range(6):
			var sim = env.clone()
			sim.apply_action({"kind": "red_power", "marble_id": mid, "power": power})
			var step: int = 0
			while str(sim.state.get("phase", "")) == Env.PHASE_RED_PICK and step < power:
				sim.apply_action({"kind": "red_dir", "dir": d})
				step += 1
			var ev: Dictionary = _score_sim(sim, mover, false)
			if float(ev["score"]) > power_best:
				power_best = float(ev["score"])
		if power_best > best_score:
			best_score = power_best
			best_power = power
	var action: Dictionary = {"kind": "red_power", "marble_id": mid, "power": best_power}
	# 选力度用 rollout 分数；TD 的下一状态是“红球待逐格”状态，特征与当前相同
	return {
		"action": action,
		"eval": {
			"ok": true,
			"score": best_score,
			"terminal": false,
			"winner": -1,
			"next_mover": mover,
			"next_value": dot(pre_features),
			"next_features": pre_features,
			"same_turn": true,
			"sim": null,
		},
	}


# ─────────────────────────────────────────────────────────────────────────
#  主决策
# ─────────────────────────────────────────────────────────────────────────

func choose(env, epsilon: float = 0.0, rng: RandomNumberGenerator = null) -> Dictionary:
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	var mover: int = env.current_team()
	var phase: String = str(env.state.get("phase", Env.PHASE_SELECT))
	var pre: Array = Features.extract(env.state, mover)
	var pre_v: float = dot(pre)

	# 小动作空间：红球逐格 / 黄球增益，直接全量评估
	if phase != Env.PHASE_SELECT:
		var actions: Array = env.get_legal_actions()
		if actions.is_empty():
			return {"action": {}, "ok": false, "score": 0.0, "value": pre_v, "pre_features": pre}
		return _choose_among(env, actions, mover, pre, pre_v, epsilon, rng, true)

	# 选珠阶段：组装候选
	var candidates: Array = []
	for m in env.state["marbles"]:
		if not bool(m["alive"]) or int(m["camp"]) != mover:
			continue
		if int(m["color"]) == Env.RED:
			# 每个红球只给一个“启发式最优力度”
			candidates.append(_red_power_action(env, m, mover, pre))
		else:
			for a in _actions_for_marble(env, m):
				candidates.append({"action": a, "eval": {}})
	if candidates.is_empty():
		return {"action": {}, "ok": false, "score": 0.0, "value": pre_v, "pre_features": pre}

	# 1. 快速初筛
	var fast: Array = []
	fast.resize(candidates.size())
	for i in range(candidates.size()):
		var c: Dictionary = candidates[i]
		var ev: Dictionary = c.get("eval", {})
		if ev.is_empty():
			ev = _eval_action(env, c["action"], mover, false)
			c["fast_eval"] = ev
		fast[i] = ev

	# 2. 前 K 名完整复评
	var order: Array = []
	for i in range(candidates.size()):
		if bool(fast[i].get("ok", false)):
			order.append(i)
	order.sort_custom(func(a, b): return float(fast[a].get("score", INF_NEG)) > float(fast[b].get("score", INF_NEG)))
	var top: Array = order.slice(0, mini(TOP_K, order.size()))
	var full_evals: Dictionary = {}
	for i in top:
		var c: Dictionary = candidates[i]
		if not c.get("eval", {}).is_empty():
			full_evals[i] = c["eval"]  # 红球已是完整特征
		else:
			var sim = fast[i].get("sim", null)
			if sim != null:
				full_evals[i] = _score_sim(sim, mover, true)
			else:
				full_evals[i] = _eval_action(env, c["action"], mover, true)

	# 3. 选择（ε-greedy；随机分支也要拿到完整特征用于 TD）
	var choose_random: bool = epsilon > 0.0 and rng.randf() < epsilon
	var chosen_index: int = top[0] if top.size() > 0 else 0
	if choose_random:
		chosen_index = rng.randi_range(0, candidates.size() - 1)
		if not full_evals.has(chosen_index):
			var sim = fast[chosen_index].get("sim", null)
			if sim != null:
				full_evals[chosen_index] = _score_sim(sim, mover, true)
			else:
				full_evals[chosen_index] = _eval_action(env, candidates[chosen_index]["action"], mover, true)
	else:
		var best_score: float = INF_NEG
		for i in top:
			var sc: float = float(full_evals[i].get("score", INF_NEG))
			if sc > best_score + 1.0e-9:
				best_score = sc
				chosen_index = i
			elif absf(sc - best_score) <= 1.0e-9 and rng.randf() < 0.5:
				chosen_index = i

	var chosen: Dictionary = full_evals.get(chosen_index, fast[chosen_index])
	if not bool(chosen.get("ok", false)):
		return {"action": {}, "ok": false, "score": 0.0, "value": pre_v, "pre_features": pre}
	return {
		"action": candidates[chosen_index]["action"],
		"ok": true,
		"score": float(chosen["score"]),
		"value": pre_v,
		"pre_features": pre,
		"terminal": bool(chosen.get("terminal", false)),
		"winner": int(chosen.get("winner", -1)),
		"next_mover": int(chosen.get("next_mover", mover)),
		"next_value": float(chosen.get("next_value", 0.0)),
		"next_features": chosen.get("next_features", []),
		"same_turn": bool(chosen.get("same_turn", false)),
		"num_candidates": candidates.size(),
	}


# 小动作空间（红球逐格 / 黄球增益）：全量完整评估
func _choose_among(env, actions: Array, mover: int, pre: Array, pre_v: float, epsilon: float, rng: RandomNumberGenerator, full: bool) -> Dictionary:
	var evals: Array = []
	evals.resize(actions.size())
	var order: Array = []
	for i in range(actions.size()):
		var ev: Dictionary = _eval_action(env, actions[i], mover, full)
		evals[i] = ev
		if bool(ev.get("ok", false)):
			order.append(i)
	if order.is_empty():
		return {"action": {}, "ok": false, "score": 0.0, "value": pre_v, "pre_features": pre}
	var choose_random: bool = epsilon > 0.0 and rng.randf() < epsilon
	var idx: int = order[0]
	if choose_random:
		idx = order[rng.randi_range(0, order.size() - 1)]
	else:
		var best: float = INF_NEG
		for i in order:
			var sc: float = float(evals[i]["score"])
			if sc > best + 1.0e-9:
				best = sc
				idx = i
			elif absf(sc - best) <= 1.0e-9 and rng.randf() < 0.5:
				idx = i
	var ev2: Dictionary = evals[idx]
	return {
		"action": actions[idx],
		"ok": true,
		"score": float(ev2["score"]),
		"value": pre_v,
		"pre_features": pre,
		"terminal": bool(ev2.get("terminal", false)),
		"winner": int(ev2.get("winner", -1)),
		"next_mover": int(ev2.get("next_mover", mover)),
		"next_value": float(ev2.get("next_value", 0.0)),
		"next_features": ev2.get("next_features", []),
		"same_turn": bool(ev2.get("same_turn", false)),
		"num_candidates": actions.size(),
	}
