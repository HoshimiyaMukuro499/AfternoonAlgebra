class_name GameManager
extends Node2D

signal state_changed(new_state)
signal ai_turn_started(camp)  # AI 开始决策

const BlueMarbleHelper = preload("res://BlueMarbleHelper.gd")
const RLAIScript = preload("res://ai/RLAI.gd")
# GameModeManager 已注册为 Autoload，可直接通过全局名称访问

# 方向名称（用于 UI 提示）
const DIRECTION_NAMES = ["东", "东南", "西南", "西", "西北", "东北"]

var hex_grid: HexGrid2D
var all_marbles: Array[Marble2D] = []
var ui: CanvasLayer
# 场景运行时保持开启；纯 UI/状态测试可关闭，避免自动开始布阵。
@export var initialize_game_on_ready: bool = true

# AI 相关变量
var ai_enabled: bool = false
var ai_teams: Array[int] = []  # AI 控制的阵营列表
var ai_strategies: Dictionary = {}  # camp -> AI策略实例
var _ai_pending: bool = false  # 防止重复触发 AI
const AI_PREVIEW_SECONDS := 0.65
const AI_RED_STEP_SECONDS := 0.32
const AI_MOVE_LOG_HOLD_SECONDS := 2.0

# 教程模式变量
var tutorial_mode: bool = false        # 是否处于教程模式
var tutorial_chapter: int = -1         # 当前教程章节（-1 = 非教程模式）
var tutorial_step: int = 0
var tutorial_steps: Array = []
var _tutorial_free_play: bool = false
var _tutorial_waiting_for: String = ""

enum TurnState {
	IDLE,
	MARBLE_SELECTED,
	DIRECTION_SELECTED,
	RED_DIRECTION_PICKING,  # 红球逐格选方向状态
	BLACK_MARBLE_SELECTED,  # 黑球已被选中，等待选择目标
	BLACK_TARGET_PICKING,   # 黑球已选目标，等待选方向
	BLACK_DIRECTION_PICKING, # 黑球方向已选，执行强制移动
	YELLOW_GAIN_PICKING,    # 黄球死亡后选择增益目标
	EXECUTING,
	VICTORY
}
var current_state = TurnState.IDLE
var selected_marble = null
var selected_direction: int = -1
var selected_power: int = 0
var current_team = MarbleConst.Camp.RED
var turn_number: int = 0

# 红球逐格选方向专用变量
var red_step_directions: Array[int] = []
var red_total_steps: int = 0
var red_current_step_index: int = 0
var red_moved_steps: int = 0
var red_start_position: Vector2 = Vector2.ZERO  # 红球开始移动时的初始位置（用于取消时回退）

# 黑球专用变量
var black_target_marble = null      # 黑球选择的敌方目标弹珠
var black_approx_direction: int = -1  # 黑球选择的大致方向

# 黄球增益专用变量
var _pending_yellow_gain: bool = false  # 是否有待处理的黄球增益
var _yellow_gain_camp: int = -1         # 死亡黄球的阵营（用于验证增益目标阵营）

# 选珠布阵阶段变量
enum SetupState { COLOR_SELECT, PLACEMENT, FINISHED }
var setup_state = SetupState.COLOR_SELECT
var setup_current_team = MarbleConst.Camp.RED
var setup_remaining_marbles = { MarbleConst.Camp.RED: 6, MarbleConst.Camp.BLUE: 6 }
var setup_selected_color = -1
var setup_phase_active = false

# ---------- 移动日志与 UI 提示 ----------
var _logging_active: bool = false
var _collision_log: Array[String] = []
var _death_log: Array[String] = []
var _move_description: String = ""

# 缓存上次移动的关键信息，用于在弹珠死亡后仍能生成描述
var _last_move_team: int = -1
var _last_move_color: int = -1
var _last_move_direction: int = -1
var _last_move_steps: int = 0
var _last_red_directions: Array[int] = []
var _last_red_total_steps: int = 0
var _is_black_move: bool = false

# 在显示移动播报后延迟执行回合后续逻辑
var _postpone_finish_timer: Timer
var _postpone_finish_pending: bool = false
const MAX_REWIND_CHECKPOINTS := 20
var _rewind_history: Array[Dictionary] = []

# 随机阵型名称列表
const FORMATION_NAMES = [
	"天使夜莺阵",
	"刻刻帝阵",
	"冰结傀儡阵",
	"破军歌姬阵",
	"赝造魔女阵",
	"飓风骑士阵",
	"灼烂歼鬼阵",
	"鏖杀公阵",
	"神威灵装阵",
	"从零开始阵",
	"帕克冰封阵",
	"雷姆流星锤阵",
	"拉姆风刃阵",
	"爱蜜莉雅冰阵",
	"碧翠丝门阵",
	"剑圣加护阵",
	"嫉妒魔女阵",
	"强欲魔女阵",
	"为美好世界阵",
	"爆裂魔法阵",
	"惠惠爆裂阵",
	"阿库娅神光阵",
	"达克妮斯铁壁阵",
	"悠悠上级魔法阵",
	"维兹死亡冰阵",
	"巴尼尔面具阵",
	"御坂妹妹阵",
	"超电磁炮阵",
	"一方通行阵",
	"未元物质阵",
	"原子崩坏阵",
	"心中探测阵",
	"黑子瞬移阵",
	"佐天泪子阵",
	"初春饰利阵",
	"北冥神功阵",
	"八荒六合阵",
	"小无相功阵",
	"天山折梅阵",
	"生死符法阵",
	"化功大法阵",
	"吸星大法阵",
	"辟邪剑阵",
	"葵花宝典阵",
	"玉女素心阵",
	"左右互搏阵",
	"空明拳阵",
	"黯然销魂阵",
	"玄铁重剑阵",
	"金蛇迷踪阵",
	"神行百变阵",
	"凝血神爪阵",
	"化骨绵掌阵",
	"吸功大法阵"
]

func _input(event):
	if not tutorial_mode:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		# 教程中若已选中弹珠，第一次 Esc 只取消当前选择；再次 Esc 才退出教程。
		if can_cancel_selection():
			cancel_selection()
			var tutorial_vp = get_viewport() if is_inside_tree() else null
			if tutorial_vp:
				tutorial_vp.set_input_as_handled()
			return
		exit_tutorial_mode()
		var vp = get_viewport() if is_inside_tree() else null
		if vp:
			vp.set_input_as_handled()

func _ready():
	if not initialize_game_on_ready:
		return
	hex_grid = $HexGrid2D
	
	# 将棋盘居中
	var screen_size = get_viewport().get_visible_rect().size
	hex_grid.position = Vector2(screen_size.x / 2, screen_size.y / 2)
	# UI 由场景文件预置，直接查找引用
	ui = get_node_or_null("GameUI")
	
	randomize()
	
	# 读取菜单选择的游戏模式并配置 AI
	_setup_ai_from_menu_mode()

	# 检查是否从教程章节选择跳转过来
	if _check_tutorial_mode():
		return

	# 先手随机
	current_team = MarbleConst.Camp.RED if randi() % 2 == 0 else MarbleConst.Camp.BLUE
	setup_current_team = current_team
	start_setup_phase()

func start_setup_phase():
	setup_phase_active = true
	_rewind_history.clear()
	hex_grid.clear_dead_zones()
	setup_state = SetupState.COLOR_SELECT
	setup_selected_color = -1
	setup_remaining_marbles = { MarbleConst.Camp.RED: 6, MarbleConst.Camp.BLUE: 6 }
	all_marbles.clear()
	
	var is_ai_turn = ai_enabled and setup_current_team in ai_teams
	if ui:
		ui.show_setup_phase(setup_current_team, setup_remaining_marbles[setup_current_team], is_ai_turn)
		if not is_ai_turn:
			ui.update_setup_message("请选择弹珠颜色（点击颜色按钮或按数字键1-6）")
	
	print("选珠阶段开始，%s 方先选" % ("红" if setup_current_team == MarbleConst.Camp.RED else "蓝"))
	
	# 如果当前阵营是 AI，自动触发 AI 选珠
	if ai_enabled and setup_current_team in ai_teams:
		_trigger_ai_turn.call_deferred()

