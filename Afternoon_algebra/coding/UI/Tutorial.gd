# Tutorial.gd — 互动式Bot对话教程系统
# 替代旧有的9页静态文字教程，改为分章节、分步对话的互动教学
extends Control

signal tutorial_finished
signal chapter_changed(chapter_index: int)

# Bot 表情映射（通过RichTextLabel的BBCode实现）
const EMOJI_MAP: Dictionary = {
	"happy": "😊",
	"thinking": "🤔",
	"surprised": "😲",
	"proud": "😎",
	"neutral": "🤖",
	"encourage": "💪",
	"warn": "⚠️",
	"tip": "💡",
}

# ── 章节定义 ──
# 每章包含多张"对话卡片"（dialogue cards）
# 每张卡片: { "emoji": 表情, "text": 对话内容, "highlight": 高亮提示(可选) }
const CHAPTERS: Array[Dictionary] = [
	# ── 第0章：欢迎 & 基础操作（白球） ──
	{
		"title": "初识弹珠 · 基础移动",
		"icon": "⚪",
		"color": "#FFFFFF",
		"summary": "学会选中弹珠、选择方向和控制力度",
		"cards": [
			{
				"emoji": "happy",
				"text": "哟！欢迎来到《六方对弈》的新手训练营！\n我是你的陪练教练——叫我 [b]Bot教练[/b] 就好。\n\n这个游戏说简单也简单：用你的弹珠把所有敌人撞出六边形棋盘，你就赢了！\n\n说复杂也复杂——六种颜色的弹珠各有独特的绝招。别担心，我们一个一个来，包教包会！"
			},
			{
				"emoji": "neutral",
				"text": "来，先从最基础的 [color=#FFFFFF][b]白球（遗愿者）[/b][/color] 开始。\n\n[color=#FFD700]【操作三步曲】[/color]\n\n第一步：[b]选中弹珠[/b] — 用鼠标左键点击场上己方的弹珠，它就会发光（被唤醒啦！）\n\n第二步：[b]选择方向[/b] — 弹珠周围会亮起6个淡蓝色的格子，点击其中一个，告诉它往哪走\n\n第三步：[b]选择力度[/b] — 按键盘数字键 1~5，力度1 = 走1格，力度5 = 走5格"
			},
			{
				"emoji": "thinking",
				"text": "看，场上那个孤单的白球就是你的第一个手下。\n\n[b]试试用鼠标左键点击它，把它'唤醒'吧！[/b]\n\n（在正式游戏中，选中的弹珠会高亮并显示6个可移动方向）"
			},
			{
				"emoji": "proud",
				"text": "干得漂亮！就这么简单。\n\n[color=#FFD700]【记住的口诀】[/color]\n[b]点球 → 点方向 → 按数字[/b]\n\n这就是所有弹珠（除了红球和黑球）通用的操作流程。\n\n掌握了基础操作，后面就是给每种弹珠加点'花活'了！"
			},
			{
				"emoji": "tip",
				"text": "[color=#FFD700]💡 白球的隐藏天赋[/color]\n\n白球看起来很普通，但它有两个特殊能力：\n\n① 当[b]友方弹珠撞到它[/b]时，它会额外获得+1步的推力（队友加油！）\n\n② 当[b]队友死亡[/b]时，白球可以继承那个队友的颜色和全部能力（含着泪变强……）\n\n这两点在后面的章节会派上大用场！"
			},
		]
	},
	# ── 第1章：碰撞传导 ──
	{
		"title": "力量的传导 · 碰撞教学",
		"icon": "💥",
		"color": "#FFD700",
		"summary": "理解弹性碰撞的动能传递机制",
		"cards": [
			{
				"emoji": "thinking",
				"text": "现在来学这个游戏最核心的机制：[b]弹性碰撞[/b]。\n\n弹珠相撞不是打台球！不是！不是！\n\n规则叫 [color=#FF4444][b]「动能传递」[/b][/color]：\n\n🔹 你撞了别人 → 你自己立即停下\n🔹 被你撞的那个 → 拿着你剩下的步数，沿同一个方向继续飞出去\n\n比如你用力度3撞到一个敌人：你走1格→撞上→你停下→敌人带着剩余2格继续飞"
			},
			{
				"emoji": "surprised",
				"text": "这意味着什么？\n\n[b]你可以隔山打牛！[/b]\n\n撞队友 → 队友飞出去 → 队友撞敌人 → 敌人出界！\n\n或者：撞敌人 → 敌人飞出去 → 敌人撞到它自己的队友 → 连带效应！\n\n一场精妙的碰撞链，可能一杆清台！"
			},
			{
				"emoji": "warn",
				"text": "[color=#FF4444]⚠️ 重要：棋盘边界 = 死亡[/color]\n\n六边形棋盘有边界。任何弹珠一旦飞出边界，[b]立即死亡[/b]（坠崖啦！）。\n\n你的目标就是把敌人撞出界，同时让自己人留在安全位置。\n\n边界判定非常严格——稍微偏一点角度就可能擦边而过。\n\n[color=#FFD700]策略：利用碰撞间接将敌人送出界，比直接推更安全。[/color]"
			},
			{
				"emoji": "tip",
				"text": "[color=#FFD700]💡 实战小贴士[/color]\n\n在游戏中，每次碰撞发生后，注意观察：\n• 碰撞弹珠的[b]剩余步数[/b]（被撞的会继续走）\n• 敌人的[b]飞行方向[/b]（会不会撞到它的队友？）\n• [b]边界距离[/b]（再走几格就出界？）\n\n移动之前先在脑子里模拟一下碰撞链，高手和新手的差距就在这里！"
			},
		]
	},
	# ── 第2章：蓝球（随从） ──
	{
		"title": "蓝球·影分身之术",
		"icon": "🔵",
		"color": "#4488FF",
		"summary": "掌握蓝球的随从召唤与安全规则",
		"cards": [
			{
				"emoji": "happy",
				"text": "轮到 [color=#4488FF][b]蓝球（统领者）[/b][/color] 登场了！\n\n蓝球的绝招：[b]召唤两个随从[/b]（影分身！）\n\n在你选定蓝球的移动方向后，它会自动在移动方向的两侧各生成一个随从。随从和蓝球本体沿同一个方向、同样的力度一起移动。\n\n移动结束后，随从自动消失（它们只是临时召唤物）。"
			},
			{
				"emoji": "warn",
				"text": "[color=#FF4444]⚠️ 蓝球最大的弱点[/color]\n\n记住这条铁律：[b]只要有一个随从飞出棋盘边界，蓝球本体也会跟着暴毙！[/b]\n\n所以使用蓝球时，一定要确保：\n• 移动路径两侧有足够的空间（别让随从一出生就出界）\n• 随从不会因为碰撞被弹飞出界\n• 选择空旷的方向移动更安全\n\n[color=#FFD700]选方向时多看一眼随从的预览位置！[/color]"
			},
			{
				"emoji": "tip",
				"text": "[color=#FFD700]💡 蓝球策略[/color]\n\n蓝球最适合用来[b]清场[/b]：\n• 随从可以同时攻击移动路线两侧的敌人\n• 即使随从撞到敌人后消失，只要没出界就没事\n• 选择斜向移动，让随从恰好撞到两个方向的敌人\n\n注意：如果蓝球周围没有足够的空位，可能只生成1个或0个随从（没人可以召唤嘛）。"
			},
			{
				"emoji": "encourage",
				"text": "蓝球用好了，一个人就是一支军队！\n\n在游戏中选中蓝球后，注意看移动方向两侧的格子——那些就是随从会出现的位置。\n\n打完这套'影分身+本体+双随从'的组合拳，敌人往往会措手不及！"
			},
		]
	},
	# ── 第3章：绿球（推挤） ──
	{
		"title": "绿球·人形推土机",
		"icon": "🟢",
		"color": "#44DD44",
		"summary": "掌握绿球的停止推挤机制",
		"cards": [
			{
				"emoji": "happy",
				"text": "[color=#44DD44][b]绿球（推挤者）[/b][/color] 是战场上最暴力的存在！\n\n白球撞到人就停了？太文明了。\n\n绿球不一样——它停下来之后，会把周围[b]6个相邻格子[/b]里的所有弹珠（不分敌我！）全部推开1格！\n\n这就是 [b]「一力降十会」[/b]——用蛮力说话。"
			},
			{
				"emoji": "thinking",
				"text": "推挤的详细规则：\n\n🔹 推的方向：以绿球为中心，向[b]远离绿球的方向[/b]各推1格\n🔹 如果被推的弹珠目标格[b]被占据[/b]：推不动，原地不动（推墙了！）\n🔹 如果被推的弹珠目标格[b]出界[/b]：直接死亡（坠崖！）\n🔹 所有推开是[b]同时结算[/b]的，不会互相影响\n🔹 存在链式推挤：被推的弹珠如果飞到有人的格子，会继续推（最多递归1次）"
			},
			{
				"emoji": "warn",
				"text": "[color=#FF4444]⚠️ 绿球的风险[/color]\n\n推挤不分敌我！你的队友如果站在绿球旁边，也会被无情推开。\n\n用绿球前务必检查：\n• 周围有没有己方弹珠会被误推？\n• 被推的队友会不会被推出界？\n\n有时候，把绿球移动到敌人群的正中心，效果最爆炸——6个方向同时推，敌人无处可逃！"
			},
			{
				"emoji": "tip",
				"text": "[color=#FFD700]💡 推挤的高级用法[/color]\n\n• 把敌人[b]推到边界[/b]：绿球停在敌人旁边，推挤让它出界\n• [b]解围[/b]：你被敌人包围了？绿球往中心一站，全推开！\n• [b]制造碰撞链[/b]：推A→A撞B→B撞C→C出界，连锁反应\n\n绿球是唯一一个可以在停止后才'发招'的弹珠，利用好这个特性！"
			},
		]
	},
	# ── 第4章：红球（定向步进） ──
	{
		"title": "红球·凌波微步",
		"icon": "🔴",
		"color": "#FF4444",
		"summary": "掌握红球的逐格方向选择",
		"cards": [
			{
				"emoji": "happy",
				"text": "[color=#FF4444][b]红球（定向者）[/b][/color] 是战场上最灵活的舞者！\n\n它不需要一次性选好方向和力度。相反，红球是 [b]「走一步看一步」[/b]：\n\n🔹 先确定要走几步（1~4步，可被黄球增益提升到5）\n🔹 然后[b]每一步单独选择方向[/b]，可以随时转弯、折返！\n🔹 每走一步，如果撞到人，立即进行弹性碰撞（速度交换）"
			},
			{
				"emoji": "thinking",
				"text": "红球的操作流程：\n\n1️⃣ 选中红球\n2️⃣ 按数字键 1~4 确定总步数\n3️⃣ 点击第一个方向（红球走第1步）\n4️⃣ 点击第二个方向（红球走第2步）\n5️⃣ ……以此类推，直到步数用完或红球死亡\n\n[color=#FFD700]每步之后都可以重新评估局势，这是红球最大的优势！[/color]"
			},
			{
				"emoji": "warn",
				"text": "[color=#FF4444]⚠️ 红球的注意事项[/color]\n\n• 每一步撞到人后，红球自己会[b]停下[/b]，被撞者获得剩余步数继续走\n• 如果某一步导致红球出界 → 立即死亡，后续步数作废\n• 红球的移动不会触发绿球的推挤（推挤是移动停止后的效果）\n• 红球不会生成蓝球随从\n\n精确计算每一步的路径，是红球玩家的必修课！"
			},
			{
				"emoji": "tip",
				"text": "[color=#FFD700]💡 红球的高阶技巧[/color]\n\n• [b]绕障碍[/b]：敌人挡路？绕过去！这是红球独有的能力\n• [b]精确撞击[/b]：用最后一步精准撞到角落里的敌人\n• [b]折返战术[/b]：走两步撞A→折返撞B→再折返，一个人打多个\n\n红球的灵活性是其他弹珠无法比拟的。善用每一步！"
			},
		]
	},
	# ── 第5章：黑球（干扰） ──
	{
		"title": "黑球·隔山打牛",
		"icon": "⚫",
		"color": "#888888",
		"summary": "掌握黑球的强制移动与风险控制",
		"cards": [
			{
				"emoji": "thinking",
				"text": "[color=#888888][b]黑球（干扰者）[/b][/color] 是战场上的指挥官。\n\n它自己 [b]不能主动移动[/b]（被封印了！），但有一个独特的能力：\n\n[b]强制命令一个敌方弹珠移动！[/b]\n\n操作流程：\n1️⃣ 选中黑球\n2️⃣ 点击一个敌方弹珠作为目标\n3️⃣ 点击目标弹珠附近的一个大致方向\n4️⃣ 系统随机确定实际方向和力度，强制敌人移动"
			},
			{
				"emoji": "surprised",
				"text": "黑球的随机性：\n\n🔹 [b]方向随机偏移[/b]：你选的方向 ±60°（共3个方向），等概率随机\n   比如你选「东」，实际可能是东、东南、东北之一\n\n🔹 [b]力度随机[/b]：2格 或 3格，等概率随机\n\n⚠️ 这意味着黑球有 [b]运气成分[/b]！\n可能恰好把敌人推出界（完美！）\n也可能把敌人推到安全位置（尴尬……）"
			},
			{
				"emoji": "tip",
				"text": "[color=#FFD700]💡 降低翻车概率的策略[/color]\n\n• [b]选空旷方向[/b]：如果敌人三面都是边界，随便偏哪个方向都可能出界\n• [b]瞄准边线附近的敌人[/b]：它们离边界越近，被推出界的概率越大\n• [b]让敌人撞自己人[/b]：强制敌人移动去撞它的队友，制造内讧\n\n黑球的力量在于 [b]打乱对手的阵型[/b]，不一定要直接杀人。把关键敌人从好位置赶走，就是胜利！"
			},
		]
	},
	# ── 第6章：黄球（牺牲增益） ──
	{
		"title": "黄球·牺牲与继承",
		"icon": "🟡",
		"color": "#FFDD00",
		"summary": "掌握黄球的死亡增益与强化选择",
		"cards": [
			{
				"emoji": "neutral",
				"text": "[color=#FFDD00][b]黄球（牺牲者）[/b][/color] 是战场上最悲壮的角色。\n\n它的作用……就是 [b]送死[/b]。\n\n别难过！黄球死亡时，会触发一个强大的效果：\n\n[b]选择一个存活的己方弹珠（不能是白球或另一个黄球），赋予它永久增益！[/b]\n\n一命换一个全队永久Buff，值不值？你自己判断。"
			},
			{
				"emoji": "thinking",
				"text": "[color=#FFD700]四种增益效果[/color]（选择目标时决定）：\n\n🔵 [b]给蓝球[/b]：「随从安全」\n   随从出界不再导致蓝球本体死亡！彻底消除蓝球的最大弱点。\n\n🟢 [b]给绿球[/b]：「推挤范围+1」\n   推挤范围从相邻1格扩展到2格，范围越大越恐怖。\n\n🔴 [b]给红球[/b]：「步数上限+1」\n   最大移动步数从4变成5（可叠加多次）。\n\n⚫ [b]给黑球[/b]：「精确距离」\n   强制移动的格数固定为3（不再随机2或3），消除运气成分。"
			},
			{
				"emoji": "encourage",
				"text": "增益可以叠加！多个黄球死亡，可以给同一个弹珠叠多层Buff。\n\n比如两个黄球都给红球 → 红球可以走6步！\n\n但如果被强化的弹珠后来死了，增益就没了（不继承给变色白球）。\n\n[color=#FFD700]黄球的移动步数有±1的随机波动（1~5 ±1），所以它自己也不太稳定。[/color]"
			},
			{
				"emoji": "proud",
				"text": "[color=#FFD700]💡 黄球使用哲学[/color]\n\n黄球的核心问题是：[b]什么时候送死？[/b]\n\n• 太早 → 增益目标可能后面死掉，白费\n• 太晚 → 可能来不及发挥增益效果\n• 主动送死 → 浪费一个回合但获得永久Buff\n• 被迫死亡 → 不亏（反正要死了）但可能没选到最优目标\n\n[b]最好的时机：当你确定增益目标会存活很久，且增益能立即发挥作用的时候。[/b]"
			},
		]
	},
]

