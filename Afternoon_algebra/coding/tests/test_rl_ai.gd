# test_rl_ai.gd
# 游戏内 RL AI 桥接测试：GameManager 状态 -> RLGameEnv -> 动作映射
extends "res://tests/base_test.gd"

const RLAIScript = preload("res://ai/RLAI.gd")
const RED = MarbleConst.Camp.RED
const BLUE = MarbleConst.Camp.BLUE
const WHITE = MarbleConst.MarbleColor.WHITE
const RED_C = MarbleConst.MarbleColor.RED
const BLUE_C = MarbleConst.MarbleColor.BLUE
const BLACK = MarbleConst.MarbleColor.BLACK

var gm: GameManager
var grid: HexGrid2D
var ai


func before_each() -> void:
	gm = GameManager.new()
	grid = HexGrid2D.new()
	grid.grid_radius = MarbleConst.GRID_RADIUS
	grid.cell_size = MarbleConst.CELL_SIZE
	gm.hex_grid = grid
	gm.setup_phase_active = false
	gm.turn_number = 1
	gm.current_team = RED
	gm.current_state = GameManager.TurnState.IDLE
	ai = RLAIScript.new()


func after_each() -> void:
	for m in gm.all_marbles:
		if is_instance_valid(m):
			m.queue_free()
	gm.all_marbles.clear()
	if grid:
		grid.queue_free()
		grid = null
	if gm:
		gm.queue_free()
		gm = null
	ai = null


func _add_marble(color: int, camp: int, q: int, r: int):
	var m = Marble2D.new()
	m.color = color
	m.camp = camp
	m.is_alive = true
	m.hex_grid = grid
	grid.place_marble(m, q, r)
	gm.all_marbles.append(m)
	return m


func test_idle_returns_select_marble() -> void:
	var w = _add_marble(WHITE, RED, -1, 0)
	_add_marble(WHITE, BLUE, 3, 0)
	var action = ai.decide(gm)
	assert_eq(action.get("action"), "select_marble", "IDLE 应返回 select_marble")
	assert_not_null(action.get("marble"), "应返回弹珠引用")
	assert_true(action["marble"] in gm.all_marbles, "弹珠应属于当前棋盘")


func test_plan_white_maps_to_direction_and_power() -> void:
	var w = _add_marble(WHITE, RED, -1, 0)
	_add_marble(WHITE, BLUE, 3, 0)
	ai._plan = {"kind": "move", "marble_id": int(w.get_instance_id()), "dir": 2, "power": 4}
	ai._plan_turn = 1
	ai._plan_camp = RED
	gm.selected_marble = w
	gm.current_state = GameManager.TurnState.MARBLE_SELECTED
	var a1 = ai.decide(gm)
	assert_eq(a1.get("action"), "select_direction", "白球先报方向")
	assert_eq(int(a1.get("direction")), 2, "方向来自计划")
	gm.current_state = GameManager.TurnState.DIRECTION_SELECTED
	var a2 = ai.decide(gm)
	assert_eq(a2.get("action"), "select_power", "再报力度")
	assert_eq(int(a2.get("power")), 4, "力度来自计划")


func test_plan_red_maps_to_red_power() -> void:
	var r = _add_marble(RED_C, RED, -2, 0)
	_add_marble(WHITE, BLUE, 3, 0)
	ai._plan = {"kind": "red_power", "marble_id": int(r.get_instance_id()), "power": 2}
	ai._plan_turn = 1
	ai._plan_camp = RED
	gm.selected_marble = r
	gm.current_state = GameManager.TurnState.MARBLE_SELECTED
	var a = ai.decide(gm)
	assert_eq(a.get("action"), "red_power", "红球报力度")
	assert_eq(int(a.get("power")), 2, "力度来自计划")


func test_red_direction_picking_returns_dir() -> void:
	var r = _add_marble(RED_C, RED, -2, 0)
	_add_marble(WHITE, BLUE, 3, 0)
	gm.selected_marble = r
	gm.current_state = GameManager.TurnState.RED_DIRECTION_PICKING
	gm.red_total_steps = 2
	gm.red_moved_steps = 0
	gm.red_step_directions = []
	var a = ai.decide(gm)
	assert_eq(a.get("action"), "red_direction", "红球逐格阶段报方向")
	assert_between(int(a.get("direction")), 0, 5, "方向应在 0~5")


func test_yellow_gain_picks_eligible_ally() -> void:
	var blue = _add_marble(BLUE_C, RED, -2, 0)
	_add_marble(WHITE, BLUE, 3, 0)
	gm.current_team = RED
	gm.current_state = GameManager.TurnState.YELLOW_GAIN_PICKING
	gm._yellow_gain_camp = RED
	var a = ai.decide(gm)
	assert_eq(a.get("action"), "yellow_gain", "黄球增益应返回 yellow_gain")
	assert_eq(a.get("marble"), blue, "应选择可增益的蓝球")


func test_black_plan_maps_to_target_and_direction() -> void:
	var b = _add_marble(BLACK, RED, -3, 0)
	var enemy = _add_marble(WHITE, BLUE, 3, 0)
	ai._plan = {"kind": "black", "marble_id": int(b.get_instance_id()), "target_id": int(enemy.get_instance_id()), "dir": 4}
	ai._plan_turn = 1
	ai._plan_camp = RED
	gm.selected_marble = b
	gm.current_state = GameManager.TurnState.BLACK_MARBLE_SELECTED
	var a1 = ai.decide(gm)
	assert_eq(a1.get("action"), "select_enemy", "黑球先选目标")
	assert_eq(a1.get("marble"), enemy, "目标来自计划")
	gm.current_state = GameManager.TurnState.BLACK_TARGET_PICKING
	gm.black_target_marble = enemy
	var a2 = ai.decide(gm)
	assert_eq(a2.get("action"), "select_approx_direction", "再选大致方向")
	assert_eq(int(a2.get("direction")), 4, "方向来自计划")