func setup_select_color(color: int):
	if not setup_phase_active:
		return
	if setup_state != SetupState.COLOR_SELECT:
		return
	if color < 0 or color >= MarbleConst.MarbleColor.size():
		return
	
	setup_selected_color = color
	setup_state = SetupState.PLACEMENT
	
	# 显示可放置区域高亮
	hex_grid.draw_available_positions(setup_current_team)
	
	if ui:
		ui.update_setup_message("请点击棋盘上的可放置位置（己方区域）")
		ui.highlight_available_positions(hex_grid.get_available_positions(setup_current_team))
	
	print("已选择颜色 %d，请放置" % color)

func setup_place_marble(q: int, r: int):
	if not setup_phase_active:
		return
	if setup_state != SetupState.PLACEMENT:
		return
	if setup_selected_color < 0:
		return
	
	# 检查是否已放置满6个弹珠
	var current_count = 0
	for m in all_marbles:
		if m.camp == setup_current_team:
			current_count += 1
	if current_count >= MarbleConst.TOTAL_MARBLE_COUNT:
		if ui:
			ui.update_setup_message("该方已放置满6个弹珠，请等待对方完成")
		return
	
	# 检查是否在己方区域内
	var in_zone = false
	if setup_current_team == MarbleConst.Camp.RED:
		in_zone = hex_grid.is_in_red_zone(q, r)
	else:
		in_zone = hex_grid.is_in_blue_zone(q, r)
	
	if not in_zone:
		if ui:
			ui.update_setup_message("此处为不可放置地块，可放置地块位于己方区域")
		return
	
	# 检查是否已被占用
	if hex_grid.get_marble_at(q, r) != null:
		if ui:
			ui.update_setup_message("该位置已被占用，请选择其他位置")
		return
	
	# 创建弹珠
	var marble = BoardInitializer.create_marble_for_setup(setup_selected_color, setup_current_team, hex_grid, q, r)
	all_marbles.append(marble)
	
	# 编号
	var count = 0
	for m in all_marbles:
		if m.camp == setup_current_team:
			count += 1
	marble.label_index = 1  # 阵营标记
	marble.update_label()
	
	# 减少剩余数量
	setup_remaining_marbles[setup_current_team] -= 1
	
	if ui:
		ui.update_setup_remaining(setup_remaining_marbles[setup_current_team])
	
	# 清除高亮
	hex_grid.clear_highlights()
	
	# 检查是否完成
	if setup_remaining_marbles[setup_current_team] <= 0:
		# 切换到对方
		if setup_current_team == MarbleConst.Camp.RED:
			setup_current_team = MarbleConst.Camp.BLUE
		else:
			setup_current_team = MarbleConst.Camp.RED

		if setup_remaining_marbles[setup_current_team] <= 0:
			# 双方都完成
			finish_setup_phase()
		else:
			setup_state = SetupState.COLOR_SELECT
			setup_selected_color = -1
			var is_ai_turn = ai_enabled and setup_current_team in ai_teams
			if ui:
				ui.show_setup_phase(setup_current_team, setup_remaining_marbles[setup_current_team], is_ai_turn)
				if not is_ai_turn:
					ui.update_setup_message("请选择弹珠颜色（点击颜色按钮或按数字键1-6）")
			print("轮到 %s 方选珠" % ("红" if setup_current_team == MarbleConst.Camp.RED else "蓝"))
			
			# 如果切换后的阵营是 AI，触发 AI 决策
			if is_ai_turn:
				_trigger_ai_turn.call_deferred()
	else:
		# 继续选择颜色
		setup_state = SetupState.COLOR_SELECT
		setup_selected_color = -1
		var is_ai_turn = ai_enabled and setup_current_team in ai_teams
		if ui:
			if is_ai_turn:
				ui.update_setup_message("")
			else:
				ui.update_setup_message("请选择弹珠颜色（点击颜色按钮或按数字键1-6）")

func finish_setup_phase():
	# 后手方阵型名称已在 setup_place_marble 中显示，此处不再重复显示
	
	setup_phase_active = false
	setup_state = SetupState.FINISHED
	
	# 清除高亮
	hex_grid.clear_highlights()
	
	# 调整弹珠视觉
	_adjust_marble_visuals()
	
	# 监听弹珠销毁事件
	for marble in all_marbles:
		marble.tree_exited.connect(_on_marble_freed.bind(marble))
	
	if ui:
		ui.hide_setup_phase()
		ui.update_message("布阵完成，游戏开始！")
	
	print("布阵完成，游戏开始")
	
	# 等待1秒让玩家看到消息
	await get_tree().create_timer(1.0).timeout
	
	# 开始正常回合
	current_team = setup_current_team  # 先手方
	turn_number = 0
	# 如果是 AI 对战，跳过后手文档
	start_turn()

func _unhandled_input(event: InputEvent):
	if not setup_phase_active:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var local_pos = hex_grid.to_local(get_global_mouse_position())
		var hex_coord = hex_grid.world_to_hex(local_pos)
		var q = round(hex_coord.x)
		var r = round(hex_coord.y)
		setup_place_marble(q, r)
	# 键盘 1~6 对应颜色选择
	if event is InputEventKey and event.pressed and not event.echo:
		var key_to_color = {
			KEY_1: 0,  # 白
			KEY_2: 1,  # 蓝
			KEY_3: 2,  # 绿
			KEY_4: 3,  # 红
			KEY_5: 4,  # 黑
			KEY_6: 5   # 黄
		}
		if event.keycode in key_to_color:
			var color_index = key_to_color[event.keycode]
			if setup_state == SetupState.COLOR_SELECT:
				setup_select_color(color_index)


func _adjust_marble_visuals():
	if not hex_grid:
		return
	var target_size = hex_grid.cell_size * 1.2
	for marble in all_marbles:
		# 调整 Sprite 大小使其在棋盘上可见
		var sprite = marble._get_sprite_node()
		if sprite and sprite.texture:
			var tex_size = sprite.texture.get_size()
			var scale_factor = target_size / max(tex_size.x, tex_size.y)
			sprite.scale = Vector2(scale_factor, scale_factor)
		# 重置碰撞体到弹珠中心
		for child in marble.get_children():
			if child is CollisionShape2D:
				child.position = Vector2.ZERO


func start_turn():
	# 布阵收尾可能还留着上一动作的播报计时器，不能让它跳过新回合。
	if _postpone_finish_pending:
		_postpone_finish_timer.stop()
		_postpone_finish_pending = false

	# 连接弹珠信号，以便收集碰撞与死亡信息
	_connect_marble_signals()

	# 清除上一回合的高亮
	hex_grid.clear_dir_highlights()

	current_state = TurnState.IDLE
	selected_marble = null
	selected_direction = -1
	selected_power = 0
	red_step_directions = []
	red_total_steps = 0
	red_current_step_index = 0
	red_moved_steps = 0
	# 重置黑球状态
	black_target_marble = null
	black_approx_direction = -1
	turn_number += 1
	if not tutorial_mode and not is_ai_turn():
		_record_rewind_checkpoint()
	var turn_text = "第 %d 回合，%s 方行动" % [turn_number, "红" if current_team == MarbleConst.Camp.RED else "蓝"]
	print(turn_text)
	if ui:
		ui.update_turn_display(self)
	state_changed.emit(current_state)
	
	# AI 回合触发
	if ai_enabled and current_team in ai_teams:
		_trigger_ai_turn.call_deferred()

func select_marble(marble):
	if current_state != TurnState.IDLE or current_state == TurnState.VICTORY: return
	if marble.camp != current_team or not marble.is_alive: return
	selected_marble = marble
	selected_marble.highlight()
	# 常驻方向高亮：显示6个可行走方向
	var steps_preview = 1 if marble.color == MarbleConst.MarbleColor.RED else 5
	hex_grid.highlight_neighbors(marble.get_current_hex(), steps_preview)
	_try_advance_tutorial("marble_selected")
	if tutorial_mode:
		_show_tutorial_visuals()
	
	# 黑球特殊处理：不能主动移动，进入选择敌方目标模式
	if marble.color == MarbleConst.MarbleColor.BLACK:
		current_state = TurnState.BLACK_MARBLE_SELECTED
		print("黑球：请选择一个敌方弹珠作为目标")
	elif marble.color == MarbleConst.MarbleColor.RED:
		# 红球特殊处理：先选力度（步数），再逐格选方向
		current_state = TurnState.MARBLE_SELECTED
		var max_steps = selected_marble.max_steps if "max_steps" in selected_marble else 4
		print("红球：请选择力度（按 1~%d 键确定步数）" % max_steps)
	else:
		current_state = TurnState.MARBLE_SELECTED
		print("选中弹珠，请选择方向")
	state_changed.emit(current_state)