# ── UI 节点引用 ──
@onready var rich_text_label: RichTextLabel = $BotBubble/RichTextLabel
@onready var prev_button: Button = $PrevButton
@onready var next_button: Button = $NextButton
@onready var skip_button: Button = $SkipButton
@onready var sprite: Sprite2D = $Sprite
@onready var chapter_title_label: Label = $ChapterTitleLabel
@onready var chapter_grid: GridContainer = $ChapterGrid
@onready var bot_emoji_label: Label = $BotEmojiLabel
@onready var progress_bar: ProgressBar = $ProgressBar

var current_chapter: int = 0      # 当前章节索引
var current_card: int = 0         # 当前对话卡片索引
var in_chapter_select: bool = true  # 是否在章节选择界面

func _ready():
	# 初始化UI引用检查
	if not chapter_title_label:
		# 兼容旧的场景结构（没有新节点时创建）
		_create_extra_ui_nodes()

	# 加载TutorialManager中的进度
	_sync_progress_from_manager()

	# 默认显示章节选择
	_show_chapter_select()

	# 连接按钮信号（如果还没连接）
	if not prev_button.pressed.is_connected(_on_prev_button_pressed):
		prev_button.pressed.connect(_on_prev_button_pressed)
	if not next_button.pressed.is_connected(_on_next_button_pressed):
		next_button.pressed.connect(_on_next_button_pressed)
	if not skip_button.pressed.is_connected(_on_skip_button_pressed):
		skip_button.pressed.connect(_on_skip_button_pressed)

