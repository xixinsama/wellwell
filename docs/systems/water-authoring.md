# 水域房间作者手册

这份手册写给"自己画房间"的人。作者只需要摆三种水节点，解算器（`WaterField` 一维水柱 / `WaterGrid` 二维格子水）运行时会自己接管：

| 节点 | 干什么 | 什么时候用 |
| :--- | :--- | :--- |
| `WaterSource` | 每秒注入体积，永不枯竭 | 瀑布源头、补水池 |
| `WaterDrain` | 每秒删掉体积 | 瀑布落点、排空池子 |
| `FluidRegion` | 一块矩形初始水体 | 房间开局就该有水的池子 |

> 只想快速摆一个瀑布：看第 1 节；想搞懂单位换算：第 0 节；"放了水源却没水"：第 3、4 节。

## 0. 单位表（先看这张）

体积的单位是 **px²**（一列水的"质量"；液面高度 = 体积 / 列宽，列宽 1px）。所以：

| 字段 | 单位 | 含义 |
| :--- | :--- | :--- |
| `WaterSource.volume_per_second` | px²/秒 | 每秒注入的体积 |
| `WaterSource.radius` | px | 水柱半宽；覆盖 `2*radius+1` 列 |
| 水源的液面上升 | px/秒 | `volume_per_second / (2*radius+1)` |
| `WaterDrain.volume_per_second` | px²/秒 | 每秒抽走的体积 |
| `WaterDrain.size` | px | 矩形；按 `size.x` 列分摊 → 液面 `volume_per_second / size.x` px/秒 |
| `FluidRegion.size_cells` | 格（8px） | 初始水体矩形 |

两个立刻能用的结论：

- `volume_per_second = 88`、`radius = 5` → 11 列 → **液面 8.0 px/秒**，正好一格/秒。想让水涨得快先加体积/秒，不是加半径：半径越大，同样的水摊得越薄。
- 排水闸 `size.x = 16`、`volume_per_second = 4000` → **液面 -250 px/秒**。排水速率必须大于水源，池子才会降。

## 1. 三步造瀑布

1. **摆 `WaterSource`**：放在崖口，`radius` 4~8（半格到一格）。按"想要的液面速度 × 列数"反推体积/秒：想 8px/秒、半径 5 → `8 × 11 = 88`。
2. **摆 `WaterDrain`**：放在瀑布落点，矩形盖住落水范围。`volume_per_second` 至少是水源的 1.2 倍，否则水会越积越多。
3. **需要时才摆 `FluidRegion`**：想让房间开局就有一池水、或让水在远离水源的地方也能积起来，就放一个（`size_cells` 是格数）。只想要一柱水就跳过这步，让水源自带区域（第 3 节）。

## 2. gizmo 怎么读

选中节点后编辑器里直接画出来，不用运行：

- 水源：半透明圆 = 水柱半径，圆心十字 = 出水点，向下小箭头 = 流向；右上三行字：
  - `r=5px (0.6格)`：半径，括号里换算成 8px 的格；
  - `+88/s → 液面 8.0px/s`：每秒注入多少 px²，以及它让这一柱液面每秒涨多少；
  - `灌满全池还需 ~73s`：房间里的 `FluidRegion` 面积 ÷ 体积/秒（不扣墙，只作量级参考）。
- 排水闸：矩形 + 45° 斜线阴影 + 四边向内的箭头；文字是 `16×4px (2.0×0.5格)` 和 `-4000/s → 液面 -250.0px/s`。

这些数字和运行时是同一套公式：`WaterSource.get_level_rise_per_second()`、`get_seconds_to_fill()`、`WaterDrain.get_level_drop_per_second()`。

## 3. `implicit_region_cells`（没有 FluidRegion 也要能成池）

`WaterGrid` 只在房间里有 `FluidRegion`（或别的自带区域的节点）时才启动。一个只放了水源的房间本来什么都不发生——这正是"放了水源却没水"的坑。选中节点时 Inspector 会给出黄色警告。

`WaterSource.implicit_region_cells`（默认 `(0, 24)`）让水源自己当区域：

- `x = 0`：宽度按半径自动（`2*radius+1` px 向上取整到 8px 格）；
- `y`：从水源往下多少格（24 = 192px）；
- `Vector2i.ZERO`：关掉自带区域。

**注意**：和 `FluidRegion` 一样，这个矩形进房时是**被填满**的，不是空水池；它负责让解算器启动并提供一块初始水。

