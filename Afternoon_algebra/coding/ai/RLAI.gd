# RLAI.gd
# 游戏内强化学习 AI：把 GameManager 的状态映射到 RLGameEnv，用训练好的
# 线性价值函数 + 1-ply 前瞻做决策。
#
# 训练入口：ai/rl/train_headless.gd
# 权重文件：ai/rl/weights/best_weights.json（不存在时回退到手工贪心权重）
#
# 决策流程：
#   IDLE                  -> 选一颗己方弹珠，并把整回合计划缓存到 _plan
#   MARBLE_SELECTED       -> 红球报 red_power，其他球报 select_direction
#   DIRECTION_SELECTED    -> 报 select_power
#   RED_DIRECTION_PICKING -> 对当前局面做 6 方向 1-ply 评估，报 red_direction
#   BLACK_MARBLE_SELECTED -> 报黑球目标
#   BLACK_TARGET_PICKING  -> 报黑球大致方向
#   YELLOW_GAIN_PICKING   -> 选一个可增益的己方弹珠
extends AIStrategy

const MC = preload("res://MarbleConst.gd.gd")
const Env = preload("res://ai/rl/RLGameEnv.gd")
const Policy = preload("res://ai/rl/RLPolicy.gd")

const FEATURE_COUNT := 24

const DEFAULT_WEIGHT_PATHS := [
	"res://ai/rl/weights/best_weights.json",
	"res://ai/rl/runs/main1/best_weights.json",
	"res://ai/rl/runs/auto/best_weights.json",
]

const DQ := [1, 0, -1, -1, 0, 1]
const DR := [0, 1, 1, 0, -1, -1]

var weights_path: String = ""
var policy
var _rng: RandomNumberGenerator
var _plan: Dictionary = {}
var _plan_turn: int = -1
var _plan_camp: int = -1


func _init() -> void:
	_rng = RandomNumberGenerator.new()
	_rng.randomize()
	policy = Policy.new(0.0)
	if not _load_default_weights():
		policy.set_weights(_greedy_weights())


# ─────────────────────────────────────────────────────────────────────────
#  权重接口（兼容旧 RLAI）
# ─────────────────────────────────────────────────────────────────────────

func _load_default_weights() -> bool:
	if weights_path != "" and policy.load(weights_path):
		return true
	for p in DEFAULT_WEIGHT_PATHS:
		if policy.load(p):
			weights_path = p
			return true
	return false


func _greedy_weights() -> Array:
	var w: Array = []
	for i in range(FEATURE_COUNT):
		w.append(0.0)
	w[0] = 0.60
	w[20] = 0.20
	w[7] = 0.12
	w[10] = 0.10
	w[8] = -0.18
	w[21] = 0.08
	return w


func get_feature_count() -> int:
	return FEATURE_COUNT


func get_weights() -> Array:
	return policy.get_weights()


func set_weights(arr: Array) -> void:
	policy.set_weights(arr)


func save_weights(path: String) -> bool:
	return policy.save(path)


func load_weights(path: String) -> bool:
	var ok: bool = policy.load(path)
	if ok:
		weights_path = path
	return ok


# ─────────────────────────────────────────────────────────────────────────
#  主决策入口
# ─────────────────────────────────────────────────────────────────────────

func decide(gm: GameManager) -> Dictionary:
	if gm.setup_phase_active:
		return _decide_setup(gm)
	match gm.current_state:
		GameManager.TurnState.IDLE:
			return _decide_idle(gm)
		GameManager.TurnState.MARBLE_SELECTED:
			return _decide_marble_selected(gm)
		GameManager.TurnState.DIRECTION_SELECTED:
			return _decide_direction_selected(gm)
		GameManager.TurnState.RED_DIRECTION_PICKING:
			return _decide_red_dir(gm)
		GameManager.TurnState.BLACK_MARBLE_SELECTED:
			return _decide_black_target(gm)
		GameManager.TurnState.BLACK_TARGET_PICKING:
			return _decide_black_dir(gm)
		GameManager.TurnState.YELLOW_GAIN_PICKING:
			return _decide_yellow_gain(gm)
	return {}


func evaluate(gm: GameManager, for_camp: int) -> float:
	var env = _capture_env(gm, "select")
	return policy.value(env.state, for_camp)


# ─────────────────────────────────────────────────────────────────────────
#  各状态决策
# ─────────────────────────────────────────────────────────────────────────