# 兼容旧场景：动态创建缺少的UI节点
func _create_extra_ui_nodes():
	# 章节标题标签
	chapter_title_label = Label.new()
	chapter_title_label.name = "ChapterTitleLabel"
	chapter_title_label.anchor_left = 0.0
	chapter_title_label.anchor_right = 1.0
	chapter_title_label.offset_top = 10
	chapter_title_label.offset_bottom = 60
	chapter_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	chapter_title_label.add_theme_font_size_override("font_size", 36)
	chapter_title_label.add_theme_color_override("font_color", Color.WHITE)
	add_child(chapter_title_label)

	# Bot 表情标签（大号emoji）
	bot_emoji_label = Label.new()
	bot_emoji_label.name = "BotEmojiLabel"
	bot_emoji_label.anchor_left = 0.0
	bot_emoji_label.anchor_right = 0.0
	bot_emoji_label.offset_left = 20
	bot_emoji_label.offset_top = 80
	bot_emoji_label.offset_right = 100
	bot_emoji_label.offset_bottom = 150
	bot_emoji_label.add_theme_font_size_override("font_size", 48)
	bot_emoji_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(bot_emoji_label)

	# 进度条
	progress_bar = ProgressBar.new()
	progress_bar.name = "ProgressBar"
	progress_bar.anchor_left = 0.1
	progress_bar.anchor_right = 0.9
	progress_bar.offset_top = 910
	progress_bar.offset_bottom = 930
	progress_bar.max_value = 100
	progress_bar.value = 0
	add_child(progress_bar)

	# 章节选择网格
	chapter_grid = GridContainer.new()
	chapter_grid.name = "ChapterGrid"
	chapter_grid.columns = 1
	chapter_grid.anchor_left = 0.15
	chapter_grid.anchor_right = 0.85
	chapter_grid.offset_top = 100
	chapter_grid.offset_bottom = 880
	add_child(chapter_grid)

