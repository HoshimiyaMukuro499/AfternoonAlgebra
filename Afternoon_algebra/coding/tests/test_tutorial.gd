# 教程目录测试：覆盖当前章节选择场景，不再依赖已移除的分页界面。
class_name TestTutorial
extends "res://tests/base_test.gd"

const TUTORIAL_SCENE := preload("res://UI/Tutorial.tscn")

var tutorial: Control
var tutorial_manager: Node

func before_each() -> void:
	tutorial_manager = get_node("/root/TutorialManager")
	tutorial_manager.reset_all()
	tutorial = TUTORIAL_SCENE.instantiate()
	add_child(tutorial)
	await get_tree().process_frame

func after_each() -> void:
	if tutorial and is_instance_valid(tutorial):
		tutorial.queue_free()
	tutorial = null
	await get_tree().process_frame
	tutorial_manager.reset_all()

func test_tutorial_scene_is_ready() -> void:
	assert_not_null(tutorial.get_script(), "Tutorial.gd 应随场景加载")
	assert_true(tutorial.is_node_ready(), "教程目录加入场景树后应完成初始化")
	assert_not_null(tutorial.get_node_or_null("ChapterList"), "章节列表节点应存在")
	assert_not_null(tutorial.get_node_or_null("SkipBtn"), "跳过按钮应存在")

func test_chapter_list_matches_manager_definition() -> void:
	var chapter_list: VBoxContainer = tutorial.chapter_list
	assert_eq(chapter_list.get_child_count(), TutorialManager.CHAPTER_COUNT)
	for i in range(chapter_list.get_child_count()):
		var row := chapter_list.get_child(i) as HBoxContainer
		assert_not_null(row, "第 %d 行应为 HBoxContainer" % i)
		var chapter_button := row.get_child(0) as Button
		assert_not_null(chapter_button, "第 %d 章应有选择按钮" % i)
		assert_true(chapter_button.text.contains(TutorialManager.CHAPTER_TITLES[i]))

func test_only_first_chapter_is_initially_enabled() -> void:
	var rows: Array = tutorial.chapter_list.get_children()
	for i in range(rows.size()):
		var chapter_button := rows[i].get_child(0) as Button
		assert_eq(chapter_button.disabled, i != 0, "初始只应开放第0章")

func test_completed_chapter_adds_check_and_unlocks_next() -> void:
	tutorial_manager.mark_completed(0)
	tutorial._build_chapter_buttons()
	await get_tree().process_frame
	var rows: Array = tutorial.chapter_list.get_children()
	var first_button := rows[0].get_child(0) as Button
	var second_button := rows[1].get_child(0) as Button
	assert_true(first_button.text.contains("✅"), "已完成章节应显示完成标记")
	assert_false(second_button.disabled, "完成上一章后应开放下一章")
	assert_true(rows[0].get_child_count() >= 2, "已完成章节应提供重新练习按钮")

func test_chapter_buttons_are_connected_to_navigation() -> void:
	var chapter_button := tutorial.chapter_list.get_child(0).get_child(0) as Button
	assert_gt(chapter_button.pressed.get_connections().size(), 0, "章节按钮应连接到开始流程")

func test_skip_button_uses_skip_handler() -> void:
	var skip_button: Button = tutorial.get_node("SkipBtn")
	assert_true(skip_button.pressed.is_connected(Callable(tutorial, "_on_skip_pressed")))

func test_all_chapters_completed_updates_hint() -> void:
	for i in range(TutorialManager.CHAPTER_COUNT):
		tutorial_manager.mark_completed(i)
	tutorial._ready()
	assert_true(tutorial.hint_label.text.contains("全部完成"))

func test_manager_chapter_definitions_have_steps() -> void:
	for i in range(TutorialManager.CHAPTER_COUNT):
		assert_gt(tutorial_manager.get_steps(i).size(), 0, "每章都应有教学步骤")

func test_invalid_chapter_has_no_steps() -> void:
	assert_true(tutorial_manager.get_steps(-1).is_empty())
	assert_true(tutorial_manager.get_steps(TutorialManager.CHAPTER_COUNT).is_empty())
