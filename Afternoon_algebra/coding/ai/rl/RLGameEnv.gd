# RLGameEnv.gd
# 《六方对弈：弹珠碰撞战》的纯逻辑、可克隆、可自对弈环境。
#
# 设计目标
#   1. 不依赖场景树 / 节点 / 动画，可在 godot --headless -s 下高速运行。
#   2. 规则与 GameManager / Marble2D / 各 Helper 的实际执行路径保持一致：
#      - 白/黄：整段移动，碰撞时把“剩余步数”交给被撞者，自身停下；
#      - 蓝：自身逐格移动（碰撞只转移 1 步），随从按完整力度一起结算；
#      - 绿：整段移动，停下后把相邻弹珠向外推 push_range 格；
#      - 红：逐格移动，每步碰撞时把“剩余总步数”交给被撞者，自身停下；
#      - 黑：不能主动移动，强制敌方弹珠沿“大致方向 ±60°”移动 2/3 格；
#      - 白球变色、黄球死亡增益、第 20 回合开始的缩圈。
#   3. 状态是普通 Dictionary/Packed 数据，deep copy 很快，便于 1-ply 前瞻。
#
# 与游戏本体的已知差异（有意为之，见 docs/rl/README.md）：
#   - 白球变色后采用“新颜色原生规则”，而不是 WhiteMarble 策略对象的历史实现差异；
#   - 黄球增益目标由当前行动方（current_team）选择，与 GameManager 的 AI 流程一致；
#   - 平局在 max_turns 时按存活数裁定（游戏本体依赖缩圈自然结束）。
extends RefCounted

const MC = preload("res://MarbleConst.gd.gd")

# 颜色（与 MarbleConst.MarbleColor 一致）
const WHITE := 0
const BLUE := 1
const GREEN := 2
const RED := 3
const BLACK := 4
const YELLOW := 5

const CAMP_RED := 0
const CAMP_BLUE := 1

const GRID_RADIUS := 7
const MAX_POWER := 5
const MARBLES_PER_SIDE := 6

# 方向 0..5，与 Marble2D.get_neighbor_hex 完全一致
const DQ := [1, 0, -1, -1, 0, 1]
const DR := [0, 1, 1, 0, -1, -1]

# 游戏本体 BoardInitializer 的初始阵位
const RED_SLOTS := [
	Vector2i(-3, 0), Vector2i(-3, 1), Vector2i(-2, -1),
	Vector2i(-2, 0), Vector2i(-2, 1), Vector2i(-1, -1),
]
const BLUE_SLOTS := [
	Vector2i(3, -1), Vector2i(3, 0), Vector2i(2, -2),
	Vector2i(2, -1), Vector2i(2, 0), Vector2i(1, -2),
]

const PHASE_SELECT := "select"
const PHASE_RED_PICK := "red_pick"
const PHASE_YELLOW_GAIN := "yellow_gain"
const PHASE_VICTORY := "victory"

var state: Dictionary
var rng: RandomNumberGenerator
var max_turns: int = 200

var _recursion_depth: int = 0


func _init(seed_value: int = 0, skip_reset: bool = false) -> void:
	rng = RandomNumberGenerator.new()
	if seed_value == 0:
		rng.randomize()
	else:
		rng.seed = seed_value
	if not skip_reset:
		reset()


# ─────────────────────────────────────────────────────────────────────────
#  初始化 / 克隆
# ─────────────────────────────────────────────────────────────────────────

func reset(opts: Dictionary = {}) -> void:
	max_turns = int(opts.get("max_turns", 200))
	var lineup_mode: String = str(opts.get("lineup_mode", "mirrored"))
	var first_player: int = int(opts.get("first_player", rng.randi_range(0, 1)))
	if first_player != CAMP_RED and first_player != CAMP_BLUE:
		first_player = rng.randi_range(0, 1)

	var colors_red: Array = _make_lineup(lineup_mode)
	var colors_blue: Array = []
	if lineup_mode == "mirrored":
		# 双方完全镜像：同一套颜色顺序
		colors_blue = colors_red.duplicate()
	else:
		colors_blue = _make_lineup(lineup_mode)

	var marbles: Array = []
	var next_id: int = 0
	for i in range(MARBLES_PER_SIDE):
		var slot: Vector2i = RED_SLOTS[i]
		marbles.append(_make_marble(next_id, CAMP_RED, int(colors_red[i]), slot.x, slot.y))
		next_id += 1
	for i in range(MARBLES_PER_SIDE):
		var slot: Vector2i = BLUE_SLOTS[i]
		marbles.append(_make_marble(next_id, CAMP_BLUE, int(colors_blue[i]), slot.x, slot.y))
		next_id += 1

	state = {
		"marbles": marbles,
		"current_team": first_player,
		"turn": 1,
		"shrink_level": 0,
		"winner": -1,
		"phase": PHASE_SELECT,
		"active_id": -1,
		"red_power": 0,
		"red_done": 0,
		"red_dirs": [],
		"yellow_queue": [],
		"pending_camp": -1,
		"last_mover": -1,
		"last_action": "",
	}


