# HeuristicAI.gd
# 启发式 AI 策略：通过评估函数对每个可能的操作评分，选择最优操作
# 支持各颜色弹珠的特性决策：
# - 白/蓝/绿/黄：方向 + 力度（标准流程）
# - 红球：先选力度，再逐格选方向
# - 黑球：先选敌方目标，再选大致方向（不能主动移动）
extends AIStrategy

# 评估函数权重
const WEIGHT_MARBLE_COUNT: float = 100.0
const WEIGHT_POSITION: float = 10.0
const WEIGHT_COLOR_VALUE: float = 20.0
const WEIGHT_THREAT: float = 30.0
const WEIGHT_OFFENSE: float = 25.0
const WEIGHT_CENTER: float = 5.0
const WEIGHT_EDGE_DANGER: float = 8.0
const WEIGHT_BOOST: float = 6.0
const WEIGHT_WHITE_POTENTIAL: float = 4.0

# 各颜色价值（白球最高因变色潜力，黑球最低因不能移动）
const COLOR_VALUES = {
	MarbleConst.MarbleColor.WHITE: 5,
	MarbleConst.MarbleColor.BLUE: 4,
	MarbleConst.MarbleColor.GREEN: 3,
	MarbleConst.MarbleColor.RED: 3,
	MarbleConst.MarbleColor.YELLOW: 2,
	MarbleConst.MarbleColor.BLACK: 1,
}

# 选珠阶段颜色优先级
const SETUP_COLOR_PRIORITY = [
	MarbleConst.MarbleColor.WHITE,
	MarbleConst.MarbleColor.BLUE,
	MarbleConst.MarbleColor.GREEN,
	MarbleConst.MarbleColor.RED,
	MarbleConst.MarbleColor.YELLOW,
	MarbleConst.MarbleColor.BLACK,
]

var _used_colors_red: Array = []
var _used_colors_blue: Array = []

func _init():
	randomize()

# ── 主决策入口 ──
func decide(gm: GameManager) -> Dictionary:
	if gm.setup_phase_active:
		return _decide_setup(gm)
	
	match gm.current_state:
		GameManager.TurnState.IDLE:
			return _decide_select_marble_heuristic(gm)
		GameManager.TurnState.MARBLE_SELECTED:
			if gm.selected_marble and gm.selected_marble.color == MarbleConst.MarbleColor.RED:
				return _decide_red_power_heuristic(gm)
			else:
				return _decide_direction_heuristic(gm)
		GameManager.TurnState.DIRECTION_SELECTED:
			return _decide_power_heuristic(gm)
		GameManager.TurnState.RED_DIRECTION_PICKING:
			return _decide_red_direction_heuristic(gm)
		GameManager.TurnState.BLACK_MARBLE_SELECTED:
			return _decide_black_target_heuristic(gm)
		GameManager.TurnState.BLACK_TARGET_PICKING:
			return _decide_black_approx_direction_heuristic(gm)
		GameManager.TurnState.YELLOW_GAIN_PICKING:
			return _decide_yellow_gain_heuristic(gm)
	return {}

# ── 棋盘评估 ──
func evaluate(gm: GameManager, for_camp: int) -> float:
	var score = 0.0
	var enemy_camp = opponent(for_camp)

	# 1. 弹珠数量优势（权重最高）
	var my_count = get_alive_marbles(gm, for_camp).size()
	var enemy_count = get_alive_marbles(gm, enemy_camp).size()
	score += (my_count - enemy_count) * WEIGHT_MARBLE_COUNT

	# 2. 位置控制 + 颜色价值 + 边缘危险 + 增益状态
	for marble in gm.all_marbles:
		if not is_instance_valid(marble) or not marble.is_alive:
			continue
		var is_mine = (marble.camp == for_camp)
		var pos_score = _evaluate_position(gm, marble)
		var color_val = COLOR_VALUES.get(marble.color, 1)

		# 黄球增益状态：被增益过的弹珠（蓝色随从安全 / 绿色范围+1 / 红色步数+1 / 黑色增强）更强
		var boost = int(marble.get("boost_count")) if "boost_count" in marble else 0

		# 边缘危险：越靠近棋盘外环越容易被推出界
		var dist = max(abs(marble.hex_coord.x), abs(marble.hex_coord.y), abs(-marble.hex_coord.x - marble.hex_coord.y))
		var edge_danger = 0.0
		if dist >= MarbleConst.GRID_RADIUS - 1:
			edge_danger = 1.0
		elif dist >= MarbleConst.GRID_RADIUS - 2:
			edge_danger = 0.5

		if is_mine:
			score += pos_score * WEIGHT_POSITION
			score += color_val * WEIGHT_COLOR_VALUE
			score += boost * WEIGHT_BOOST
			score -= edge_danger * WEIGHT_EDGE_DANGER
			# 未变色的白球仍有变色潜力，价值最高（最宝贵棋子）
			if marble.color == MarbleConst.MarbleColor.WHITE and marble.get("has_changed") != true:
				score += WEIGHT_WHITE_POTENTIAL
		else:
			score -= pos_score * WEIGHT_POSITION
			score -= color_val * WEIGHT_COLOR_VALUE
			score -= boost * WEIGHT_BOOST
			score += edge_danger * WEIGHT_EDGE_DANGER
			if marble.color == MarbleConst.MarbleColor.WHITE and marble.get("has_changed") != true:
				score -= WEIGHT_WHITE_POTENTIAL

	# 3. 威胁评估（敌方可能吃掉己方弹珠）
	score -= _evaluate_threats(gm, for_camp) * WEIGHT_THREAT

	# 4. 己方进攻能力（己方可能吃掉敌方弹珠）
	score += _evaluate_offense(gm, for_camp) * WEIGHT_OFFENSE

	return score

