# test_rl_trainer.gd
# 训练器冒烟测试：短训练能跑完、权重会更新、产物会落盘
extends "res://tests/base_test.gd"

const Trainer = preload("res://ai/rl/RLTrainer.gd")


func test_short_training_run_updates_weights_and_writes_files() -> void:
	var out_dir: String = "res://ai/rl/runs/_gut_test"
	var cfg: Dictionary = {
		"games": 3,
		"max_turns": 60,
		"max_decisions": 120,
		"eval_every": 3,
		"eval_games": 1,
		"report_every": 1,
		"checkpoint_every": 1,
		"seed": 7,
		"out": out_dir,
		"quiet": true,
	}
	var t = Trainer.new(cfg)
	var before: Array = t.policy.get_weights()
	var res: Dictionary = t.run()
	var after: Array = t.policy.get_weights()

	assert_eq(int(res.get("games", 0)), 3, "应完成 3 局")
	var changed: bool = false
	for i in range(before.size()):
		if absf(float(before[i]) - float(after[i])) > 1.0e-10:
			changed = true
			break
	assert_true(changed, "3 局后权重应发生变化")

	var best_path: String = ProjectSettings.globalize_path(out_dir.path_join("best_weights.json"))
	assert_true(FileAccess.file_exists(best_path), "应写出 best_weights.json")
	var metrics_path: String = ProjectSettings.globalize_path(out_dir.path_join("metrics.jsonl"))
	assert_true(FileAccess.file_exists(metrics_path), "应写出 metrics.jsonl")
	var ev: Dictionary = res.get("final_eval", {})
	for key in ["random", "greedy", "best"]:
		assert_true(ev.has(key), "评测应包含 %s" % key)
		var wr: float = float(ev[key]["win_rate"])
		assert_between(wr, 0.0, 1.0, "胜率应在 [0,1]")
