# BoardInitializer.gd
class_name BoardInitializer
extends Node

const BlueMarbleHelper = preload("res://BlueMarbleHelper.gd")

# 初始化双方弹珠
static func initialize_board(hex_grid: HexGrid2D) -> Array[Marble2D]:
	var all_marbles: Array[Marble2D] = []

	# 红方起始位置（左侧）
	var red_positions = [
		Vector2(-3, 0), Vector2(-3, 1), Vector2(-2, -1),
		Vector2(-2, 0), Vector2(-2, 1), Vector2(-1, -1)
	]

	# 蓝方起始位置（右侧）
	var blue_positions = [
		Vector2(3, -1), Vector2(3, 0), Vector2(2, -2),
		Vector2(2, -1), Vector2(2, 0), Vector2(1, -2)
	]

	# 每方的弹珠颜色配置（可根据需求调整）
	var red_colors = [
		MarbleConst.MarbleColor.WHITE,
		MarbleConst.MarbleColor.BLUE,
		MarbleConst.MarbleColor.GREEN,
		MarbleConst.MarbleColor.RED,
		MarbleConst.MarbleColor.BLACK,
		MarbleConst.MarbleColor.YELLOW
	]

	var blue_colors = [
		MarbleConst.MarbleColor.WHITE,
		MarbleConst.MarbleColor.BLUE,
		MarbleConst.MarbleColor.GREEN,
		MarbleConst.MarbleColor.RED,
		MarbleConst.MarbleColor.BLACK,
		MarbleConst.MarbleColor.YELLOW
	]

	# 创建红方弹珠
	for i in range(red_positions.size()):
		var marble = _create_marble(red_colors[i], MarbleConst.Camp.RED)
		hex_grid.add_child(marble)
		hex_grid.place_marble(marble, red_positions[i].x, red_positions[i].y)
		all_marbles.append(marble)

	# 创建蓝方弹珠
	for i in range(blue_positions.size()):
		var marble = _create_marble(blue_colors[i], MarbleConst.Camp.BLUE)
		hex_grid.add_child(marble)
		hex_grid.place_marble(marble, blue_positions[i].x, blue_positions[i].y)
		all_marbles.append(marble)

	print("初始化完成：创建了 %d 个弹珠" % all_marbles.size())
	return all_marbles

# ── 教程关卡棋盘预设 ──
# 为每个教程章节创建特定的教学棋盘布局
static func create_tutorial_board(chapter: int, hex_grid: HexGrid2D) -> Array[Marble2D]:
	var marbles: Array[Marble2D] = []
	match chapter:
		0:  # 白球基础：单个白球在中心，无敌人
			var m = _create_marble(MarbleConst.MarbleColor.WHITE, MarbleConst.Camp.RED)
			hex_grid.add_child(m)
			hex_grid.place_marble(m, 0, 0)
			marbles.append(m)
		1:  # 碰撞教学：白球 + 敌方弹珠在路径上
			var white = _create_marble(MarbleConst.MarbleColor.WHITE, MarbleConst.Camp.RED)
			hex_grid.add_child(white)
			hex_grid.place_marble(white, -3, 0)
			marbles.append(white)
			var enemy = _create_marble(MarbleConst.MarbleColor.WHITE, MarbleConst.Camp.BLUE)
			hex_grid.add_child(enemy)
			hex_grid.place_marble(enemy, -1, 0)
			marbles.append(enemy)
		2:  # 蓝球随从：蓝球在通道入口，两个敌人在两侧
			var blue = _create_marble(MarbleConst.MarbleColor.BLUE, MarbleConst.Camp.RED)
			hex_grid.add_child(blue)
			hex_grid.place_marble(blue, 0, 0)
			marbles.append(blue)
			var e1 = _create_marble(MarbleConst.MarbleColor.WHITE, MarbleConst.Camp.BLUE)
			hex_grid.add_child(e1)
			hex_grid.place_marble(e1, 1, -1)
			marbles.append(e1)
			var e2 = _create_marble(MarbleConst.MarbleColor.WHITE, MarbleConst.Camp.BLUE)
			hex_grid.add_child(e2)
			hex_grid.place_marble(e2, 1, 1)
			marbles.append(e2)
		3:  # 绿球推挤：绿球 + 三个敌人在相邻位置
			var green = _create_marble(MarbleConst.MarbleColor.GREEN, MarbleConst.Camp.RED)
			hex_grid.add_child(green)
			hex_grid.place_marble(green, 0, 0)
			marbles.append(green)
			var tri_positions = [Vector2(1, 0), Vector2(0, 1), Vector2(1, -1)]
			for pos in tri_positions:
				var enemy2 = _create_marble(MarbleConst.MarbleColor.WHITE, MarbleConst.Camp.BLUE)
				hex_grid.add_child(enemy2)
				hex_grid.place_marble(enemy2, pos.x, pos.y)
				marbles.append(enemy2)
		4:  # 红球定向：红球 + 散落敌人
			var red = _create_marble(MarbleConst.MarbleColor.RED, MarbleConst.Camp.RED)
			hex_grid.add_child(red)
			hex_grid.place_marble(red, -2, 0)
			marbles.append(red)
			var scattered = [Vector2(2, -1), Vector2(1, 1), Vector2(3, -2)]
			for pos in scattered:
				var enemy3 = _create_marble(MarbleConst.MarbleColor.WHITE, MarbleConst.Camp.BLUE)
				hex_grid.add_child(enemy3)
				hex_grid.place_marble(enemy3, pos.x, pos.y)
				marbles.append(enemy3)
		5:  # 黑球干扰：黑球被包围 + 远处目标
			var black = _create_marble(MarbleConst.MarbleColor.BLACK, MarbleConst.Camp.RED)
			hex_grid.add_child(black)
			hex_grid.place_marble(black, -3, 0)
			marbles.append(black)
			var target = _create_marble(MarbleConst.MarbleColor.WHITE, MarbleConst.Camp.BLUE)
			hex_grid.add_child(target)
			hex_grid.place_marble(target, 3, 0)
			marbles.append(target)
		6:  # 黄球增益：黄球 + 蓝球 + 红球 + 敌人
			var yellow = _create_marble(MarbleConst.MarbleColor.YELLOW, MarbleConst.Camp.RED)
			hex_grid.add_child(yellow)
			hex_grid.place_marble(yellow, -1, 0)
			marbles.append(yellow)
			var blue2 = _create_marble(MarbleConst.MarbleColor.BLUE, MarbleConst.Camp.RED)
			hex_grid.add_child(blue2)
			hex_grid.place_marble(blue2, -3, 1)
			marbles.append(blue2)
			var red2 = _create_marble(MarbleConst.MarbleColor.RED, MarbleConst.Camp.RED)
			hex_grid.add_child(red2)
			hex_grid.place_marble(red2, -3, -1)
			marbles.append(red2)
			var enemy4 = _create_marble(MarbleConst.MarbleColor.WHITE, MarbleConst.Camp.BLUE)
			hex_grid.add_child(enemy4)
			hex_grid.place_marble(enemy4, 2, 0)
			marbles.append(enemy4)
		_:
			push_error("未知教程章节: %d" % chapter)
	return marbles