# 评估单颗弹珠的位置得分（中心区域更高）
func _evaluate_position(gm: GameManager, marble: Marble2D) -> float:
	var q = marble.hex_coord.x
	var r = marble.hex_coord.y
	# 到棋盘中心的距离（轴向距离）
	var dist = max(abs(q), abs(r), abs(-q - r))
	# 中心区域（dist小）得分高
	var center_score = float(MarbleConst.GRID_RADIUS - dist) / MarbleConst.GRID_RADIUS
	return max(0.0, center_score)

# 威胁评估：敌方可能吃掉己方弹珠的情况
func _evaluate_threats(gm: GameManager, for_camp: int) -> float:
	var enemy_camp = opponent(for_camp)
	var total_threat = 0.0
	
	for my_marble in get_alive_marbles(gm, for_camp):
		if not is_instance_valid(my_marble):
			continue
		var my_pos = my_marble.hex_coord
		
		# 检查是否有敌方弹珠在附近（距离 ≤ 2）
		for enemy in get_alive_marbles(gm, enemy_camp):
			if not is_instance_valid(enemy):
				continue
			var enemy_pos = enemy.hex_coord
			var dist = _hex_distance(my_pos, enemy_pos)
			
			if dist <= 2:
				# 检查敌方攻击方向是否有障碍
				var dir_to_me = _direction_towards(enemy_pos, my_pos)
				var can_attack = _can_reach_in_straight_line(gm, enemy_pos, my_pos, dir_to_me)
				
				if can_attack:
					# 距离越近威胁越大
					total_threat += 1.0 / max(1.0, float(dist))
	
	return total_threat

# 进攻评估：己方可能吃掉敌方弹珠
func _evaluate_offense(gm: GameManager, for_camp: int) -> float:
	var enemy_camp = opponent(for_camp)
	var total_offense = 0.0
	
	for my_marble in get_alive_marbles(gm, for_camp):
		if not is_instance_valid(my_marble):
			continue
		var my_pos = my_marble.hex_coord
		
		for enemy in get_alive_marbles(gm, enemy_camp):
			if not is_instance_valid(enemy):
				continue
			var enemy_pos = enemy.hex_coord
			var dist = _hex_distance(my_pos, enemy_pos)
			
			if dist <= 3:
				# 检查己方弹珠到敌方弹珠的直线上是否有障碍
				var dir_to_enemy = _direction_towards(my_pos, enemy_pos)
				var can_reach = _can_reach_in_straight_line(gm, my_pos, enemy_pos, dir_to_enemy)
				
				if can_reach:
					# 距离越近得分越高
					total_offense += 1.0 / max(1.0, float(dist))
	
	return total_offense

# ── 黄球增益：优先给红球（步数）> 绿球（推距）> 黑球（强化）> 蓝球（随从安全）──
func _decide_yellow_gain_heuristic(gm: GameManager) -> Dictionary:
	var camp: int = int(gm._yellow_gain_camp) if "_yellow_gain_camp" in gm else int(gm.current_team)
	var priority := [MarbleConst.MarbleColor.RED, MarbleConst.MarbleColor.GREEN, MarbleConst.MarbleColor.BLACK, MarbleConst.MarbleColor.BLUE]
	for color in priority:
		for m in gm.all_marbles:
			if is_instance_valid(m) and m.is_alive and int(m.camp) == camp and int(m.color) == color:
				return {"action": "yellow_gain", "marble": m}
	return {}

# ── 辅助工具方法 ──

# 计算两个六边形坐标的轴向距离
func _hex_distance(a: Vector2, b: Vector2) -> int:
	var dq = abs(a.x - b.x)
	var dr = abs(a.y - b.y)
	var ds = abs((-a.x - a.y) - (-b.x - b.y))
	return max(dq, dr, ds)

# 计算从 from 指向 to 的最佳六边形方向（0-5）
func _direction_towards(from: Vector2, to: Vector2) -> int:
	var diff = to - from
	var dirs = [
		Vector2(1, 0),   # 0: RIGHT
		Vector2(0, 1),   # 1: RIGHT_UP
		Vector2(-1, 1),  # 2: LEFT_UP
		Vector2(-1, 0),  # 3: LEFT
		Vector2(0, -1),  # 4: LEFT_DOWN
		Vector2(1, -1)   # 5: RIGHT_DOWN
	]
	
	# 使用六边形距离公式，找到使目标"在方向上的投影"最大的方向
	# 对于轴向坐标，轴向距离公式 d = max(|dx|, |dy|, |dx+dy|)
	var best_dir = 0
	var best_score = -999.0
	for i in range(6):
		var d = dirs[i]
		var dot = d.x * diff.x + d.y * diff.y
		# 辅助指标：方向向量各分量与 diff 各分量的"匹配度"
		var match_q = sign(d.x) == sign(diff.x) or d.x == 0 or diff.x == 0
		var match_r = sign(d.y) == sign(diff.y) or d.y == 0 or diff.y == 0
		# 综合评分：点积为主，匹配度为辅
		var score = dot * 10.0
		if match_q:
			score += 2.0
		if match_r:
			score += 2.0
		# 对纯轴向（只有一个分量非零）加分
		if (d.x == 0 or d.y == 0) and dot > 0:
			score += 1.0
		if score > best_score:
			best_score = score
			best_dir = i
	return best_dir

