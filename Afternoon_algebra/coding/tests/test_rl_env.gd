# test_rl_env.gd
# 强化学习环境的规则单元测试（纯逻辑，不依赖场景树）
extends "res://tests/base_test.gd"

const Env = preload("res://ai/rl/RLGameEnv.gd")
const Features = preload("res://ai/rl/RLFeatures.gd")
const Policy = preload("res://ai/rl/RLPolicy.gd")

const RED_CAMP = 0
const BLUE_CAMP = 1
const WHITE = 0
const BLUE = 1
const GREEN = 2
const RED = 3
const BLACK = 4
const YELLOW = 5

var env


func before_each() -> void:
	env = Env.new(1234)


func after_each() -> void:
	env = null


func _m(id: int, camp: int, color: int, q: int, r: int) -> Dictionary:
	return {
		"id": id, "camp": camp, "color": color, "q": q, "r": r, "alive": true,
		"push_range": 1, "max_steps": 5, "enhanced": false, "follower_safe": false,
		"has_changed": false, "white_origin": color == WHITE, "boost_count": 0,
	}


func _scenario(marbles: Array, team: int = RED_CAMP) -> void:
	env.state["marbles"] = marbles
	env.state["current_team"] = team
	env.state["turn"] = 1
	env.state["shrink_level"] = 0
	env.state["winner"] = -1
	env.state["phase"] = "select"
	env.state["active_id"] = -1
	env.state["red_power"] = 0
	env.state["red_done"] = 0
	env.state["red_dirs"] = []
	env.state["yellow_queue"] = []
	env.state["pending_camp"] = -1
	env.state["last_mover"] = 1 - team
	env.state["last_action"] = ""


func test_reset_creates_full_board() -> void:
	var e = Env.new(7)
	e.reset({"lineup_mode": "mirrored"})
	assert_eq(e.state["marbles"].size(), 12, "应创建 12 颗弹珠")
	assert_eq(e.count_alive(RED_CAMP), 6, "红方 6 颗")
	assert_eq(e.count_alive(BLUE_CAMP), 6, "蓝方 6 颗")
	var ids = {}
	for m in e.state["marbles"]:
		assert_true(bool(m["alive"]), "初始全部存活")
		assert_true(e.in_bounds(int(m["q"]), int(m["r"])), "初始位置应在棋盘内")
		ids[int(m["id"])] = true
	assert_eq(ids.size(), 12, "id 唯一")


func test_legal_actions_non_empty() -> void:
	var e = Env.new(8)
	e.reset({"lineup_mode": "mirrored"})
	assert_gt(e.get_legal_actions().size(), 0, "应有合法动作")
	for a in e.get_legal_actions():
		assert_true(a.has("kind"), "动作应包含 kind")


func test_white_collision_transfers_remaining_steps() -> void:
	_scenario([_m(0, RED_CAMP, WHITE, -1, 0), _m(1, BLUE_CAMP, WHITE, 0, 0)])
	var r = env.apply_action({"kind": "move", "marble_id": 0, "dir": 0, "power": 3})
	assert_true(bool(r["ok"]), "动作应成功")
	assert_eq(env.get_marble(0)["q"], -1, "白球撞到目标后停在原地")
	assert_eq(env.get_marble(0)["r"], 0, "白球停在原地")
	assert_eq(env.get_marble(1)["q"], 3, "被撞白球获得剩余 3 步")
	assert_eq(env.current_team(), BLUE_CAMP, "应切换到蓝方")


func test_friendly_white_collision_gets_bonus_step() -> void:
	_scenario([_m(0, RED_CAMP, WHITE, -1, 0), _m(1, RED_CAMP, WHITE, 0, 0)])
	env.apply_action({"kind": "move", "marble_id": 0, "dir": 0, "power": 3})
	assert_eq(env.get_marble(1)["q"], 4, "友方白球被撞时 +1 步（3+1=4）")


func test_red_step_and_collision_transfer() -> void:
	_scenario([_m(0, RED_CAMP, RED, -1, 0), _m(1, BLUE_CAMP, WHITE, 1, 0)])
	var r = env.apply_action({"kind": "red_power", "marble_id": 0, "power": 3})
	assert_true(bool(r["ok"]), "选力度成功")
	assert_eq(env.state["phase"], "red_pick", "进入逐格选方向")
	env.apply_action({"kind": "red_dir", "dir": 0})
	assert_eq(env.get_marble(0)["q"], 0, "红球走到 (0,0)")
	assert_eq(env.state["phase"], "red_pick", "还剩步数")
	env.apply_action({"kind": "red_dir", "dir": 0})
	assert_eq(env.get_marble(0)["q"], 0, "红球碰撞后停在 (0,0)")
	assert_eq(env.get_marble(1)["q"], 3, "目标获得总剩余 2 步")
	assert_eq(env.current_team(), BLUE_CAMP, "回合结束")