func select_direction(direction: int):
	if current_state != TurnState.MARBLE_SELECTED or current_state == TurnState.VICTORY: return
	selected_direction = direction
	_try_advance_tutorial("direction_selected")
	if tutorial_mode:
		_show_tutorial_visuals()
	# 常驻方向高亮：显示方向指示
	if selected_marble and selected_marble.is_alive:
		hex_grid.highlight_path(selected_marble.get_current_hex(), direction, 5, Color(0.3, 0.8, 1.0, 0.5))
	current_state = TurnState.DIRECTION_SELECTED
	print("已选方向，请选择力度")
	state_changed.emit(current_state)
	
	# 蓝球（或变色后具有蓝色特性的白球）在选定方向后立即生成随从
	if selected_marble and selected_marble.is_alive:
		var is_blue = false
		if selected_marble.color == MarbleConst.MarbleColor.BLUE:
			is_blue = true
		elif selected_marble is WhiteMarble and selected_marble.current_strategy is BlueMoveStrategy:
			is_blue = true
		if is_blue:
			var followers = BlueMarbleHelper.spawn_followers(selected_marble, direction)
			# 存储到弹珠的临时变量中
			if selected_marble.has_method("set_temp_followers"):
				selected_marble.set_temp_followers(followers)
			elif "temp_followers" in selected_marble:
				selected_marble.temp_followers = followers
			elif "followers" in selected_marble:
				selected_marble.followers = followers

# 红球选择力度（步数），然后进入逐格选方向模式
func red_select_power(power: int):
	if current_state != TurnState.MARBLE_SELECTED or current_state == TurnState.VICTORY: return
	if selected_marble == null or selected_marble.color != MarbleConst.MarbleColor.RED:
		return
	
	# 限制力度不超过 max_steps（红球特性）
	if selected_marble and "max_steps" in selected_marble:
		var max_allowed = selected_marble.max_steps
		if power > max_allowed:
			print("红球力度受限：%d > 最大步数 %d，调整为 %d" % [power, max_allowed, max_allowed])
			power = max_allowed
	
	# 开始收集移动日志
	_start_move_logging()
	
	# 缓存红球关键信息，以备死亡后仍可生成描述
	_last_move_team = current_team
	_last_move_color = selected_marble.color
	_last_red_total_steps = power
	_last_red_directions = []
	
	red_total_steps = power
	red_step_directions = []
	red_current_step_index = 0
	red_moved_steps = 0
	# 保存起始位置（用于取消时回退）
	red_start_position = selected_marble.hex_coord if selected_marble.hex_coord != Vector2.ZERO else selected_marble.hex_grid.get_marble_hex(selected_marble)
	# 调用移动前钩子（方向暂时用0，后续每步会更新）
	if selected_marble.is_alive:
		selected_marble.on_before_move(0, power)
	current_state = TurnState.RED_DIRECTION_PICKING
	print("红球：请选择第 1 步的方向（点击相邻格子）")
	state_changed.emit(current_state)

# 红球追加一个方向
func red_append_direction(direction: int):
	if current_state != TurnState.RED_DIRECTION_PICKING or current_state == TurnState.VICTORY: return
	if selected_marble == null: return
	# 人类红球必须看完当前一格后再选下一方向；AI 路径本来就会逐格等待。
	if not is_ai_turn() and hex_grid.ai_move_tween and hex_grid.ai_move_tween.is_running():
		return
	
	red_step_directions.append(direction)
	red_current_step_index += 1
	
	# 执行一步移动
	_ensure_move_tween()
	var before_hex: Vector2 = selected_marble.get_current_hex()
	var success = _red_execute_single_step(direction)
	
	if not success:
		# 移动失败（死亡），结束回合
		_red_finish_turn()
		return
	var after_hex: Vector2 = selected_marble.get_current_hex()
	# 红球撞到弹珠后速度已完整传给目标，红球自身停下；本回合也不能再继续
	# 选后续方向，否则会把同一份移动能量重复赋予红球和目标。
	if after_hex == before_hex:
		_red_finish_turn()
		return
	
	_try_advance_tutorial("red_step_done")
	red_moved_steps += 1

	if red_moved_steps >= red_total_steps or not selected_marble.is_alive:
		# 所有步数完成或死亡，结束回合
		_red_finish_turn()
	else:
		# 刷新高亮：红球每步后更新相邻格子显示
		hex_grid.highlight_neighbors(selected_marble.get_current_hex(), 1)
		print("红球：请选择第 %d 步的方向（点击相邻格子）" % (red_moved_steps + 1))
		state_changed.emit(current_state)

# ── 黑球行动方法 ──

# 黑球选择目标敌方弹珠
func black_select_target(target: Marble2D):
	if current_state != TurnState.BLACK_MARBLE_SELECTED or current_state == TurnState.VICTORY:
		return
	if selected_marble == null or selected_marble.color != MarbleConst.MarbleColor.BLACK:
		return
	if target == null or not target.is_alive or target.camp == current_team:
		print("黑球目标无效：不能选择己方或已死亡弹珠")
		return
	
	_try_advance_tutorial("black_target_selected")
	black_target_marble = target
	current_state = TurnState.BLACK_TARGET_PICKING
	print("黑球：请选择一个大致方向（6个主方向之一）")
	state_changed.emit(current_state)

# 黑球选择大致方向，执行强制移动
func black_select_approx_direction(direction: int):
	if current_state != TurnState.BLACK_TARGET_PICKING or current_state == TurnState.VICTORY:
		return
	if selected_marble == null or black_target_marble == null:
		return
	
	_try_advance_tutorial("black_direction_selected")
	black_approx_direction = direction
	current_state = TurnState.BLACK_DIRECTION_PICKING
	state_changed.emit(current_state)
	
	# 执行强制移动
	_execute_black_move()

# 执行黑球强制移动
func _execute_black_move():
	# 开始收集移动日志
	_start_move_logging()
	
	current_state = TurnState.EXECUTING
	state_changed.emit(current_state)
	
	if selected_marble and selected_marble.is_alive:
		var black_marble = selected_marble
		var enemy = black_target_marble
		
		var camp_str = "红方" if current_team == MarbleConst.Camp.RED else "蓝方"
		var color_name = MarbleConst.COLOR_NAMES.get(black_marble.color, "?")
		var dir_name = DIRECTION_NAMES[black_approx_direction]
		_move_description = "%s%s 强制对方弹珠往大致方向 %s 移动" % [camp_str, color_name, dir_name]
		# 缓存信息
		_last_move_team = current_team
		_last_move_color = black_marble.color
		_is_black_move = true
		_ensure_move_tween()
		
		# 使用 BlackMarbleHelper 执行强制移动
		if black_marble.has_method("force_enemy_move"):
			black_marble.force_enemy_move(enemy, black_approx_direction)
		elif enemy.is_alive:
			# 兜底：直接调用 continue_move
			enemy.continue_move(3, black_approx_direction)
		
		black_marble.unhighlight()
	
	# 等待一下
	if is_inside_tree():
		await get_tree().create_timer(0.3).timeout
	
	_finish_turn()

# 红球执行移动（传入方向列表）
func _red_execute_single_step(direction: int) -> bool:
	if not selected_marble or not selected_marble.is_alive:
		return false
	# 传递正确的剩余步数（红球逐格移动模式下剩余步数 = 总步数 - 已走步数）
	selected_marble._pending_collision_steps = red_total_steps - red_moved_steps
	var success = selected_marble._move_step_by_step(direction, 1)
	return success