# 检查在直线方向上是否可以从 from 到达 to（中间无障碍）
func _can_reach_in_straight_line(gm: GameManager, from: Vector2, to: Vector2, direction: int) -> bool:
	var current = from
	var steps = 0
	var max_steps = 10  # 防止无限循环
	
	var dirs = [
		Vector2(1, 0),
		Vector2(0, 1),
		Vector2(-1, 1),
		Vector2(-1, 0),
		Vector2(0, -1),
		Vector2(1, -1)
	]
	
	while current != to and steps < max_steps:
		var next = current + dirs[direction]
		# 如果到了目标位置，无论是否有弹珠（碰撞处理）都算可到达
		if next == to:
			return true
		# 检查是否有障碍物
		if gm.hex_grid.get_marble_at(int(next.x), int(next.y)) != null:
			return false
		current = next
		steps += 1
	return current == to

# 模拟在六边形网格上沿直线移动
func _simulate_line_movement(start: Vector2, direction: int, steps: int) -> Vector2:
	var dirs = [
		Vector2(1, 0),
		Vector2(0, 1),
		Vector2(-1, 1),
		Vector2(-1, 0),
		Vector2(0, -1),
		Vector2(1, -1)
	]
	return start + dirs[direction] * steps

# 获取颜色名称（用于调试）
func _color_name(color: int) -> String:
	match color:
		MarbleConst.MarbleColor.WHITE: return "白"
		MarbleConst.MarbleColor.BLUE: return "蓝"
		MarbleConst.MarbleColor.GREEN: return "绿"
		MarbleConst.MarbleColor.RED: return "红"
		MarbleConst.MarbleColor.BLACK: return "黑"
		MarbleConst.MarbleColor.YELLOW: return "黄"
	return "未知"

# 计算邻接坐标
func _get_neighbor_hex(hex: Vector2, dir: int) -> Vector2:
	var dirs = [
		Vector2(1, 0),
		Vector2(0, 1),
		Vector2(-1, 1),
		Vector2(-1, 0),
		Vector2(0, -1),
		Vector2(1, -1)
	]
	return hex + dirs[dir]

# ── 选珠阶段 ──
func _decide_setup(gm: GameManager) -> Dictionary:
	match gm.setup_state:
		GameManager.SetupState.COLOR_SELECT:
			return _decide_setup_color_heuristic(gm)
		GameManager.SetupState.PLACEMENT:
			return _decide_setup_placement_heuristic(gm)
	return {}

func _decide_setup_color_heuristic(gm: GameManager) -> Dictionary:
	var camp = gm.setup_current_team
	var used = _used_colors_red if camp == MarbleConst.Camp.RED else _used_colors_blue
	
	# 按优先级选择未选过的颜色
	for color in SETUP_COLOR_PRIORITY:
		if color not in used:
			used.append(color)
			return {"action": "setup_color", "color": color}
	
	# 如果所有颜色都已选（不应该发生），随机选
	var fallback = randi() % MarbleConst.MarbleColor.size()
	used.append(fallback)
	return {"action": "setup_color", "color": fallback}

func _decide_setup_placement_heuristic(gm: GameManager) -> Dictionary:
	var positions = gm.hex_grid.get_available_positions(gm.setup_current_team)
	var available = []
	
	for pos in positions:
		var q = int(pos.x)
		var r = int(pos.y)
		if gm.hex_grid.get_marble_at(q, r) == null:
			available.append(pos)
	
	if available.size() == 0:
		push_error("HeuristicAI: 没有可放置的位置")
		return {}
	
	# 评分策略：
	# 1. 中心区域优先（但不过于集中）
	# 2. 与已有弹珠保持适当距离（分散布局防碰撞）
	var existing_positions = []
	for marble in gm.all_marbles:
		if is_instance_valid(marble) and marble.camp == gm.setup_current_team:
			existing_positions.append(marble.hex_coord)
	
	var best_pos = available[0]
	var best_score = -9999.0
	
	for pos in available:
		var q = int(pos.x)
		var r = int(pos.y)
		var dist_to_center = max(abs(q), abs(r), abs(-q - r))
		
		# 1. 中心偏好：靠近中心得分高
		var center_score = float(MarbleConst.GRID_RADIUS - dist_to_center) / MarbleConst.GRID_RADIUS
		
		# 2. 分散布局：与已有弹珠保持距离
		var min_dist_to_existing = 999.0
		for ep in existing_positions:
			var d = _hex_distance(Vector2(q, r), ep)
			if d < min_dist_to_existing:
				min_dist_to_existing = d
		
		var spread_score = 0.0
		if existing_positions.size() > 0:
			spread_score = min_dist_to_existing / 3.0  # 期望距离3左右
			spread_score = clamp(spread_score, 0.0, 1.0)
		else:
			spread_score = 1.0  # 第一个弹珠任意位置
		
		# 3. 靠近自己半区边界（便于向敌方推进）
		var zone_edge_bonus = 0.0
		if gm.setup_current_team == MarbleConst.Camp.RED:
			# 红方在左侧，右侧边界更好（靠近战场）
			if q >= -3:
				zone_edge_bonus = 0.3
		else:
			# 蓝方在右侧，左侧边界更好
			if q <= 3:
				zone_edge_bonus = 0.3
		
		var score = center_score * 0.4 + spread_score * 0.4 + zone_edge_bonus * 0.2
		
		if score > best_score:
			best_score = score
			best_pos = pos
	
	return {"action": "setup_place", "q": int(best_pos.x), "r": int(best_pos.y)}

