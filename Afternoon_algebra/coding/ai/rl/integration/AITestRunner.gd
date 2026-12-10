# Headless AI-vs-AI smoke test runner.
# Usage: godot --headless res://ai/rl/integration/AITestRunner.tscn --fixed-fps 60 --quit-after 7200
extends Node

func _ready() -> void:
	GameModeManager.mode = GameModeManager.GameMode.AIVS_AI
	get_tree().change_scene_to_file.call_deferred("res://main.tscn")
