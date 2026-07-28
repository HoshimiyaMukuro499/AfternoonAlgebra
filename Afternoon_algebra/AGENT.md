# AGENT.md — 六方对弈项目指南

> 最后更新：2026-07-28
> 给下一任 Claude 的交接文档

---

## 一、场景导航流程

```
menu.tscn (主菜单，选游戏模式)
  ↓
Tutorial.tscn (章节选择)
  ├── 点击章节 → tutorial_game.tscn (教程对战)
  │                 └── Esc/通关 → Tutorial.tscn
  └── 点击跳过 → main.tscn (正常对战)
```

### 两种游戏场景的区别

| | `main.tscn` | `tutorial_game.tscn` |
|---|---|---|
| 用途 | 正常 PvP/PvAI 对战 | 教程章节 |
| 流程 | 选珠布阵 → 对战 | 直接布好棋盘 → Bot引导 |
| GameManager 行为 | `_check_tutorial_mode()` 返回 false | `_check_tutorial_mode()` 返回 true |
| 节点结构 | Background + HexGrid2D + HexGridDrawer + InputHandler + GameUI | 同左 |

两个场景的根节点都是 `Node2D` 挂载 `GameManager.gd`，子节点结构完全一样，区别仅在于 TutorialManager.autoload 的 `active_chapter` 是否 >= 0。

---

## 二、核心文件地图

| 文件 | 职责 | 注意事项 |
|------|------|---------|
| `coding/GameManager.gd` | 游戏主控：回合、选珠、移动、教程、AI | **巨大文件，修改要小心缩进** |
| `coding/UI/UI.gd` | UI 面板逻辑，`@onready` 引用场景节点 | **不要用 `Node.new()` 创建节点** |
| `coding/UI/GameUI.tscn` | UI 节点树预置场景 | Godot 自动生成 UID，**不要手写 UID** |
| `coding/UI/Tutorial.gd` | 章节选择界面 | 点击章节 → `tutorial_game.tscn`；跳过 → `main.tscn` |
| `coding/TutorialManager.gd` | Autoload：7章步骤数据 + 进度 | `mark_completed()` 会解锁下一章 |
| `coding/hex_grid_2d.gd` | 六边形棋盘 + 高光系统 | 高光用 `_draw_hex_highlight()` 填充六边形+描边 |
| `coding/hex_grid_drawer.gd` | 棋盘底色绘制 | 配色为深灰蓝调 |
| `coding/BoardInitializer.gd` | 教程棋盘预设 + 弹珠创建 | `create_tutorial_board(chapter)` |
| `coding/InputHandler.gd` | 鼠标/键盘输入 → GameManager | **`game_manager = get_parent() as GameManager`** |
| `coding/Marble2D.gd` | 弹珠基类：移动、碰撞、死亡、阵营标记点 | `update_label()` 现在画 ● 而非 R1/R2 |
| `coding/main.tscn` | 正常游戏场景 | 含 Background/HexGrid/GameUI/InputHandler |
| `coding/tutorial_game.tscn` | 教程游戏场景 | 结构同 main.tscn |
| `coding/menu.gd` | 主菜单 | 设 `GameModeManager.mode` → 跳 Tutorial.tscn |

---

## 三、配色参考

### 棋盘
```
hex_grid_drawer.gd:
  fill_color  = Color(0.22, 0.22, 0.27, 0.5)   # 深灰蓝底色
  grid_color  = Color(0.42, 0.42, 0.47, 0.7)   # 网格线
  line_width  = 1.2
```

### 高光（hex_grid_2d.gd 默认值）
```
highlight_neighbors:  Color(0.3, 0.7, 1.0, 0.5)    # 蓝色方向预览
highlight_path:       Color(0.3, 0.8, 1.0, 0.55)   # 蓝色路径
highlight_cells:      Color(1.0, 0.45, 0.3, 0.55)  # 橙色敌方格
```

### 教程视觉提示（GameManager.gd `_show_tutorial_visuals()`）
```
glow_marble:          Color(0.4, 0.75, 1.0, 0.45)  # 蓝色弹珠高亮
highlight_neighbors:  Color(0.4, 0.85, 1.0, 0.5)   # 蓝色邻居格
highlight_enemy:      Color(1.0, 0.4, 0.25, 0.55)  # 橙红敌方
highlight_direction:  Color(0.3, 1.0, 0.4, 0.6)    # 绿色方向提示
highlight_teammates:  Color(1, 0.9, 0.15, 0.55)    # 金色队友
```

### 可放置区域（hex_grid_2d.gd `draw_available_positions()`）
```
红方: Color(1.0, 0.75, 0.3, 0.30)   # 暖金色
蓝方: Color(0.35, 0.7, 1.0, 0.30)   # 天蓝色
```

### UI 文字
```
"蓝方" 文字: Color(0.35, 0.55, 1.0)  # 浅蓝（不是纯蓝 Color.BLUE）
"红方" 文字: Color.RED               # 纯红
```

---

## 四、教程系统

### 章节数据
7 个章节定义在 `TutorialManager.gd` 的 `CHAPTER_STEPS` 数组中。每个步骤 `{msg, wait, hint?, target?}`。

### 步骤匹配
`GameManager._try_advance_tutorial(action, data)` → match `wait` 字段：