func _decide_idle(gm: GameManager) -> Dictionary:
	var env = _capture_env(gm, "select")
	var d: Dictionary = policy.choose(env, 0.0, _rng)
	if not bool(d.get("ok", false)):
		return _fallback_select(gm)
	var action: Dictionary = d["action"]
	_plan = action.duplicate(true)
	_plan_turn = int(gm.turn_number)
	_plan_camp = int(gm.current_team)
	var marble = _find_marble_by_id(gm, int(action.get("marble_id", -1)))
	if marble == null:
		return _fallback_select(gm)
	return {"action": "select_marble", "marble": marble}


func _decide_marble_selected(gm: GameManager) -> Dictionary:
	var marble = gm.selected_marble
	if marble == null or not is_instance_valid(marble):
		return _fallback_select(gm)
	if _plan_valid(gm) and int(_plan.get("marble_id", -1)) == int(marble.get_instance_id()):
		var kind: String = str(_plan.get("kind", ""))
		if kind == "red_power":
			return {"action": "red_power", "power": int(_plan.get("power", 3))}
		if kind == "move":
			return {"action": "select_direction", "direction": int(_plan.get("dir", 0))}
	# 计划缺失：用局部启发式
	if int(marble.color) == MC.MarbleColor.RED:
		var max_steps: int = int(marble.get("max_steps")) if "max_steps" in marble else 5
		return {"action": "red_power", "power": mini(3, max_steps)}
	return {"action": "select_direction", "direction": _best_direction_to_enemy(gm, marble)}


func _decide_direction_selected(gm: GameManager) -> Dictionary:
	if _plan_valid(gm) and str(_plan.get("kind", "")) == "move":
		return {"action": "select_power", "power": int(_plan.get("power", 3))}
	return {"action": "select_power", "power": 3}


func _decide_red_dir(gm: GameManager) -> Dictionary:
	var env = _capture_env(gm, "red_pick")
	var d: Dictionary = policy.choose(env, 0.0, _rng)
	if bool(d.get("ok", false)):
		var a: Dictionary = d["action"]
		if str(a.get("kind", "")) == "red_dir":
			return {"action": "red_direction", "direction": int(a.get("dir", 0))}
	return {"action": "red_direction", "direction": 0}


func _decide_black_target(gm: GameManager) -> Dictionary:
	if _plan_valid(gm) and str(_plan.get("kind", "")) == "black":
		var t = _find_marble_by_id(gm, int(_plan.get("target_id", -1)))
		if t != null:
			return {"action": "select_enemy", "marble": t}
	# 回退：选择最靠近边缘的敌方
	var best = null
	var best_edge: float = 1.0e30
	for m in gm.all_marbles:
		if not is_instance_valid(m) or not m.is_alive or int(m.camp) == int(gm.current_team):
			continue
		var p: Vector2i = _hex_of(gm, m)
		var d: int = maxi(absi(p.x), maxi(absi(p.y), absi(p.x + p.y)))
		if float(d) < best_edge:
			best_edge = float(d)
			best = m
	if best == null:
		return {}
	return {"action": "select_enemy", "marble": best}


func _decide_black_dir(gm: GameManager) -> Dictionary:
	if _plan_valid(gm) and str(_plan.get("kind", "")) == "black":
		return {"action": "select_approx_direction", "direction": int(_plan.get("dir", 0))}
	return {"action": "select_approx_direction", "direction": 0}


func _decide_yellow_gain(gm: GameManager) -> Dictionary:
	var env = _capture_env(gm, "yellow_gain")
	var d: Dictionary = policy.choose(env, 0.0, _rng)
	if bool(d.get("ok", false)):
		var a: Dictionary = d["action"]
		if str(a.get("kind", "")) == "yellow_gain":
			var t = _find_marble_by_id(gm, int(a.get("target_id", -1)))
			if t != null:
				return {"action": "yellow_gain", "marble": t}
	# 回退：第一个可增益的己方弹珠
	var camp: int = int(gm._yellow_gain_camp) if "_yellow_gain_camp" in gm else int(gm.current_team)
	for m in gm.all_marbles:
		if not is_instance_valid(m) or not m.is_alive or int(m.camp) != camp:
			continue
		var c: int = int(m.color)
		if c == MC.MarbleColor.BLUE or c == MC.MarbleColor.GREEN or c == MC.MarbleColor.RED or c == MC.MarbleColor.BLACK:
			return {"action": "yellow_gain", "marble": m}
	return {}


