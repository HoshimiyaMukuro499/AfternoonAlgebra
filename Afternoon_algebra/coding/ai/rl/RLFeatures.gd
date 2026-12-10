# RLFeatures.gd
# 强化学习的“评分项目”（状态特征）与势函数。
#
# 所有特征都严格“反对称”：φ(s, BLUE) = -φ(s, RED)，所以
#   V(s, camp) = w · φ(s, camp)
# 天然满足零和性质：V(s, RED) = -V(s, BLUE)。
# 这样一套权重可以同时服务红蓝两方，并与“行动方视角”的 TD 更新一致。
#
# 特征分为六组（详见 docs/rl/README.md 的评分表）：
#   A. 兵力（7 项）      存活数、六种颜色数量
#   B. 空间（3 项）      中心控制、边缘风险、中心区占位
#   C. 阵型（3 项）      友方邻接、敌方邻接、展开度
#   D. 机动/生存（1 项）  即时安全方向数
#   E. 特性/增益（7 项）  白球潜力、红球步数、绿球推距、黑球强化、蓝球随从安全、黄球资源、总增益
#   F. 战术（3 项）      直线威胁、直线击杀机会、行棋节奏（tempo）
#
# 合计 FEATURE_COUNT = 24。
extends RefCounted

const WHITE := 0
const BLUE := 1
const GREEN := 2
const RED := 3
const BLACK := 4
const YELLOW := 5

const GRID_RADIUS := 7

const DQ := [1, 0, -1, -1, 0, 1]
const DR := [0, 1, 1, 0, -1, -1]

const FEATURE_COUNT := 24

const FEATURE_NAMES := [
	"兵力差 (存活数)",
	"白球数差",
	"蓝球数差",
	"绿球数差",
	"红球数差",
	"黑球数差",
	"黄球数差",
	"中心控制差",
	"边缘风险差 (负=更危险)",
	"友方邻接差",
	"敌方邻接差",
	"阵型展开度差",
	"安全方向差",
	"黄球增益总量差",
	"未变色白球潜力差",
	"红球总步数差",
	"绿球总推距差",
	"黑球强化差",
	"蓝球随从安全差",
	"中心区占位差",
	"子力价值差 (白5/蓝4/绿3/红3/黄2/黑1)",
	"直线威胁差",
	"直线击杀机会差",
	"行棋节奏 (tempo)",
]

const COLOR_VALUES := [5.0, 4.0, 3.0, 3.0, 1.0, 2.0]


# ─────────────────────────────────────────────────────────────────────────
#  主入口
# ─────────────────────────────────────────────────────────────────────────

static func extract(state: Dictionary, camp: int) -> Array:
	var occ: PackedInt32Array = _build_occ(state)
	var by_camp: Array = _build_lists(state)
	var shrink: int = int(state.get("shrink_level", 0))
	var mine: Dictionary = _metrics(state, camp, occ, by_camp[camp], shrink, true)
	var theirs: Dictionary = _metrics(state, 1 - camp, occ, by_camp[1 - camp], shrink, true)
	return _assemble(state, camp, mine, theirs)


# 快速特征：跳过展开度与直线战术扫描，用于候选动作的初筛
static func extract_fast(state: Dictionary, camp: int) -> Array:
	var occ: PackedInt32Array = _build_occ(state)
	var by_camp: Array = _build_lists(state)
	var shrink: int = int(state.get("shrink_level", 0))
	var mine: Dictionary = _metrics(state, camp, occ, by_camp[camp], shrink, false)
	var theirs: Dictionary = _metrics(state, 1 - camp, occ, by_camp[1 - camp], shrink, false)
	return _assemble(state, camp, mine, theirs)


static func _build_occ(state: Dictionary) -> PackedInt32Array:
	var occ := PackedInt32Array()
	occ.resize(256)
	occ.fill(-1)
	var marbles: Array = state["marbles"]
	for i in range(marbles.size()):
		var m: Dictionary = marbles[i]
		if bool(m["alive"]):
			var q: int = int(m["q"])
			var r: int = int(m["r"])
			if q >= -8 and q <= 7 and r >= -8 and r <= 7:
				occ[((q + 8) << 4) | (r + 8)] = i
	return occ


static func _build_lists(state: Dictionary) -> Array:
	var by_camp: Array = [[], []]
	for m in state["marbles"]:
		if bool(m["alive"]):
			by_camp[int(m["camp"])].append(m)
	return by_camp


