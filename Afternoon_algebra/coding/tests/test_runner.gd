# test_runner.gd
# GUT 测试运行器配置脚本
# GUT 会自动发现并运行所有 extends GutTest 的测试脚本，
# 此脚本仅作为测试基础设施的完整性检查。
extends "res://addons/gut/test.gd"

func test_test_runner_works() -> void:
	var runner_script = get_script()
	assert_not_null(runner_script, "GUT 应能加载测试运行器脚本")
	assert_true(runner_script.can_instantiate(), "GUT 测试脚本应可实例化")

