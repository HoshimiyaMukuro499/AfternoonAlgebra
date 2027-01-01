# AI 回合预告与动画只影响表现，不改变棋盘的结算顺序。
class_name TestAIMovePreview
extends "res://tests/base_test.gd"

const RIGHT := MarbleConst.HexDirection.RIGHT

var gm: GameManager
var grid: HexGrid2D

func before_each() -> void:
	gm = GameManager.new()
	grid = HexGrid2D.new()
	grid.cell_size = 32.0
	gm.hex_grid = grid

func after_each() -> void:
	gm.free()
	grid.free()

func _place(q: int, camp: int, color: int) -> Marble2D:
	var marble := Marble2D.new()
	marble.camp = camp
	marble.color = color
	marble.hex_grid = grid
	grid.add_child(marble)
	grid.place_marble(marble, q, 0)
	return marble

func test_ai_preview_stops_at_first_contact_and_clears() -> void:
	_place(2, MarbleConst.Camp.BLUE, MarbleConst.MarbleColor.GREEN)
	grid.preview_ai_move(Vector2.ZERO, RIGHT, 5)
	assert_eq(grid.dir_highlight_lines.size(), 2)
	assert_eq(grid.dir_highlight_cells.back()[0], Vector2(2, 0))
	grid.clear_dir_highlights()
	assert_true(grid.dir_highlight_cells.is_empty())
	grid.highlight_path(Vector2.ZERO, RIGHT, 5)
	assert_eq(grid.dir_highlight_lines.size(), 5, "玩家原有的方向高亮不受影响")

func test_ai_slide_keeps_all_steps_without_delaying_board_state() -> void:
	var m := _place(0, MarbleConst.Camp.RED, MarbleConst.MarbleColor.WHITE)
	add_child(grid)
	grid.ai_move_tween = grid.create_tween()
	m.move(RIGHT, 3)
	assert_eq(m.get_current_hex(), Vector2(3, 0))
	assert_eq(m.position, Vector2.ZERO)
	grid.ai_move_tween.custom_step(0.15)
	assert_almost_eq(m.position.x, grid.hex_to_world(1, 0).x, 0.001)
	grid.ai_move_tween.custom_step(0.31)
	assert_eq(m.position, grid.hex_to_world(3, 0))

func test_human_move_uses_the_same_serial_queue() -> void:
	var m := _place(0, MarbleConst.Camp.RED, MarbleConst.MarbleColor.WHITE)
	add_child(grid)
	# 未配置任何 AI 阵营；这里明确验证玩家也走共享队列。
	assert_false(gm.is_ai_turn())
	gm._ensure_move_tween()
	m.move(RIGHT, 3)
	assert_eq(m.get_current_hex(), Vector2(3, 0), "玩家移动仍应立即完成逻辑结算")
	assert_eq(m.position, Vector2.ZERO, "视觉位置从起点逐格播放")
	# 首个更新先执行清高亮/轨迹回调，随后才开始滑动属性。
	grid.ai_move_tween.custom_step(0.001)
	grid.ai_move_tween.custom_step(0.15)
	assert_almost_eq(m.position.x, grid.hex_to_world(1, 0).x, 0.5)
	grid.ai_move_tween.custom_step(0.31)
	assert_eq(m.position, grid.hex_to_world(3, 0), "多步玩家移动应保留每一步动画")

func test_human_red_step_blocks_next_input_and_cancel_while_sliding() -> void:
	var m := _place(0, MarbleConst.Camp.RED, MarbleConst.MarbleColor.RED)
	add_child(grid)
	gm.current_team = MarbleConst.Camp.RED
	gm.current_state = GameManager.TurnState.RED_DIRECTION_PICKING
	gm.selected_marble = m
	gm.red_total_steps = 2

	gm.red_append_direction(RIGHT)
	assert_eq(m.get_current_hex(), Vector2(1, 0))
	gm.red_append_direction(MarbleConst.HexDirection.LEFT)
	assert_eq(gm.red_step_directions.size(), 1, "上一步尚未播完时不能继续改方向")
	gm.cancel_selection()
	assert_eq(gm.current_state, GameManager.TurnState.RED_DIRECTION_PICKING, "轨迹播放期间不能回退")

	grid.ai_move_tween.custom_step(0.001)
	grid.ai_move_tween.custom_step(0.15)
	gm.cancel_selection()
	assert_eq(gm.current_state, GameManager.TurnState.IDLE, "轨迹播完后恢复取消操作")
	assert_eq(m.get_current_hex(), Vector2.ZERO)