**优先级**：房间里有显式 `FluidRegion` 时，水源的自带区域会被忽略，绝不会重复计体积——现有房间的行为不变。

## 4. 常见坑

| 现象 | 原因 / 修法 |
| :--- | :--- |
| 水源/排水闸完全没反应 | 房间没有 `FluidRegion`；选中节点看 Inspector 的黄色警告，或给水源设 `implicit_region_cells` |
| 水"漏掉"、池子不涨 | 水源在 `FluidRegion` 矩形之外（警告会提示）。把水柱放进区域，或把区域罩住落水点 |
| 水柱像一条细线 | `radius < 8`（不到一格）。至少一格宽（radius 8 → 17 列） |
| 液面涨得比想象慢 | 单位是 px²/秒，不是 px/秒；除以 `2*radius+1` 才是液面速度 |
| 池子永远排不干 | 排水闸的 px²/秒小于水源；按 `size.x` 反推需要的速率 |
| 尺寸改成 0 后没反应 | `size` 有 0 分量，节点永不生效（Inspector 警告） |
| 改了 `implicit_region_cells` 没变化 | 区域只在进房（`bind_room_with_origin`）时读取；改完重新进入房间 |

## 5. 自检命令

```powershell
godot --headless --path . -s res://tests/run_runtime_suite.gd -- --group=world
godot --headless --path . --check-only -s res://addons/fluid_kit/runtime/water/water_source.gd
```

---

# 二：一维水柱（`WaterField`）

示例数值都来自 `water_cascade`（`tools/build_water_cascade.gd` 生成），可以直接对照。

## 1. 模型速览（先理解这三件事）

- 水是**一维高度场**：每 8px 一列，一列只有一个"水面高度"和一个"地面高度"。
- **地面来自地形**：从房间底部往上找，连续实心的那一摞的顶面就是这一列的地面。所以"池底"必须是**一直实心到底部**的一摞砖，不能悬空。
- **模拟范围来自水盆标记**：`WaterField` 只模拟所有 `WaterBasin` 矩形的并集。没有水盆标记的池子根本不会参与模拟。

## 2. 画地形

规则只有一条：**每一层水面下面都要有实心砖撑到房间底部**。

- 高池（A）：`cols 2..12`，从 `row 7` 一直实心到底（`row 22`）。水面在 `row 2`。
- 堰口（A→B）：`col 13`，从 `row 5` 实心到底。它比 A 的池底高 2 格，所以 A 的水必须先涨到 `row 5` 才能漫过去；水柱会自动画在它右侧。
- 中池（B）：`cols 14..25`，`row 12` 实心到底。
- 堰口（B→C）：`col 26`，`row 11` 实心到底（只比 B 的池底高 1 格，这样 B 很快就能漫过去）。
- 低池（C）：`cols 27..38`，`row 19` 实心到底。

注意：

- 池底下面**不要留空气**（比如在 `row 7` 铺一层砖、下面空着）。扫描会一直走到房间底部，悬空的一层砖不会成为"池底"。
- 所有 x 尽量落在 8px 网格上（`col * 8`），否则列会错半格。
- 水面不要贴到房间最上面一行（`row 0` 是边界墙）。

## 3. 初始水体：`WaterBasin`

一个 `WaterBasin` 标记 = 一块初始水：

| 属性 | 含义 |
| :--- | :--- |
| `position` | 水池**左上角**的格子（`col * 8, row * 8`） |
| `size_cells.x` | 水池宽度（格） |
| `size_cells.y` | 初始水深（格，向下数） |
| `surface_offset` | 水面再往下偏移多少 px（可选） |
| `basin_id` | 调试名 |

它的**上边缘就是初始水面**，水会从那里一直填到地形池底：

```
A: position = (2*8, 2*8)   size = (11, 5)   # 11 格宽，水面 row 2，池底 row 7 → 深 40px
B: position = (14*8, 12*8) size = (12, 1)   # 顶部贴在池底 → 初始为空，只用来撑开模拟范围
C: position = (27*8, 19*8) size = (12, 1)   # 同上，空的
```

**空的池子也要放一个贴底的标记**（高度填 1），否则它不在模拟范围里，上池的水落下来也不会有水面。

## 4. 落差水柱的自动规则

`WaterField` 每帧找出所有"相邻两列水面差超过 `waterfall_min_drop`（默认 5px）"的地方，最多同时画 4 根水柱：

