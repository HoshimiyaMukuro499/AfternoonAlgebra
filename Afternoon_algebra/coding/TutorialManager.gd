# TutorialManager.gd — Autoload 单例
# 管理教程进度、章节解锁、存储活跃章节供 GameManager 读取
extends Node

signal chapter_completed(chapter_index: int)
signal tutorial_step_changed(step: int, total: int)

# 活跃的教程章节（-1 = 无，由 Tutorial.gd 设置后跳转 main.tscn）
var active_chapter: int = -1

# 已完成章节
var completed_chapters: Array[int] = []
# 全部完成标志
var tutorial_all_done: bool = false

# ── 章节定义 ──
const CHAPTER_COUNT: int = 7
const CHAPTER_TITLES: Array[String] = [
	"白球 · 基础移动",
	"碰撞 · 动能传递",
	"蓝球 · 影分身",
	"绿球 · 推土机",
	"红球 · 凌波微步",
	"黑球 · 隔山打牛",
	"黄球 · 牺牲增益",
]
const CHAPTER_ICONS: Array[String] = [
	"⚪", "💥", "🔵", "🟢", "🔴", "⚫", "🟡"
]

# ── 每章教程步骤（在棋盘上执行的互动指令） ──
# wait 类型: "select_marble" | "select_direction" | "select_power" | "collision" | "death" | "auto"
const CHAPTER_STEPS: Array[Array] = [
	# 0: 白球基础
	[
		{"msg": "🤖 看！场上那个白球是你的手下。点击它把它唤醒吧~", "wait": "select_marble", "target": "white"},
		{"msg": "😊 漂亮！白球周围亮了6个格子，这就是它能走的方向。点击一个亮格选方向！", "wait": "select_direction"},
		{"msg": "🤔 方向选好了。按键盘数字「3」，给这脚射门加力度3。力度=格数！", "wait": "select_power", "target": 3},
		{"msg": "😎 完美！点球→选方向→按力度。这就是所有弹珠的基本操作。右键可取消重来。\n试试自己走走，好了按Enter进入下一章~", "wait": "free_play"},
	],
	# 1: 碰撞传导
	[
		{"msg": "🤔 路上有个拦路虎！选中白球，瞄准那个敌方弹珠的方向撞过去~", "wait": "select_direction_toward_enemy"},
		{"msg": "🔍 用力度「2」撞它！力度太大反而可能把敌人推出安全区哦", "wait": "select_power", "target": 2},
		{"msg": "😲 看到了吗？你撞人→你停下→被撞的拿着你的力继续飞！这叫「动能传递」。\n要是敌人飞出边线，就坠崖死亡了！", "wait": "collision_done"},
		{"msg": "💪 试试力度4，选个角度把敌人撞出棋盘边界！", "wait": "enemy_out_of_bounds"},
	],
	# 2: 蓝球
	[
		{"msg": "🔵 蓝球的绝招：选中它，选方向后会自动在两侧生成2个随从！试试选中蓝球", "wait": "select_marble", "target": "blue"},
		{"msg": "选一个斜向方向，让随从出现在敌人的两侧~", "wait": "select_direction"},
		{"msg": "力度随意。记住铁律：随从出界=蓝球本体暴毙！确保随从路径安全", "wait": "select_power"},
		{"msg": "😎 蓝球+随从=影分身三连击。移动前看清楚两侧有没有出界风险！", "wait": "auto"},
	],
	# 3: 绿球
	[
		{"msg": "🟢 绿球是推土机。选中绿球，移动到三个敌人中间的空位", "wait": "select_marble", "target": "green"},
		{"msg": "选方向移动绿球，目标是停在三角阵的正中心", "wait": "select_direction"},
		{"msg": "选力度让它刚好停在中间", "wait": "select_power"},
		{"msg": "😲 看！绿球停下后周围三个敌人同时被震飞了！推挤不分敌我，小心别误伤队友！", "wait": "auto"},
	],
	# 4: 红球
	[
		{"msg": "🔴 红球每步都能换方向！选中红球，先按数字选步数（1~5）", "wait": "select_marble", "target": "red"},
		{"msg": "按 4 选4步，然后第1步：点击右边相邻格子", "wait": "red_step", "target": 0},
		{"msg": "第2步：点右上", "wait": "red_step", "target": 1},
		{"msg": "第3步：继续右", "wait": "red_step", "target": 0},
		{"msg": "最后一步：右下！用最后一步撞角落里的敌人", "wait": "red_step", "target": 5},
		{"msg": "😎 凌波微步！红球每步都能转弯，是场上最灵活的舞者", "wait": "auto"},
	],
	# 5: 黑球
	[
		{"msg": "⚫ 黑球自己不能动！但它能遥控敌人。选中黑球~", "wait": "select_marble", "target": "black"},
		{"msg": "点远处那个敌方弹珠，选它为目标", "wait": "black_select_target"},
		{"msg": "点敌人附近的方向（比如它的左边），黑球会在这个方向±60°随机发力", "wait": "black_select_direction"},
		{"msg": "😲 敌人被遥控走了！方向有随机偏移，力度随机2或3。选空旷方向降低翻车概率！", "wait": "auto"},
	],
	# 6: 黄球
	[
		{"msg": "🟡 黄球的使命是送死。选中黄球，主动撞向敌人或在边缘自尽", "wait": "select_marble", "target": "yellow"},
		{"msg": "选方向，往敌人身上撞！", "wait": "select_direction"},
		{"msg": "力度大一点，确保撞到", "wait": "select_power"},
		{"msg": "😇 黄球死了！现在选一个队友继承它的力量。点一个蓝/绿/红/黑队友", "wait": "yellow_gain"},
		{"msg": "😎 永久增益！蓝球随从安全 / 绿球范围+1 / 红球步数+1 / 黑球固定3格。用强化棋子反杀吧！", "wait": "auto"},
	],
]

func _ready():
	pass

func mark_completed(chapter: int):
	if chapter < 0 or chapter >= CHAPTER_COUNT:
		return
	if chapter not in completed_chapters:
		completed_chapters.append(chapter)
		chapter_completed.emit(chapter)
		if completed_chapters.size() >= CHAPTER_COUNT:
			tutorial_all_done = true

func is_completed(chapter: int) -> bool:
	return chapter in completed_chapters

func is_unlocked(chapter: int) -> bool:
	if chapter == 0:
		return true
	return is_completed(chapter - 1) or is_completed(chapter)

func get_steps(chapter: int) -> Array:
	if chapter >= 0 and chapter < CHAPTER_STEPS.size():
		return CHAPTER_STEPS[chapter]
	return []

func reset_all():
	completed_chapters.clear()
	tutorial_all_done = false
	active_chapter = -1
