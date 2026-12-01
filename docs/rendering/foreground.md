# 前景层：圆形镂空与落水 / 流沙

前景是画在玩家前面的东西（水柱、沙幕）。玩家走到它后面时，以玩家为圆心挖一个圆孔
让他可见，圆孔边缘用 4×4 有序抖动（Bayer）点阵过渡，不是硬边。

## 放在哪

节点挂进房间源场景的 `RoomContent/Foreground`（烘焙后是 `room/RoomRuntimeContent/Foreground`），
**不要**挂 `WorldRoot`：它是房间子树的一部分，房间卸载就随之消失，天然只影响当前房间，
也不会在换房间时留下幽灵块。当前有实例的是 `scenes/levels/the_world/room_00_00.tscn`。

一个板子 = 一个 `scenes/world/foreground_sheet.tscn` 实例，参数全在检查器里：

| 参数 | 默认 | 作用 |
| :--- | :--- | :--- |
| `sheet_mode` | `0` 落水 | 图案：0 水帘 / 1 沙幕；**切换模式会装入该模式的整套参数** |
| `sheet_size` | `(20, 56)` | 板子像素尺寸，图案就按这个分辨率逐像素生成 |
| `hole_radius` | `11.0` | 圆孔半径 px（玩家 10×10，11 够露出全身） |
| `hole_feather` | `5.0` | 抖动环宽度 px，0 = 硬边 |
| `drift_speed` | `1.0` | 流动速度倍率，0 冻结 |
| `sheet_opacity` | `0.9` | 整块不透明度上限 |
| `sheet_tint` | 白 | 最终乘色；水/沙的本色由着色器按模式给，这里保持白色 |
| `sheet_z_index` | `11` | 绘制深度，见下 |
| `line_period` / `line_width` | 水 6 / 1 | 竖线周期与线宽，竖线间隔 = `line_period - line_width` |
| `dash_on` / `dash_off` | 水 16 / 16 | 虚线：实多少 px、空多少 px |
| `fall_speed` | 水 68 | 下落速度 px/s |
| `line_stagger` | 水 26 | **每根竖线起始错开的距离 px**，让线一根接一根落下而不是整排一起落 |
| `line_speed_spread` | 水 0.5 | **每根竖线自己的速度浮动**，±50%，所以越落越不同步 |
| `veil_alpha` / `veil_offset` / `veil_dash_on` / `veil_dash_off` | 水 0.30 / 3 / 22 / 10 | 更透明的第二档竖线，给水帘做明暗层次 |
| `grain_alpha` / `grain_period` / `grain_dash_on` / `grain_dash_off` | 水 0.14 / 2 / 3 / 5 | 最密最淡的一档，冲刷感 |
| `wave_amp` / `wave_length` / `wave_rate` | 水 2.5 / 18 / 2.0 | 第一层：竖条相位被正弦波推上推下的幅度、波长、速度 |
| `drift_amp` / `drift_length` / `drift_wave_speed` | 水 1 / 44 / 26 | 第三层：整片图案被长正弦横向推的距离、波长、**向下**移动速度 |

两种模式的出厂值（`SAND_PRESET` / `WATER_PRESET` 在 `foreground_sheet.gd`）：

| | 沙 | 水 |
| :--- | :--- | :--- |
| 竖线 | 1px 实 / 1px 空（周期 2） | 1px 实 / 5px 空（周期 6） |
| 虚线 | 2px 实 / 2px 空 | 16px 实 / 16px 空 |
| 下落 | 24 px/s | 68 px/s（比沙快，但比"整排一起落"慢） |
| 交错 | 3px | 26px，且每线速度 ±50% |
| 第一层 / 第三层 | 关 | 开 |

## 为什么是 z_index = 11

玩家 `scenes/player/player.tscn` 自身是 `z_index = 10`，所以前景只有 ≥ 11 才可能挡住他；
光照暗部 pass 在 8、加色光晕 9、`DustField` 9、`FogOfWar` 10，前景因此也在尘埃、雾之上。
配上 `z_as_relative = false`，深度是绝对值，跟父节点设置无关。

## 圆形镂空 + 抖动环

着色器在板子局部像素坐标里算（`px = floor(UV * sheet_size)`，整数像素）：

    d    = distance(px + 0.5, player_local)              # player_local 已取整
    ring = clamp((d - hole_radius) / hole_feather, 0, 1) # 0 孔内 / 1 孔外
    ring <= 0        → alpha = 0                          # 玩家完全可见
    0 < ring < 1     → alpha *= step(BAYER[y%4][x%4]/16, clamp(ring + jitter, 0, 1))
    ring >= 1        → 完整图案