# ── 选弹珠阶段 ──
func _decide_select_marble_heuristic(gm: GameManager) -> Dictionary:
	var my_marbles = get_alive_marbles(gm, gm.current_team)
	if my_marbles.size() == 0:
		push_error("HeuristicAI: 没有可选的己方弹珠")
		return {}
	
	# 除非所有弹珠都是黑色的（不会发生），否则不选黑球
	var non_black = []
	for m in my_marbles:
		if is_instance_valid(m) and m.color != MarbleConst.MarbleColor.BLACK:
			non_black.append(m)
	
	var candidates = non_black if non_black.size() > 0 else my_marbles
	
	# 评分选择：选能造成最大伤害或最有战略价值的弹珠
	var best_marble = candidates[0]
	var best_score = -9999.0
	
	var enemy_camp = opponent(gm.current_team)
	
	for marble in candidates:
		if not is_instance_valid(marble):
			continue
		var pos = marble.hex_coord
		var score = 0.0
		
		# 1. 靠近敌方弹珠的优先（进攻价值）
		for enemy in get_alive_marbles(gm, enemy_camp):
			if not is_instance_valid(enemy):
				continue
			var enemy_pos = enemy.hex_coord
			var dist = _hex_distance(pos, enemy_pos)
			if dist <= 3:
				score += 1.0 / max(1.0, float(dist))
		
		# 2. 颜色价值加权（白球价值最高，优先出动价值高的棋子）
		score += COLOR_VALUES.get(marble.color, 1) * 0.5

		# 2.1 未变色的白球仍有变色潜力，额外加分
		if marble.color == MarbleConst.MarbleColor.WHITE and marble.get("has_changed") != true:
			score += 1.0

		# 2.2 已被黄球增益的弹珠更强（随从安全/范围+1/步数+1/增强），优先出动
		score += int(marble.get("boost_count")) * 0.5 if "boost_count" in marble else 0.0

		# 3. 靠近边界（可能把对方推出界）加分
		var dist_to_center = max(abs(pos.x), abs(pos.y), abs(-pos.x - pos.y))
		var edge_dist = MarbleConst.GRID_RADIUS - dist_to_center
		if edge_dist <= 2:
			score += 2.0
		
		if score > best_score:
			best_score = score
			best_marble = marble
	
	return {"action": "select_marble", "marble": best_marble}

# ── 方向选择（非红球）──
func _decide_direction_heuristic(gm: GameManager) -> Dictionary:
	if not is_instance_valid(gm.selected_marble) or not gm.selected_marble.is_alive:
		return {"action": "select_direction", "direction": randi() % 6}
	
	var marble = gm.selected_marble
	var marble_pos = marble.hex_coord
	var enemy_camp = opponent(gm.current_team)
	
	# 根据颜色选择最佳方向
	var marble_color = marble.color
	
	match marble_color:
		MarbleConst.MarbleColor.WHITE:
			return _decide_white_direction(gm, marble, marble_pos, enemy_camp)
		MarbleConst.MarbleColor.BLUE:
			return _decide_blue_direction(gm, marble, marble_pos, enemy_camp)
		MarbleConst.MarbleColor.GREEN:
			return _decide_green_direction(gm, marble, marble_pos, enemy_camp)
		MarbleConst.MarbleColor.YELLOW:
			return _decide_yellow_direction(gm, marble, marble_pos, enemy_camp)
		_:
			# 默认：评估每个方向
			return _evaluate_directions(gm, marble, marble_pos, enemy_camp)

# 评估所有6个方向，选择最佳
func _evaluate_directions(gm: GameManager, marble: Marble2D, pos: Vector2, enemy_camp: int, power: int = 3) -> Dictionary:
	var best_dir = 0
	var best_score = -9999.0
	
	# 如果当前弹珠是蓝色，还需要考虑随从生成位
	var is_blue = (marble.color == MarbleConst.MarbleColor.BLUE)
	
	for dir in range(6):
		var score = _evaluate_single_direction(gm, marble, pos, dir, enemy_camp, power, is_blue)
		if score > best_score:
			best_score = score
			best_dir = dir
	
	return {"action": "select_direction", "direction": best_dir}

# 评估单个方向
func _evaluate_single_direction(gm: GameManager, marble: Marble2D, pos: Vector2, dir: int, enemy_camp: int, power: int, is_blue: bool) -> float:
	var score = 0.0
	var target_pos = _simulate_line_movement(pos, dir, power)
	
	# 1. 如果方向指向棋盘外（自杀），负分
	if gm.hex_grid.is_out_of_bounds(int(target_pos.x), int(target_pos.y)):
		score -= 100.0
	
	# 2. 沿途经过敌方弹珠加分（碰撞可能吃掉对方）
	var current = pos
	for step in range(1, power + 1):
		current = _get_neighbor_hex(current, dir)
		if gm.hex_grid.is_out_of_bounds(int(current.x), int(current.y)):
			break
		var other = gm.hex_grid.get_marble_at(int(current.x), int(current.y))
		if other != null and other.is_alive:
			if other.camp == enemy_camp:
				score += 15.0  # 能撞到敌方弹珠
			else:
				score -= 5.0  # 撞到友方弹珠
	
	# 3. 指向敌方区域加分
	var dist_to_enemy = 999
	for enemy in get_alive_marbles(gm, enemy_camp):
		if not is_instance_valid(enemy):
			continue
		var d = _hex_distance(target_pos, enemy.hex_coord)
		if d < dist_to_enemy:
			dist_to_enemy = d
	score += 10.0 / max(1.0, float(dist_to_enemy))
	
	# 4. 指向棋盘中心方向加分（控制力）
	var target_dist_to_center = max(abs(target_pos.x), abs(target_pos.y), abs(-target_pos.x - target_pos.y))
	if target_dist_to_center <= MarbleConst.GRID_RADIUS:
		score += (MarbleConst.GRID_RADIUS - target_dist_to_center) * 0.5
	
	# 5. 蓝色：检查随从生成位是否可用，并评估随从出界风险
	if is_blue:
		var follower_safe = marble.get("follower_safe") == true if "follower_safe" in marble else false
		var left_dir = (dir + 1) % 6
		var right_dir = (dir + 5) % 6
		for spawn_dir in [left_dir, right_dir]:
			var spawn_pos = _get_neighbor_hex(pos, spawn_dir)
			if gm.hex_grid.is_out_of_bounds(int(spawn_pos.x), int(spawn_pos.y)):
				continue  # 生成位本身出界，无法生成随从（无额外收益/风险）
			var existing = gm.hex_grid.get_marble_at(int(spawn_pos.x), int(spawn_pos.y))
			if existing == null or not existing.is_alive:
				score += 3.0  # 有随从生成位加分
			else:
				score -= 2.0  # 生成位被占减分

			# 随从会沿移动方向同步走 power 步；若随从出界且无 follower_safe 增益，蓝球会一起死亡
			var follower_end = _simulate_line_movement(spawn_pos, dir, power)
			if gm.hex_grid.is_out_of_bounds(int(follower_end.x), int(follower_end.y)):
				if follower_safe:
					score -= 3.0  # 随从会死，但蓝球存活
				else:
					score -= 40.0  # 随从出界会连累蓝球死亡，必须规避
			else:
				# 侧翼越靠内越安全，奖励"生成位安全朝内"的方向
				var spawn_dist = max(abs(spawn_pos.x), abs(spawn_pos.y), abs(-spawn_pos.x - spawn_pos.y))
				score += max(0.0, float(MarbleConst.GRID_RADIUS - spawn_dist)) * 0.5
	
	return score

