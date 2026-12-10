# Code Review — 缩圈机制(Shrink Ring)

> 两轴独立评审结果,供下次查看与逐条改进。改完一条勾一条并在“处理”列记 commit。

## 元信息

| 项 | 值 |
|---|---|
| 日期 | 2026-09-06 |
| 仓库 / 分支 | `AfternoonAlgebra` @ `main`(HEAD `f954f2c`,与 origin/main 同步) |
| 审阅范围 | `git diff 8d5684a...HEAD`(4 个提交) |
| 提交 | `059c645` feat 缩圈机制 → `bf9223b` / `8ebb130` / `f954f2c`(缩进/解析/边界修复) |
| 改动文件 | `Afternoon_algebra/coding/GameManager.gd`、`Afternoon_algebra/coding/hex_grid_2d.gd` |
| 规范源 | `Afternoon_algebra/AGENT.md`(§五 已知陷阱) + Fowler 代码异味基线 |
| Spec 源 | feat `059c645` 提交正文 |
| 状态 | ⬜ open(两条线结论独立,未跨轴合并排序) |
| 行号 | 基于当前工作树,改动后可能位移 |

---

## Standards 轴

### 文档规范违规(AGENT.md §五)
✅ **无。** Tab 缩进全合规(§五.2);未引入手写 UID / `Node.new()` / `call_deferred`(§五.1/3/6);新函数无未用参数(§五.10);教程 `tutorial_mode` 门控与双场景设计一致(§一)。

### 代码异味(judgement calls)

#### `hex_grid_2d.gd`

- [ ] **S1 · Speculative Generality(死代码)** — `get_effective_radius()`(~L156)、`is_in_dead_zone()`(~L160)新增但全仓库**零调用**。`is_in_dead_zone` 恰是缩圈杀珠所需谓词,应使用而非闲置。
  - 处理:
- [ ] **S2 · Mysterious Name** — `new_dead_d`(~L167)是标量环索引(注释“D 值”),却像 `new_dead` 列表的兄弟,且易与 GameManager 同名局部 `new_dead` 混淆。建议改名,如 `new_dead_ring`。
  - 处理:
- [ ] **S3 · Duplicated Code(轻度,同模块)** — 死区判定写了三种:`is_out_of_bounds` 逐轴式(~L23)、`is_in_dead_zone` 立方体 D 式(~L161)、`apply_shrink` 的 `d == new_dead_d` 扫描(~L174)。收敛为一种。
  - 处理:
- [ ] **S4 · Duplicated Code** — 手写 `Color(1.0, 0.25, 0.25, 0.7)` 边框(~L211),与 `dead_zone_color` 字段(~L87)重复,应引用字段。
  - 处理:

#### `GameManager.gd`

- [ ] **S5 · Feature Envy / Duplicated Code(最重)** — `_apply_zone_shrink`(~L939–947)用 `O(所有弹珠 × new_dead)` 暴力扫描 + `int(hex.x)==int(dead.x)` 直取 hex_grid 坐标表示重推死区归属;而 hex_grid 已持有 `dead_zone_cells`/`is_in_dead_zone()`。杀珠过滤应收归棋盘模块或改调 `hex_grid.is_in_dead_zone()`。
  - 处理:
- [ ] **S6 · Feature Envy** — ~L949 `hex_grid.grid_radius - hex_grid.shrink_level + 1` 越过两个 hex_grid 字段重算 `apply_shrink` 已算过的环。“哪一环变死区”应由收缩方返回/持有。
  - 处理:
- [ ] **S7 · Duplicated Code** — 胜利判定 `var winner=_check_victory(); if winner!=-1: _on_victory(winner)` 出现两处:旧 ~L724–727 与新增 ~L957–961,且 `tutorial_mode` 守卫写法不一。抽 `_resolve_victory()`。
  - 处理:
- [ ] **S8 · 魔法数** — 缩圈节奏 `20` / `6`(~L926–928)为未命名字面量;L949 消息复述环运算。提取具名常量/让消息使用返回值。
  - 处理:

---

## Spec 轴

### (a) 缺失 / 未完全实现
✅ **无。** 全部 spec 项已落地:字段;`is_out_of_bounds()` 用 `grid_radius - shrink_level`;`apply_shrink()` 杀 `D == grid_radius - shrink_level` 环(先增后判,无 off-by-one);`_draw()` 红死区底层绘制;`clear_dead_zones()`;触发在 `_continue_finish_turn`、`not tutorial_mode` 门控;`_apply_zone_shrink()` 顺序=缩圈→杀珠→UI→胜利检查;`start_setup_phase()` 重置。

### (b) 未被要求(scope creep)

- [ ] **P1 · 死 API** — `hex_grid_2d.gd:156 get_effective_radius()`、`:160 is_in_dead_zone()` 无人调用(spec 未要求)。删,或(推荐)让 S1/S5 用起来。
  - 处理:
- [ ] **P2 · 冗余门控(无害)** — 教程门控施加两次(触发点 + `_apply_zone_shrink` 内部)。可保留,若要清理则去掉内层。
  - 处理:

### (c) 实现存疑 / 值得挑战

- [ ] **P3 · 缩圈杀珠走完整 `die()` 副作用链(最重)** — spec 仅说“杀死死区弹珠+UI+胜利检查”,但 `marble.die()` 会使死区黄珠触发 `yellow_marble.on_death()` → `notify_yellow_death()` 置 `_pending_yellow_gain`,控制流落入 `YELLOW_GAIN_PICKING`(给被灭阵营发 buff),白方队友变色。环境击杀是否应发 buff,需设计审定。
  - 处理:
- [ ] **P4 · 触发奇偶性不对称** — `(turn_number-20)%6==0` 在 `_continue_finish_turn`(行动方回合末)检查;回合归属由随机先手固定 → 某色总在缩圈前走最后一步、另一色总先踏入缩圈后棋盘。spec 未考虑。
  - 处理:
- [ ] **P5 · 渲染器不感知缩圈** — `hex_grid_drawer.gd` 仍按 `grid_radius` 全盘填色/描边,忽略 `shrink_level`;死区保留棋盘底纹;红遮罩相对该 drawer 节点的实际 z 序未能从 diff 确认。
  - 处理:

---

## 下次如何更新

- **查看/更改**:直接在本文勾选;每项“处理:”行写解决方式与 commit SHA。
- **复查**:改完后重跑
  `git -C "D:/Files/AfternoonAlgebra" diff 8d5684a...HEAD`
  或换新基准;两轴报告将反映修复状态。
- 两轴故意不合并排序:可能“规范全过但功能错”或反之,分开看。