# 同步TutorialManager中的进度
func _sync_progress_from_manager():
	var tm = _get_tutorial_manager()
	if tm:
		for i in range(TutorialManager.CHAPTER_COUNT):
			if tm.is_chapter_completed(i):
				# 在本地也标记为已完成
				pass  # 进度由 TutorialManager 管理

func _get_tutorial_manager():
	# 尝试获取 TutorialManager autoload
	var tree = get_tree()
	if tree and tree.root:
		return tree.root.get_node_or_null("TutorialManager")
	return null

# ── 章节选择界面 ──
func _show_chapter_select():
	in_chapter_select = true
	current_chapter = -1
	current_card = 0

	if chapter_title_label:
		chapter_title_label.text = "📖 选择教程章节"

	# 隐藏阅读模式元素
	if bot_emoji_label:
		bot_emoji_label.visible = false
	if progress_bar:
		progress_bar.visible = false

	# 显示章节选择网格
	if chapter_grid:
		chapter_grid.visible = true
		_build_chapter_buttons()

	# 调整按钮
	prev_button.visible = false
	next_button.text = "开始游戏"
	next_button.visible = true
	skip_button.visible = true
	skip_button.text = "跳过全部教程"

	# 隐藏弹珠娘图片(章节选择不需要)
	if sprite:
		sprite.visible = false

	# 显示欢迎文本
	if rich_text_label:
		rich_text_label.text = "[font_size=32][center]欢迎来到《六方对弈》训练营！[/center][/font_size]\n\n[font_size=24]请选择一个章节开始学习，或点击「开始游戏」直接进入对战。\n已完成章节会显示 ✅ 标记。[/font_size]"
		rich_text_label.visible = true