- **贴边**：向右流（左侧高）时，水柱的左边缘正好贴着低处水池的左边缘；向左流（右侧高）时，右边缘贴着低处水池的右边缘。
- **加宽**：流量越大（用该列的通量速度估算），水柱越宽，**朝背离堰口的方向**加宽；最宽 3 格（24px）。
- **不越界**：只会占用开放格子，撞到实心砖就停，所以永远不会画到碰撞体上。
- **高度**：就是上下两个水面的真实落差。

所以画地图时不用手动放瀑布，只需要把"堰口"（高池底 + 实心底）和"低池"画对，水柱会自己贴到正确的一侧。

## 5. 让级联真正流起来（水量计算）

一个容易踩的坑：上池漫过一次之后，会**留下和堰口等高的一层水**，剩下的才流走。所以：

```
上池存水量   = 宽(格) × 8 × 深(px)
残留在上池的 = 宽(格) × 8 × (堰口高度 - 上池底高度)
能流出去的   = 上池存水量 - 残留
下池要装满到它的堰口 = 下池宽(格) × 8 × (下池底到堰口的高度)
```

`water_cascade` 的数值：

- A：11 格宽、深 40px → 3520 px²；堰口比池底高 16px → 残留 1408；**可流出 2112**。
- B 要涨到自己的堰口需要 12 × 8 × 8 = 768 → 2112 - 768 = 1344 会继续流向 C ✓。
- 如果 B 的堰口太高（比如比池底高 24px，需要 2304），A 的水就不够，B 永远到不了堰口，C 会一直干着。

想让水**持续流动**而不是流干，再加一个水源：上池左侧再放一个更高的 `WaterBasin`（或打开一个 `WaterGate` 的储水），或者周期性调用 `WaterField.request_splash()` 补水。

## 6. 编辑器里的操作顺序

1. 打开 `scenes/levels/test_world/water_cascade.tscn`（或复制一个模板房间），在 `RoomContent/Terrain/SolidTiles` 里按上面规则铺砖。
2. 在 `RoomContent/Entities` 下放 `WaterBasin`（每池一个，空池贴底放高度 1）。
3. 需要闸门就放 `WaterGate`（它会把覆盖的列临时当成墙，`open_delay_seconds` 后放开）。
4. 房间必须有覆盖全房的 `FogZone(Light)`；如果用气体，再放 1–2 个 `FogLight`。
5. 保存源场景，运行生成器重新烘焙：
   ```powershell
   godot --headless --path . -s res://tools/build_water_cascade.gd
   ```
6. 运行 `examples/fluid_demos/water_demo.tscn`（气体已关）看效果。

## 7. 常见问题

| 现象 | 原因 |
| :--- | :--- |
| 水没有出现在某个池子 | 那个池子没有 `WaterBasin` 标记（模拟范围只覆盖标记的并集） |
| 池底不对/水填到房间底部 | 池底那摞砖没有一直实心到底，或者中间有空气 |
| 水一直漫不过去 | 上池的水量不足以让水面升到堰口高度（按第 5 节算一下） |
| 水柱画到了砖上 | 堰口的"低处一侧"其实是实心砖：检查堰口列右侧/左侧第一列是否有开放格 |
| 水面高度差半格 | 地形没有对齐 8px 网格 |
| 级联停下来 | 正常：上池已经降到堰口高度，没有水源补充 |

## 8. 两池变三池的最短步骤

在现有两池房间上加高池：

1. 在 `SolidTiles` 里给新池铺一摞到底的砖（例如 `cols 27..38`、`row 19`）。
2. 在它左边放一个堰口列（比新池底高一格），实心到底。
3. 给新池放一个贴底的 `WaterBasin`（`size = (宽, 1)`），保证模拟范围覆盖它。
4. 如果希望它把水**送给**左边的池子（向左流），把左边池子的堰口画成"左边低、右边高"，水柱会自动贴左侧低池的右边缘。
5. 重新烘焙 + 跑 `water_demo`，按第 5 节把水量调够。

---

# 三：2D 栅格流体（`WaterGrid` + `FluidRegion`）

上面那套是**一维水柱**：每个 x 只有一个水面，适合池塘、级联、瀑布。如果你想要 Noita 那种"每个格子都有水、水会在墙与墙之间流动、会从洞里漏下去"的效果，用这一套。

只需要摆两种东西：

1. **一堵墙** —— 就是普通的 `SolidTiles` 瓦片（和画地形完全一样）。
2. **一块流体** —— 放一个 `FluidRegion`（`RoomContent/Entities` 下），矩形区域就是初始水体的体积。

