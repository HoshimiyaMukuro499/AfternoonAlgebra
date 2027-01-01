# HexGrid2D.gd（2D棋盘控制器脚本）
class_name HexGrid2D
extends Node2D

@export var grid_radius: int = MarbleConst.GRID_RADIUS
@export var cell_size: float = MarbleConst.CELL_SIZE

var marbles: Dictionary = {}

func hex_to_world(q: int, r: int) -> Vector2:
	var world_x: float = cell_size * (sqrt(3) * q + sqrt(3)/2 * r)
	var world_y: float = cell_size * (3.0/2 * r)
	return Vector2(world_x, world_y)

func world_to_hex(world_pos: Vector2) -> Vector2:
	var sqrt3 = sqrt(3)
	var q = (world_pos.x * sqrt3 / 3 - world_pos.y / 3) / cell_size
	var r = (world_pos.y * 2.0 / 3) / cell_size
	return Vector2(round(q), round(r))

func is_out_of_bounds(q: int, r: int) -> bool:
	var s: int = -q - r
	return abs(q) > grid_radius - shrink_level or abs(r) > grid_radius - shrink_level or abs(s) > grid_radius - shrink_level

func place_marble(marble: Node2D, q: int, r: int) -> void:
	if marble.has_meta("hex_pos"):
		var old_pos: Vector2 = marble.get_meta("hex_pos")
		marbles.erase(old_pos)
	var hex_pos: Vector2 = Vector2(q, r)
	marbles[hex_pos] = marble
	marble.set_meta("hex_pos", hex_pos)
	marble.position = hex_to_world(q, r)
	if marble is Marble2D:
		marble.update_hex_coord(hex_pos)

func remove_marble(q: int, r: int) -> void:
	var hex_pos: Vector2 = Vector2(q, r)
	if marbles.has(hex_pos):
		marbles.erase(hex_pos)

func get_marble_hex(marble: Node2D) -> Vector2:
	if marble.has_meta("hex_pos"):
		return marble.get_meta("hex_pos")
	return Vector2.ZERO

func get_marble_at(q: int, r: int) -> Node2D:
	return marbles.get(Vector2(q, r), null)

func move_marble(marble: Node2D, from_hex: Vector2, to_hex: Vector2) -> void:
	marbles.erase(from_hex)
	marbles[to_hex] = marble
	marble.set_meta("hex_pos", to_hex)
	marble.position = hex_to_world(to_hex.x, to_hex.y)

func remove_marble_by_node(marble: Node2D) -> void:
	var hex = get_marble_hex(marble)
	marbles.erase(hex)

func is_in_red_zone(q: int, r: int) -> bool:
	var s = -q - r
	var D = max(abs(q), abs(r), abs(s))
	return q >= -7 and q <= -2 and D <= 8

func is_in_blue_zone(q: int, r: int) -> bool:
	var s = -q - r
	var D = max(abs(q), abs(r), abs(s))
	return q >= 2 and q <= 7 and D <= 8

func get_available_positions(camp: int) -> Array:
	var positions = []
	for q in range(-7, 8):
		for r in range(-7, 8):
			if is_out_of_bounds(q, r):
				continue
			if camp == MarbleConst.Camp.RED and is_in_red_zone(q, r):
				positions.append(Vector2(q, r))
			elif camp == MarbleConst.Camp.BLUE and is_in_blue_zone(q, r):
				positions.append(Vector2(q, r))
	return positions

var highlight_positions: Array = []
var highlight_color: Color = Color(0.5, 0.5, 1.0, 0.3)

# ── 缩圈机制 ──
var shrink_level: int = 0
var dead_zone_cells: Array = []  # 死区格坐标 [Vector2, ...]
var dead_zone_color: Color = Color(1.0, 0.12, 0.12, 0.4)  # 红色死区高亮
func draw_available_positions(camp: int):
	highlight_positions = get_available_positions(camp)
	if camp == MarbleConst.Camp.RED:
		highlight_color = Color(1.0, 0.75, 0.3, 0.30)   # 暖金色
	else:
		highlight_color = Color(0.35, 0.7, 1.0, 0.30)    # 天蓝色
	queue_redraw()

func clear_highlights():
	highlight_positions.clear()
	queue_redraw()

# ── 通用方向高光系统（教程+正式比赛共用） ──
var dir_highlight_cells: Array = []   # 格子高光 [[Vector2, Color], ...]
var dir_highlight_lines: Array = []   # 方向连线 [[from, to, Color], ...]