func _red_finish_turn():
	current_state = TurnState.EXECUTING
	state_changed.emit(current_state)
	
	# 记录红球最终的方向列表（即使弹珠死亡，日志仍能使用）
	_last_red_directions = red_step_directions
	_last_red_total_steps = red_total_steps
	
	# 提前构建移动描述，以防 selected_marble 已在死亡后失效
	var camp_str = "红方" if _last_move_team == MarbleConst.Camp.RED else "蓝方"
	var color_name = MarbleConst.COLOR_NAMES.get(_last_move_color, "?")
	var dir_names: Array[String] = []
	for d in _last_red_directions:
		if d >= 0 and d < DIRECTION_NAMES.size():
			dir_names.append(DIRECTION_NAMES[d])
		else:
			dir_names.append("?")
	_move_description = "%s%s 进行了 %d 步长步移动，方向依次：%s" % [camp_str, color_name, _last_red_total_steps, ", ".join(dir_names)]
	
	if selected_marble and is_instance_valid(selected_marble):
		var last_dir = red_step_directions[-1] if red_step_directions.size() > 0 else 0
		selected_marble.on_after_move(last_dir, red_total_steps, selected_marble.is_alive)
		selected_marble.unhighlight()
	
	# 等本步滑动真正结束。AI 的共享动画由 _finish_turn 等待；这里只等待
	# 玩家侧单独创建的 _slide_tween，避免固定等待 0.5 秒拖慢红球。
	if is_inside_tree() and selected_marble and is_instance_valid(selected_marble):
		var slide_tween = selected_marble._slide_tween
		if slide_tween and slide_tween.is_running():
			await slide_tween.finished
	
	_finish_turn()

func select_power(power: int):
	if current_state != TurnState.DIRECTION_SELECTED or current_state == TurnState.VICTORY: return
	_try_advance_tutorial("power_selected", power)
	selected_power = power
	execute_move()


func execute_move():
	# 清除方向高亮
	hex_grid.clear_dir_highlights()
	# 开始收集移动日志（会在 _finish_turn 中输出）
	_start_move_logging()
	
	# 提前构建移动描述并缓存关键数据，这样即使 selected_marble 在移动中死亡，描述仍可保留
	if selected_marble:
		_last_move_team = current_team
		_last_move_color = selected_marble.color
		var camp_str = "红方" if current_team == MarbleConst.Camp.RED else "蓝方"
		var color_name = MarbleConst.COLOR_NAMES.get(selected_marble.color, "?")
		var dir_str = DIRECTION_NAMES[selected_direction] if selected_direction >= 0 and selected_direction < DIRECTION_NAMES.size() else "?"
		_move_description = "%s%s 向%s方向移动了 %d 步" % [camp_str, color_name, dir_str, selected_power]
	
	current_state = TurnState.EXECUTING
	state_changed.emit(current_state)
	_ensure_move_tween()
	
	if selected_marble and selected_marble.is_alive:
		var marble = selected_marble
		var direction = selected_direction
		var steps = selected_power
		
		# 红球特殊处理：保持原有逐格移动逻辑
		if marble.color == MarbleConst.MarbleColor.RED:
			# 移动前钩子（红球在 red_select_power 中已调用）
			marble.on_before_move(direction, steps)
			
			for step in range(steps):
				if not marble.is_alive:
					break
				marble._pending_collision_steps = steps - step  # 传递正确剩余步数给碰撞目标
				var success = marble._move_step_by_step(direction, 1)
				if not success:
					break
				if is_inside_tree():
					await get_tree().create_timer(0.15).timeout
			
			marble.on_after_move(direction, steps, marble.is_alive)
		else:
			# 非红球：使用弹珠自身的 move() 方法（蓝球、白球等）
			marble.move(direction, steps)
	
	# 再稍微等一下，确保所有动画效果结束
	if is_inside_tree():
		await get_tree().create_timer(0.1).timeout
	
	_finish_turn()

# 提取回合结束公共逻辑，方便测试和代码复用
func _finish_turn():
	# 碰撞可能让多颗球依次移动，播报要等实际轨迹播完。
	if is_inside_tree() and hex_grid and hex_grid.ai_move_tween and hex_grid.ai_move_tween.is_running():
		await hex_grid.ai_move_tween.finished
	# 收集移动过程中的日志，并在 UI 上显示
	if _logging_active:
		_finish_move_logging()
		# 看清移动播报只对 AI 回合有价值。玩家行动结算后应立即交还操作权。
		if _last_move_team in ai_teams and is_inside_tree():
			_postpone_finish_pending = true
			if not _postpone_finish_timer:
				_postpone_finish_timer = Timer.new()
				_postpone_finish_timer.one_shot = true
				_postpone_finish_timer.timeout.connect(_on_postpone_finish_timeout)
				add_child(_postpone_finish_timer)
			_postpone_finish_timer.start(AI_MOVE_LOG_HOLD_SECONDS)
			return
	# 如果不需要延迟，直接继续后续逻辑
	_continue_finish_turn()

func _on_postpone_finish_timeout():
	_postpone_finish_pending = false
	_continue_finish_turn()

func _continue_finish_turn():
	if tutorial_mode and not _tutorial_free_play:
		_try_advance_tutorial("move_complete")
	var winner = -1 if tutorial_mode else _check_victory()
	if winner != -1:
		_on_victory(winner)
		return
	
	# 缩圈检查（非教程模式）
	if not tutorial_mode:
		_check_zone_shrink()
		if current_state == TurnState.VICTORY:
			return
	# 检查是否有待处理的黄球增益
	if _pending_yellow_gain:
		_pending_yellow_gain = false
		current_state = TurnState.YELLOW_GAIN_PICKING
		print("黄球增益：请选择一个己方非白非黄弹珠作为增益目标")
		if ui:
			ui.update_message("黄球增益：请选择一个己方弹珠（蓝/绿/红/黑）")
		state_changed.emit(current_state)
		if ai_enabled and current_team in ai_teams:
			_trigger_ai_turn.call_deferred()
		return
	
	# 切换回合（教程模式不换边）
	if not tutorial_mode:
		current_team = MarbleConst.Camp.BLUE if current_team == MarbleConst.Camp.RED else MarbleConst.Camp.RED
	start_turn()

func can_cancel_selection() -> bool:
	if setup_phase_active or is_ai_turn() or selected_marble == null:
		return false
	if hex_grid and hex_grid.ai_move_tween and hex_grid.ai_move_tween.is_running():
		return false
	var cancelable_states := [
		TurnState.MARBLE_SELECTED,
		TurnState.DIRECTION_SELECTED,
		TurnState.RED_DIRECTION_PICKING,
		TurnState.BLACK_MARBLE_SELECTED,
		TurnState.BLACK_TARGET_PICKING,
	]
	if current_state not in cancelable_states:
		return false
	# 红球一旦选择过第一步就已开始移动，不能再退回；未选方向前可以取消。
	if current_state == TurnState.RED_DIRECTION_PICKING:
		return red_current_step_index == 0 and red_moved_steps == 0
	return true

func cancel_selection() -> bool:
	if current_state == TurnState.YELLOW_GAIN_PICKING:
		print("黄球增益：必须选择一个增益目标，不能取消")
		return false
	if not can_cancel_selection():
		hex_grid.clear_dir_highlights()
		return false

	hex_grid.clear_dir_highlights()
	
	# 移动过程中取消时，清除尚未完成的日志
	if _logging_active:
		_collision_log.clear()
		_death_log.clear()
		_move_description = ""
		_logging_active = false
	
	# 黑球选择模式取消
	if current_state in [TurnState.BLACK_MARBLE_SELECTED, TurnState.BLACK_TARGET_PICKING]:
		if selected_marble:
			selected_marble.unhighlight()
		selected_marble = null
		black_target_marble = null
		black_approx_direction = -1
		current_state = TurnState.IDLE
		print("黑球：已取消选择")
		if ui:
			ui.update_message("已取消选择，请点击己方弹珠")
		state_changed.emit(current_state)
		return true
	
	# 红球逐格选方向模式取消
	if current_state == TurnState.RED_DIRECTION_PICKING:
		if selected_marble:
			selected_marble.unhighlight()
			# 恢复红球到起始位置
			var current_hex = selected_marble.hex_coord if selected_marble.hex_coord != Vector2.ZERO else selected_marble.hex_grid.get_marble_hex(selected_marble)
			if current_hex != red_start_position and selected_marble.hex_grid:
				# 需要把红球移回起始位置（交换位置，因为起始位置可能已被其他球占据或已清除）
				# 先从当前位置移除
				selected_marble.hex_grid.remove_marble_by_node(selected_marble)
				# 放回起始位置（如果起始位置空闲）
				if selected_marble.hex_grid.get_marble_at(red_start_position.x, red_start_position.y) == null:
					selected_marble.hex_grid.place_marble(selected_marble, red_start_position.x, red_start_position.y)
					selected_marble.hex_coord = red_start_position
				else:
					# 起始位置已被占用，重新放置到空位置
					selected_marble.hex_grid.place_marble(selected_marble, red_start_position.x, red_start_position.y)
					selected_marble.hex_coord = red_start_position
		selected_marble = null
		selected_direction = -1   # 添加：重置方向
		selected_power = 0         # 添加：重置力度
		red_step_directions = []
		red_total_steps = 0
		red_current_step_index = 0
		red_moved_steps = 0
		current_state = TurnState.IDLE
		print("已取消选择")
		if ui:
			ui.update_message("已取消选择，请点击己方弹珠")
		state_changed.emit(current_state)
		return true
	
	# 普通球取消选择
	if selected_marble:
		selected_marble.unhighlight()
		# 清除蓝球随从
		if selected_marble.has_method("clear_temp_followers"):
			selected_marble.clear_temp_followers()
		elif "temp_followers" in selected_marble and selected_marble.temp_followers.size() > 0:
			BlueMarbleHelper.clear_followers(selected_marble, selected_marble.temp_followers)
			selected_marble.temp_followers = []
		elif "followers" in selected_marble and selected_marble.followers.size() > 0:
			BlueMarbleHelper.clear_followers(selected_marble, selected_marble.followers)
			selected_marble.followers = []
	selected_marble = null
	selected_direction = -1
	selected_power = 0
	current_state = TurnState.IDLE
	print("已取消选择")
	if ui:
		ui.update_message("已取消选择，请点击己方弹珠")
	state_changed.emit(current_state)
	return true