func _make_lineup(mode: String) -> Array:
	var colors: Array = []
	if mode == "random":
		for i in range(MARBLES_PER_SIDE):
			colors.append(rng.randi_range(0, 5))
		return colors
	if mode == "fixed":
		return [WHITE, BLUE, GREEN, RED, BLACK, YELLOW]
	# mirrored：每种颜色各一个，随机排列
	colors = [WHITE, BLUE, GREEN, RED, BLACK, YELLOW]
	_shuffle(colors)
	return colors


func _make_marble(id: int, camp: int, color: int, q: int, r: int) -> Dictionary:
	return {
		"id": id,
		"camp": camp,
		"color": color,
		"q": q,
		"r": r,
		"alive": true,
		"push_range": 1,
		"max_steps": 4,
		"enhanced": false,
		"follower_safe": false,
		"has_changed": false,
		"white_origin": color == WHITE,
		"boost_count": 0,
	}


func clone():
	var e = get_script().new(1, true)
	e.state = state.duplicate(true)
	e.max_turns = max_turns
	e.rng.seed = rng.seed
	e.rng.state = rng.state
	e._recursion_depth = 0
	return e


func _shuffle(arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


# ─────────────────────────────────────────────────────────────────────────
#  基础查询
# ─────────────────────────────────────────────────────────────────────────

func is_terminal() -> bool:
	return int(state.get("winner", -1)) != -1


func current_team() -> int:
	return int(state.get("current_team", CAMP_RED))


func get_marble(id: int) -> Dictionary:
	for m in state["marbles"]:
		if int(m["id"]) == id:
			return m
	return {}


func alive_marbles(camp: int = -1) -> Array:
	var out: Array = []
	for m in state["marbles"]:
		if bool(m["alive"]) and (camp < 0 or int(m["camp"]) == camp):
			out.append(m)
	return out


func count_alive(camp: int) -> int:
	var n: int = 0
	for m in state["marbles"]:
		if bool(m["alive"]) and int(m["camp"]) == camp:
			n += 1
	return n


func in_bounds(q: int, r: int) -> bool:
	var d: int = maxi(absi(q), maxi(absi(r), absi(q + r)))
	return d <= GRID_RADIUS - int(state.get("shrink_level", 0))


func hex_distance(q1: int, r1: int, q2: int, r2: int) -> int:
	var dq: int = absi(q1 - q2)
	var dr: int = absi(r1 - r2)
	var ds: int = absi((q1 + r1) - (q2 + r2))
	return maxi(dq, maxi(dr, ds))


func marble_at(q: int, r: int) -> Dictionary:
	return _marble_at(q, r)


func _marble_at(q: int, r: int) -> Dictionary:
	for m in state["marbles"]:
		if bool(m["alive"]) and int(m["q"]) == q and int(m["r"]) == r:
			return m
	return {}


func _set_pos(m: Dictionary, q: int, r: int) -> void:
	m["q"] = q
	m["r"] = r


func _set_phase(p: String) -> void:
	state["phase"] = p


# ─────────────────────────────────────────────────────────────────────────
#  合法动作
#  动作格式：
#    {"kind":"move", "marble_id":id, "dir":0..5, "power":1..5}
#    {"kind":"red_power", "marble_id":id, "power":1..max_steps}
#    {"kind":"red_dir", "dir":0..5}
#    {"kind":"black", "marble_id":id, "target_id":id, "dir":0..5}
#    {"kind":"yellow_gain", "target_id":id}
# ─────────────────────────────────────────────────────────────────────────

func get_legal_actions() -> Array:
	var actions: Array = []
	match str(state.get("phase", PHASE_SELECT)):
		PHASE_RED_PICK:
			for d in range(6):
				actions.append({"kind": "red_dir", "dir": d})
			return actions
		PHASE_YELLOW_GAIN:
			var camp: int = int(state.get("pending_camp", CAMP_RED))
			for m in state["marbles"]:
				if bool(m["alive"]) and int(m["camp"]) == camp and _can_receive_boost(int(m["color"])):
					actions.append({"kind": "yellow_gain", "target_id": int(m["id"])})
			return actions
		PHASE_VICTORY:
			return actions

	var team: int = current_team()
	for m in state["marbles"]:
		if not bool(m["alive"]) or int(m["camp"]) != team:
			continue
		var color: int = int(m["color"])
		var mid: int = int(m["id"])
		if color == BLACK:
			for t in state["marbles"]:
				if bool(t["alive"]) and int(t["camp"]) != team:
					for d in range(6):
						actions.append({"kind": "black", "marble_id": mid, "target_id": int(t["id"]), "dir": d})
		elif color == RED:
			var max_p: int = int(m["max_steps"])
			for p in range(1, max_p + 1):
				actions.append({"kind": "red_power", "marble_id": mid, "power": p})
		else:
			for d in range(6):
				for p in range(1, MAX_POWER + 1):
					actions.append({"kind": "move", "marble_id": mid, "dir": d, "power": p})
	return actions


# 只针对某颗已选中的弹珠生成动作（用于 GameManager 的分步状态机）
func get_actions_for_marble(marble_id: int) -> Array:
	var actions: Array = []
	var m: Dictionary = get_marble(marble_id)
	if m.is_empty() or not bool(m["alive"]):
		return actions
	var team: int = int(m["camp"])
	var color: int = int(m["color"])
	if color == BLACK:
		for t in state["marbles"]:
			if bool(t["alive"]) and int(t["camp"]) != team:
				for d in range(6):
					actions.append({"kind": "black", "marble_id": marble_id, "target_id": int(t["id"]), "dir": d})
	elif color == RED:
		for p in range(1, int(m["max_steps"]) + 1):
			actions.append({"kind": "red_power", "marble_id": marble_id, "power": p})
	else:
		for d in range(6):
			for p in range(1, MAX_POWER + 1):
				actions.append({"kind": "move", "marble_id": marble_id, "dir": d, "power": p})
	return actions


# ─────────────────────────────────────────────────────────────────────────
#  执行动作
#  返回字典：
#    ok, terminal, winner, next_mover, phase, same_turn
# ─────────────────────────────────────────────────────────────────────────

func apply_action(action: Dictionary) -> Dictionary:
	if is_terminal():
		return _result(true, int(state["winner"]), current_team(), false)

	var kind: String = str(action.get("kind", ""))
	var phase: String = str(state.get("phase", PHASE_SELECT))
	var mover: int = current_team()

	match phase:
		PHASE_YELLOW_GAIN:
			if kind != "yellow_gain":
				return _result(false, -1, mover, false)
			var target: Dictionary = get_marble(int(action.get("target_id", -1)))
			if target.is_empty() or not bool(target["alive"]):
				return _result(false, -1, mover, false)
			_apply_yellow_gain(target)
			if state["yellow_queue"].size() > 0:
				state["pending_camp"] = int(state["yellow_queue"][0])
				return _result(true, -1, mover, true)
			state["pending_camp"] = -1
			_set_phase(PHASE_SELECT)
			_switch_turn()
			return _result(true, int(state["winner"]), current_team(), false)

		PHASE_RED_PICK:
			if kind != "red_dir":
				return _result(false, -1, mover, false)
			var m: Dictionary = get_marble(int(state.get("active_id", -1)))
			if m.is_empty() or not bool(m["alive"]):
				_end_red_turn()
				return _result(true, int(state["winner"]), current_team(), false)
			_execute_red_step(m, int(action.get("dir", 0)))
			if str(state["phase"]) == PHASE_RED_PICK:
				return _result(true, -1, mover, true)
			return _result(true, int(state["winner"]), current_team(), false)

		PHASE_SELECT:
			var m2: Dictionary = get_marble(int(action.get("marble_id", -1)))
			if m2.is_empty() or not bool(m2["alive"]) or int(m2["camp"]) != mover:
				return _result(false, -1, mover, false)
			match kind:
				"move":
					state["last_mover"] = mover
					state["last_action"] = "move"
					_execute_move(m2, int(action.get("dir", 0)), int(action.get("power", 3)))
					_after_turn()
				"red_power":
					state["last_mover"] = mover
					state["last_action"] = "red"
					state["active_id"] = int(m2["id"])
					state["red_power"] = clampi(int(action.get("power", 3)), 1, int(m2["max_steps"]))
					state["red_done"] = 0
					state["red_dirs"] = []
					_set_phase(PHASE_RED_PICK)
				"red":
					# 宏动作：一次性执行整段红球路线（训练 / 评估用）
					state["last_mover"] = mover
					state["last_action"] = "red"
					var total_p: int = clampi(int(action.get("power", 1)), 1, int(m2["max_steps"]))
					var plan_dirs: Array = action.get("dirs", [])
					state["active_id"] = int(m2["id"])
					state["red_power"] = total_p
					state["red_done"] = 0
					state["red_dirs"] = []
					_set_phase(PHASE_RED_PICK)
					for d in plan_dirs:
						if str(state["phase"]) != PHASE_RED_PICK:
							break
						if not bool(m2["alive"]):
							break
						_execute_red_step(m2, int(d))
						if int(state["red_done"]) >= total_p:
							break
					if str(state["phase"]) == PHASE_RED_PICK:
						_end_red_turn()
				"black":
					var t: Dictionary = get_marble(int(action.get("target_id", -1)))
					if t.is_empty() or not bool(t["alive"]) or int(t["camp"]) == mover:
						return _result(false, -1, mover, false)
					state["last_mover"] = mover
					state["last_action"] = "black"
					_execute_black(m2, t, int(action.get("dir", 0)))
					_after_turn()
				_:
					return _result(false, -1, mover, false)
			return _result(true, int(state["winner"]), current_team(), false)
	return _result(false, -1, mover, false)


func _result(ok: bool, winner: int, next_mover: int, same_turn: bool) -> Dictionary:
	return {
		"ok": ok,
		"terminal": winner != -1,
		"winner": winner,
		"next_mover": next_mover,
		"phase": str(state.get("phase", PHASE_SELECT)),
		"same_turn": same_turn,
	}


# ─────────────────────────────────────────────────────────────────────────
#  移动规则
# ─────────────────────────────────────────────────────────────────────────

func _execute_move(m: Dictionary, dir: int, power: int) -> void:
	match int(m["color"]):
		BLUE:
			_execute_blue(m, dir, power)
		GREEN:
			_execute_green(m, dir, power)
		YELLOW:
			var actual: int = clampi(power + rng.randi_range(-1, 1), 1, MAX_POWER)
			_execute_generic(m, dir, actual)
		_:
			_execute_generic(m, dir, power)


# 白球 / 黄球 / 变色后的通用移动：整段逐格，碰撞时把剩余步数交给对方
func _execute_generic(m: Dictionary, dir: int, power: int) -> void:
	var cur_q: int = int(m["q"])
	var cur_r: int = int(m["r"])
	var remaining: int = power
	while remaining > 0 and bool(m["alive"]):
		var nq: int = cur_q + int(DQ[dir])
		var nr: int = cur_r + int(DR[dir])
		if not in_bounds(nq, nr):
			_kill(m)
			return
		var target: Dictionary = _marble_at(nq, nr)
		if not target.is_empty():
			var transfer: int = remaining
			transfer = _as_collision_target(target, m, transfer)
			_continue_move(target, dir, transfer)
			return
		_set_pos(m, nq, nr)
		cur_q = nq
		cur_r = nr
		remaining -= 1


# 被撞时的步数修正：白色弹珠被友方撞击 +1
func _as_collision_target(target: Dictionary, collider: Dictionary, steps: int) -> int:
	if int(target["color"]) == WHITE and int(target["camp"]) == int(collider["camp"]):
		return steps + 1
	return steps


# 碰撞后的继续移动（通用逐格）
func _continue_move(m: Dictionary, dir: int, steps: int) -> void:
	if not bool(m["alive"]) or steps <= 0:
		return
	if _recursion_depth > 12:
		return
	_recursion_depth += 1
	var cur_q: int = int(m["q"])
	var cur_r: int = int(m["r"])
	var remaining: int = steps
	while remaining > 0 and bool(m["alive"]):
		var nq: int = cur_q + int(DQ[dir])
		var nr: int = cur_r + int(DR[dir])
		if not in_bounds(nq, nr):
			_kill(m)
			break
		var target: Dictionary = _marble_at(nq, nr)
		if not target.is_empty():
			var transfer: int = _as_collision_target(target, m, remaining)
			_continue_move(target, dir, transfer)
			break
		_set_pos(m, nq, nr)
		cur_q = nq
		cur_r = nr
		remaining -= 1
	_recursion_depth -= 1


# 蓝球：自身逐格移动（碰撞只转移 1 步），随后随从按完整力度同步结算
func _execute_blue(m: Dictionary, dir: int, power: int) -> void:
	var start_q: int = int(m["q"])
	var start_r: int = int(m["r"])
	var followers: Array = _spawn_followers(start_q, start_r, dir)

	# 蓝球自身逐格移动
	var remaining: int = power
	while remaining > 0 and bool(m["alive"]):
		var before_q: int = int(m["q"])
		var before_r: int = int(m["r"])
		_blue_step(m, dir)
		if not bool(m["alive"]):
			break
		if int(m["q"]) == before_q and int(m["r"]) == before_r:
			break
		remaining -= 1

	# 蓝球死亡则随从不再移动
	if not bool(m["alive"]):
		return
	if followers.is_empty():
		return

	var follower_cells: Dictionary = {}
	for f in followers:
		follower_cells[Vector2i(int(f["q"]), int(f["r"]))] = true

	var fail: bool = false
	for f in followers:
		if fail:
			break
		var cur_q: int = int(f["q"])
		var cur_r: int = int(f["r"])
		var rem: int = power
		while rem > 0:
			var nq: int = cur_q + int(DQ[dir])
			var nr: int = cur_r + int(DR[dir])
			if not in_bounds(nq, nr):
				fail = true
				break
			var key := Vector2i(nq, nr)
			var target: Dictionary = _marble_at(nq, nr)
			if not target.is_empty():
				# 随从撞到弹珠：对方获得剩余步数，随从停下（不进入该格）
				_continue_move(target, dir, rem)
				break
			if follower_cells.has(key):
				# 随从撞到另一个随从：随从停下
				break
			follower_cells.erase(Vector2i(cur_q, cur_r))
			follower_cells[key] = true
			cur_q = nq
			cur_r = nr
			rem -= 1

	if fail and not bool(m.get("follower_safe", false)):
		_kill(m)


func _blue_step(m: Dictionary, dir: int) -> void:
	var nq: int = int(m["q"]) + int(DQ[dir])
	var nr: int = int(m["r"]) + int(DR[dir])
	if not in_bounds(nq, nr):
		_kill(m)
		return
	var target: Dictionary = _marble_at(nq, nr)
	if not target.is_empty():
		var transfer: int = _as_collision_target(target, m, 1)
		_continue_move(target, dir, transfer)
		return
	_set_pos(m, nq, nr)


func _spawn_followers(q: int, r: int, dir: int) -> Array:
	var left: int = (dir + 1) % 6
	var right: int = (dir + 5) % 6
	var opposite: int = (dir + 3) % 6
	var out: Array = []
	var cells: Dictionary = {}
	for d in [left, right]:
		var nq: int = q + int(DQ[d])
		var nr: int = r + int(DR[d])
		if in_bounds(nq, nr) and _marble_at(nq, nr).is_empty():
			out.append({"q": nq, "r": nr})
			cells[Vector2i(nq, nr)] = true
	if out.size() < 2:
		var others: Array = []
		for d in range(6):
			if d != dir and d != opposite and d != left and d != right:
				others.append(d)
		_shuffle(others)
		for d in others:
			if out.size() >= 2:
				break
			var nq: int = q + int(DQ[d])
			var nr: int = r + int(DR[d])
			if in_bounds(nq, nr) and _marble_at(nq, nr).is_empty() and not cells.has(Vector2i(nq, nr)):
				out.append({"q": nq, "r": nr})
				cells[Vector2i(nq, nr)] = true
	return out


# 绿球：整段移动，停下后把相邻弹珠向外推 push_range 格（同时结算）
func _execute_green(m: Dictionary, dir: int, power: int) -> void:
	_execute_generic(m, dir, power)
	if not bool(m["alive"]):
		return
	var gq: int = int(m["q"])
	var gr: int = int(m["r"])
	var targets: Array = []
	for d in range(6):
		var nq: int = gq + int(DQ[d])
		var nr: int = gr + int(DR[d])
		var t: Dictionary = _marble_at(nq, nr)
		if not t.is_empty():
			targets.append({"marble": t, "dir": d})
	if targets.is_empty():
		return
	var push: int = int(m.get("push_range", 1))
	for item in targets:
		_continue_move(item["marble"], int(item["dir"]), push)


# 红球：逐格移动；碰撞时把“总剩余步数（含当前这一步）”交给对方
func _execute_red_step(m: Dictionary, dir: int) -> void:
	var total: int = int(state.get("red_power", 1))
	var done: int = int(state.get("red_done", 0))
	var nq: int = int(m["q"]) + int(DQ[dir])
	var nr: int = int(m["r"]) + int(DR[dir])
	if not in_bounds(nq, nr):
		_kill(m)
		state["red_done"] = total
		_end_red_turn()
		return

	var target: Dictionary = _marble_at(nq, nr)
	if not target.is_empty():
		var transfer: int = maxi(1, total - done)
		transfer = _as_collision_target(target, m, transfer)
		_continue_move(target, dir, transfer)
		state["red_done"] = total
		_end_red_turn()
		return

	_set_pos(m, nq, nr)
	state["red_done"] = done + 1
	var dirs: Array = state["red_dirs"]
	dirs.append(dir)
	state["red_dirs"] = dirs

	if int(state["red_done"]) >= total:
		_end_red_turn()
	else:
		_set_phase(PHASE_RED_PICK)


func _end_red_turn() -> void:
	_set_phase(PHASE_SELECT)
	state["active_id"] = -1
	state["red_power"] = 0
	state["red_done"] = 0
	state["red_dirs"] = []
	_after_turn()


# 黑球：强制敌方弹珠沿大致方向 ±60° 移动 2/3 格
func _execute_black(black: Dictionary, target: Dictionary, approx_dir: int) -> void:
	var actual_dir: int = (approx_dir + rng.randi_range(-1, 1)) % 6
	if actual_dir < 0:
		actual_dir += 6
	var steps: int = 3 if bool(black.get("enhanced", false)) else rng.randi_range(2, 3)
	_continue_move(target, actual_dir, steps)


# ─────────────────────────────────────────────────────────────────────────
#  死亡 / 后效事件
# ─────────────────────────────────────────────────────────────────────────

func _kill(m: Dictionary) -> void:
	if not bool(m["alive"]):
		return
	m["alive"] = false
	_process_death(m)


func _process_death(dead: Dictionary) -> void:
	var color: int = int(dead["color"])
	var camp: int = int(dead["camp"])

	# 黄球死亡：只有“原生黄球”才触发增益（变色成黄球的白球不触发）
	if color == YELLOW and not bool(dead.get("white_origin", false)):
		if _has_boost_target(camp):
			state["yellow_queue"].append(camp)
		return

	# 白球变色：非白、非黄的己方弹珠死亡时，一个白球变为其颜色
	if color == WHITE or color == YELLOW:
		return
	var chosen: Dictionary = {}
	var fallback: Dictionary = {}
	for m in state["marbles"]:
		if not bool(m["alive"]) or int(m["camp"]) != camp:
			continue
		if not bool(m.get("white_origin", false)):
			continue
		if int(m["color"]) != WHITE:
			if fallback.is_empty():
				fallback = m
			continue
		if not bool(m.get("has_changed", false)):
			chosen = m
			break
		if fallback.is_empty():
			fallback = m
	if chosen.is_empty():
		chosen = fallback
	if not chosen.is_empty():
		chosen["color"] = color
		chosen["has_changed"] = true


func _can_receive_boost(color: int) -> bool:
	return color == BLUE or color == GREEN or color == RED or color == BLACK


func _has_boost_target(camp: int) -> bool:
	for m in state["marbles"]:
		if bool(m["alive"]) and int(m["camp"]) == camp and _can_receive_boost(int(m["color"])):
			return true
	return false


func _apply_yellow_gain(target: Dictionary) -> void:
	var color: int = int(target["color"])
	match color:
		BLUE:
			target["follower_safe"] = true
		GREEN:
			target["push_range"] = int(target.get("push_range", 1)) + 1
		RED:
					target["max_steps"] = int(target.get("max_steps", 4)) + 1
		BLACK:
			target["enhanced"] = true
	target["boost_count"] = int(target.get("boost_count", 0)) + 1
	state["yellow_queue"].pop_front()


# ─────────────────────────────────────────────────────────────────────────
#  回合结算
# ─────────────────────────────────────────────────────────────────────────

func _after_turn() -> void:
	state["last_mover"] = int(state.get("last_mover", current_team()))
	if _check_victory():
		return
	_maybe_shrink()
	if _check_victory():
		return

	# 黄球死亡增益：在切换回合前处理
	while state["yellow_queue"].size() > 0:
		var camp: int = int(state["yellow_queue"][0])
		if _has_boost_target(camp):
			state["pending_camp"] = camp
			_set_phase(PHASE_YELLOW_GAIN)
			return
		state["yellow_queue"].pop_front()

	state["pending_camp"] = -1
	_set_phase(PHASE_SELECT)
	_switch_turn()


func _switch_turn() -> void:
	if is_terminal():
		return
	state["current_team"] = CAMP_BLUE if current_team() == CAMP_RED else CAMP_RED
	state["turn"] = int(state["turn"]) + 1
	state["phase"] = PHASE_SELECT
	state["active_id"] = -1
	state["red_power"] = 0
	state["red_done"] = 0
	state["red_dirs"] = []
	if int(state["turn"]) > max_turns:
		_adjudicate()


func _check_victory() -> bool:
	if is_terminal():
		return true
	var red_alive: bool = false
	var blue_alive: bool = false
	for m in state["marbles"]:
		if not bool(m["alive"]):
			continue
		if int(m["camp"]) == CAMP_RED:
			red_alive = true
		else:
			blue_alive = true
	if not red_alive:
		state["winner"] = CAMP_BLUE
		state["phase"] = PHASE_VICTORY
		return true
	if not blue_alive:
		state["winner"] = CAMP_RED
		state["phase"] = PHASE_VICTORY
		return true
	return false


func _adjudicate() -> void:
	var red_n: int = count_alive(CAMP_RED)
	var blue_n: int = count_alive(CAMP_BLUE)
	if red_n > blue_n:
		state["winner"] = CAMP_RED
	elif blue_n > red_n:
		state["winner"] = CAMP_BLUE
	else:
		state["winner"] = -1
	state["phase"] = PHASE_VICTORY


func _maybe_shrink() -> void:
	var turn: int = int(state["turn"])
	if turn < 20:
		return
	if (turn - 20) % 6 != 0:
		return
	var ring: int = GRID_RADIUS - int(state["shrink_level"])
	var killed: Array = []
	for m in state["marbles"]:
		if not bool(m["alive"]):
			continue
		var d: int = maxi(absi(int(m["q"])), maxi(absi(int(m["r"])), absi(int(m["q"]) + int(m["r"]))))
		if d == ring:
			killed.append(m)
	state["shrink_level"] = int(state["shrink_level"]) + 1
	for m in killed:
		_kill(m)


# ─────────────────────────────────────────────────────────────────────────
#  描述 / 调试
# ─────────────────────────────────────────────────────────────────────────

func action_to_string(a: Dictionary) -> String:
	var kind: String = str(a.get("kind", "?"))
	match kind:
		"move":
			return "move(m%d d%d p%d)" % [int(a.get("marble_id", -1)), int(a.get("dir", -1)), int(a.get("power", -1))]
		"red_power":
			return "red_power(m%d p%d)" % [int(a.get("marble_id", -1)), int(a.get("power", -1))]
		"red_dir":
			return "red_dir(d%d)" % int(a.get("dir", -1))
		"black":
			return "black(m%d -> t%d d%d)" % [int(a.get("marble_id", -1)), int(a.get("target_id", -1)), int(a.get("dir", -1))]
		"yellow_gain":
			return "yellow_gain(t%d)" % int(a.get("target_id", -1))
	return kind


func state_summary() -> String:
	var lines: Array = []
	lines.append("turn=%d team=%d phase=%s shrink=%d" % [int(state["turn"]), current_team(), str(state["phase"]), int(state["shrink_level"])])
	for m in state["marbles"]:
		if bool(m["alive"]):
			lines.append("  #%d %s %s (%d,%d)%s" % [
				int(m["id"]),
				"R" if int(m["camp"]) == CAMP_RED else "B",
				str(MC.COLOR_NAMES.get(int(m["color"]), "?")),
				int(m["q"]), int(m["r"]),
				" *" if bool(m.get("has_changed", false)) else "",
			])
	return "\n".join(lines)