func test_black_forces_enemy_move() -> void:
	_scenario([_m(0, RED_CAMP, BLACK, -3, 0), _m(1, BLUE_CAMP, WHITE, 0, 0), _m(2, BLUE_CAMP, WHITE, 4, 0)])
	var r = env.apply_action({"kind": "black", "marble_id": 0, "target_id": 1, "dir": 0})
	assert_true(bool(r["ok"]), "黑球动作应成功")
	assert_eq(env.get_marble(0)["q"], -3, "黑球不移动")
	var moved = env.get_marble(1)
	assert_false(int(moved["q"]) == 0 and int(moved["r"]) == 0, "目标被强制移动")
	assert_eq(env.current_team(), BLUE_CAMP, "回合结束")


func test_yellow_death_queues_gain_and_boosts() -> void:
	_scenario([
		_m(0, RED_CAMP, YELLOW, -1, 0),
		_m(1, RED_CAMP, BLUE, -2, 0),
		_m(2, BLUE_CAMP, WHITE, 3, 0),
	])
	var yellow = env.get_marble(0)
	env._kill(yellow)
	env._after_turn()
	assert_eq(env.state["phase"], "yellow_gain", "黄球死亡应进入增益选择")
	assert_eq(int(env.state["pending_camp"]), RED_CAMP, "增益目标属于红方")
	var r = env.apply_action({"kind": "yellow_gain", "target_id": 1})
	assert_true(bool(r["ok"]), "增益动作成功")
	assert_true(bool(env.get_marble(1)["follower_safe"]), "蓝球获得随从安全")
	assert_eq(env.current_team(), BLUE_CAMP, "增益后切换回合")


func test_shrink_kills_outer_ring() -> void:
	_scenario([
		_m(0, RED_CAMP, WHITE, 7, 0),
		_m(1, BLUE_CAMP, WHITE, -7, 0),
	])
	env.state["turn"] = 20
	env.state["shrink_level"] = 0
	env._maybe_shrink()
	assert_eq(int(env.state["shrink_level"]), 1, "缩圈等级 +1")
	assert_false(bool(env.get_marble(0)["alive"]), "第 7 环红球死亡")
	assert_false(bool(env.get_marble(1)["alive"]), "第 7 环蓝球死亡")


func test_terminal_when_one_side_dead() -> void:
	_scenario([_m(0, RED_CAMP, WHITE, 0, 0), _m(1, BLUE_CAMP, WHITE, 1, 0)])
	env.get_marble(1)["alive"] = false
	assert_true(env._check_victory(), "一方全灭应终局")
	assert_eq(int(env.state["winner"]), RED_CAMP, "红方获胜")


func test_clone_is_independent() -> void:
	_scenario([_m(0, RED_CAMP, WHITE, -1, 0), _m(1, BLUE_CAMP, WHITE, 3, 0)])
	var c = env.clone()
	c.get_marble(0)["q"] = 5
	assert_eq(int(env.get_marble(0)["q"]), -1, "克隆修改不影响原环境")


func test_features_are_antisymmetric() -> void:
	var e = Env.new(9)
	e.reset({"lineup_mode": "mirrored"})
	var a = Features.extract(e.state, RED_CAMP)
	var b = Features.extract(e.state, BLUE_CAMP)
	assert_eq(a.size(), Features.FEATURE_COUNT, "特征数量正确")
	for i in range(a.size()):
		assert_almost_eq(float(a[i]), -float(b[i]), 1.0e-9, "特征 %d 应反对称" % i)


func test_policy_choose_returns_legal_action() -> void:
	var e = Env.new(10)
	e.reset({"lineup_mode": "mirrored"})
	var p = Policy.new(0.02)
	var d = p.choose(e, 0.0, null)
	assert_true(bool(d["ok"]), "策略应给出动作")
	var a = d["action"]
	var r = e.apply_action(a)
	assert_true(bool(r["ok"]), "策略动作在环境中合法")
