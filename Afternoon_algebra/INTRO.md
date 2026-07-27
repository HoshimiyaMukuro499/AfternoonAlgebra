# INTRO.md — 项目结构观察报告

> 观察时间：2026-07-27
> 项目：《六方对弈：弹珠碰撞战》（原《六色弹珠：六边形碰撞战》）
> 引擎：Godot 4.x (GDScript)
> 仓库：https://github.com/HoshimiyaMukuro499/AfternoonAlgebra

---

## 一、总体目录结构

```
Afternoon_algebra/
├── coding/                          # 主 Godot 项目目录
│   ├── project.godot                # 项目配置（入口 scene=menu.tscn, 1920x1080）
│   ├── GameManager.gd               # 游戏主控制器（状态机、回合流程）
│   ├── GameModeManager.gd           # Autoload 单例（存储游戏模式选择）
│   ├── MarbleConst.gd.gd            # Autoload 全局常量（枚举、方向定义）
│   ├── InputHandler.gd              # 鼠标/键盘输入 → GameManager 分发
│   ├── BoardInitializer.gd          # 静态初始化和选珠创建
│   ├── DeathResolver.gd             # 纯函数死亡结算
│   ├── MoveStrategyBase.gd          # 移动策略模式基类
│   ├── HexGrid2D 相关               # 六边形棋盘数据结构
│   ├── HexGridDrawer.gd             # 棋盘绘制节点
│   ├── Marble2D.gd                  # 弹珠基类（逐格移动、碰撞）
│   ├── white_marble.gd              # 白球（遗愿者）— 含变色逻辑
│   ├── blue_marble.gd               # 蓝球（统领者）— 随从系统
│   ├── green_marble.gd              # 绿球（推挤者）— 推挤逻辑
│   ├── red_marble.gd                # 红球（定向者）— 逐格方向选择
│   ├── black_marble.gd              # 黑球（干扰者）— 强制移动
│   ├── yellow_marble.gd             # 黄球（牺牲者）— 死亡增益
│   ├── *MarbleHelper.gd             # 各颜色辅助静态类（5个）
│   ├── *MoveStrategy.gd             # 白球变色用的策略子类（6个）
│   ├── UI/
│   │   ├── UI.gd                    # 游戏内 HUD（回合/消息/选珠面板）
│   │   ├── Tutorial.gd             # 现有教程系统（9 页静态分页）
│   │   ├── Tutorial.tscn           # 教程场景
│   │   └── *.png                    # 弹珠娘插图资源
│   ├── ai/
│   │   ├── AIStrategy.gd           # AI 基类
│   │   ├── RandomAI.gd            # 随机 AI
│   │   ├── HeuristicAI.gd         # 启发式 AI（29.6KB）
│   │   └── MCTS_AI.gd             # 蒙特卡洛树搜索 AI（37.4KB）
│   ├── tests/                       # GUT 单元测试（17 个测试文件）
│   ├── planning/                    # 开发计划文档
│   └── addons/gut/                  # GUT 测试框架
├── game_rule.md                     # 游戏规则书 v1.2
├── *.md                             # 18 个策划/规则/会议文档
└── 代码文件.zip                     # 最近添加的备份
```

---

## 二、核心架构

### 2.1 场景结构

```
menu.tscn (主菜单)
  ├─ 4 个按钮：PvP / 人机对战 / AI对战 / 退出
  └─ → 跳转 Tutorial.tscn 或直接 main.tscn

main.tscn (游戏主场景)
  ├─ GameManager (Node2D) — 核心控制器
  ├─ HexGrid2D — 棋盘数据结构
  ├─ HexGridDrawer — 棋盘绘制
  ├─ InputHandler — 输入处理
  └─ Camera2D + DirectionalLight2D

UI/Tutorial.tscn (教程覆盖层)
  ├─ RichTextLabel — 教程文本
  ├─ PrevButton / NextButton / SkipButton — 导航
  └─ Sprite — 弹珠娘图片
```

### 2.2 状态机（TurnState 枚举）

```
IDLE → MARBLE_SELECTED → DIRECTION_SELECTED → EXECUTING → (回到 IDLE)
                         ↑ 力度 1~5 键盘输入

特殊分支：
  MARBLE_SELECTED → RED_DIRECTION_PICKING (红球逐格方向)
  MARBLE_SELECTED → BLACK_MARBLE_SELECTED → BLACK_TARGET_PICKING → BLACK_DIRECTION_PICKING
  (任意死亡后) → YELLOW_GAIN_PICKING → (回到流程)
  EXECUTING → VICTORY
```

### 2.3 弹珠颜色与能力速查