# ── 白球策略 ──
func _decide_white_direction(gm: GameManager, marble: Marble2D, pos: Vector2, enemy_camp: int) -> Dictionary:
	# 白球：往有敌方弹珠的方向走，利用碰撞将对方推出界
	# 白球被友方碰撞时步数+1，所以也可以往友方密集区走
	# 白球是己方最宝贵的棋子（可变色潜力），优先保证自身安全：
	# 避免停在棋盘外环（下回合容易被推出界），偏好安全的内侧位置
	var best_dir = 0
	var best_score = -9999.0
	var power = 3

	for dir in range(6):
		var score = _evaluate_single_direction(gm, marble, pos, dir, enemy_camp, power, false)

		var target_pos = _simulate_line_movement(pos, dir, power)
		if not gm.hex_grid.is_out_of_bounds(int(target_pos.x), int(target_pos.y)):
			var target_dist = max(abs(target_pos.x), abs(target_pos.y), abs(-target_pos.x - target_pos.y))
			var edge_margin = MarbleConst.GRID_RADIUS - target_dist
			if edge_margin <= 1:
				score -= 15.0  # 停在最外环，危险
			elif edge_margin <= 2:
				score -= 5.0

		if score > best_score:
			best_score = score
			best_dir = dir

	return {"action": "select_direction", "direction": best_dir}

# ── 蓝球策略 ──
func _decide_blue_direction(gm: GameManager, marble: Marble2D, pos: Vector2, enemy_camp: int) -> Dictionary:
	# 蓝球：选择随从生成位置最优的方向
	# 随从在两侧生成，随从会沿移动方向同步前进；
	# 随从出界且无 follower_safe 增益时会连累蓝球一起死亡（见 _evaluate_single_direction 蓝色分支）
	# 这里额外考虑随从能否堵住敌方路线
	var best_dir = 0
	var best_score = -9999.0
	var power = 3
	
	for dir in range(6):
		var score = _evaluate_single_direction(gm, marble, pos, dir, enemy_camp, power, true)
		
		# 额外：随从是否能堵住敌方路线
		var left_dir = (dir + 1) % 6
		var right_dir = (dir + 5) % 6
		for spawn_dir in [left_dir, right_dir]:
			var spawn_pos = _get_neighbor_hex(pos, spawn_dir)
			if not gm.hex_grid.is_out_of_bounds(int(spawn_pos.x), int(spawn_pos.y)):
				# 如果随从生成位靠近敌方弹珠，加分
				for enemy in get_alive_marbles(gm, enemy_camp):
					if not is_instance_valid(enemy):
						continue
					var d = _hex_distance(spawn_pos, enemy.hex_coord)
					if d <= 2:
						score += 2.0  # 随从可以阻塞敌方路线
		
		if score > best_score:
			best_score = score
			best_dir = dir
	
	return {"action": "select_direction", "direction": best_dir}