static func _assemble(state: Dictionary, camp: int, mine: Dictionary, theirs: Dictionary) -> Array:
	var f: Array = []
	f.resize(FEATURE_COUNT)
	f[0] = (float(mine["alive"]) - float(theirs["alive"])) / 6.0
	for c in range(6):
		f[1 + c] = (float(mine["colors"][c]) - float(theirs["colors"][c])) / 6.0
	f[7] = (float(mine["center"]) - float(theirs["center"])) / 6.0
	f[8] = (float(mine["edge_risk"]) - float(theirs["edge_risk"])) / 6.0
	f[9] = (float(mine["adj_friend"]) - float(theirs["adj_friend"])) / 12.0
	f[10] = (float(mine["adj_enemy"]) - float(theirs["adj_enemy"])) / 12.0
	f[11] = (float(mine["spread"]) - float(theirs["spread"])) / float(2 * GRID_RADIUS)
	f[12] = (float(mine["safe_dirs"]) - float(theirs["safe_dirs"])) / 6.0
	f[13] = (float(mine["boost"]) - float(theirs["boost"])) / 24.0
	f[14] = (float(mine["white_fresh"]) - float(theirs["white_fresh"])) / 6.0
	f[15] = (float(mine["red_mob"]) - float(theirs["red_mob"])) / 30.0
	f[16] = (float(mine["green_push"]) - float(theirs["green_push"])) / 18.0
	f[17] = (float(mine["black_enh"]) - float(theirs["black_enh"])) / 6.0
	f[18] = (float(mine["blue_safe"]) - float(theirs["blue_safe"])) / 6.0
	f[19] = (float(mine["center_zone"]) - float(theirs["center_zone"])) / 6.0
	f[20] = (float(mine["material"]) - float(theirs["material"])) / 30.0
	f[21] = (float(mine["aligned_threat"]) - float(theirs["aligned_threat"])) / 6.0
	f[22] = (float(mine["kill_lines"]) - float(theirs["kill_lines"])) / 6.0
	f[23] = _tempo(state, camp)
	return f


# 线性势函数（用于 potential-based reward shaping，不参与最终 V）
static func potential(state: Dictionary, camp: int) -> float:
	return potential_from_features(extract(state, camp))


# 从已算好的特征直接得到势函数，避免重复提取特征
static func potential_from_features(phi: Array) -> float:
	if phi.size() < FEATURE_COUNT:
		return 0.0
	return (
		0.60 * float(phi[0])
		+ 0.20 * float(phi[20])
		+ 0.12 * float(phi[7])
		+ 0.10 * float(phi[10])
		- 0.18 * float(phi[8])
		+ 0.08 * float(phi[21])
	)


static func terminal_value(winner: int, camp: int) -> float:
	if winner == -1:
		return 0.0
	return 1.0 if winner == camp else -1.0


static func _tempo(state: Dictionary, camp: int) -> float:
	var lm: int = int(state.get("last_mover", -1))
	if lm == -1:
		return 0.0
	return 1.0 if lm == camp else -1.0


# ─────────────────────────────────────────────────────────────────────────
#  单方指标
# ─────────────────────────────────────────────────────────────────────────