func test_ai_preview_rejects_player_power_and_cancel() -> void:
	var handler = preload("res://InputHandler.gd").new()
	handler.game_manager = gm
	gm.set_ai_for_camp(MarbleConst.Camp.RED, RefCounted.new())
	gm.select_marble(_place(0, MarbleConst.Camp.RED, MarbleConst.MarbleColor.RED))
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_2
	handler._input(key)
	assert_eq(gm.current_state, GameManager.TurnState.MARBLE_SELECTED)
	var click := InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_RIGHT
	handler._unhandled_input(click)
	assert_eq(gm.current_state, GameManager.TurnState.MARBLE_SELECTED)
	gm.remove_ai_for_camp(MarbleConst.Camp.RED)
	handler._input(key)
	assert_eq(gm.current_state, GameManager.TurnState.RED_DIRECTION_PICKING)
	handler.free()

func test_ai_new_turn_cancels_previous_announcement_timer() -> void:
	var timer := Timer.new()
	add_child(timer)
	gm._postpone_finish_timer = timer
	gm._postpone_finish_pending = true
	timer.start(2.0)
	gm.start_turn()
	assert_true(timer.is_stopped())
	assert_false(gm._postpone_finish_pending)
	timer.free()

func test_ai_followers_slide_and_clear_after_the_shared_queue() -> void:
	var blue := _place(0, MarbleConst.Camp.BLUE, MarbleConst.MarbleColor.BLUE)
	add_child(grid)
	grid.ai_move_tween = grid.create_tween()
	var followers = BlueMarbleHelper.spawn_followers(blue, RIGHT)
	var follower = followers[0]
	var start_hex = grid.get_marble_hex(follower)
	var start_position = follower.position

	assert_true(BlueMarbleHelper.move_followers(blue, followers, RIGHT, 2))
	var target_hex = grid.get_marble_hex(follower)
	assert_ne(target_hex, start_hex, "目标格应立即完成逻辑结算")
	assert_eq(follower.position, start_position, "表现位置仍应等待共享动画")
	BlueMarbleHelper.clear_followers(blue, followers)
	assert_false(follower.is_queued_for_deletion(), "随从不能在动画开始前被清除")

	grid.ai_move_tween.custom_step(1.0)
	assert_eq(follower.position, grid.hex_to_world(int(target_hex.x), int(target_hex.y)))
	assert_true(follower.is_queued_for_deletion(), "动画播完后随从才应清除")

func test_ai_green_push_queues_a_visible_direction_hint() -> void:
	var green := _place(0, MarbleConst.Camp.RED, MarbleConst.MarbleColor.GREEN)
	var target := _place(1, MarbleConst.Camp.BLUE, MarbleConst.MarbleColor.WHITE)
	add_child(grid)
	grid.ai_move_tween = grid.create_tween()
	var start_position = target.position

	GreenMarbleHelper.push_neighbors(green, 1)
	assert_eq(target.get_current_hex(), Vector2(2, 0), "推挤结果应立即完成逻辑结算")
	assert_eq(target.position, start_position, "目标应由共享队列滑出")
	assert_eq(grid.get_node_or_null("AI_MotionHint"), null, "提示要与目标移动一起开始")

	grid.ai_move_tween.custom_step(0.01)
	assert_not_null(grid.get_node_or_null("AI_MotionHint"), "推挤开始时应有方向提示")