# 构建章节选择按钮
func _build_chapter_buttons():
	# 清除旧按钮
	for child in chapter_grid.get_children():
		child.queue_free()

	var tm = _get_tutorial_manager()

	# 每个章节一个按钮
	for i in range(TutorialManager.CHAPTER_COUNT):
		var btn = Button.new()
		btn.custom_minimum_size = Vector2(0, 50)

		var status = ""
		var unlocked = true
		if tm:
			if tm.is_chapter_completed(i):
				status = "  ✅"
			elif not tm.is_chapter_unlocked(i):
				status = "  🔒"
				unlocked = false

		btn.text = "%s  %s%s" % [TutorialManager.CHAPTER_ICONS[i], TutorialManager.CHAPTER_TITLES[i], status]
		btn.add_theme_font_size_override("font_size", 22)
		btn.disabled = not unlocked

		# 用闭包绑定章节索引
		btn.pressed.connect(_on_chapter_button_pressed.bind(i))
		chapter_grid.add_child(btn)

func _on_chapter_button_pressed(index: int):
	_start_chapter(index)

# ── 进入章节阅读 ──
func _start_chapter(index: int):
	in_chapter_select = false
	current_chapter = index
	current_card = 0

	# 切换UI模式
	if chapter_grid:
		chapter_grid.visible = false
	if bot_emoji_label:
		bot_emoji_label.visible = true
	if progress_bar:
		progress_bar.visible = true
	if sprite:
		sprite.visible = true
		# 尝试加载该章节的弹珠娘图片
		_show_chapter_image()

	prev_button.visible = true
	prev_button.text = "← 上一页"
	prev_button.disabled = true  # 第一页不能回退
	next_button.visible = true
	next_button.text = "下一页 →"
	skip_button.visible = true
	skip_button.text = "返回目录"

	# 显示第一张卡片
	_show_current_card()

	# 通知
	chapter_changed.emit(current_chapter)

	# 保存进度到TutorialManager
	var tm = _get_tutorial_manager()
	if tm:
		tm.complete_chapter(current_chapter)

