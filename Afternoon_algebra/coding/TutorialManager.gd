# TutorialManager.gd — Autoload 单例
extends Node

signal chapter_completed(chapter_index: int)

var active_chapter: int = -1
var completed_chapters: Array[int] = []
var tutorial_all_done: bool = false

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

# ── 每章教程步骤 ──
# msg: Bot对话; wait: 等待操作类型; hint: 视觉提示(可选); on_fail: 失败时的话(可选)
const CHAPTER_STEPS: Array[Array] = [
	# ═══ 0: 白球基础 ═══
	[
		{
			"msg": "看，场上那个孤单的白球就是你的第一个手下！\n试试用鼠标左键点击它，把它「唤醒」吧~\n（选中的弹珠会发光，周围会亮起6个蓝色格子哦）\n\n💡 提示：随时按 Esc 键可退出教程返回目录",
			"wait": "select_marble",
			"hint": "glow_marble"
		},
		{
			"msg": "干得漂亮！看到周围那六个亮起来的格子了吗？\n那是白球能走的方向。点击一个亮格，告诉白球往哪走！",
			"wait": "select_direction",
			"hint": "highlight_neighbors"
		},
		{
			"msg": "方向选好了，现在要给这脚射门加点力道了！\n规则书太厚不想看？没关系，你只需要知道：\n力度1 = 走1格，力度5 = 走5格。先输入数字「3」试试手！",
			"wait": "select_power",
			"target": 3,
			"hint": "show_power_path:3"
		},
		{
			"msg": "不错！白球向那个方向移动了3格。这就是最基本的操作。\n\n现在你可以自由练习：点球→选方向→按力度。\n练好了就按 Esc 返回目录，选择下一章继续！",
			"wait": "free_play",
		},
	],
	# ═══ 1: 碰撞传导 ═══
	[
		{
			"msg": "现在路上多了个「拦路虎」——看见那个敌方弹珠了吗？\n选中你的白球，瞄准它的方向撞过去！",
			"wait": "select_direction_toward_enemy",
			"hint": "highlight_enemy"
		},
		{
			"msg": "用力度「2」撞它！别用太大力——\n我们只是要演示碰撞，不是要把它打飞（暂时）。",
			"wait": "select_power",
			"target": 2,
			"hint": "show_power_path:2"
		},
		{
			"msg": "看清楚了！白球走了1格撞上敌人→白球自己停下→\n敌人拿着你剩下的1格步数向前飞了出去！\n\n这不是打台球，这是「动能传递」——\n你撞了别人，自己就得停下，被撞的带着你的力气飞出去。\n要是把它撞出棋盘边线，它就「坠崖」（死亡）了！",
			"wait": "collision_done",
		},
		{
			"msg": "好，现在挑战升级！用力度「4」，选个刁钻的角度，\n把那个倒霉蛋撞出棋盘边界！\n\n💡 提示：六边形边界判定很严格，稍微偏一点就可能擦边而过哦~",
			"wait": "enemy_out_of_bounds",
			"hint": "highlight_boundary",
		},
	],
	# ═══ 2: 蓝球 ═══
	[
		{
			"msg": "轮到蓝球登场了！它的绝招是——召唤两个小弟（随从）！\n看场上那个蓝色的弹珠，点它一下让它露一手！\n\n注意：蓝球会在移动方向的两侧自动生成随从。",
			"wait": "select_marble",
			"hint": "glow_marble"
		},
		{
			"msg": "选一个斜向方向移动！让随从出现在敌人两侧。\n看清楚随从的预览位置——蓝色的那两个小点就是。\n\n⚠️ 铁律：只要有一个随从飞出界，蓝球本体也会跟着暴毙！\n所以一定要确保随从路径安全。",
			"wait": "select_direction",
			"hint": "show_follower_preview"
		},
		{
			"msg": "力度随意（1~5）。随从会跟你同向同距移动，\n移动结束后就消失了。\n\n蓝球一人+两个随从，就是一支小军队！\n利用随从同时撞两侧的敌人，清场效果一流。",
			"wait": "select_power",
		},
		{
			"msg": "😎 影分身之术！蓝球+随从三连击。\n记住：选方向时多看两侧——随从安全，蓝球才安全。\n练好了就进入下一章吧！",
			"wait": "auto",
		},
	],
	# ═══ 3: 绿球 ═══
	[
		{
			"msg": "白球撞到人就停？太文明了！\n绿球不一样——它是「人形推土机」！\n\n选中绿球，让我们看看推挤的威力。",
			"wait": "select_marble",
			"hint": "glow_marble"
		},
		{
			"msg": "看到那三个紧紧挤在一起的敌人了吗？\n移动绿球，目标是停在它们三角阵的正中心！",
			"wait": "select_direction",
			"hint": "highlight_target_cell"
		},
		{
			"msg": "选好力度，让绿球刚好停在那三个敌人中间~",
			"wait": "select_power",
		},
		{
			"msg": "😲 看到了吗？！绿球停下的瞬间，周围所有弹珠\n被同时震飞了！这就是推挤——不分敌我，全部推开！\n\n规则：被推的格子如果出界→死亡；如果被占→推不动（推墙了！）。\n多个绿球可以形成链式推挤，连锁反应非常壮观~",
			"wait": "auto",
		},
	],
	# ═══ 4: 红球 ═══
	[
		{
			"msg": "红球不需要一次选好方向和力度！\n它是「走一步看一步」的精确舞者——\n每一步都能重新选择往哪走。\n\n选中红球，先按数字键选总步数（1~4）。\n这次选「4」步！",
			"wait": "select_marble",
			"hint": "glow_marble"
		},
		{
			"msg": "第1步：点击红球右边相邻的格子 → 走！",
			"wait": "red_step",
			"hint": "highlight_direction:0"
		},
		{
			"msg": "第2步：点右上方向！绕开挡路的~",
			"wait": "red_step",
			"hint": "highlight_direction:1"
		},
		{
			"msg": "第3步：继续向右。快到目标了！",
			"wait": "red_step",
			"hint": "highlight_direction:0"
		},
		{
			"msg": "最后一步：点右下！用第4步精准撞到躲在角落的敌人！\n🔑 关键：每步碰到人红球自己就停了，所以最后一步的路径要算准！",
			"wait": "red_step",
			"hint": "highlight_direction:5"
		},
		{
			"msg": "😎 凌波微步！红球就像一位棋手——\n每一步都可以重新判断局势，随时转弯折返。\n这是其他弹珠做不到的灵活性！",
			"wait": "auto",
		},
	],
	# ═══ 5: 黑球 ═══
	[
		{
			"msg": "黑球是战场上的指挥官——它自己不能动！\n但它可以强制命令一个敌人移动。\n\n选中黑球，看看它的特殊能力。",
			"wait": "select_marble",
			"hint": "glow_marble"
		},
		{
			"msg": "点远处那个敌方弹珠，把它选为「遥控」目标！",
			"wait": "black_select_target",
			"hint": "highlight_enemy"
		},
		{
			"msg": "好，现在点一个大致方向（比如敌人的左边）。\n⚠️ 注意：黑球发力方向有 ±60° 的随机偏移，\n力度也是随机的 2 或 3 格。\n\n选空旷方向能降低翻车概率——如果敌人三面都是边界，\n随便往哪偏都可能出界！",
			"wait": "black_select_direction",
			"hint": "highlight_directions_around_enemy"
		},
		{
			"msg": "😲 看到了吗？敌人被你的黑球「遥控」走了！\n黑球不一定直接杀人，但可以打乱对手阵型——\n把关键敌人从好位置赶走，就是战略胜利。",
			"wait": "auto",
		},
	],
	# ═══ 6: 黄球 ═══
	[
		{
			"msg": "黄球是「冲锋陷阵的烈士」。它的使命……\n就是送死。\n\n别难过！黄球死亡时会触发一个强大的效果：\n你可以选一个活着的队友，赋予它永久增益！\n\n选中黄球，让我们主动撞向敌人。",
			"wait": "select_marble",
			"hint": "glow_marble"
		},
		{
			"msg": "选方向——朝那个敌人撞过去！勇敢的球！",
			"wait": "select_direction",
			"hint": "highlight_enemy"
		},
		{
			"msg": "力度大一点，确保撞上！1~5都可以~",
			"wait": "select_power",
		},
		{
			"msg": "😇 黄球牺牲了……但它留下了最后的礼物！\n\n请选择一个队友来继承它的力量：\n🔵 蓝球 → 随从死了本体不再跟着死！\n🟢 绿球 → 推挤范围扩大一圈！\n🔴 红球 → 移动步数从4变成5！\n⚫ 黑球 → 强制移动固定3格（不再随机）！\n\n点击一个队友，赋予增益！",
			"wait": "yellow_gain",
			"hint": "highlight_teammates"
		},
		{
			"msg": "😎 永久增益！看到那个「+」标记了吗？\n现在用你强化后的棋子去反杀吧！\n\n增益可以叠加——多个黄球死亡给同一个棋子叠多层Buff。\n一命换全队永久强化，这就是黄球的价值。",
			"wait": "auto",
		},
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