# ─────────────────────────────────────────────────────────────────────────
#  GameManager -> RLGameEnv
# ─────────────────────────────────────────────────────────────────────────

func _capture_env(gm: GameManager, phase: String) -> Env:
	var marbles: Array = []
	for marble in gm.all_marbles:
		if not is_instance_valid(marble) or not bool(marble.is_alive):
			continue
		var p: Vector2i = _hex_of(gm, marble)
		var is_white_origin: bool = "has_changed" in marble
		marbles.append({
			"id": int(marble.get_instance_id()),
			"camp": int(marble.camp),
			"color": int(marble.color),
			"q": p.x,
			"r": p.y,
			"alive": true,
			"push_range": int(marble.get("push_range")) if "push_range" in marble else 1,
			"max_steps": int(marble.get("max_steps")) if "max_steps" in marble else 5,
			"enhanced": bool(marble.get("enhanced")) if "enhanced" in marble else false,
			"follower_safe": bool(marble.get("follower_safe")) if "follower_safe" in marble else false,
			"has_changed": bool(marble.get("has_changed")) if "has_changed" in marble else false,
			"white_origin": is_white_origin,
			"boost_count": int(marble.get("boost_count")) if "boost_count" in marble else 0,
		})

	var shrink: int = 0
	if gm.hex_grid:
		shrink = int(gm.hex_grid.shrink_level)

	var state: Dictionary = {
		"marbles": marbles,
		"current_team": int(gm.current_team),
		"turn": maxi(1, int(gm.turn_number)),
		"shrink_level": shrink,
		"winner": -1,
		"phase": phase if phase != "auto" else Env.PHASE_SELECT,
		"active_id": -1,
		"red_power": 0,
		"red_done": 0,
		"red_dirs": [],
		"yellow_queue": [],
		"pending_camp": -1,
		"last_mover": int(gm.current_team) if _is_mid_turn(gm) else (1 - int(gm.current_team)),
		"last_action": "",
	}

	if phase == "red_pick":
		var red = gm.selected_marble
		if red != null and is_instance_valid(red):
			state["active_id"] = int(red.get_instance_id())
		state["red_power"] = int(gm.red_total_steps)
		state["red_done"] = int(gm.red_moved_steps)
		state["red_dirs"] = gm.red_step_directions.duplicate()
	elif phase == "yellow_gain":
		var camp: int = int(gm.current_team)
		if "_yellow_gain_camp" in gm:
			camp = int(gm._yellow_gain_camp)
		state["pending_camp"] = camp

	var env = Env.new(1, true)
	env.state = state
	env.max_turns = 1000
	env.rng.seed = _rng.randi()
	return env


func _is_mid_turn(gm: GameManager) -> bool:
	return gm.current_state in [
		GameManager.TurnState.MARBLE_SELECTED,
		GameManager.TurnState.DIRECTION_SELECTED,
		GameManager.TurnState.RED_DIRECTION_PICKING,
		GameManager.TurnState.BLACK_MARBLE_SELECTED,
		GameManager.TurnState.BLACK_TARGET_PICKING,
		GameManager.TurnState.BLACK_DIRECTION_PICKING,
		GameManager.TurnState.YELLOW_GAIN_PICKING,
	]


func _hex_of(gm: GameManager, marble) -> Vector2i:
	var v: Vector2 = Vector2.ZERO
	if gm.hex_grid:
		v = gm.hex_grid.get_marble_hex(marble)
	else:
		v = marble.hex_coord
	return Vector2i(int(round(v.x)), int(round(v.y)))


func _find_marble_by_id(gm: GameManager, id: int):
	for marble in gm.all_marbles:
		if is_instance_valid(marble) and int(marble.get_instance_id()) == id:
			return marble
	return null


func _plan_valid(gm: GameManager) -> bool:
	return (
		not _plan.is_empty()
		and _plan_turn == int(gm.turn_number)
		and _plan_camp == int(gm.current_team)
	)


# ─────────────────────────────────────────────────────────────────────────
#  回退启发式
# ─────────────────────────────────────────────────────────────────────────