`jitter = (hash(px + floor(t*8)) - 0.5) * 0.30`，每秒重摇 8 次，所以环是一圈会呼吸的点阵。
`BAYER` 是标准 4×4 表（0,8,2,10 / 12,4,14,6 / 3,11,1,9 / 15,7,13,5），16 个阈值各出现一次，
环中央约 62% 的像素被保留。想更"碎"就调大 `hole_feather`（环更宽）或减小 `hole_radius`；
想更"硬"就把 `hole_feather` 压到 1–2。

`game/world/foreground_sheet.gd` 里的 `cutout_mask` / `bayer4` / `dithered_mask` 是同一套数学的
纯函数版本，`tests/game/test_foreground_sheet.gd` 直接验证它们，不需要截图。

## 三层图案

**第二层（两种模式都有）：下落竖虚线。** 每根竖线有**自己的起始偏移**（`line_stagger`）和
**自己的速度**（`line_speed_spread`）：

    line_index = floor(pattern_x / line_period)                 # 这根线是谁
    stagger    = round((hash(line_index,11) - 0.5) * 2 * line_stagger)
    speed      = fall_speed * (1 + (hash(line_index,17) - 0.5) * 2 * spread)
    dash_phase = mod(px.y - floor(t * speed) + stagger, dash_on + dash_off)
    实线 = mod(pattern_x, line_period) < line_width && dash_phase < dash_on

所以第一根线落到 12px 时第二根才刚开始，第三根又在别的位置——这正是"交错落下"。
`line_stagger` 负责起始差，`line_speed_spread` 负责越落越不同步（水用 26px / ±50%，
沙只用 3px / ±20%，因为沙的虚线周期只有 4px，错太多就糊了）。

**第一层（仅水）：正弦抖动。** `grain` 这一档的虚线相位被一条横向正弦波推上推下：

    grain_wave = round(sin(x * 2π / wave_length + t * wave_rate) * wave_amp)

相邻竖条因此排成一条会动的波，而不是各摇各的噪声。`wave_amp` 是上下偏移量（2.5px），
`wave_length` 是波长（18px），`wave_rate` 是动画速度。

**第三层（仅水）：横向下落的慢波。** 把整片图案按一条很长的正弦横向推 1px：

    drift_phase = (y - t * drift_wave_speed) * 2π / drift_length
    pattern_x += round(sin(drift_phase) * drift_amp)

关键是 `y - t*speed`：波形随时间**向下走**，和落水同向（`drift_wave_speed` 26 px/s，
`drift_length` 44px，`drift_amp` 1px）。它只推图案，圆孔仍按原始 `px` 算，所以玩家的可视窗口不会跟着抖。

## 实测（冻结帧 + 逐像素统计，`room_00_00`）

| | 实测 | 期望 |
| :--- | :--- | :--- |
| 沙：竖线列 | 26,0,26,0…（1 实 1 空） | 周期 2 |
| 沙：纵向游程 | 2 实 / 2 空 | 2 / 2 |
| 水：线列位置 | 0, 6, 12, 18, 24 | 周期 6 |
| 水：虚线长度 | 16 px | 16 / 16 |
| 水：每线起始 | 0, 12, 5, 10, 24 px | 互不相同 = 交错 |
| 水：每线速度 | 80/60/105/55/45 px/s | 均值 69 ≈ 68，±50% |
| 水：覆盖率 | 8.3% | 1/6 × 1/2 |

## 单房间烘焙

改了房间源场景后**只重烘这一个房间**（`tools/rebake_all_rooms.gd` 会重烘全部房间，会踩别人的产出）：
写一个临时的 `tools/_tmp_bake_room_00_00.gd`：

    var world := load("res://resources/worlds/the_world.tres")
    var room := world.get_room("room_00_00")
    var source_root := (load(String(room.source_scene_path)) as PackedScene).instantiate()
    var baker := preload("res://addons/world_editor/authoring/room/room_baker.gd").new()
    baker.bake(source_root, String(room.source_scene_path),
        world.get_room_origin_chunk("room_00_00"), String(world.get_terrain_scene_path()))

跑 `godot --headless --path . -s res://tools/_tmp_bake_room_00_00.gd`，检查
`scenes/rooms/generated/room_00_00/runtime.tscn` 的 `Foreground` 下出现前景节点及参数，然后删掉临时脚本。

## 已知限制

- 一块板子只有一个圆孔（一个玩家）。多孔需要把孔位置改成数组 uniform。
- 孔是像素圆：`d` 在整数像素中心算，所以放大看是阶梯状，这是刻意的（像素画）。
- 不参与光照/法线：`render_mode unshaded`，且深度在光照 pass 之上，暗房间里前景不会变暗。
- 雾在 z 10，前景在 11，所以前瞻会盖住雾；当前房间永远已探索，实际看不出差别。