func _show_chapter_image():
	var img_paths = [
		"res://UI/page0.png",  # 白球
		"",                      # 碰撞（无特定图片）
		"res://UI/page1.png",   # 蓝球
		"res://UI/page2.png",   # 绿球
		"res://UI/page3.png",   # 红球
		"res://UI/page4.png",   # 黑球
		"res://UI/page5.png",   # 黄球
	]
	if current_chapter >= 0 and current_chapter < img_paths.size():
		var path = img_paths[current_chapter]
		if path != "":
			var tex = load(path)
			if tex:
				sprite.texture = tex
				sprite.visible = true
				var viewport = get_viewport()
				if viewport:
					var region_size = Vector2(0.35, 0.75) * viewport.get_visible_rect().size
					var tex_size = tex.get_size()
					if tex_size.x > 0 and tex_size.y > 0:
						var scale_factor = min(region_size.x / tex_size.x, region_size.y / tex_size.y)
						sprite.scale = Vector2(scale_factor, scale_factor)
				return

	# 没有图片时显示通用图示
	if sprite and current_chapter == 1:
		# 碰撞章节：尝试显示弹珠娘集合图
		var tex = load("res://UI/b163c6d317906d18affe29d6de91fbbf.png")
		if tex:
			sprite.texture = tex
			sprite.visible = true
			return

	sprite.visible = false

