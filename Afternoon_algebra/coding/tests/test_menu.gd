# 菜单场景测试：生命周期、可操作入口和信号连接都要来自真实场景。
class_name TestMenu
extends "res://tests/base_test.gd"

const MENU_SCENE := preload("res://menu.tscn")

var menu: Control

func before_each() -> void:
	menu = MENU_SCENE.instantiate()
	add_child(menu)
	await get_tree().process_frame

func after_each() -> void:
	if menu and is_instance_valid(menu):
		menu.queue_free()
	menu = null
	await get_tree().process_frame

func test_menu_scene_ready_and_script_loaded() -> void:
	assert_true(menu is Control, "菜单根节点应为 Control")
	assert_not_null(menu.get_script(), "menu.gd 应随场景加载")
	assert_true(menu.is_node_ready(), "加入场景树后应完成 _ready")

func test_required_menu_buttons_exist() -> void:
	for node_name in ["start", "ai_start", "ai_vs_ai", "tutorial", "quit"]:
		var button = menu.get_node_or_null("VBoxContainer/" + node_name)
		assert_true(button is Button, "%s 应为按钮" % node_name)

func test_menu_handlers_are_bound() -> void:
	var expected = {
		"start": "_on_start_pressed",
		"ai_start": "_on_ai_start_pressed",
		"ai_vs_ai": "_on_ai_vs_ai_pressed",
		"tutorial": "_on_tutorial_pressed",
		"quit": "_on_quit_pressed",
	}
	for button_name in expected:
		var button: Button = menu.get_node("VBoxContainer/" + button_name)
		assert_true(button.pressed.is_connected(Callable(menu, expected[button_name])),
			"%s 应连接到 %s" % [button_name, expected[button_name]])
