# AGENT.md — 互动性教程系统（已实现）

> 最后更新：2026-07-28

---

## 一、架构概览

```
menu.tscn
  → Tutorial.tscn（章节选择界面）
     ├── 点击章节 → tutorial_game.tscn（教程棋盘，专用场景）
     │                 └── Esc/完成 → Tutorial.tscn
     └── 点击跳过 → main.tscn（正常游戏，无教程叠加层）
```

### 核心文件

| 文件 | 职责 |
|------|------|
| `coding/UI/Tutorial.gd` | 章节选择界面（7个按钮 + 跳过） |
| `coding/UI/Tutorial.tscn` | 章节选择场景布局 |
| `coding/UI/GameUI.tscn` | **预置UI节点树**（CanvasLayer + 所有Label/Panel/Button） |
| `coding/UI/UI.gd` | UI逻辑脚本，`@onready`引用场景节点 |
| `coding/TutorialManager.gd` | Autoload：章节定义、步骤数据、进度追踪 |
| `coding/GameManager.gd` | 教程状态机：步骤验证、视觉提示、失败处理 |
| `coding/hex_grid_2d.gd` | 方向高光系统（六边形着色 + 完整路径预览） |
| `coding/hex_grid_drawer.gd` | 棋盘绘制（填充六边形） |
| `coding/BoardInitializer.gd` | 7个教学关卡的棋盘预设 |
| `coding/main.tscn` | 正常游戏场景（含Background + GameUI子节点） |
| `coding/tutorial_game.tscn` | 教程专用场景（含Background + GameUI子节点） |

---

## 二、教程流程

### 章节选择 → 棋盘教学

1. 玩家在 Tutorial.tscn 选择章节 → `TutorialManager.active_chapter = index`
2. 跳转 **tutorial_game.tscn** → `GameManager._ready()` → `_check_tutorial_mode()` 检测活跃章节
3. 创建教程棋盘（`BoardInitializer.create_tutorial_board`）
4. 跳过选珠阶段，直接开始回合
5. 每步显示 Bot 消息 → 等玩家操作 → 验证 → 推进
6. 全部步骤完成 → `call_deferred("exit_tutorial_mode")` → 返回 Tutorial.tscn

### 步骤类型

| wait 值 | 触发条件 |
|---------|---------|
| `select_marble` | 玩家点击己方弹珠 |
| `select_direction` | 玩家点击相邻方向 |
| `select_power` | 玩家按数字键选力度 |
| `select_direction_toward_enemy` | 同 select_direction |
| `collision_done` | 移动完成（发生碰撞） |
| `enemy_out_of_bounds` | 敌人死亡 或 移动完成 |
| `red_step` | 红球每步方向选择 |
| `black_select_target` | 黑球选择敌方目标 |
| `black_select_direction` | 黑球选择大致方向 |
| `yellow_gain` | 黄球增益目标选择 |
| `auto` | 延迟2.5秒自动推进 |
| `free_play` | 显示消息 + 标记章节完成，保持tutorial_mode让Esc可用 |

---

## 三、方向高光系统（六边形着色）

选中弹珠后，每个方向显示**完整移动范围**（普通球5格，红球1格）。

### hex_grid_2d.gd API

```gdscript
# 高亮弹珠周围6个方向的完整路径（带渐变，max_steps=5 for 普通，1 for 红球）
highlight_neighbors(hex: Vector2, max_steps: int = 5, col: Color)

# 高亮指定方向路径（力度预览，渐淡效果）
highlight_path(hex: Vector2, direction: int, steps: int, col: Color)

# 高亮任意格子集合（教程标敌人/目标位置）
highlight_cells(cells: Array, col: Color)

# 清理所有方向高光
clear_dir_highlights()
```

### 调用时机

- `select_marble()` → `highlight_neighbors(hex, steps_preview)` — 常驻
- `select_direction()` → `highlight_path(hex, dir, 5, ...)` — 显示5格范围
- `execute_move()` → `clear_dir_highlights()` — 移动时清除
- `start_turn()` → `clear_dir_highlights()` — 新回合清除
- `red_append_direction()` → `highlight_neighbors(hex, 1)` — 红球每步刷新

### 渲染方式

- 高亮格子用 `_draw_hex_highlight()` 绘制：**填充六边形 + 亮色描边**
- 连线用 `draw_line()` 细线连接相邻格子

---

## 四、教程步骤数据

每个步骤的字段：

```gdscript
{
    "msg": "Bot对话内容（支持\\n换行）",
    "wait": "操作类型（见上表）",
    "hint": "视觉提示类型（可选）",
    "target": 目标值（select_power时表示期望力度）,
}
```

### 视觉提示类型

| hint 值 | 效果 |
|---------|------|
| `glow_marble` | 高亮首个己方弹珠的6个邻居格 |
| `highlight_neighbors` | 高亮已选弹珠的邻居 |
| `highlight_enemy` | 红色高亮所有敌方弹珠 |
| `show_power_path:N` | 路径预览N格 |
| `highlight_direction:D` | 方向D的单格绿色高亮 |
| `highlight_teammates` | 金色高亮可增益队友 |
| `highlight_target_cell` | 绿色高亮目标位置（绿球） |

---

## 五、失败处理

- 玩家弹珠死亡 → `_restart_tutorial_step()` → 显示"哎呀！弹珠掉出棋盘了……"→ `call_deferred("_do_restart_tutorial")` 重建棋盘
- 敌方弹珠死亡 → `_try_advance_tutorial("enemy_died")` → 如匹配 `enemy_out_of_bounds` 步骤则推进

---

## 六、退出机制

- **Esc 键** → `GameManager._input()` → `exit_tutorial_mode()` → 清棋盘 → 跳转 `Tutorial.tscn`
- UI 消息始终显示 "按 Esc 退出教程"
- 教程完成后自动 `call_deferred("exit_tutorial_mode")` 返回目录

---

## 七、章节棋盘预设

`BoardInitializer.create_tutorial_board(chapter, hex_grid)`：

| 章节   | 棋盘布局                    |
| ---- | ----------------------- |
| 0 白球 | 1个白球在(0,0)，无敌人          |
| 1 碰撞 | 白球(-3,0) + 敌方白球(-1,0)   |
| 2 蓝球 | 蓝球(0,0) + 2个敌方白球在两侧     |
| 3 绿球 | 绿球(0,0) + 3个敌方白球三角围绕    |
| 4 红球 | 红球(-2,0) + 3个散落敌方白球     |
| 5 黑球 | 黑球(-3,0) + 远处敌方目标(3,0)  |
| 6 黄球 | 黄球(-1,0) + 蓝球/红球队友 + 敌方 |

---

## 八、场景文件规范

**禁止程序化创建节点**。所有节点树必须在 `.tscn` 场景文件中预置：

- `Menu.tscn` → 主菜单
- `Tutorial.tscn` → 章节选择
- `main.tscn` → 正常游戏（Background + HexGrid2D + GameUI + InputHandler）
- `tutorial_game.tscn` → 教程游戏（同上结构，复用 GameManager.gd）
- `UI/GameUI.tscn` → UI 面板（CanvasLayer + 所有 Label/Panel/Button）

加载方式：`load("res://xxx.tscn").instantiate()` 或场景文件中 `instance=ExtResource(...)`。