没有别的标记，也不用画水面线：运行时 `WaterGrid` 会自动接管，整间房按 8px 一格模拟。

## 1. 规则

- `FluidRegion` 的矩形**被水填满**：区域内每个空格子初始都是满的。
- 区域里的瓦片墙**不占水**：那块体积直接被扣掉（"保留墙之外的体积"）。
- 水会自己往下掉、往低处摊平、从边缘漫出去；**不会向上流**，所以不会爬上墙。
- 水位高过堰口就会漫过去，形成瀑布；地面有洞就漏下去。
- 体积严格守恒：水只是从一格搬到另一格，不会凭空消失或产生。

## 2. 房间示例（`water_grid`）

`scenes/levels/test_world/water_grid.tscn`（生成器 `tools/build_water_grid.gd`，**手改过瓦片就不要重跑它**）：

```
左侧水池：cols 1..18 一直实心到 row 22，池底 row 14
堰口/dam：col 19，从 row 9 实心到底
右侧地面：cols 20..38，地面 row 19
排水洞：  cols 30..31，rows 19..21 空着（掉到 row 22 的坑里）
岩石柱：  cols 8..9，rows 8..13 —— 故意立在流体区域里
FluidRegion：position (2*8, 5*8)，size (17, 9)
```

岩石柱就是"墙在流体里"的例子：区域表面积是 17×9，实际体积少了 2×6 格。

## 3. 参数（`WaterGrid` 节点）

| 参数 | 默认 | 作用 |
| :--- | :--- | :--- |
| `cell_pixels` | 4 | 模拟格子大小。8 更省 CPU，4 更细腻；格子变小时会自动用更小的时间步，所以下落和漫流速度不变 |
| `sim_hz` | 60 | 模拟频率 |
| `lateral_rate` / `fall_rate` | 24 / 1 | 横向摊平速度 / 每步下落格数 |
| `ripple_amplitude` | 3.6 | 入水波纹振幅（px），纯视觉 |
| `ripple_speed` | 64 | 波纹向外传播的速度（px/s），越小越像"厚重的水" |
| `ripple_damping` | 1.1 | 波纹衰减（1/s），越小晃得越久 |
| `shallow_color` / `deep_color` | 见节点 | 浅水/深水颜色 |

放在 `scenes/runtime/world_root.tscn` 的 `WaterGrid` 节点上；房间里没有 `FluidRegion` 时它完全不启动（除非某个 `WaterSource` 用 `implicit_region_cells` 自带区域，见第 3 节）。

## 4. 和玩家/代码交互

`WaterGrid` 实现了和 `WaterField` 相同的查询，玩家游泳组件不用改：

```gdscript
water_grid.is_ready()
water_grid.get_surface_y_at_point(player.global_position)   # 优先用这个（2D 精确）
water_grid.get_surface_y_at(x)                             # 兼容旧接口
water_grid.get_flow_velocity_at_point(point)
water_grid.add_water(point, radius, volume)                # 加水（水源）
water_grid.remove_water(point, radius, volume)             # 抽水
water_grid.request_splash(x, impact_speed)                 # 入水水花（只有 x，取该列最上面那层水）
water_grid.request_splash_at(point, impact_speed)          # 入水水花（按落点，取角色所在的那层水）
```

## 5. 注意事项

- 一片很宽的水池要**摊平需要几秒**：模型是守恒的格子流，不是无粘流体。
- 房间太大（多个 chunk）时把 `cell_pixels` 调成 8 或 16，格子数按面积平方增长。
- 静止后模拟会自己睡眠，`step` 不再花时间；只有水在动时才占用 CPU。
- 全部房间跑满水的最坏情况约 0.8ms / 步（320×180、8px 格）；普通水池只占其中一小块。
- 入水/跳跃的水花是**纯视觉**的：粒子 + 着色器里的一圈表面波纹（`ripple_amplitude`）。它不会排开水面、也不会增加体积，所以跳进跳出水面完全不花模拟时间。
- 波纹的形态：**落点处振幅最大**，然后一圈波从落点向外扩散并逐渐衰减（约 2 秒）。调参：`ripple_amplitude`（幅度）、`ripple_speed`（传播速度，默认 64px/s）、`ripple_damping`（阻尼，默认 1.1/s）。
- 水面不是"每格一个台阶"：着色器在相邻格子中心之间插值出一个连续的水面高度，所以 4px 格子看起来也是平滑的曲线，落下的水边缘是斜的而不是锯齿。