# 仅显示 AI 实战动作时共享，按触发顺序播放移动和碰撞。
var ai_move_tween: Tween
var _ai_focus: Array[Vector2] = []

func preview_ai_move(origin: Vector2, direction: int, steps: int, source: Vector2 = Vector2.INF):
	clear_dir_highlights()
	_ai_focus.append(origin)
	if source != Vector2.INF:
		_ai_focus.append(source)
	if direction >= 0:
		highlight_path(origin, direction, steps, Color(1.0, 0.66, 0.16, 0.85))

# 在共享动画队列中的正确时刻播放一次方向提示。蓝球随从和绿球推挤共用它，
# 使附加移动不会被误看成普通瞬移或与主动弹珠无关的位移。
func queue_motion_hint(from_hex: Vector2, to_hex: Vector2, color: Color, duration: float = 0.34) -> void:
	var from_world = hex_to_world(int(from_hex.x), int(from_hex.y))
	var to_world = hex_to_world(int(to_hex.x), int(to_hex.y))
	if ai_move_tween and ai_move_tween.is_running():
		ai_move_tween.tween_callback(_play_motion_hint.bind(from_world, to_world, color, duration))
	else:
		_play_motion_hint(from_world, to_world, color, duration)

func _play_motion_hint(from_world: Vector2, to_world: Vector2, color: Color, duration: float) -> void:
	if from_world.distance_to(to_world) < 1.0:
		return
	var hint = Node2D.new()
	hint.name = "AI_MotionHint"
	hint.z_index = 5
	add_child(hint)

	var line = Line2D.new()
	line.points = PackedVector2Array([from_world, to_world])
	line.width = max(5.0, cell_size * 0.14)
	line.default_color = color
	line.antialiased = true
	hint.add_child(line)

	var direction = (to_world - from_world).normalized()
	var back = -direction * cell_size * 0.38
	var head = Line2D.new()
	head.points = PackedVector2Array([
		to_world + back.rotated(0.65),
		to_world,
		to_world + back.rotated(-0.65),
	])
	head.width = line.width
	head.default_color = color
	head.antialiased = true
	hint.add_child(head)

	var fade = create_tween()
	fade.tween_property(hint, "modulate:a", 0.0, duration).set_delay(duration * 0.55)
	fade.tween_callback(hint.queue_free)

# 高亮弹珠周围的可行走方向（常驻功能），显示每个方向的最大移动范围
func highlight_neighbors(hex: Vector2, max_steps: int = 5, col: Color = Color(0.3, 0.7, 1.0, 0.5)):
	dir_highlight_cells.clear()
	dir_highlight_lines.clear()
	var dirs = [Vector2(1,0), Vector2(0,1), Vector2(-1,1), Vector2(-1,0), Vector2(0,-1), Vector2(1,-1)]
	for d in dirs:
		var cur = hex
		for i in range(max_steps):
			cur = cur + d
			if is_out_of_bounds(int(cur.x), int(cur.y)):
				break
			var alpha = col.a * (1.0 - float(i) / float(max_steps + 1))  # 渐变淡出
			dir_highlight_cells.append([cur, Color(col.r, col.g, col.b, alpha)])
			# 连线
			var prev = cur - d
			dir_highlight_lines.append([prev, cur, Color(col.r, col.g, col.b, alpha * 0.5)])
	queue_redraw()

# 高亮指定方向上的路径（力度预览）
func highlight_path(hex: Vector2, direction: int, steps: int, col: Color = Color(0.3, 0.8, 1.0, 0.55)):
	dir_highlight_cells.clear()
	dir_highlight_lines.clear()
	var dirs = [Vector2(1,0), Vector2(0,1), Vector2(-1,1), Vector2(-1,0), Vector2(0,-1), Vector2(1,-1)]
	var d = dirs[direction]
	var cur = hex
	var prev = hex
	for i in range(steps):
		cur = cur + d
		if is_out_of_bounds(int(cur.x), int(cur.y)):
			break
		var alpha = col.a * (1.0 - float(i) / float(steps + 1))  # 渐变淡出
		dir_highlight_cells.append([cur, Color(col.r, col.g, col.b, alpha)])
		# 连线（无箭头，细线）
		dir_highlight_lines.append([prev, cur, Color(col.r, col.g, col.b, alpha * 0.6)])
		if not _ai_focus.is_empty() and marbles.has(cur):
			break
		prev = cur
	queue_redraw()

# 高亮特定格子（教程用：标敌人、标目标位置等）
func highlight_cells(cells: Array, col: Color = Color(1.0, 0.45, 0.3, 0.55)):
	dir_highlight_cells.clear()
	dir_highlight_lines.clear()
	for c in cells:
		dir_highlight_cells.append([c, col])
	queue_redraw()

