extends CanvasLayer

@onready var turn_label: Label = $"UIContainer/TurnLabel"
@onready var message_label: Label = $"UIContainer/MessageLabel"
@onready var team_label: Label = $"UIContainer/TeamLabel"
@onready var setup_container: Control = $"UIContainer/SetupContainer"
@onready var setup_team_label: Label = $"UIContainer/SetupContainer/SetupTeamLabel"
@onready var setup_remaining_label: Label = $"UIContainer/SetupContainer/SetupRemainingLabel"
@onready var setup_message_label: Label = $"UIContainer/SetupContainer/SetupMessageLabel"
@onready var formation_label: Label = $"UIContainer/SetupContainer/FormationLabel"
@onready var formation_timer: Timer = $"FormationTimer"
@onready var cancel_selection_button: Button = $"UIContainer/CancelSelectionButton"
@onready var rewind_button: Button = $"UIContainer/RewindButton"
@onready var victory_actions: CenterContainer = $"VictoryActions"
@onready var replay_button: Button = $"VictoryActions/ReplayButton"

var color_buttons: Array[Button] = []
var setup_active = false

func _ready():
	# 收集选珠阶段颜色按钮（场景中已预置）
	var btn_container = $"UIContainer/SetupContainer/ColorButtonContainer"
	for i in range(btn_container.get_child_count()):
		var btn = btn_container.get_child(i)
		if btn is Button:
			btn.pressed.connect(_on_color_button_pressed.bind(i))
			color_buttons.append(btn)
	cancel_selection_button.pressed.connect(_on_cancel_selection_pressed)
	rewind_button.pressed.connect(_on_rewind_pressed)
	replay_button.pressed.connect(_on_replay_pressed)
	cancel_selection_button.visible = false
	rewind_button.visible = false
	victory_actions.visible = false

	# 连接 GameManager 信号
	call_deferred("_connect_gm")

func _connect_gm():
	var gm = _find_game_manager()
	if gm:
		if not gm.is_connected("state_changed", _on_state_changed):
			gm.connect("state_changed", _on_state_changed)
		update_turn_display(gm)
		_update_action_buttons(gm)
		# 不手动调用 _on_state_changed，避免覆盖教程消息
		# 教程消息由 _show_tutorial_step_msg() 设置
		# 正常游戏由 start_turn() → state_changed 信号触发

func _on_color_button_pressed(color_index: int):
	if not setup_active:
		return
	var gm = _find_game_manager()
	if gm:
		gm.setup_select_color(color_index)

func _on_rewind_pressed() -> void:
	var gm = _find_game_manager()
	if gm and gm.rewind_one_move():
		update_message("已悔棋，请重新选择本回合操作")

func _on_cancel_selection_pressed() -> void:
	var gm = _find_game_manager()
	if gm:
		gm.cancel_selection()

func _on_replay_pressed() -> void:
	var gm = _find_game_manager()
	if gm:
		gm.restart_game()

func show_setup_phase(team: int, remaining: int, is_ai: bool = false):
	setup_active = true
	victory_actions.visible = false
	cancel_selection_button.visible = false
	rewind_button.visible = false
	setup_container.visible = true
	var team_name = "红方" if team == MarbleConst.Camp.RED else "蓝方"
	var team_color = Color.RED if team == MarbleConst.Camp.RED else Color(0.35, 0.55, 1.0)
	setup_team_label.text = "当前玩家：%s" % team_name
	setup_team_label.add_theme_color_override("font_color", team_color)
	setup_remaining_label.text = "剩余棋子：%d" % remaining
	turn_label.visible = false
	team_label.visible = false
	message_label.visible = false
	setup_team_label.visible = true
	setup_remaining_label.visible = true
	setup_message_label.visible = true
	for btn in color_buttons:
		btn.visible = not is_ai
	if is_ai:
		setup_message_label.text = "%s 方正在选择颜色..." % team_name
	else:
		setup_message_label.visible = true
	if formation_label:
		formation_label.visible = false

func hide_setup_phase():
	setup_active = false
	setup_container.visible = false
	turn_label.visible = true
	team_label.visible = true
	message_label.visible = true
	var gm = _find_game_manager()
	_update_action_buttons(gm)

func update_setup_message(text: String):
	if setup_message_label:
		setup_message_label.text = text

func update_setup_remaining(remaining: int):
	if setup_remaining_label:
		setup_remaining_label.text = "剩余棋子：%d" % remaining