# ── 绿球策略 ──
func _decide_green_direction(gm: GameManager, marble: Marble2D, pos: Vector2, enemy_camp: int) -> Dictionary:
	# 绿球：往敌方密集区走，利用推挤一次推动多个敌方弹珠
	# 推挤范围受 push_range 影响（初始1，可被黄球增益提升）；范围越大越危险
	# 停止后会对相邻6格的弹珠同时推挤 push_range 格，优先瞄准边界附近的敌方弹珠
	var push_range = int(marble.get("push_range")) if "push_range" in marble else 1
	var best_dir = 0
	var best_score = -9999.0
	var power = 3

	for dir in range(6):
		var score = _evaluate_single_direction(gm, marble, pos, dir, enemy_camp, power, false)

		# 绿球特有1：沿移动路径上的碰撞推挤（被撞弹珠沿移动方向被推离）
		var current = pos
		for step in range(power):
			current = _get_neighbor_hex(current, dir)
			if gm.hex_grid.is_out_of_bounds(int(current.x), int(current.y)):
				break
			var other = gm.hex_grid.get_marble_at(int(current.x), int(current.y))
			if other != null and other.is_alive and other.camp == enemy_camp:
				# 敌方弹珠后面有边界？容易被推出界
				var behind = _get_neighbor_hex(current, dir)
				if gm.hex_grid.is_out_of_bounds(int(behind.x), int(behind.y)):
					score += 20.0  # 一击必杀！
				else:
					score += 10.0  # 可以推挤

		# 绿球特有2：移动停止后，对相邻6格弹珠的同时推挤
		var final_pos = _simulate_line_movement(pos, dir, power)
		if not gm.hex_grid.is_out_of_bounds(int(final_pos.x), int(final_pos.y)):
			var pushed_enemy_count = 0
			for ndir in range(6):
				var nb = _get_neighbor_hex(final_pos, ndir)
				if gm.hex_grid.is_out_of_bounds(int(nb.x), int(nb.y)):
					continue
				var nb_marble = gm.hex_grid.get_marble_at(int(nb.x), int(nb.y))
				if nb_marble == null or not nb_marble.is_alive:
					continue
				if nb_marble.camp == enemy_camp:
					pushed_enemy_count += 1
					# 沿远离绿球的方向 ndir 推 push_range 步，检查是否会被推出界
					var pushed_end = _simulate_line_movement(nb, ndir, push_range)
					if gm.hex_grid.is_out_of_bounds(int(pushed_end.x), int(pushed_end.y)):
						score += 25.0  # 把敌人推出界
					else:
						score += 8.0 + float(push_range)  # 推挤伤害，范围越大越强
				# 友方也会被推，轻微负面（打乱己方阵型）
				else:
					score -= 2.0

			# 同时推挤多个敌人，额外加分（连锁收益）
			if pushed_enemy_count >= 2:
				score += 6.0

		if score > best_score:
			best_score = score
			best_dir = dir

	return {"action": "select_direction", "direction": best_dir}

# ── 黄球策略 ──
func _decide_yellow_direction(gm: GameManager, marble: Marble2D, pos: Vector2, enemy_camp: int) -> Dictionary:
	# 黄球：实际步数 = 力度 ± 1（限制在 1~5）
	# 方向阶段力度未定，用期望值（力度3 → 实际2/3/4）做决策
	# 关键风险：+1 波动可能把黄球送出界导致死亡，需重点规避
	var best_dir = 0
	var best_score = -9999.0
	var base_power = 3
	var actual_steps_options = [base_power - 1, base_power, base_power + 1]

	for dir in range(6):
		var score = 0.0

		# 评估3种可能的实际步数（均匀分布期望值）
		for actual_steps in actual_steps_options:
			if actual_steps < 1 or actual_steps > 5:
				continue
			var prob = 1.0 / 3.0  # 均匀分布
			var target_pos = _simulate_line_movement(pos, dir, actual_steps)

			if gm.hex_grid.is_out_of_bounds(int(target_pos.x), int(target_pos.y)):
				# 可能出界自杀；+1 波动（超出期望步数）出界额外加重惩罚
				var penalty = 50.0
				if actual_steps > base_power:
					penalty = 80.0
				score -= penalty * prob
				continue

			# 沿途碰撞加分
			var current = pos
			for step in range(1, actual_steps + 1):
				current = _get_neighbor_hex(current, dir)
				if gm.hex_grid.is_out_of_bounds(int(current.x), int(current.y)):
					score -= 50.0 * prob
					break
				var other = gm.hex_grid.get_marble_at(int(current.x), int(current.y))
				if other != null and other.is_alive and other.camp == enemy_camp:
					score += 15.0 * prob

			# 指向敌方区域
			var min_dist = 999
			for enemy in get_alive_marbles(gm, enemy_camp):
				if not is_instance_valid(enemy):
					continue
				var d = _hex_distance(target_pos, enemy.hex_coord)
				if d < min_dist:
					min_dist = d
			score += (10.0 / max(1.0, float(min_dist))) * prob

		if score > best_score:
			best_score = score
			best_dir = dir

	return {"action": "select_direction", "direction": best_dir}

# ── 力度选择 ──
func _decide_power_heuristic(gm: GameManager) -> Dictionary:
	if not is_instance_valid(gm.selected_marble) or not gm.selected_marble.is_alive:
		return {"action": "select_power", "power": 3}
	
	var marble = gm.selected_marble
	var pos = marble.hex_coord
	var dir = gm.selected_direction
	var enemy_camp = opponent(gm.current_team)
	
	var best_power = 3
	var best_score = -9999.0
	
	for power in range(1, 6):
		var score = 0.0
		
		# 检查是否会把自己送出界
		var target_pos = _simulate_line_movement(pos, dir, power)
		if gm.hex_grid.is_out_of_bounds(int(target_pos.x), int(target_pos.y)):
			# 威力过大会出界
			score -= 80.0 + (power * 5)  # 越大的力量出界代价越高
		else:
			# 步数适中加分
			score += power * 2.0
		
		# 沿途碰撞敌方弹珠加分
		var current = pos
		var hit_enemy = false
		for step in range(1, power + 1):
			current = _get_neighbor_hex(current, dir)
			if gm.hex_grid.is_out_of_bounds(int(current.x), int(current.y)):
				break
			var other = gm.hex_grid.get_marble_at(int(current.x), int(current.y))
			if other != null and other.is_alive:
				if other.camp == enemy_camp:
					score += 20.0
					hit_enemy = true
				else:
					score -= 5.0
		
		# 黄球：实际步数可能 ±1 波动，重点检查 +1 波动是否会把黄球送出界
		if marble.color == MarbleConst.MarbleColor.YELLOW:
			if power == 3:
				score += 3.0  # 推荐3步（期望值稳定）
			var overshoot_pos = _simulate_line_movement(pos, dir, power + 1)
			if gm.hex_grid.is_out_of_bounds(int(overshoot_pos.x), int(overshoot_pos.y)):
				score -= 60.0  # +1 波动可能致死，规避该力度
		
		if score > best_score:
			best_score = score
			best_power = power
	
	return {"action": "select_power", "power": best_power}