func clear_dir_highlights():
	_ai_focus.clear()
	dir_highlight_cells.clear()
	dir_highlight_lines.clear()
	queue_redraw()

# ── 缩圈方法 ──
# 获取当前有效棋盘半径
func get_effective_radius() -> int:
	return grid_radius - shrink_level

# 检查坐标是否在死区（因缩圈而失效，非原始界外）
func is_in_dead_zone(q: int, r: int) -> bool:
	var d = max(abs(q), abs(r), abs(-q - r))
	return d > grid_radius - shrink_level and d <= grid_radius

# 执行一次缩圈：shrink_level += 1，返回本次新增的死区格坐标列表
func apply_shrink() -> Array:
	var new_dead: Array = []
	var new_dead_d = grid_radius - shrink_level  # 本次缩圈要杀死的环的 D 值
	for q in range(-grid_radius, grid_radius + 1):
		for r in range(-grid_radius, grid_radius + 1):
			var s = -q - r
			if abs(s) > grid_radius:
				continue
			var d = max(abs(q), abs(r), abs(s))
			if d == new_dead_d:
				var coord = Vector2(q, r)
				new_dead.append(coord)
				dead_zone_cells.append(coord)
	shrink_level += 1
	queue_redraw()
	return new_dead

# 清除所有死区（重置缩圈）
func clear_dead_zones() -> void:
	shrink_level = 0
	dead_zone_cells.clear()
	queue_redraw()
# 绘制单个六边形高光（填充 + 可选描边）
func _draw_hex_highlight(world_pos: Vector2, fill_color: Color, border_color: Color = Color(1, 1, 1, 0)):
	var points = PackedVector2Array()
	for i in range(6):
		var angle = deg_to_rad(30 + i * 60)
		var x = world_pos.x + cell_size * cos(angle)
		var y = world_pos.y + cell_size * sin(angle)
		points.append(Vector2(x, y))
	# 填充六边形
	var colors = PackedColorArray()
	colors.resize(6)
	colors.fill(fill_color)
	draw_polygon(points, colors)
	# 描边（仅当 border_color 有 alpha 时绘制）
	if border_color.a > 0:
		var outline = points.duplicate()
		outline.append(points[0])
		draw_polyline(outline, border_color, 1.5)

func _draw():
	# ── 缩圈死区高亮（红色，最底层）──
	if dead_zone_cells.size() > 0:
		for cell in dead_zone_cells:
			var wp = hex_to_world(int(cell.x), int(cell.y))
			_draw_hex_highlight(wp, dead_zone_color, Color(1.0, 0.25, 0.25, 0.7))
	if highlight_positions.size() > 0:
		for pos in highlight_positions:
			var world_pos = hex_to_world(int(pos.x), int(pos.y))
			_draw_hex_highlight(world_pos, highlight_color)
	# 方向高光格子：绘制带描边的六边形
	for h in dir_highlight_cells:
		var wp = hex_to_world(int(h[0].x), int(h[0].y))
		var fill = h[1]
		# 描边比填充更亮更不透明，使六边形清晰可见
		var border = Color(
			min(fill.r * 1.3, 1.0),
			min(fill.g * 1.3, 1.0),
			min(fill.b * 1.3, 1.0),
			min(fill.a * 1.8, 0.9)
		)
		_draw_hex_highlight(wp, fill, border)
	# 方向连线（细线）
	for ln in dir_highlight_lines:
		var fw = hex_to_world(int(ln[0].x), int(ln[0].y))
		var tw = hex_to_world(int(ln[1].x), int(ln[1].y))
		draw_line(fw, tw, ln[2], 2.5)
		if not _ai_focus.is_empty():
			var tip := fw.lerp(tw, 0.62)
			var back := (fw - tw).normalized() * cell_size * 0.36
			draw_polyline(PackedVector2Array([tip + back.rotated(0.65), tip, tip + back.rotated(-0.65)]), Color.WHITE, 4.0, true)
	# 黑球强制移动时同时指出出手者和被推的目标。
	for cell in _ai_focus:
		var center := hex_to_world(int(cell.x), int(cell.y))
		if cell != _ai_focus.front():
			var target := hex_to_world(int(_ai_focus[0].x), int(_ai_focus[0].y))
			draw_dashed_line(center, target, Color.GOLD, 3.0, 9.0)
		draw_arc(center, cell_size * 0.73, 0, TAU, 40, Color.GOLD, 5.0, true)