func highlight_available_positions(positions: Array):
	if setup_message_label:
		setup_message_label.text = "可放置位置数量：%d" % positions.size()

func show_formation_name(text: String):
	if formation_label:
		formation_label.text = text
		formation_label.visible = true
		setup_team_label.visible = false
		setup_remaining_label.visible = false
		setup_message_label.visible = false
		for btn in color_buttons:
			btn.visible = false

func _find_game_manager() -> GameManager:
	var parent = get_parent()
	while parent:
		if parent is GameManager:
			return parent
		parent = parent.get_parent()
	return null

func update_turn(text: String):
	if turn_label:
		turn_label.text = text

func update_message(text: String):
	if message_label:
		var gm = _find_game_manager()
		if gm and gm.tutorial_mode:
			message_label.text = text + " | 按 Esc 退出教程"
		else:
			message_label.text = text

func update_turn_display(gm: GameManager):
	if not turn_label or not team_label:
		return
	var team_name = "红方" if gm.current_team == MarbleConst.Camp.RED else "蓝方"
	var team_color = Color.RED if gm.current_team == MarbleConst.Camp.RED else Color(0.35, 0.55, 1.0)
	turn_label.text = "第 %d 回合行动：" % gm.turn_number
	team_label.text = team_name
	team_label.add_theme_color_override("font_color", team_color)

func show_victory(team_name: String):
	if message_label:
		message_label.text = "%s 获胜！" % team_name
		message_label.add_theme_color_override("font_color", Color(1, 0.8, 0))
	rewind_button.visible = false
	cancel_selection_button.visible = false
	victory_actions.visible = true

func hide_victory() -> void:
	victory_actions.visible = false
	message_label.add_theme_color_override("font_color", Color(1, 1, 0.8, 1))
	var gm = _find_game_manager()
	_update_action_buttons(gm)

func _update_action_buttons(gm) -> void:
	if not rewind_button or not cancel_selection_button:
		return
	if not gm:
		cancel_selection_button.visible = false
		rewind_button.visible = false
		return
	var during_game = not gm.setup_phase_active and not gm.tutorial_mode and gm.current_state != GameManager.TurnState.VICTORY
	cancel_selection_button.visible = not gm.setup_phase_active and gm.current_state != GameManager.TurnState.VICTORY
	cancel_selection_button.disabled = not gm.can_cancel_selection()
	rewind_button.visible = during_game
	rewind_button.disabled = not gm.can_rewind()
	if gm.current_state != GameManager.TurnState.VICTORY:
		victory_actions.visible = false

func _on_state_changed(new_state):
	if not message_label:
		return
	var gm = _find_game_manager()
	if not gm:
		return
	update_turn_display(gm)
	_update_action_buttons(gm)
	if new_state == GameManager.TurnState.MARBLE_SELECTED and gm.selected_marble and gm.selected_marble.color == MarbleConst.MarbleColor.RED:
		var max_steps = gm.selected_marble.max_steps if "max_steps" in gm.selected_marble else 4
		message_label.text = "红球：请选择力度 (按 1~%d 键)" % max_steps
		return
	match new_state:
		GameManager.TurnState.IDLE:
			message_label.text = "请点击己方弹珠"
		GameManager.TurnState.MARBLE_SELECTED:
			message_label.text = "请选择移动方向 (点击相邻格子)"
		GameManager.TurnState.DIRECTION_SELECTED:
			message_label.text = "请选择力度 (按 1~5)"
		GameManager.TurnState.RED_DIRECTION_PICKING:
			message_label.text = "红球：请选择第 %d 步方向 (点击相邻格子)" % (gm.red_current_step_index + 1)
		GameManager.TurnState.BLACK_MARBLE_SELECTED:
			message_label.text = "黑球：请点击一个敌方弹珠作为目标"
		GameManager.TurnState.BLACK_TARGET_PICKING:
			message_label.text = "黑球：请点击敌方目标弹珠周围的六个方向之一"
		GameManager.TurnState.BLACK_DIRECTION_PICKING:
			message_label.text = "黑球：正在执行强制移动..."
		GameManager.TurnState.YELLOW_GAIN_PICKING:
			message_label.text = "黄球增益：请选择一个己方弹珠（蓝/绿/红/黑）"
		GameManager.TurnState.EXECUTING:
			message_label.text = "移动中..."
		GameManager.TurnState.VICTORY:
			pass