# ── 黄球增益方法 ──

# 由 yellow_marble.on_death() 调用，标记有待处理的增益
func notify_yellow_death(camp: int) -> void:
	_pending_yellow_gain = true
	_yellow_gain_camp = camp
	print("黄球死亡，阵营 %d，等待选择增益目标" % camp)


# 选择黄球增益目标（玩家点击己方弹珠）
func yellow_select_gain_target(target: Marble2D) -> void:
	if current_state != TurnState.YELLOW_GAIN_PICKING:
		return
	if target == null or not target.is_alive:
		return
	if target.camp != _yellow_gain_camp:
		print("黄球增益目标无效：不能选择敌方弹珠")
		return
	if target.color == MarbleConst.MarbleColor.WHITE or target.color == MarbleConst.MarbleColor.YELLOW:
		print("黄球增益目标无效：不能选择白球或黄球")
		return
	
	# 执行增益
	_try_advance_tutorial("yellow_gain_done")
	_execute_yellow_gain(target)
	
	# 继续正常回合流程：检查胜负，切换回合
	var winner = _check_victory()
	if winner != -1:
		_on_victory(winner)
		return
	
	current_team = MarbleConst.Camp.BLUE if current_team == MarbleConst.Camp.RED else MarbleConst.Camp.RED
	start_turn()


# 对目标弹珠施加黄球增益效果
func _execute_yellow_gain(target: Marble2D) -> void:
	print("黄球增益：对 %s (颜色=%d) 施加增益" % [target.get_class(), target.color])
	
	# 显示 "+" 标签
	target.add_yellow_boost()
	
	# 根据目标颜色施加对应增益效果
	match target.color:
		MarbleConst.MarbleColor.BLUE:
			if target.has_method("set_follower_safe"):
				target.set_follower_safe(true)
			print("  -> 蓝球增益：随从出界不再导致死亡")
		MarbleConst.MarbleColor.GREEN:
			if target.has_method("increase_push_range"):
				target.increase_push_range(1)
			print("  -> 绿球增益：推挤范围 +1")
		MarbleConst.MarbleColor.RED:
			if target.has_method("increase_max_steps"):
				target.increase_max_steps(1)
			print("  -> 红球增益：最大步数 +1")
		MarbleConst.MarbleColor.BLACK:
			if target.has_method("set_enhanced"):
				target.set_enhanced(true)
			print("  -> 黑球增益：强制移动距离固定为3")
		_:
			print("  -> 未知颜色，无法施加增益")


func _check_victory() -> int:
	var red_alive = false
	var blue_alive = false
	for marble in all_marbles:
		if not is_instance_valid(marble):
			continue
		if marble.is_alive:
			if marble.camp == MarbleConst.Camp.RED:
				red_alive = true
			else:
				blue_alive = true
	if not red_alive:
		return MarbleConst.Camp.BLUE
	if not blue_alive:
		return MarbleConst.Camp.RED
	return -1

func _on_victory(winner: int):
	current_state = TurnState.VICTORY
	state_changed.emit(current_state)
	var winner_name = "红方" if winner == MarbleConst.Camp.RED else "蓝方"
	print("游戏结束，%s 获胜！" % winner_name)
	if ui:
		ui.show_victory(winner_name)

func restart_game() -> void:
	if is_inside_tree():
		get_tree().reload_current_scene()

func can_rewind() -> bool:
	if tutorial_mode or setup_phase_active or _rewind_history.size() < 2:
		return false
	if current_state != TurnState.IDLE or is_ai_turn() or _ai_pending:
		return false
	if hex_grid and hex_grid.ai_move_tween and hex_grid.ai_move_tween.is_running():
		return false
	return true

# 记录每个玩家决策点的完整棋盘。PVP 中每回合都有记录；人机对战中只记录
# 玩家回合，所以一次悔棋会同时撤销玩家上一步和 AI 随后的回应。
func _record_rewind_checkpoint() -> void:
	var marble_states: Array = []
	for marble in all_marbles:
		if is_instance_valid(marble) and marble.is_alive:
			marble_states.append(marble.capture_runtime_state())
	var snapshot := {
		"turn_number": turn_number,
		"current_team": int(current_team),
		"shrink_level": hex_grid.shrink_level,
		"dead_zone_cells": hex_grid.dead_zone_cells.duplicate(true),
		"marbles": marble_states,
	}
	_rewind_history.append(snapshot)
	if _rewind_history.size() > MAX_REWIND_CHECKPOINTS:
		_rewind_history.pop_front()

func rewind_one_move() -> bool:
	if not can_rewind():
		return false
	# 当前最后一项是正在进行的决策点；弹掉它后恢复到上一次玩家决策。
	_rewind_history.pop_back()
	var snapshot: Dictionary = _rewind_history.back()
	_restore_rewind_snapshot(snapshot)
	print("悔棋：恢复到第 %d 回合，%s方行动" % [turn_number, "红" if current_team == MarbleConst.Camp.RED else "蓝"])
	return true

func _restore_rewind_snapshot(snapshot: Dictionary) -> void:
	if _postpone_finish_pending and _postpone_finish_timer:
		_postpone_finish_timer.stop()
	_postpone_finish_pending = false
	_ai_pending = false
	_logging_active = false
	_collision_log.clear()
	_death_log.clear()
	_moving_batch_reset()

	# 清理当前棋子、随从及移动中的对象。先清空数组，tree_exited 回调不会误删新棋子。
	var old_marbles: Array[Marble2D] = all_marbles.duplicate()
	all_marbles.clear()
	for marble in old_marbles:
		if is_instance_valid(marble):
			marble.free()
	for node in hex_grid.marbles.values():
		if is_instance_valid(node):
			node.free()
	hex_grid.marbles.clear()
	hex_grid.clear_highlights()
	hex_grid.clear_dir_highlights()
	hex_grid.ai_move_tween = null

	turn_number = int(snapshot.get("turn_number", 1))
	current_team = int(snapshot.get("current_team", int(MarbleConst.Camp.RED))) as MarbleConst.Camp
	hex_grid.shrink_level = int(snapshot.get("shrink_level", 0))
	hex_grid.dead_zone_cells = snapshot.get("dead_zone_cells", []).duplicate(true)
	hex_grid.queue_redraw()

	current_state = TurnState.IDLE
	selected_marble = null
	selected_direction = -1
	selected_power = 0
	red_step_directions = []
	red_total_steps = 0
	red_current_step_index = 0
	red_moved_steps = 0
	black_target_marble = null
	black_approx_direction = -1
	_pending_yellow_gain = false
	_yellow_gain_camp = -1

	for state in snapshot.get("marbles", []):
		var marble := BoardInitializer.create_marble_from_snapshot(state, hex_grid)
		all_marbles.append(marble)
		var callback := _on_marble_freed.bind(marble)
		if not marble.tree_exited.is_connected(callback):
			marble.tree_exited.connect(callback)
	_adjust_marble_visuals()
	_connect_marble_signals()
	if ui:
		ui.hide_victory()
		ui.hide_setup_phase()
		ui.update_turn_display(self)
	state_changed.emit(current_state)