# 选珠阶段创建单个弹珠
static func create_marble_for_setup(color: int, camp: int, hex_grid: HexGrid2D, q: int, r: int) -> Marble2D:
	var marble = _create_marble(color, camp)
	hex_grid.add_child(marble)
	hex_grid.place_marble(marble, q, r)
	return marble

# 按悔棋快照恢复节点。优先使用原场景，这样已变色的白球仍保持 WhiteMarble，
# 不会因为 snapshot.color 是蓝色就被错误重建成普通 BlueMarble。
static func create_marble_from_snapshot(state: Dictionary, hex_grid: HexGrid2D) -> Marble2D:
	var color_value = int(state.get("color", MarbleConst.MarbleColor.WHITE))
	var camp_value = int(state.get("camp", MarbleConst.Camp.RED))
	var scene_path = str(state.get("scene_path", ""))
	var marble: Marble2D
	if scene_path != "" and ResourceLoader.exists(scene_path):
		var packed := load(scene_path) as PackedScene
		if packed:
			marble = packed.instantiate() as Marble2D
	if not marble:
		marble = _create_marble(color_value, camp_value)
	marble.skip_placement_effect = true
	marble.color = color_value as MarbleConst.MarbleColor
	marble.camp = camp_value as MarbleConst.Camp
	hex_grid.add_child(marble)
	marble.restore_runtime_state(state)
	var hex: Vector2 = state.get("hex", Vector2.ZERO)
	hex_grid.place_marble(marble, int(hex.x), int(hex.y))
	marble.update_label()
	return marble

# 创建弹珠实例
static func _create_marble(color: int, camp: int) -> Marble2D:
	var scene_path = _get_marble_scene_path(color)
	var scene = load(scene_path)
	var marble: Marble2D

	if scene:
		marble = scene.instantiate()
	else:
		# 如果找不到专用场景，使用通用的 Marble2D 节点
		marble = Marble2D.new()

		# 添加 Sprite2D 子节点
		var sprite = Sprite2D.new()
		sprite.name = "Sprite"
		var texture = _get_marble_texture(color)
		if texture:
			sprite.texture = texture
		marble.add_child(sprite)

		# 添加 CollisionShape2D
		var collision = CollisionShape2D.new()
		var shape = CircleShape2D.new()
		shape.radius = 16
		collision.shape = shape
		marble.add_child(collision)

	# 确保 marble 是 Marble2D 类型
	if marble is Marble2D:
		marble.color = color
		marble.camp = camp
		marble.is_alive = true
	else:
		push_error("BoardInitializer: 创建弹珠失败，类型错误")

	return marble

static func _get_marble_texture(color: int) -> Texture2D:
	var path := ""
	match color:
		MarbleConst.MarbleColor.WHITE:
			path = "res://e38f2b561d3b4729548c49c70ff55bfc_副本.png"
		MarbleConst.MarbleColor.BLUE:
			path = "res://72ecbf01174f9811d8d12cb4db99ff12.png"
		MarbleConst.MarbleColor.GREEN:
			path = "res://e0b8bb4e61a2c84b61cb88da0639f13f.png"
		MarbleConst.MarbleColor.RED:
			path = "res://51aaad4f97bb00788f135d0f723e824b.png"
		MarbleConst.MarbleColor.BLACK:
			path = "res://b764655fb551105500b3ff458d9a265f.png"
		MarbleConst.MarbleColor.YELLOW:
			path = "res://448f9290e54cf220665a9acb90b58e08.png"
	if path != "":
		return load(path)
	return null

static func _get_marble_scene_path(color: int) -> String:
	match color:
		MarbleConst.MarbleColor.WHITE:
			return "res://white_marble.tscn"
		MarbleConst.MarbleColor.BLUE:
			return "res://blue_marble.tscn"
		MarbleConst.MarbleColor.GREEN:
			return "res://green_marble.tscn"
		MarbleConst.MarbleColor.RED:
			return "res://red_marble.tscn"
		MarbleConst.MarbleColor.BLACK:
			return "res://black_marble.tscn"
		MarbleConst.MarbleColor.YELLOW:
			return "res://yellow_marble.tscn"
		_:
			return ""