# ── 红球专属：力度选择 ──
func _decide_red_power_heuristic(gm: GameManager) -> Dictionary:
	if not is_instance_valid(gm.selected_marble) or not gm.selected_marble.is_alive:
		return {"action": "red_power", "power": 3}

	var marble = gm.selected_marble
	var pos = marble.hex_coord
	var enemy_camp = opponent(gm.current_team)

	# 红球：尊重实际 max_steps（默认5，可被黄球增益提升），暴力枚举步数1~max_steps
	var max_steps = int(marble.get("max_steps")) if "max_steps" in marble else 5
	var best_power = min(3, max_steps)
	var best_score = -9999.0

	for power in range(1, max_steps + 1):
		var sim_score = _simulate_red_path(gm, marble, pos, power, enemy_camp)
		if sim_score > best_score:
			best_score = sim_score
			best_power = power

	return {"action": "red_power", "power": best_power}

# 模拟红球路径：用贪心策略逐格选方向
func _simulate_red_path(gm: GameManager, marble: Marble2D, start_pos: Vector2, steps: int, enemy_camp: int) -> float:
	var total_score = 0.0
	var current = start_pos

	# 尊重红球实际 max_steps（默认5，可被黄球增益提升）
	var max_steps = int(marble.get("max_steps")) if "max_steps" in marble else 5
	var effective_steps = min(steps, max_steps)

	for step in range(effective_steps):
		# 对当前步的6个方向评分
		var best_dir = 0
		var best_dir_score = -9999.0

		for dir in range(6):
			var next_pos = _get_neighbor_hex(current, dir)
			var dir_score = 0.0

			# 出界 = 死亡
			if gm.hex_grid.is_out_of_bounds(int(next_pos.x), int(next_pos.y)):
				continue

			# 有弹珠？看是不是敌方的
			var other = gm.hex_grid.get_marble_at(int(next_pos.x), int(next_pos.y))
			if other != null and other.is_alive:
				if other.camp == enemy_camp:
					dir_score += 25.0  # 吃到敌方弹珠
					# 红球碰撞规则：被撞目标获得 remaining-2 步，红球继续
					var remaining = effective_steps - step
					var push_steps = remaining - 2
					if push_steps > 0:
						var pushed_end = _simulate_line_movement(next_pos, dir, push_steps)
						if gm.hex_grid.is_out_of_bounds(int(pushed_end.x), int(pushed_end.y)):
							dir_score += 40.0  # 一击把敌人推出界
						else:
							dir_score += 5.0
				else:
					dir_score -= 10.0  # 撞到友方

			# 向敌方方向前进
			var min_enemy_dist = 999.0
			for enemy in get_alive_marbles(gm, enemy_camp):
				if not is_instance_valid(enemy):
					continue
				var d = _hex_distance(next_pos, enemy.hex_coord)
				if d < min_enemy_dist:
					min_enemy_dist = d
			dir_score += 15.0 / max(1.0, min_enemy_dist)

			# 靠近边界加分（有机会把敌方推出界）
			var dist_to_edge = MarbleConst.GRID_RADIUS - max(abs(next_pos.x), abs(next_pos.y), abs(-next_pos.x - next_pos.y))
			if dist_to_edge <= 1:
				dir_score += 5.0

			if dir_score > best_dir_score:
				best_dir_score = dir_score
				best_dir = dir

		# 更新位置
		total_score += best_dir_score
		current = _get_neighbor_hex(current, best_dir)

		# 如果当前位置有敌方弹珠（碰撞），加分
		var enemy_at_pos = gm.hex_grid.get_marble_at(int(current.x), int(current.y))
		if enemy_at_pos != null and enemy_at_pos.is_alive and enemy_at_pos.camp == enemy_camp:
			total_score += 10.0

	return total_score

# ── 红球专属：逐格方向选择 ──
func _decide_red_direction_heuristic(gm: GameManager) -> Dictionary:
	if not is_instance_valid(gm.selected_marble) or not gm.selected_marble.is_alive:
		return {"action": "red_direction", "direction": randi() % 6}
	
	var marble = gm.selected_marble
	var current_pos = marble.hex_coord
	var enemy_camp = opponent(gm.current_team)
	
	var best_dir = 0
	var best_score = -999.0
	
	for dir in range(6):
		var next_pos = _get_neighbor_hex(current_pos, dir)
		var dir_score = 0.0
		
		# 出界 = 死亡
		if gm.hex_grid.is_out_of_bounds(int(next_pos.x), int(next_pos.y)):
			continue
		
		# 有弹珠？看是不是敌方的
		var other = gm.hex_grid.get_marble_at(int(next_pos.x), int(next_pos.y))
		if other != null and other.is_alive:
			if other.camp == enemy_camp:
				dir_score += 25.0  # 吃到敌方弹珠
				# 红球碰撞：被撞目标获得 remaining-2 步；这一步若能把敌人推出界则强烈加分
				var remaining = gm.red_total_steps - gm.red_moved_steps
				var push_steps = remaining - 2
				if push_steps > 0:
					var pushed_end = _simulate_line_movement(next_pos, dir, push_steps)
					if gm.hex_grid.is_out_of_bounds(int(pushed_end.x), int(pushed_end.y)):
						dir_score += 40.0  # 这一步直接把敌人撞出界
					else:
						dir_score += 5.0
			else:
				dir_score -= 10.0  # 撞到友方
		
		# 向敌方方向前进
		var min_enemy_dist = 999.0
		for enemy in get_alive_marbles(gm, enemy_camp):
			if not is_instance_valid(enemy):
				continue
			var d = _hex_distance(next_pos, enemy.hex_coord)
			if d < min_enemy_dist:
				min_enemy_dist = d
		dir_score += 15.0 / max(1.0, min_enemy_dist)
		
		# 靠近边界加分（有机会把敌方推出界）
		var dist_to_edge = MarbleConst.GRID_RADIUS - max(abs(next_pos.x), abs(next_pos.y), abs(-next_pos.x - next_pos.y))
		if dist_to_edge <= 1:
			dir_score += 5.0
		
		# 靠近己方弹珠的加分（利于后续碰撞）
		for friend in get_alive_marbles(gm, gm.current_team):
			if not is_instance_valid(friend) or friend == marble:
				continue
			var d = _hex_distance(next_pos, friend.hex_coord)
			if d == 1:
				dir_score += 3.0  # 紧邻友方，可能有碰撞加成
		
		if dir_score > best_score:
			best_score = dir_score
			best_dir = dir
	
	return {"action": "red_direction", "direction": best_dir}
