# Tutorial.gd — 章节选择界面（简洁版）
# 选章节 → 设 TutorialManager.active_chapter → 跳 tutorial_game.tscn → 在真实棋盘上互动教学
# 完成/Esc → 返回 menu.tscn
extends Control

signal tutorial_finished

@onready var chapter_list: VBoxContainer = $ChapterList
@onready var title_label: Label = $TitleLabel
@onready var hint_label: Label = $HintLabel
@onready var sprite: Sprite2D = $Sprite

func _ready():
	_build_chapter_buttons()
	var tm = _tm()
	if tm and tm.tutorial_all_done:
		hint_label.text = "🎉 全部完成！选择章节复习，或直接开始游戏"
	else:
		hint_label.text = "💡 完成前一章解锁下一章  ·  教学在真实棋盘上进行"

func _tm():
	var tree = get_tree()
	if tree and tree.root:
		return tree.root.get_node_or_null("TutorialManager")
	return null

func _build_chapter_buttons():
	for c in chapter_list.get_children():
		c.queue_free()

	var tm = _tm()
	for i in range(TutorialManager.CHAPTER_COUNT):
		var row = HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row.custom_minimum_size = Vector2(0, 60)

		var unlocked = true
		var completed = false
		if tm:
			completed = tm.is_completed(i)
			unlocked = tm.is_unlocked(i)

		var btn = Button.new()
		btn.text = "%s  %s" % [TutorialManager.CHAPTER_ICONS[i], TutorialManager.CHAPTER_TITLES[i]]
		if completed:
			btn.text += "  ✅"
		elif not unlocked:
			btn.text += "  🔒"
		btn.add_theme_font_size_override("font_size", 24)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(480, 52)
		btn.disabled = not unlocked
		btn.pressed.connect(_start_chapter.bind(i))
		row.add_child(btn)

		if completed:
			var rp = Button.new()
			rp.text = "🔄"
			rp.tooltip_text = "重新练习"
			rp.custom_minimum_size = Vector2(50, 52)
			rp.add_theme_font_size_override("font_size", 20)
			rp.pressed.connect(_start_chapter.bind(i))
			row.add_child(rp)

		chapter_list.add_child(row)

func _start_chapter(index: int):
	var tm = _tm()
	if tm:
		tm.active_chapter = index
	# 教程章节 → 专用教程游戏场景
	var tree = get_tree()
	if tree and tree.get_root():
		tree.change_scene_to_file("res://tutorial_game.tscn")

func _on_skip_pressed():
	# 跳过教程 → 返回主菜单
	var tree = get_tree()
	if tree and tree.get_root():
		tree.change_scene_to_file("res://menu.tscn")

func _emit_finish():
	# 兼容作为子节点嵌入的情况（旧代码路径）
	if tutorial_finished.get_connections().size() > 0:
		tutorial_finished.emit()
	else:
		var tree = get_tree()
		if tree and tree.get_root():
			tree.change_scene_to_file("res://menu.tscn")
