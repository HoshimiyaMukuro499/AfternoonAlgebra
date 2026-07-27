# TutorialManager.gd — Autoload 单例，管理教程进度与状态
# 负责跨场景保存教程完成情况、解锁章节、在游戏中提供上下文提示
extends Node

signal chapter_completed(chapter_index: int)
signal tutorial_mode_changed(active: bool)

# 教程章节定义
const CHAPTER_COUNT: int = 7
const CHAPTER_TITLES: Array[String] = [
	"白球·基础移动",
	"碰撞·动能传递",
	"蓝球·影分身",
	"绿球·推土机",
	"红球·凌波微步",
	"黑球·隔山打牛",
	"黄球·牺牲增益",
]
const CHAPTER_ICONS: Array[String] = [
	"⚪", "💥", "🔵", "🟢", "🔴", "⚫", "🟡"
]
const CHAPTER_COLORS: Array[String] = [
	"#FFFFFF", "#FFD700", "#4488FF", "#44DD44", "#FF4444", "#888888", "#FFDD00"
]

# 已完成的章节索引列表
var completed_chapters: Array[int] = []
# 当前激活的教程模式（在游戏中是否开启了教程覆盖层）
var tutorial_overlay_active: bool = false
# 是否完成了整体教程（所有章节）
var tutorial_all_done: bool = false
# 在游戏中的上下文提示是否已显示过（每种提示只显示一次）
var shown_context_hints: Dictionary = {}

func _ready() -> void:
	pass

# 标记章节为已完成
func complete_chapter(index: int) -> void:
	if index < 0 or index >= CHAPTER_COUNT:
		return
	if index not in completed_chapters:
		completed_chapters.append(index)
		chapter_completed.emit(index)
		# 检查是否全部完成
		if completed_chapters.size() >= CHAPTER_COUNT:
			tutorial_all_done = true

# 检查某章节是否已完成
func is_chapter_completed(index: int) -> bool:
	return index in completed_chapters

# 检查某章节是否已解锁（按顺序解锁，或者之前已完成）
func is_chapter_unlocked(index: int) -> bool:
	if index == 0:
		return true  # 第一章始终解锁
	if is_chapter_completed(index - 1):
		return true
	if is_chapter_completed(index):
		return true  # 已完成的始终可回看
	return false

# 获取下一个未完成的章节（用于"继续"按钮）
func get_next_uncompleted() -> int:
	for i in range(CHAPTER_COUNT):
		if not is_chapter_completed(i):
			return i
	return -1  # 全部完成

# 重置所有教程进度（用于"重新开始教程"）
func reset_all() -> void:
	completed_chapters.clear()
	tutorial_all_done = false
	shown_context_hints.clear()

# 检查某个上下文提示是否已显示
func has_shown_hint(hint_key: String) -> bool:
	return shown_context_hints.get(hint_key, false)

# 标记上下文提示已显示
func mark_hint_shown(hint_key: String) -> void:
	shown_context_hints[hint_key] = true

# 设置教程覆盖层状态
func set_tutorial_overlay(active: bool) -> void:
	tutorial_overlay_active = active
	tutorial_mode_changed.emit(active)