| 颜色 | 中文名 | 移动方式 | 核心特性 |
|------|--------|----------|----------|
| 白 | 遗愿者 | 方向+力度1-5 | 友撞+1步；队友死亡变色继承 |
| 蓝 | 统领者 | 方向+力度1-5 | 生成2个随从同向移动；随从出界=本体死 |
| 绿 | 推挤者 | 方向+力度1-5 | 停止后推开相邻6格所有弹珠 |
| 红 | 定向者 | 步数1-4，每步可选方向 | 每步后立即碰撞；精确走位 |
| 黑 | 干扰者 | 不能主动移动 | 强制敌方移动（方向±60°随机，步数2/3随机） |
| 黄 | 牺牲者 | 方向+力度1-5（±1随机） | 死亡时给己方弹珠永久增益 |

### 2.4 六边形坐标系统

- **坐标**：轴向坐标 (q, r)，原点在中心
- **方向**：6 个（RIGHT, RIGHT_UP, LEFT_UP, LEFT, LEFT_DOWN, RIGHT_DOWN）
- **边界判定**：立方体坐标 `s = -q-r`，`max(|q|,|r|,|s|) >= 8` 则出界
- **格子大小**：cell_size = 32.0
- **有效格点数**：169 个

### 2.5 设计模式

- **策略模式**：`MoveStrategyBase` 及其 6 个子类，白球变色时切换策略
- **静态辅助类**：Blue/Green/Red/Black/YellowMarbleHelper，代码复用和白球继承
- **纯函数**：DeathResolver 无副作用，便于测试
- **信号驱动**：弹珠碰撞/死亡通过信号通知 GameManager 记录日志

---

## 三、现有教程系统分析

### 3.1 当前位置

- **场景文件**：`coding/UI/Tutorial.tscn`
- **脚本**：`coding/UI/Tutorial.gd`（约 120 行）
- **触发时机**：菜单选择模式后，`GameManager.show_tutorial()` 或 PvP 模式完成选珠后

### 3.2 现有问题

1. **纯文字阅读**：9 页静态文本 + 图片，类似 PPT 翻页，无互动
2. **信息过载**：一次性灌输全部 6 种弹珠规则（共 9 页），新手难以消化
3. **无操作验证**：玩家读完后直接进入正式游戏，没有机会在安全环境中练习
4. **无即时反馈**：没有"做对了"或"做错了"的提示
5. **无分步引导**：没有像"点击白球→选方向→选力度→看到结果"这样的 step-by-step 拆解

### 3.3 现有流程

```
菜单选择模式 → Tutorial.tscn (9页翻页) → 点"开始游戏" → main.tscn
                                                 ↓
                                     GameManager.finish_setup_phase()
                                     也可能调用 show_tutorial()
```

---

## 四、关键交互模式（现有代码中的）

1. **选中弹珠**：点击己方弹珠 → `GameManager.select_marble()` → 弹珠高亮
2. **选方向**：点击相邻格子 → `InputHandler._try_select_direction()` → 确定移动方向
3. **选力度**：键盘 1~5 → `InputHandler._input()` → `GameManager.select_power()`
4. **红球**：先按数字选步数 → 逐格点方向 → 每步实时碰撞
5. **黑球**：点敌方弹珠 → 点大致方向 → 系统随机执行
6. **黄球增益**：死亡后弹出选择 → 点己方非白非黄弹珠 → 施加增益
7. **取消操作**：右键 → `GameManager.cancel_selection()`
8. **UI 消息**：`message_label.text` 实时显示当前操作提示

---

## 五、技术要点

### 5.1 移动系统

- `Marble2D._move_step_by_step(direction, remaining_steps)` 逐格移动
- 碰撞时速度交换：移动方停下，被撞方继承剩余步数
- 每步后检查出界死亡
- 绿球推挤在所有移动完成后同时结算

### 5.2 白球变色系统

- `WhiteMarble.on_teammate_died()` → `change_color()` → 切换 `current_strategy`
- DeathResolver 优先级：未变色白球 > 已变色白球
- 变色后外观切换（不同纹理）

### 5.3 蓝球随从系统

- `BlueMarbleHelper.spawn_followers()` 在垂直于移动方向的 4 个位置中选 2 个
- 随从与本体同向同距移动
- 移动后随从清除；随从出界 = 本体死亡（除非黄球增益保护）

### 5.4 分步测试覆盖

- 17 个测试文件，覆盖弹珠基类、各颜色特性、棋盘、GameManager 流程、死亡结算、UI、AI
- `test_tutorial.gd` 有 17 个测试用例（页数、导航、图片路径）

---

## 六、开发团队与迭代计划

- **4 人团队**：孙浩睿(框架)、朱浩天(特殊机制)、肖云天(UI/交互)、周锦添(规则/AI/测试)
- **3 周迭代**：Demo(白+蓝) → 完整版(6种) → 稳定优化
- **当前状态**：第 3 周 / 后期优化阶段
- **Git 状态**：main 分支，有未提交的会议记录修改