func _moving_batch_reset() -> void:
	if hex_grid:
		hex_grid.cancel_move_batch()

# ── 缩圈机制 ──
# 检查是否需要缩圈（回合 >= 20 且每 6 回合触发一次）
func _check_zone_shrink():
	if turn_number < 20:
		return
	if (turn_number - 20) % 6 != 0:
		return
	_apply_zone_shrink()

# 执行缩圈：缩小棋盘有效半径，杀死位于死区的弹珠
func _apply_zone_shrink():
	var new_dead = hex_grid.apply_shrink()
	if new_dead.is_empty():
		return

	var killed_count = 0
	for marble in all_marbles:
		if not is_instance_valid(marble) or not marble.is_alive:
			continue
		var hex = marble.hex_coord
		for dead in new_dead:
			if int(hex.x) == int(dead.x) and int(hex.y) == int(dead.y):
				marble.die()
				killed_count += 1
				break

	var dead_ring = hex_grid.grid_radius - hex_grid.shrink_level + 1
	var msg = "⚠ 缩圈！棋盘第 %d 环变为死区" % dead_ring
	if killed_count > 0:
		msg += "，%d 个弹珠被消灭" % killed_count
	print(msg)
	if ui:
		ui.update_message(msg)

	# 缩圈可能导致一方全灭，检查胜利
	if not tutorial_mode:
		var winner = _check_victory()
		if winner != -1:
			_on_victory(winner)

func _on_marble_freed(marble: Marble2D):
	var idx = all_marbles.find(marble)
	if idx != -1:
		all_marbles.remove_at(idx)

func remove_marble(marble: Marble2D):
	# 供外部（如 DeathResolver）调用，手动移除弹珠
	var idx = all_marbles.find(marble)
	if idx != -1:
		all_marbles.remove_at(idx)

# 从菜单模式配置 AI
func _setup_ai_from_menu_mode():
	var mode = GameModeManager.mode
	
	match mode:
		GameModeManager.GameMode.PVAI_BLUE:
			# 蓝方 AI（玩家 VS AI）：使用训练好的强化学习 AI
			var ai = RLAIScript.new()
			set_ai_for_camp(MarbleConst.Camp.BLUE, ai)
			print("[AI模式] 蓝方由 RL AI 控制")
		GameModeManager.GameMode.PVAI_RED:
			# 红方 AI（AI VS 玩家）：使用训练好的强化学习 AI
			var ai = RLAIScript.new()
			set_ai_for_camp(MarbleConst.Camp.RED, ai)
			print("[AI模式] 红方由 RL AI 控制")
		GameModeManager.GameMode.AIVS_AI:
			# 双方都是强化学习 AI（加载 ai/rl/weights/best_weights.json）
			var ai_red = RLAIScript.new()
			var ai_blue = RLAIScript.new()
			set_ai_for_camp(MarbleConst.Camp.RED, ai_red)
			set_ai_for_camp(MarbleConst.Camp.BLUE, ai_blue)
			print("[AI模式] 双方都由 RL AI 控制")
		_:
			# PvP 模式，不需要 AI
			print("[PvP模式] 玩家对战")

# ── AI 相关方法 ──

# 设置 AI 策略
func set_ai_for_camp(camp: int, strategy):
	ai_strategies[camp] = strategy
	if camp not in ai_teams:
		ai_teams.append(camp)
	ai_enabled = true

# 移除 AI 设置
func remove_ai_for_camp(camp: int):
	ai_strategies.erase(camp)
	ai_teams.erase(camp)
	if ai_teams.size() == 0:
		ai_enabled = false

# 检查当前回合是否是 AI 控制
func is_ai_turn() -> bool:
	return ai_enabled and current_team in ai_teams

# 触发 AI 决策
func _trigger_ai_turn():
	if _ai_pending:
		return
	if not ai_enabled:
		return
	
	# 选珠阶段使用 setup_current_team，正常回合使用 current_team
	var active_team = setup_current_team if setup_phase_active else current_team
	if active_team not in ai_teams:
		return
	if current_state == TurnState.VICTORY:
		return
	
	_ai_pending = true
	ai_turn_started.emit(active_team)
	
	var strategy = ai_strategies.get(active_team)
	if not strategy:
		_ai_pending = false
		return
	
	var action = strategy.decide(self)
	if action.is_empty():
		_ai_pending = false
		return
	
	var delay := _preview_ai_action(action)
	if delay > 0.0:
		var turn := turn_number
		var state: int = current_state
		await get_tree().create_timer(delay, false).timeout
		if not is_inside_tree() or turn != turn_number or state != current_state \
				or current_team != active_team or not is_ai_turn() or ai_strategies.get(active_team) != strategy:
			_ai_pending = false
			if is_inside_tree() and turn == turn_number:
				hex_grid.clear_dir_highlights()
			return
		if action.action != "yellow_gain":
			_ensure_move_tween()

	await _execute_ai_action(action)
	_ai_pending = false

# 同一回合的所有主动移动、碰撞、随从和推挤共享一条串行动画队列。
# 人类和 AI 都通过它播放，避免多步动作在一个帧内互相覆盖。
func _ensure_move_tween() -> void:
	# 纯逻辑单元测试没有把棋盘加入场景树，不创建无法运行的 Tween。
	if not hex_grid or not hex_grid.is_inside_tree():
		return
	if hex_grid.ai_move_tween and hex_grid.ai_move_tween.is_running():
		return
	hex_grid.ai_move_tween = hex_grid.create_tween()
	hex_grid.ai_move_tween.tween_callback(hex_grid.clear_dir_highlights)

# 只预告已经决定的操作。碰撞、黄球的随机步数和黑球的偏转仍由原有规则结算。
func _preview_ai_action(action: Dictionary) -> float:
	if setup_phase_active or turn_number == 0 or tutorial_mode or not ui:
		return 0.0
	if not is_inside_tree() or DisplayServer.get_name() == "headless":
		return 0.0

	var focus: Marble2D
	var source := Vector2.INF
	var direction := selected_direction
	var steps := 1
	var delay := AI_PREVIEW_SECONDS
	var message: String
	match action.action:
		"select_power":
			focus = selected_marble
			steps = action.power
			message = "%s球向%s · 力度 %d" % [MarbleConst.COLOR_NAMES[focus.color], DIRECTION_NAMES[direction], steps]
			if focus.color == MarbleConst.MarbleColor.YELLOW:
				steps = 1
		"red_direction":
			focus = selected_marble
			direction = action.direction
			message = "红球第 %d/%d 步 · 向%s" % [red_moved_steps + 1, red_total_steps, DIRECTION_NAMES[direction]]
			if red_moved_steps > 0:
				delay = AI_RED_STEP_SECONDS
		"select_approx_direction":
			focus = black_target_marble
			source = selected_marble.get_current_hex()
			direction = action.direction
			message = "黑球推动%s球 · 大致向%s" % [MarbleConst.COLOR_NAMES[focus.color], DIRECTION_NAMES[direction]]
		"yellow_gain":
			focus = action.marble
			direction = -1
			message = "黄球增益给%s球" % MarbleConst.COLOR_NAMES[focus.color]
		_:
			return 0.0

	hex_grid.preview_ai_move(focus.get_current_hex(), direction, steps, source)
	ui.update_message("AI · " + message)
	return delay

