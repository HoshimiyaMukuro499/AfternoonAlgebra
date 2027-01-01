# 悔棋与再来一局：使用真实场景树验证快照恢复和胜利界面入口。
class_name TestRewindAndReplay
extends "res://tests/base_test.gd"

const GAME_UI_SCENE := preload("res://UI/GameUI.tscn")

var gm: GameManager
var grid: HexGrid2D
var ui: CanvasLayer

func before_each() -> void:
	gm = GameManager.new()
	gm.initialize_game_on_ready = false
	grid = HexGrid2D.new()
	grid.grid_radius = MarbleConst.GRID_RADIUS
	grid.cell_size = MarbleConst.CELL_SIZE
	gm.hex_grid = grid
	gm.add_child(grid)
	ui = GAME_UI_SCENE.instantiate() as CanvasLayer
	gm.add_child(ui)
	gm.ui = ui
	add_child(gm)
	await get_tree().process_frame
	await get_tree().process_frame
	gm.setup_phase_active = false
	gm.current_state = GameManager.TurnState.IDLE
	gm.current_team = MarbleConst.Camp.RED
	gm.turn_number = 0
	gm._rewind_history.clear()

func after_each() -> void:
	if gm and is_instance_valid(gm):
		gm.queue_free()
	gm = null
	grid = null
	ui = null
	await get_tree().process_frame

func _create_marble(color: int, camp: int, q: int, r: int) -> Marble2D:
	var marble := BoardInitializer.create_marble_for_setup(color, camp, grid, q, r)
	gm.all_marbles.append(marble)
	return marble

func _prepare_two_checkpoints() -> Array:
	var white := _create_marble(MarbleConst.MarbleColor.WHITE, MarbleConst.Camp.RED, -2, 0)
	var red := _create_marble(MarbleConst.MarbleColor.RED, MarbleConst.Camp.RED, -1, 0)
	gm.start_turn()  # 第1个决策点
	grid.move_marble(white, Vector2(-2, 0), Vector2(0, 0))
	white.change_color(MarbleConst.MarbleColor.BLUE)
	white.has_changed = true
	red.max_steps = 5
	red.boost_count = 1
	grid.apply_shrink()
	gm.start_turn()  # 第2个决策点
	return [white, red]

func test_rewind_restores_board_colors_boosts_and_zone() -> void:
	var marbles := _prepare_two_checkpoints()
	var old_white: Marble2D = marbles[0]
	assert_eq(gm._rewind_history.size(), 2)
	assert_true(gm.can_rewind())

	assert_true(gm.rewind_one_move())
	assert_eq(gm.turn_number, 1)
	assert_eq(gm.current_team, MarbleConst.Camp.RED)
	assert_eq(gm._rewind_history.size(), 1)
	assert_false(gm.can_rewind(), "没有更早决策点时按钮应禁用")
	assert_false(is_instance_valid(old_white), "恢复时应替换旧节点，避免残留旧属性")
	assert_eq(grid.shrink_level, 0)
	assert_eq(grid.dead_zone_cells.size(), 0)

	var restored_white: Marble2D
	var restored_red: Marble2D
	for marble in gm.all_marbles:
		if marble is WhiteMarble:
			restored_white = marble
		elif marble.get_script().resource_path == "res://red_marble.gd":
			restored_red = marble
	assert_not_null(restored_white)
	assert_not_null(restored_red)
	assert_true(restored_white is WhiteMarble)
	assert_eq(restored_white.color, MarbleConst.MarbleColor.WHITE)
	assert_false(restored_white.has_changed)
	assert_eq(restored_white.get_current_hex(), Vector2(-2, 0))
	assert_eq(restored_red.max_steps, 4)
	assert_eq(restored_red.boost_count, 0)

func test_rewind_requires_a_previous_decision_point() -> void:
	_create_marble(MarbleConst.MarbleColor.WHITE, MarbleConst.Camp.RED, -2, 0)
	_create_marble(MarbleConst.MarbleColor.WHITE, MarbleConst.Camp.BLUE, 2, 0)
	gm.start_turn()
	assert_false(gm.can_rewind())
	assert_false(gm.rewind_one_move())

func test_ctrl_z_uses_the_rewind_action() -> void:
	_prepare_two_checkpoints()
	assert_eq(gm.turn_number, 2)
	var handler = preload("res://InputHandler.gd").new()
	handler.game_manager = gm
	var event := InputEventKey.new()
	event.pressed = true
	event.ctrl_pressed = true
	event.keycode = KEY_Z
	handler._input(event)
	handler.free()
	assert_eq(gm.turn_number, 1, "Ctrl+Z 应恢复上一个玩家决策点")

func test_victory_shows_replay_button_and_hides_rewind() -> void:
	assert_not_null(ui.cancel_selection_button)
	assert_true(ui.cancel_selection_button.pressed.is_connected(Callable(ui, "_on_cancel_selection_pressed")))
	assert_not_null(ui.rewind_button)
	assert_not_null(ui.replay_button)
	assert_eq(ui.replay_button.text, "再来一局")
	assert_true(ui.replay_button.pressed.is_connected(Callable(ui, "_on_replay_pressed")))
	ui.show_victory("红方")
	assert_true(ui.victory_actions.visible)
	assert_true(ui.replay_button.visible)
	assert_false(ui.rewind_button.visible)
	assert_false(ui.cancel_selection_button.visible)
	ui.hide_victory()
	assert_false(ui.victory_actions.visible)
	assert_true(gm.has_method("restart_game"))
