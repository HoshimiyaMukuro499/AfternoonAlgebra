extends Control

# GameModeManager 已注册为 Autoload，可通过 GameModeManager.mode 访问

func _on_quit_pressed() -> void:
	get_tree().quit()


func _on_start_pressed() -> void:
	# 玩家 vs 玩家 → 直接开始游戏
	GameModeManager.mode = GameModeManager.GameMode.PVP
	get_tree().change_scene_to_file("res://main.tscn")

func _on_ai_start_pressed() -> void:
	# 玩家 vs AI（AI 控制蓝方）
	GameModeManager.mode = GameModeManager.GameMode.PVAI_BLUE
	get_tree().change_scene_to_file("res://main.tscn")

func _on_ai_vs_ai_pressed() -> void:
	# AI vs AI
	GameModeManager.mode = GameModeManager.GameMode.AIVS_AI
	get_tree().change_scene_to_file("res://main.tscn")

func _on_tutorial_pressed() -> void:
	# 新手教程 → 进入教程章节选择
	GameModeManager.mode = GameModeManager.GameMode.TUTORIAL
	get_tree().change_scene_to_file("res://UI/Tutorial.tscn")