func _fallback_select(gm: GameManager) -> Dictionary:
	var fallback = null
	for m in gm.all_marbles:
		if is_instance_valid(m) and m.is_alive and int(m.camp) == int(gm.current_team):
			if int(m.color) != MC.MarbleColor.BLACK:
				return {"action": "select_marble", "marble": m}
			if fallback == null:
				fallback = m
	if fallback != null:
		return {"action": "select_marble", "marble": fallback}
	return {}


func _best_direction_to_enemy(gm: GameManager, marble) -> int:
	var p: Vector2i = _hex_of(gm, marble)
	var target: Vector2i = p
	var best_d: int = 1 << 30
	for m in gm.all_marbles:
		if is_instance_valid(m) and m.is_alive and int(m.camp) != int(marble.camp):
			var q: Vector2i = _hex_of(gm, m)
			var d: int = maxi(absi(p.x - q.x), maxi(absi(p.y - q.y), absi((p.x + p.y) - (q.x + q.y))))
			if d < best_d:
				best_d = d
				target = q
	var best_dir: int = 0
	var best_score: int = 1 << 30
	for dir in range(6):
		var nq: int = p.x + int(DQ[dir])
		var nr: int = p.y + int(DR[dir])
		var d2: int = maxi(absi(nq - target.x), maxi(absi(nr - target.y), absi((nq + nr) - (target.x + target.y))))
		if d2 < best_score:
			best_score = d2
			best_dir = dir
	return best_dir


# ─────────────────────────────────────────────────────────────────────────
#  选珠 / 布阵阶段（沿用启发式，不参与 RL 训练）
# ─────────────────────────────────────────────────────────────────────────

func _decide_setup(gm: GameManager) -> Dictionary:
	match gm.setup_state:
		GameManager.SetupState.COLOR_SELECT:
			return _decide_setup_color(gm)
		GameManager.SetupState.PLACEMENT:
			return _decide_setup_placement(gm)
	return {}


func _decide_setup_color(gm: GameManager) -> Dictionary:
	var camp: int = int(gm.setup_current_team)
	var used: Array = []
	for marble in gm.all_marbles:
		if is_instance_valid(marble) and int(marble.camp) == camp:
			used.append(int(marble.color))
	var priority := [
		MC.MarbleColor.WHITE,
		MC.MarbleColor.BLUE,
		MC.MarbleColor.GREEN,
		MC.MarbleColor.RED,
		MC.MarbleColor.YELLOW,
		MC.MarbleColor.BLACK,
	]
	for color in priority:
		if color not in used:
			return {"action": "setup_color", "color": color}
	return {"action": "setup_color", "color": _rng.randi_range(0, 5)}


func _decide_setup_placement(gm: GameManager) -> Dictionary:
	var positions: Array = gm.hex_grid.get_available_positions(gm.setup_current_team)
	var available: Array = []
	for pos in positions:
		var q: int = int(pos.x)
		var r: int = int(pos.y)
		if gm.hex_grid.get_marble_at(q, r) == null:
			available.append(Vector2i(q, r))
	if available.is_empty():
		return {}
	var existing: Array = []
	for marble in gm.all_marbles:
		if is_instance_valid(marble) and int(marble.camp) == int(gm.setup_current_team):
			existing.append(_hex_of(gm, marble))
	var best_pos: Vector2i = available[0]
	var best_score: float = -1.0e30
	for pos in available:
		var center_score: float = float(MC.GRID_RADIUS - _hex_dist(pos, Vector2i.ZERO)) / float(MC.GRID_RADIUS)
		var min_dist: float = 999.0
		for ep in existing:
			min_dist = minf(min_dist, float(_hex_dist(pos, ep)))
		var spread_score: float = 1.0 if existing.is_empty() else clampf(min_dist / 3.0, 0.0, 1.0)
		var zone_bonus: float = 0.0
		if int(gm.setup_current_team) == MC.Camp.RED and pos.x >= -3:
			zone_bonus = 0.3
		elif int(gm.setup_current_team) == MC.Camp.BLUE and pos.x <= 3:
			zone_bonus = 0.3
		var score: float = center_score * 0.4 + spread_score * 0.4 + zone_bonus * 0.2
		if score > best_score:
			best_score = score
			best_pos = pos
	return {"action": "setup_place", "q": best_pos.x, "r": best_pos.y}


func _hex_dist(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), maxi(absi(a.y - b.y), absi((a.x + a.y) - (b.x + b.y))))