# 执行 AI 动作
func _execute_ai_action(action: Dictionary):
	match action.get("action"):
		"select_marble":
			select_marble(action.marble)
			# 选中后，根据不同颜色进入不同状态，AI 需要继续决策
			if ai_enabled and current_team in ai_teams:
				_trigger_ai_turn.call_deferred()
		"select_direction":
			select_direction(action.direction)
			# 选完方向后进入 DIRECTION_SELECTED，AI 需要继续选力度
			if ai_enabled and current_team in ai_teams:
				_trigger_ai_turn.call_deferred()
		"select_power":
			select_power(action.power)
			# select_power 会触发 execute_move，然后 _finish_turn -> start_turn
			# start_turn 中会再次触发 AI
		"red_power":
			red_select_power(action.power)
			# 进入 RED_DIRECTION_PICKING，AI 需要继续选方向（逐格）
			if ai_enabled and current_team in ai_teams:
				_trigger_ai_turn.call_deferred()
		"red_direction":
			red_append_direction(action.direction)
			if hex_grid.ai_move_tween and hex_grid.ai_move_tween.is_running():
				if current_state == TurnState.RED_DIRECTION_PICKING:
					ui.update_message("AI · 红球移动中")
				await hex_grid.ai_move_tween.finished
			# red_append_direction 内部可能会调用 _red_finish_turn -> _finish_turn
			# 如果红球还没走完，留在 RED_DIRECTION_PICKING，需要继续触发 AI
			if ai_enabled and current_team in ai_teams and current_state == TurnState.RED_DIRECTION_PICKING:
				_trigger_ai_turn.call_deferred()
		# 黑球动作
		"select_enemy":
			black_select_target(action.marble)
			if ai_enabled and current_team in ai_teams:
				_trigger_ai_turn.call_deferred()
		"select_approx_direction":
			black_select_approx_direction(action.direction)
			# black_select_approx_direction 内部会调用 _execute_black_move，然后 _finish_turn
		"yellow_gain":
			yellow_select_gain_target(action.marble)
		# 选珠动作
		"setup_color":
			setup_select_color(action.color)
			# 选完颜色后进入 PLACEMENT，AI 需要继续放置
			if ai_enabled and setup_phase_active and setup_current_team in ai_teams:
				_trigger_ai_turn.call_deferred()
		"setup_place":
			# 必须 await：setup_place_marble 是协程（含有 await），
			# 不 await 的话最后一颗弹珠显示阵型名称时的3秒等待会触发并发 AI 决策，
			# 导致 AI 在无可用位置时反复尝试（返回无效的(0,0)），造成死循环
			await setup_place_marble(action.q, action.r)
			# setup_place_marble 会内部切换颜色选择或切换阵营，AI 继续
			if ai_enabled and setup_phase_active:
				if setup_current_team in ai_teams:
					_trigger_ai_turn.call_deferred()
				# 如果 setup_current_team 切换到另一方且那方也是 AI
				elif setup_phase_active and ai_enabled and ai_teams.size() > 1:
					_trigger_ai_turn.call_deferred()

# ── 移动日志与 UI 显示辅助方法 ──

func _start_move_logging():
	_collision_log.clear()
	_death_log.clear()
	_move_description = ""
	_last_move_team = -1
	_last_move_color = -1
	_last_move_direction = -1
	_last_move_steps = 0
	_last_red_directions.clear()
	_last_red_total_steps = 0
	_is_black_move = false
	_logging_active = true

func _finish_move_logging():
	if not _logging_active:
		return
	var desc = _move_description
	if desc == "":
		desc = _build_move_description()
	# 使用普通数组（而非 PackedStringArray）确保 join 正常工作
	var lines = [desc]
	for entry in _collision_log:
		lines.append(entry)
	for entry in _death_log:
		lines.append(entry)
	if ui:
		ui.update_message("\n".join(lines))
	_logging_active = false

func _build_move_description() -> String:
	# 优先使用已缓存的 _move_description，若为空再根据缓存信息生成
	if _move_description != "":
		return _move_description
	# 尝试根据缓存生成
	if _last_move_team == -1:
		return ""
	var camp_str = "红方" if _last_move_team == MarbleConst.Camp.RED else "蓝方"
	var color_name = MarbleConst.COLOR_NAMES.get(_last_move_color, "?")
	if _is_black_move:
		return "%s%s 执行了强制移动" % [camp_str, color_name]
	if _last_move_color == MarbleConst.MarbleColor.RED:
		var dir_names: Array[String] = []
		for d in _last_red_directions:
			if d >= 0 and d < DIRECTION_NAMES.size():
				dir_names.append(DIRECTION_NAMES[d])
			else:
				dir_names.append("?")
		return "%s%s 进行了 %d 步长步移动，方向依次：%s" % [camp_str, color_name, _last_red_total_steps, ", ".join(dir_names)]
	var dir = _last_move_direction
	var steps = _last_move_steps
	if steps <= 0:
		steps = selected_power  # fallback
	var dir_str = DIRECTION_NAMES[dir] if dir >= 0 and dir < DIRECTION_NAMES.size() else "?"
	return "%s%s 向%s方向移动了 %d 步" % [camp_str, color_name, dir_str, steps]

func _connect_marble_signals():
	for marble in all_marbles:
		if not is_instance_valid(marble):
			continue
		if marble.is_connected("collision_occurred", _on_marble_collision):
			marble.disconnect("collision_occurred", _on_marble_collision)
		if marble.is_connected("marble_died", _on_marble_died):
			marble.disconnect("marble_died", _on_marble_died)
		marble.connect("collision_occurred", _on_marble_collision)
		marble.connect("marble_died", _on_marble_died)

func _on_marble_collision(collider: Marble2D, target: Marble2D, remaining_steps: int, direction: int):
	if not _logging_active:
		return
	var col_color = MarbleConst.COLOR_NAMES.get(collider.color, "?")
	var tgt_color = MarbleConst.COLOR_NAMES.get(target.color, "?")
	var col_camp = "红方" if collider.camp == MarbleConst.Camp.RED else "蓝方"
	var tgt_camp = "红方" if target.camp == MarbleConst.Camp.RED else "蓝方"
	var dir_name = DIRECTION_NAMES[direction] if direction >= 0 and direction < DIRECTION_NAMES.size() else "方向%d" % direction
	var entry = "碰撞：%s%s 撞到了 %s%s，%s 获得剩余 %d 步，朝%s方向移动" % [col_camp, col_color, tgt_camp, tgt_color, tgt_color, remaining_steps, dir_name]
	_collision_log.append(entry)

func _on_marble_died(marble: Marble2D):
	if not _logging_active:
		return
	if tutorial_mode and marble.camp != current_team:
		_try_advance_tutorial("enemy_died")
	elif tutorial_mode and marble.camp == current_team:
		_restart_tutorial_step()
		return
	if not is_instance_valid(marble):
		return
	var camp_name = "红方" if marble.camp == MarbleConst.Camp.RED else "蓝方"
	var color_name = MarbleConst.COLOR_NAMES.get(marble.color, "?")
	_death_log.append("弹珠死亡：%s%s 阵亡" % [camp_name, color_name])

# ── 教程系统 ──

# ---------- 教程步骤系统 ----------

func _check_tutorial_mode() -> bool:
	var tm = get_node_or_null("/root/TutorialManager")
	if not tm or tm.active_chapter < 0:
		return false
	var chapter = tm.active_chapter
	tm.active_chapter = -1
	tutorial_mode = true
	tutorial_chapter = chapter
	tutorial_step = 0
	tutorial_steps = tm.get_steps(chapter)
	_tutorial_free_play = false
	for marble in all_marbles:
		if is_instance_valid(marble):
			marble.queue_free()
	all_marbles.clear()
	hex_grid.marbles.clear()
	var marbles = BoardInitializer.create_tutorial_board(chapter, hex_grid)
	for m in marbles:
		all_marbles.append(m)
		var c = 0
		for o in all_marbles:
			if o.camp == m.camp:
				c += 1
		m.label_index = 1  # 阵营标记
		m.update_label()
	setup_phase_active = false
	setup_state = SetupState.FINISHED
	_adjust_marble_visuals()
	for marble in all_marbles:
		marble.tree_exited.connect(_on_marble_freed.bind(marble))
	if ui:
		ui.hide_setup_phase()
	current_team = MarbleConst.Camp.RED
	turn_number = 0
	start_turn()
	_show_tutorial_step_msg()
	return true

func _show_tutorial_step_msg():
	if not tutorial_mode or tutorial_step >= tutorial_steps.size():
		return
	var step = tutorial_steps[tutorial_step]
	var msg = step.get("msg", "")
	_tutorial_waiting_for = step.get("wait", "auto")
	_tutorial_free_play = (_tutorial_waiting_for == "free_play")
	hex_grid.clear_dir_highlights()
	_show_tutorial_visuals()
	call_deferred("_show_tutorial_visuals")
	if ui:
		var txt = msg
		if tutorial_step == 0:
			var tm2 = get_node_or_null("/root/TutorialManager")
			if tm2 and tutorial_chapter < tm2.CHAPTER_TITLES.size():
				txt = "[" + tm2.CHAPTER_TITLES[tutorial_chapter] + "]\n" + msg
		ui.update_message(txt)
	# free_play步骤：标记章节完成，保持tutorial_mode让Esc仍可退出
	if _tutorial_waiting_for == "free_play":
		var tm3 = get_node_or_null("/root/TutorialManager")
		if tm3:
			tm3.mark_completed(tutorial_chapter)
		# 不设置 tutorial_mode = false，让 Esc 键仍可退出
	if _tutorial_waiting_for == "auto":
		if is_inside_tree():
			await get_tree().create_timer(2.5).timeout
		_advance_tutorial_step()

