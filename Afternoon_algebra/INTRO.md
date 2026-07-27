# INTRO.md — 项目结构观察报告

> 最后更新：2026-07-28
> 项目：《六方对弈：弹珠碰撞战》
> 引擎：Godot 4.x (GDScript)

---

## 一、目录结构

```
Afternoon_algebra/
├── AGENT.md                          # 互动教程系统设计文档
├── INTRO.md                          # 本文件
├── game_rule.md                      # 游戏规则书 v1.2
├── coding/                           # Godot 项目
│   ├── project.godot                 # 入口 scene=menu.tscn, 1920x1080
│   ├── GameManager.gd                # 主控制器（状态机 + 教程状态机）
│   ├── GameModeManager.gd            # Autoload 游戏模式选择
│   ├── MarbleConst.gd.gd             # Autoload 全局常量（枚举、方向）
│   ├── TutorialManager.gd            # Autoload 教程进度 + 步骤数据
│   ├── InputHandler.gd               # 鼠标/键盘 → GameManager
│   ├── BoardInitializer.gd           # 棋盘初始化 + 教程棋盘预设
│   ├── DeathResolver.gd              # 纯函数死亡结算
│   ├── MoveStrategyBase.gd           # 移动策略基类
│   ├── hex_grid_2d.gd                # 六边形棋盘数据 + 方向高光系统
│   ├── hex_grid_drawer.gd            # 棋盘六边形边框绘制
│   ├── Marble2D.gd                   # 弹珠基类（逐格移动、碰撞、轨迹）
│   ├── white_marble.gd               # 白球（变色继承）
│   ├── blue_marble.gd                # 蓝球（随从）
│   ├── green_marble.gd               # 绿球（推挤）
│   ├── red_marble.gd                 # 红球（定向步进）
│   ├── black_marble.gd               # 黑球（强制移动）
│   ├── yellow_marble.gd              # 黄球（牺牲增益）
│   ├── *MarbleHelper.gd              # 各颜色辅助类（5个）
│   ├── *MoveStrategy.gd              # 白球变色策略子类（6个）
│   ├── menu.gd / menu.tscn           # 主菜单
│   ├── main.tscn                     # 游戏主场景（棋盘+UI）
│   ├── UI/
│   │   ├── UI.gd                     # HUD（回合/消息/选珠/教程提示）
│   │   ├── Tutorial.gd              # 章节选择界面
│   │   ├── Tutorial.tscn            # 章节选择场景
│   │   └── *.png                     # 弹珠娘插图
│   ├── ai/                           # AI（Random/Heuristic/MCTS）
│   ├── tests/                        # GUT 单元测试（17个文件）
│   └── addons/gut/                   # GUT 测试框架
└── *.md                              # 策划/会议文档
```

---

## 二、核心架构

### Autoload 单例（3个）

| 名称 | 文件 | 职责 |
|------|------|------|
| `MarbleConst` | `MarbleConst.gd.gd` | 枚举定义（HexDirection, MarbleColor, Camp）+ 常量 |
| `GameModeManager` | `GameModeManager.gd` | 跨场景存储游戏模式（PVP/PVAI/AIVS） |
| `TutorialManager` | `TutorialManager.gd` | 教程章节进度 + 7章步骤数据 + 解锁管理 |

### GameManager 状态机

```
TurnState: IDLE → MARBLE_SELECTED → DIRECTION_SELECTED → EXECUTING
            ↑                                                    ↓
            └────────────── (下一回合) ←──────────────────────────┘

特殊分支:
  MARBLE_SELECTED → RED_DIRECTION_PICKING (红球逐格)
  MARBLE_SELECTED → BLACK_MARBLE_SELECTED → BLACK_TARGET_PICKING
  EXECUTING → YELLOW_GAIN_PICKING (黄球增益)
  EXECUTING → VICTORY
```

### 教程状态机（GameManager 内）

```
_check_tutorial_mode() → 创建棋盘 → start_turn()
  → _show_tutorial_step_msg() → 显示消息 + 视觉提示
  → 等玩家操作 → select_marble/direction/power 等钩子
  → _try_advance_tutorial() → 匹配步骤? → _advance_tutorial_step()
  → 下一消息 → ... → free_play/auto → mark_completed
```

---

## 三、弹珠能力速查

| 颜色 | 移动 | 特性 |
|------|------|------|
| ⚪ 白 | 方向+力度1-5 | 友撞+1步；队友死变色继承 |
| 🔵 蓝 | 方向+力度1-5 | 方向两侧生成2随从；随从出界=本体死 |
| 🟢 绿 | 方向+力度1-5 | 停止后推开相邻6格所有弹珠（不分敌我） |
| 🔴 红 | 步数1-4，每步选方向 | 可折返，每步碰撞立即结算 |
| ⚫ 黑 | 不能主动移动 | 强制敌方移动（方向±60°随机，步数2/3随机） |
| 🟡 黄 | 方向+力度1-5(±1) | 死亡时选队友永久增益（蓝/绿/红/黑各有专属） |

---

## 四、方向高光系统

`hex_grid_2d.gd` 中的通用视觉系统，教程和正式比赛共用：

- **`highlight_neighbors(hex, color)`** — 选中弹珠时高亮6个可走方向
- **`highlight_path(hex, dir, steps, color)`** — 路径预览（渐淡格子+细连线）
- **`highlight_cells(cells, color)`** — 通用格子高亮（教程标敌人/目标）
- **`clear_dir_highlights()`** — 清理所有方向高光

调用点：
- `select_marble()` → `highlight_neighbors()`
- `select_direction()` → `highlight_path()`
- `cancel_selection()` → `clear_dir_highlights()`
- `_show_tutorial_visuals()` → 按 hint 调用对应方法

---

## 五、最近改动记录（git log）

```
c4ba3f4 refactor: 方向高光替代箭头 + 常驻所有模式
9ab1bc6 fix: get_viewport()空值保护
d7835f2 fix: get_viewport()返回null改用accept_event
20e805e fix: 清理_input死代码 + Esc退出提示
00ac275 fix: 修复视觉高亮不更新 + 添加Esc退出教程
f877917 fix: 修复hex_grid_2d.gd缩进错误
2ac6e54 fix: _restart_tutorial_step改为call_deferred
8dfc7b6 feat: 增强教程体验 - Bot对话 + 视觉引导 + 失败处理
7e7e1e3 fix: 修复GameManager教程变量缺失和方法定义丢失
6b88981 fix: 修复教程变量重复和错误缩进
8a94e31 refactor: 重构教程为真实棋盘互动教学模式
```
