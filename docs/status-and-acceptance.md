# 系统状态与验收标准（任务 1–7）

每条给出：现在到什么程度、验收需要的证据、已知限制。证据都是可复现的命令或实测数字，
不是"看起来对"。

## 5. 笔记实体与阅读弹窗 — 完成

`scenes/world/note_entity.tscn` 放在 `room_00_00` 的 `(108,140)`。进入 14px 感应圈头顶浮出
`↑`，按「上」在 HUD 层（SubViewport 之外）弹出阅读窗，离开自动收起。

**这轮修掉的三处**：`open()` 从未把文本赋给 Label；自绘文字被面板盖住（改成
`PanelContainer + Label`）；`_to_local()` 漏了控件自身的 canvas 变换，弹窗被甩到左上角。

**证据**：面板内部 5704 个采样点里 767 个墨迹像素（13%）；面板与尾巴都在 1280×720 内；
离开感应区 `visible=false`。

**取舍**：字体统一用思源宋体（含拉丁字形）。"英文 JetBrains + 中文宋体"的 fallback 链在
本机实测会丢中文字形，需 `FontVariation` 再验一轮。

## 2. 静态水 — 重设计完成（水源/排水闸已删除）

**改成了什么**：水不再靠"某处每秒灌、某处每秒抽"，而是**直接摆一块水**。新增
`StaticWater`（`addons/fluid_kit/runtime/water/static_water.gd`）：矩形范围内就是水，
不流动、不下落、不漫开，所以**可以悬浮在空中**，想放哪放哪。`WaterSource` / `WaterDrain`
连同它们的 gizmo、`implicit_region_cells` 兜底逻辑和测试一起删除。

**结构**
- `StaticWater` 自己画（水面起伏 + 深度渐变 + 水下焦散，编辑器里也有动画预览），
  在 `StaticWater` 组里登记。
- `WaterGrid` 成为房间唯一的水查询门面：进房时收集静态水块，`is_ready()` / `is_water_at()` /
  `get_surface_y_at_point()` / `get_flow_velocity_at_point()` / `request_splash_at()` 全部代理。
  **只有静态水的房间不建格子、不跑模拟、不上传贴图**（`cells=0, volume=0`），但玩家照样游泳。
- 查询是精确的：水块下方是干的；静态水没有流速，游泳者不会被推。

**实测（`room_00_00`，`.tres`/场景见下）**
- 摆了两块：`FloatWater` (136,84) 8×4 格 = 64×32px **悬空**；`PoolWater` (200,136) 8×2 格贴地。
- `get_debug_state()`：`ready=true, static_bodies=2, cells=0, volume=0`（没有模拟）。
- 采样：水块内 (168,100) 是水、上方 (168,80) 否、下方 (168,124) 否、中间空隙 (168,132) 否；
  水面查询分别返回 84 / INF；流速 0。
- 渲染：屏幕帧里水块正好 64px 宽、约 32px 高，下方一行之后没有任何蓝色像素（真的悬空）。
- 游泳：把玩家放进悬空水块 (168,104)，0.9s 后浮到 y=89.3（`submerged 0.86`），再 2s 稳定在
  y=87.9（`submerged 0.64`）——**在半空中被水托住**，没有掉到地板。

**这轮顺带修掉的 bug**：玩家的水组件只在绑定的场节点失效时才重新解析，导致从无水的房间启动
后会一直绑在一维水柱上，即使房间的水来自 `WaterGrid` 也不游泳。现在场"对当前房间不再就绪"
就重新解析。

**成功判据（已满足）**：水块摆哪就在哪、能悬空；不可见之处（水块外/下方）不报水；
玩家在水里能浮起、无人机被挡；编辑器里选中就能看到范围与尺寸。

## 6. 求解取点位置 — 完成

取点/图钉落在砖块顶面中心；`cell_has_full_floor()` 要求脚下整格为实心或整条单向平台，
楼梯斜面/半格/薄唇边不再可选。求解器基准 16/16 通过。

## 7. 删除无依赖的探针脚本 — 完成

`tools/_one_way_probe_scene.tscn` 及其 `.uid` 已删，全仓无引用。

## 1. 无人机 — 完成（长按释放 / 短按切换模型）

**结构**：`scenes/world/drone.tscn` 实例化成 `WorldRoot/Drone`，和 Player 同级；`DroneRelay`
是它的兄弟节点，负责读 `interact`、换相机、换房间跟踪目标、写存档、喂 HUD 圆环。世界地形一次
装载后常驻，房间实体才会随切换 `free()`——所以无人机不住在房间里。

**控制**：默认收在包里（完全不显示）。玩家长按 0.55s → 头顶 4 格（32px）弹出并接管；短按在
两个受控体之间切换（无人机留在原地停放）；无人机视角下长按 = 收回。空中不能放（圆环变红）。
相机与方向键跟着当前受控体走，玩家被 `set_control_locked(true)` 冻住并隐藏。

**实测**
- 圆环：按住 25ms 出现（progress 0→0.03），578ms 时长按触发（`view player→drone`、
  `player_locked false→true`、`drone_deployed false→true`），松手立刻隐藏；窗口帧里圆环像素
  23（对照帧 0）。