static func _metrics(state: Dictionary, camp: int, occ: PackedInt32Array, list: Array, shrink: int, full: bool = true) -> Dictionary:
	var eff_r: float = float(GRID_RADIUS - shrink)
	if eff_r <= 0.0:
		eff_r = 1.0
	var colors: Array = [0, 0, 0, 0, 0, 0]
	var alive: int = 0
	var center: float = 0.0
	var edge_risk: float = 0.0
	var adj_friend: int = 0
	var adj_enemy: int = 0
	var safe_dirs: int = 0
	var boost: int = 0
	var white_fresh: int = 0
	var red_mob: int = 0
	var green_push: int = 0
	var black_enh: int = 0
	var blue_safe: int = 0
	var center_zone: int = 0
	var material: float = 0.0
	var positions: Array = []

	for m in list:
		alive += 1
		var color: int = int(m["color"])
		colors[color] += 1
		material += float(COLOR_VALUES[color])
		if color == WHITE and not bool(m.get("has_changed", false)):
			white_fresh += 1

		var q: int = int(m["q"])
		var r: int = int(m["r"])
		var d: float = float(maxi(absi(q), maxi(absi(r), absi(q + r))))
		center += clampf((eff_r - d) / eff_r, 0.0, 1.0)
		if d >= eff_r:
			edge_risk += 1.0
		elif d >= eff_r - 1.0:
			edge_risk += 0.5
		if d <= 2.0:
			center_zone += 1
		positions.append(Vector2i(q, r))

		boost += int(m.get("boost_count", 0)) * 2
		boost += int(m.get("push_range", 1)) - 1
		boost += int(m.get("max_steps", 5)) - 5
		if bool(m.get("enhanced", false)):
			boost += 1
		if bool(m.get("follower_safe", false)):
			boost += 1
		if color == RED:
			red_mob += int(m.get("max_steps", 5))
		elif color == GREEN:
			green_push += int(m.get("push_range", 1))
		elif color == BLACK and bool(m.get("enhanced", false)):
			black_enh += 1
		elif color == BLUE and bool(m.get("follower_safe", false)):
			blue_safe += 1

		for dir in range(6):
			var nq: int = q + int(DQ[dir])
			var nr: int = r + int(DR[dir])
			if _in_bounds(nq, nr, shrink):
				safe_dirs += 1
			if _in_bounds(nq, nr, shrink):
				var oi: int = occ[((nq + 8) << 4) | (nr + 8)]
				if oi >= 0 and int(state["marbles"][oi]["camp"]) != camp:
					adj_enemy += 1

	for i in range(positions.size()):
		var p: Vector2i = positions[i]
		for j in range(i + 1, positions.size()):
			if _dist(p, positions[j]) == 1.0:
				adj_friend += 2

	var spread: float = 0.0
	var threat: Dictionary = {"threat": 0.0, "kills": 0.0}
	if full:
		if positions.size() >= 2:
			var total: float = 0.0
			var pairs: int = 0
			for i in range(positions.size()):
				for j in range(i + 1, positions.size()):
					total += _dist(positions[i], positions[j])
					pairs += 1
			spread = total / float(pairs)
		threat = _aligned_threat(state, occ, list, camp, shrink)

	return {
		"alive": alive,
		"colors": colors,
		"center": center,
		"edge_risk": edge_risk,
		"adj_friend": adj_friend,
		"adj_enemy": adj_enemy,
		"spread": spread,
		"safe_dirs": float(safe_dirs) / float(maxi(1, alive)),
		"boost": boost,
		"white_fresh": white_fresh,
		"red_mob": red_mob,
		"green_push": green_push,
		"black_enh": black_enh,
		"blue_safe": blue_safe,
		"center_zone": center_zone,
		"material": material,
		"aligned_threat": float(threat["threat"]),
		"kill_lines": float(threat["kills"]),
	}


# 沿 6 个方向扫描：我方弹珠能否直线威胁/击杀敌方弹珠
static func _aligned_threat(state: Dictionary, occ: PackedInt32Array, list: Array, camp: int, shrink: int) -> Dictionary:
	var threat: float = 0.0
	var kills: float = 0.0
	for m in list:
		var q: int = int(m["q"])
		var r: int = int(m["r"])
		for dir in range(6):
			var cq: int = q
			var cr: int = r
			for step in range(1, 6):
				cq += int(DQ[dir])
				cr += int(DR[dir])
				if not _in_bounds(cq, cr, shrink):
					break
				var oi: int = occ[((cq + 8) << 4) | (cr + 8)]
				if oi < 0:
					continue
				if int(state["marbles"][oi]["camp"]) == camp:
					break
				threat += 1.0 / float(step)
				# 目标沿同方向 1~2 格内出界：粗略击杀机会
				var bq: int = cq
				var br: int = cr
				var dist_edge: int = 0
				for k in range(2):
					bq += int(DQ[dir])
					br += int(DR[dir])
					dist_edge += 1
					if not _in_bounds(bq, br, shrink):
						break
				if dist_edge <= 2 and not _in_bounds(bq, br, shrink):
					kills += 1.0
				break
	return {"threat": threat, "kills": kills}




static func _in_bounds(q: int, r: int, shrink: int) -> bool:
	var d: int = maxi(absi(q), maxi(absi(r), absi(q + r)))
	return d <= GRID_RADIUS - shrink


static func _dist(a: Vector2i, b: Vector2i) -> float:
	return float(maxi(absi(a.x - b.x), maxi(absi(a.y - b.y), absi((a.x + a.y) - (b.x + b.y)))))