| wait 值 | 触发 action | 备注 |
|---------|------------|------|
| `select_marble` | `marble_selected` | |
| `select_direction` / `select_direction_toward_enemy` | `direction_selected` | |
| `select_power` | `power_selected` | 有 `target` 时需 `data == target` |
| `collision_done` / `enemy_out_of_bounds` | `move_complete` 或 `enemy_died` | 每次回合结束都会触发 `move_complete` |
| `red_step` | `red_step_done` | |
| `black_select_target` | `black_target_selected` | |
| `black_select_direction` | `black_direction_selected` | |
| `yellow_gain` | `yellow_gain_done` | |
| `auto` | 不匹配，延迟 2.5s 自动推进 | |
| `free_play` | 不推进 | 标记完成，保持 `tutorial_mode=true` |

### 教程完成流程
```
_advance_tutorial_step() → 检测所有步骤完成 →
  mark_completed(chapter) → 解锁下一章 →
  SceneTreeTimer(1.5s) → exit_tutorial_mode() →
  清棋盘 → change_scene("Tutorial.tscn")
```

### Esc 退出也会解锁
`exit_tutorial_mode()` 开头会调用 `mark_completed(tutorial_chapter)`，确保 Esc 退出也能解锁下一章。

---

## 五、已知陷阱 & 注意事项

### 1. 绝对不要手写 UID
`GameUI.tscn` 的 Godot 自动 UID 是 `uid://tuungj8a6emi`。**永远不要编造 UID**。如果在 `.tscn` 文件中引用其他场景/脚本，要么用 path-only 引用，要么等到 Godot 打开场景后复制它自动生成的 UID。

### 2. 缩进是 Tab，不是空格
这个项目的 `.gd` 文件全部用 **Tab** 缩进。`Edit` 工具经常因为空格/Tab 不匹配而失败。复杂修改用 `sed` 直接操作文件更可靠。

### 3. 不要用 `Node.new()` 创建节点
所有 UI 节点在 `GameUI.tscn` 中预置。`GameManager._ready()` 里只做 `ui = get_node_or_null("GameUI")`，不再创建 CanvasLayer/ColorRect 等。

例外：`_postpone_finish_timer`（回合结束延迟 Timer）仍在代码中 `Timer.new()` 创建——这是临时节点，不需要放在场景里。

### 4. `InputHandler` 的 game_manager 获取
旧代码 `get_node_or_null("/root/Node2D")` 会返回 null（因为根节点现在叫 `Game`/`TutorialGame`）。正确方式：`get_parent() as GameManager`，因为 InputHandler 是场景根的直接子节点。

### 5. `_logging_active` 守卫 `_on_marble_died`
`_on_marble_died()` 第一行检查 `if not _logging_active: return`。必须确保 `_start_move_logging()` 在 `execute_move()` 开头被调用，否则死亡事件会被忽略，教程步骤不会推进。

### 6. `call_deferred` 不可靠
在深层信号回调链中 `call_deferred("method")` 可能不触发。改用 `get_tree().create_timer(delay).timeout.connect(method)` 更可靠。

### 7. UI 消息覆盖问题
`UI._connect_gm()` 用 `call_deferred` 延迟执行，**不要**在里面手动调用 `_on_state_changed()`——这会在教程模式中把 Bot 对话覆盖成"请点击己方弹珠"。只连接 `state_changed` 信号即可，教程消息由 `_show_tutorial_step_msg()` 设置，正常游戏由 `start_turn() → state_changed.emit()` 触发。

### 8. `finish_setup_phase()` 不再显示教程叠加层
旧代码在布阵完成后调用 `show_tutorial()` 加载 `Tutorial.tscn` 作为子节点，然后 `_on_tutorial_finished()` 又 `change_scene_to_file("res://main.tscn")`，造成无限循环。**已删除 `show_tutorial()` 和 `_on_tutorial_finished()` 两个函数**。布阵完成直接 `start_turn()`。

### 9. 弹珠阵营标记
`Marble2D.update_label()` 现在显示彩色圆点 **●**（红方红色、蓝方蓝色），不再显示 R1/R2 编号。`label_index` 设为 1 即可触发显示。

### 10. UNUSED_PARAMETER 警告
基类抽象方法（`MoveStrategyBase.execute()`、`Marble2D.on_before_move()` 等）的参数必须加 `_` 前缀。Godot 4 会对未使用参数报警告。

---

## 六、修改文件时的手顺

1. **改场景** → 直接编辑 `.tscn` 文本文件，但 UID 要让 Godot 自动生成
2. **改脚本** → 注意 Tab 缩进，复杂修改优先用 `sed`
3. **改颜色** → 先在 `hex_grid_2d.gd`（高光默认值）或 `hex_grid_drawer.gd`（棋盘底色）里找
4. **改教程步骤** → `TutorialManager.gd` 的 `CHAPTER_STEPS`
5. **改 UI 布局** → 编辑 `GameUI.tscn`（节点结构）和 `UI/UI.gd`（逻辑）
6. **改完就 commit** → 每次改完立即提交，commit message 用中文描述改动

---

## 七、Git 提交历史摘要

```
cf0419d feat: 弹珠上显示阵营标记点 ●
86ef75a fix: 恢复被误删的 setup_remaining_marbles 条件判断
5ccd6fc chore: 删除弹珠标号、阵型展示文字和等待、棋盘底色调亮7%
4db64cb fix: Esc退出解锁下一关 + 高亮颜色提亮 + 可放置区域改暖金色
edc2731 fix: 教程完成后用 SceneTreeTimer 替代 call_deferred
e6172a0 fix: 修复教程文字消失 + UID不匹配 + 棋盘配色调亮
a3644c1 fix: 修复 InputHandler 空指针 + 所有 UNUSED_PARAMETER 警告
0195bb6 docs: 更新AGENT.md反映场景分离重构
a55a89d refactor: 教程场景分离 + UI场景化 + 高亮六边形改造
9e73e28 fix: 修复 UNUSED_PARAMETER 警告
```