# ── 显示当前对话卡片 ──
func _show_current_card():
	if current_chapter < 0 or current_chapter >= CHAPTERS.size():
		return

	var chapter = CHAPTERS[current_chapter]
	var cards = chapter["cards"]

	if current_card < 0 or current_card >= cards.size():
		return

	var card = cards[current_card]
	var emoji_key = card.get("emoji", "neutral")
	var emoji = EMOJI_MAP.get(emoji_key, "🤖")
	var text = card["text"]

	# 更新Bot表情
	if bot_emoji_label:
		bot_emoji_label.text = emoji

	# 更新章节标题
	if chapter_title_label:
		chapter_title_label.text = "%s  %s" % [chapter["icon"], chapter["title"]]

	# 更新对话框内容（富文本格式）
	if rich_text_label:
		# 添加卡片编号和Bot对话框架
		var total = cards.size()
		var display_text = "[font_size=22]%s[/font_size]\n\n" % text
		display_text += "\n[font_size=16][color=#888888]— Bot教练 · %d/%d —[/color][/font_size]" % [current_card + 1, total]
		rich_text_label.text = display_text

	# 更新进度条
	if progress_bar and cards.size() > 1:
		progress_bar.max_value = cards.size()
		progress_bar.value = current_card + 1

	# 更新按钮状态
	prev_button.disabled = (current_card == 0)

	if current_card >= cards.size() - 1:
		# 最后一张卡片
		next_button.text = "✓ 完成本章"
	else:
		next_button.text = "下一页 →"

	# 更新跳过按钮
	skip_button.text = "返回目录"

# ── 按钮回调 ──
func _on_prev_button_pressed():
	if in_chapter_select:
		return

	if current_card > 0:
		current_card -= 1
		_show_current_card()

func _on_next_button_pressed():
	if in_chapter_select:
		# 在目录界面点"开始游戏"
		_emit_finish()
		return

	var chapter = CHAPTERS[current_chapter]
	var cards = chapter["cards"]

	if current_card < cards.size() - 1:
		# 下一张卡片
		current_card += 1
		_show_current_card()
	else:
		# 章节完成，返回目录
		_show_chapter_select()

func _on_skip_button_pressed():
	if in_chapter_select:
		# 在目录界面点"跳过全部教程"
		_emit_finish()
	else:
		# 在章节阅读中点"返回目录"
		_show_chapter_select()

func _emit_finish():
	# 先尝试发射 signal
	if tutorial_finished.get_connections().size() > 0:
		tutorial_finished.emit()
	else:
		var tree = get_tree()
		if tree and tree.get_root():
			tree.change_scene_to_file("res://main.tscn")