func _try_advance_tutorial(action: String, data = null) -> bool:
	if not tutorial_mode or _tutorial_free_play:
		return false
	if tutorial_step >= tutorial_steps.size():
		return false
	var step = tutorial_steps[tutorial_step]
	var expected = step.get("wait", "")
	var matched = false
	match expected:
		"select_marble":
			matched = (action == "marble_selected")
		"select_direction", "select_direction_toward_enemy":
			matched = (action == "direction_selected")
		"select_power":
			matched = (action == "power_selected")
			if data is int and step.has("target"):
				matched = (data == step["target"])
		"collision_done", "enemy_out_of_bounds":
			matched = (action == "move_complete" or action == "enemy_died")
		"black_select_target":
			matched = (action == "black_target_selected")
		"black_select_direction":
			matched = (action == "black_direction_selected")
		"yellow_gain":
			matched = (action == "yellow_gain_done")
		"red_step":
			matched = (action == "red_step_done")
		"free_play", "auto":
			matched = false
	if matched:
		_advance_tutorial_step()
	return matched


# 根据当前步骤的hint字段设置棋盘视觉提示
func _show_tutorial_visuals():
	if not hex_grid:
		return
	if not tutorial_mode or tutorial_step >= tutorial_steps.size():
		return
	hex_grid.clear_dir_highlights()
	var step = tutorial_steps[tutorial_step]
	var hint = step.get("hint", "")
	print("[TutorialVisual] step=", tutorial_step, " hint='", hint, "'")
	if hint == "":
		return

	# glow_marble: 高亮目标弹珠的相邻格子
	if hint == "glow_marble":
		var target = null
		for m in all_marbles:
			if is_instance_valid(m) and m.is_alive and m.camp == current_team:
				target = m
				break
		if target:
			var hx = target.get_current_hex()
			var cells = []
			for d in range(6):
				var nb = _get_neighbor(hx, d)
				if not hex_grid.is_out_of_bounds(int(nb.x), int(nb.y)):
					cells.append(nb)
			hex_grid.highlight_cells(cells, Color(0.4, 0.75, 1.0, 0.45))
			print("[TutorialVisual] hint=", hint, " cells=", cells.size())

	# highlight_neighbors: 高亮已选弹珠的6个相邻格
	elif hint == "highlight_neighbors" and selected_marble:
		var hx = selected_marble.get_current_hex()
		var cells = []
		for d in range(6):
			var nb = _get_neighbor(hx, d)
			if not hex_grid.is_out_of_bounds(int(nb.x), int(nb.y)):
				cells.append(nb)
		hex_grid.highlight_cells(cells, Color(0.4, 0.85, 1.0, 0.5))

	# highlight_enemy: 高亮敌方弹珠
	elif hint == "highlight_enemy":
		var cells = []
		for m in all_marbles:
			if is_instance_valid(m) and m.is_alive and m.camp != current_team:
				cells.append(m.get_current_hex())
		hex_grid.highlight_cells(cells, Color(1.0, 0.4, 0.25, 0.55))

	# show_power_path:N: 显示力度路径预览
	elif hint.begins_with("show_power_path:"):
		var power = hint.split(":")[1].to_int()
		if selected_marble and selected_direction >= 0:
			hex_grid.highlight_path(selected_marble.get_current_hex(), selected_direction, power, Color(0.3, 0.8, 1.0, 0.55))

	# highlight_boundary: 高亮边界危险区
	elif hint == "highlight_boundary":
		# Don't highlight all boundary cells - just note it in message
		pass

	# highlight_direction:D: 高亮特定方向
	elif hint.begins_with("highlight_direction:"):
		var d = hint.split(":")[1].to_int()
		if selected_marble:
			hex_grid.highlight_path(selected_marble.get_current_hex(), d, 1, Color(0.3, 1.0, 0.4, 0.6))

	# highlight_teammates: 高亮可增益队友
	elif hint == "highlight_teammates":
		var cells = []
		for m in all_marbles:
			if is_instance_valid(m) and m.is_alive and m.camp == current_team:
				if m.color != MarbleConst.MarbleColor.WHITE and m.color != MarbleConst.MarbleColor.YELLOW:
					cells.append(m.get_current_hex())
		hex_grid.highlight_cells(cells, Color(1, 0.9, 0.15, 0.55))

	# 高亮目标格子（绿球推挤用）
	elif hint == "highlight_target_cell":
		if selected_marble:
			var hx = selected_marble.get_current_hex()
			# Find the center of the enemy triangle
			var ex = Vector2.ZERO
			var cnt = 0
			for m in all_marbles:
				if is_instance_valid(m) and m.is_alive and m.camp != current_team:
					ex += m.get_current_hex()
					cnt += 1
			if cnt > 0:
				ex = ex / cnt
				hex_grid.highlight_cells([ex], Color(0.3, 1.0, 0.4, 0.6))
# 重新开始当前教程步骤（弹珠死亡时调用）
func _restart_tutorial_step():
	if not tutorial_mode:
		return
	if ui:
		ui.update_message("哎呀！你的弹珠掉出棋盘了……没关系，我们重新来过~")

	# 使用call_deferred延迟重建，避免在信号回调中修改棋盘
	call_deferred("_do_restart_tutorial")

func _do_restart_tutorial():
	if not tutorial_mode:
		return
	# 清理棋盘
	for marble in all_marbles:
		if is_instance_valid(marble):
			marble.queue_free()
	all_marbles.clear()
	hex_grid.marbles.clear()
	hex_grid.clear_dir_highlights()

	# 重建教程棋盘
	var marbles = BoardInitializer.create_tutorial_board(tutorial_chapter, hex_grid)
	for m in marbles:
		all_marbles.append(m)
		var c = 0
		for o in all_marbles:
			if o.camp == m.camp:
				c += 1
		m.label_index = 1  # 阵营标记
		m.update_label()

	_adjust_marble_visuals()
	for marble in all_marbles:
		marble.tree_exited.connect(_on_marble_freed.bind(marble))

	# 重置回合
	selected_marble = null
	selected_direction = -1
	selected_power = 0
	current_state = TurnState.IDLE
	current_team = MarbleConst.Camp.RED
	turn_number = 0
	start_turn()
	_show_tutorial_step_msg()


func exit_tutorial_mode():
	# Esc退出时也标记当前章节完成，解锁下一关
	if tutorial_chapter >= 0:
		var tm = get_node_or_null("/root/TutorialManager")
		if tm:
			tm.mark_completed(tutorial_chapter)
	tutorial_mode = false
	_tutorial_free_play = false
	_tutorial_waiting_for = ""
	# 清理棋盘
	for marble in all_marbles:
		if is_instance_valid(marble):
			marble.queue_free()
	all_marbles.clear()
	hex_grid.marbles.clear()
	hex_grid.clear_dir_highlights()
	# 重置状态
	selected_marble = null
	selected_direction = -1
	selected_power = 0
	current_state = TurnState.IDLE
	# 返回主菜单
	get_tree().change_scene_to_file("res://menu.tscn")

# 辅助：获取邻居坐标
func _get_neighbor(hex: Vector2, d: int) -> Vector2:
	var dirs = [
		Vector2(1, 0), Vector2(0, 1), Vector2(-1, 1),
		Vector2(-1, 0), Vector2(0, -1), Vector2(1, -1)
	]
	return hex + dirs[d]


func _advance_tutorial_step():
	tutorial_step += 1
	if tutorial_step >= tutorial_steps.size():
		var tm3 = get_node_or_null("/root/TutorialManager")
		if tm3:
			tm3.mark_completed(tutorial_chapter)
		if ui:
			ui.update_message("🎉 本章完成！返回教程目录...")
		_tutorial_free_play = true
		_tutorial_waiting_for = ""
		# 用 Timer 延迟返回目录（比 call_deferred 更可靠）
		if is_inside_tree():
			var t = get_tree().create_timer(1.5)
			t.timeout.connect(exit_tutorial_mode)
		else:
			exit_tutorial_mode()
		return
	_show_tutorial_step_msg()