- 手感：按住 `move_right` 0.6s，无人机 `x 68→121.5`，玩家 `(68,152)` 一动不动。
- 短按切换：`player→drone→player→drone` 连续四次都正确，无人机每次都停在原地并保留状态。
- 换房：无人机飞到 `room_04_00` 后 `current_room_id` 跟着变，无人机坐标**不动**；切回玩家
  房间回到 `room_03_00`，存档记的是它停下的实时坐标；玩家再走进 `room_04_00`，无人机在原位
  出现。
- 存档重开：停在 `(1059.08, 119.93)` 后重启游戏，无人机在同一坐标、同一房间原样回来
  （`drone_deployed: true`、可见、停放）。
- 收回：长按后 `deployed=false`、存档变成 `{deployed:false}`、机体隐藏；再长按照旧从玩家头上
  4 格放出（`(1047, 119.93)` = 玩家 `(1047,151.93)` − 32）。

**这轮修掉的三个"位置不对"根因**：换房时会重新读存档把无人机拽回旧坐标；激活存档槽时的
预提交把 `{deployed:false}` 覆盖掉存档；飞行中提交记的是上次切换时的坐标。另外停放时不再跑
物理，停在墙边的机体会被 `move_and_slide` 每帧推开一点。

**已知限制**：非当前房间没有水体模拟，所以那里不阻挡；同时只有一个无人机；收回包里不记"上次
停哪"，重新放出总是从玩家头顶开始。

## 3. 前景内容 — 完成

**结构**：房间自带的 `Foreground` 节点下放 `ForegroundSheet`（`z_index=11`、
`z_as_relative=false`，压在玩家 z=10 之上、尘埃/迷雾之下）。房间卸载时它跟着消失，只影响
当前房间。一块板 = 一张水帘或沙幕，尺寸/孔半径/环宽/漂移速度/颜色都导出。

**圆形镂空 + 抖动点阵**：`foreground_cutout.gdshader` 用整像素坐标 `floor(UV*sheet_size)`，
`d < hole_radius` 完全透明；`hole_radius..+hole_feather` 之间用 4×4 Bayer 阈值决定该像素
留不留，并且每秒重掷 8 次抖动，边缘会闪。环内保底 0.35 不透明度，否则细腻的水帘图案会让
环几乎看不见。

**实测（A/B 差分：隐藏/显示前景板，阈值 6/255，像素为单位）**
| 区域 | 沙幕 `room_00_00` `(64,148)` | 水帘 `room_00_00` `(110,148)` |
| --- | --- | --- |
| 孔内 0–7px | 0.7% 变化 | 0.0% |
| 环 7–9px | 10.6% | 1.9% |
| 环 9–11px | 51.6% | 3.2% |
| 环 11–13px | 85.4% | 13.9% |
| 外侧 15–22px | 76.3% | 34.7% |

孔内为 0 说明玩家真的透出来了；环上是从 0 爬到外侧的抖动阶梯。沙幕孔半径 8/环宽 4，
水帘 11/5，所以两者的绝对带宽不同。

**已知限制**：一块板只有一个孔；孔是阶梯像素圆（刻意）；`unshaded` 且画在光照 pass 之上，
暗房间里前景不会跟着变暗；水帘很淡（水下只有 ~1/3 像素超过差分阈值），要更实就调
`sheet_opacity` 或 shader 里 `pattern_water` 的下限。

## 4. 大房间滚动视差 — 完成（多层可见）

`BackdropField` 按房间像素尺寸铺底板：单屏房间**保持原样**（一张 `BackdropPlate`、
贴图原始尺寸、region 关、不写 offset、没有额外层）；多 chunk 房间才建三层——
`BackdropPlate`（系数 1.0、不透明底、按 320px 周期无缝平铺）+ `BackdropHazeNear`
（0.6、α0.35）+ `BackdropHazeFar`（0.35、α0.22）。雾幕画在基底**之上**、瓦片之下，所以看得见。

**实测（离屏 640×184 真渲染，相机推到房间右边缘）**：三层 `parallax_offset` 分别为
`(0,0) / (64,0) / (104,0)`；只叠近雾幕使 88.9% 像素变化，再叠远雾幕 90.5%；相机再推 32px
后合成图 67.5% 像素变化。单屏房间：旧/新 shader 在 `parallax_offset=0` 下逐像素比对
57600 像素 **0 差异**。

**已知限制**：房间尺寸改了要重新 `world_ready` 才重建层；目前游戏里还没有多 chunk 房间，
所以这套是"支持已就绪、尚未有房间用到"。

## 验证命令

```powershell
godot --headless --path . -s res://tests/run_runtime_suite.gd          # 74 tests, 0 failures
godot --headless --path . --quit-after 90                             # 0 ERROR / 0 WARNING
```

## 基准与工具（前情）

- 16 房求解器基准 `tools/benchmark/run_benchmark.gd`：16/16 PASS。
- 真实物理逐房 runner `addons/platformer_debug/runtime/benchmark_world_runner.gd`：链路已通，
  16 房完整结果表还没跑完。
- 手写世界清单见 [benchmark-world-checklist.md](benchmark-world-checklist.md)。