# ── 黑球专属：选择敌方目标 ──
func _decide_black_target_heuristic(gm: GameManager) -> Dictionary:
	var enemy_marbles = get_alive_marbles(gm, opponent(gm.current_team))
	if enemy_marbles.size() == 0:
		push_error("HeuristicAI: 黑球没有敌方目标可选")
		return {}

	# 黑球自身状态：增强（enhanced）时强制移动固定为3步，更可靠、射程更远
	var black_marble = gm.selected_marble
	var enhanced = black_marble.get("enhanced") == true if is_instance_valid(black_marble) and "enhanced" in black_marble else false
	var forced_steps = 3 if enhanced else 2  # 未增强时随机2或3步，按较保守的2步估计

	# 评分每个敌方目标
	var best_target = enemy_marbles[0]
	var best_score = -9999.0

	for enemy in enemy_marbles:
		if not is_instance_valid(enemy) or not enemy.is_alive:
			continue
		var pos = enemy.hex_coord
		var score = 0.0

		# 1. 靠近棋盘边缘的优先（容易被黑球推出界）
		var dist_to_center = max(abs(pos.x), abs(pos.y), abs(-pos.x - pos.y))
		var edge_dist = MarbleConst.GRID_RADIUS - dist_to_center
		score += (MarbleConst.GRID_RADIUS - edge_dist) * 1.0  # 越靠近边缘分越高

		# 2. 高价值颜色优先（优先消灭白/蓝）
		score += COLOR_VALUES.get(enemy.color, 1) * 2.0

		# 3. 与目标附近友方密集程度（黑球推出会导致连带碰撞）
		var friend_nearby = 0
		for friend in get_alive_marbles(gm, gm.current_team):
			if not is_instance_valid(friend):
				continue
			var d = _hex_distance(pos, friend.hex_coord)
			if d <= 2:
				friend_nearby += 1
		score -= friend_nearby * 3.0  # 附近有友方可能误伤

		# 4. 敌方周围是否有其他敌方弹珠（推出界可能导致连锁反应）
		var enemy_nearby = 0
		for other_enemy in enemy_marbles:
			if not is_instance_valid(other_enemy) or other_enemy == enemy:
				continue
			var d = _hex_distance(pos, other_enemy.hex_coord)
			if d <= 2:
				enemy_nearby += 1
		score += enemy_nearby * 1.0  # 周边敌方多，碰撞效果更好

		# 5. 哪些方向能把目标强制移出界（方向越多、越靠边缘越值得选）
		#    增强黑球固定3步更可靠，权重更高
		var offboard_dirs = 0
		for d in range(6):
			var forced_end = _simulate_line_movement(pos, d, forced_steps)
			if gm.hex_grid.is_out_of_bounds(int(forced_end.x), int(forced_end.y)):
				offboard_dirs += 1
		score += offboard_dirs * (3.0 if enhanced else 1.5)

		if score > best_score:
			best_score = score
			best_target = enemy

	return {"action": "select_enemy", "marble": best_target}
# ── 黑球专属：选择大致方向（倾向指向棋盘外）──
func _decide_black_approx_direction_heuristic(gm: GameManager) -> Dictionary:
	var enemy = gm.black_target_marble
	if enemy and is_instance_valid(enemy) and enemy.is_alive:
		var q = enemy.hex_coord.x
		var r = enemy.hex_coord.y

		# 根据敌方坐标计算6个方向的"出界评分"
		# 强制移动步数为 2 或 3（增强黑球固定3步），用3步（上限）估计出界方向，倾向把目标推向外侧
		var dir_scores = []
		for dir in range(6):
			var score = 0
			var current = Vector2(q, r)
			for step in range(3):
				var neighbor = _get_neighbor_hex(current, dir)
				if gm.hex_grid.is_out_of_bounds(int(neighbor.x), int(neighbor.y)):
					score += 1
				current = neighbor
			dir_scores.append(score)

		# 选最高分方向（越早出界、出界越多，分数越高）
		var best_dir = 0
		var best_score = -1
		for dir in range(6):
			if dir_scores[dir] > best_score:
				best_score = dir_scores[dir]
				best_dir = dir

		return {"action": "select_approx_direction", "direction": best_dir}

	# 没有目标信息，随机选方向
	return {"action": "select_approx_direction", "direction": randi() % 6}
