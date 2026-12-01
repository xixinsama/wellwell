# 大房间滚动视差背景

一间房的背景由 `game/world/backdrop_field.gd` 铺：在每个房间的 `Background` 下挂 `Sprite2D`，
贴 `assets/images/backdrop_well.png`（320×180），材质是 `game/shaders/backdrop_drift.gdshader`。
纯计算部分在 `game/world/backdrop_parallax.gd`（`BackdropParallax`，不碰节点树）。

## 什么时候几层

判断用 `room_size_chunks.x <= 1 and room_size_chunks.y <= 1`（拿不到 `room_data` 时按单屏处理）。

| 房间 | 节点 | factor | z | alpha | 处理 |
| --- | --- | --- | --- | --- | --- |
| 单屏（1 chunk） | 只有 `BackdropPlate` | 1.0 | −1 | 1.0 | 贴图原始 320×180，region/repeat 全关 |
| 多 chunk | `BackdropPlate` | 1.0 | −3 | 1.0 | 不透明基底，tiled 铺满整间房 |
| 多 chunk | `BackdropHazeNear` | 0.6 | −2 | 0.35 | tint `(0.8,1.0,1.0)`，brightness ×1.0 |
| 多 chunk | `BackdropHazeFar` | 0.35 | −1 | 0.22 | tint `(0.45,0.68,0.95)`，brightness ×1.2（更冷更暗） |

每层一个独立 `ShaderMaterial`（同一 shader、各自的 `parallax_offset`），否则三层会一起动。

## 为什么雾幕画在基底之上

基底 `BackdropPlate` 的 shader 输出不透明（`COLOR.a = 1.0`），画在它下面的层永远被盖住 ——
那样"视差"只存在于代码里，画面上只有一张平铺底板。所以层次反过来：**不透明基底在最下**，
两张半透明雾幕（alpha 0.35 / 0.22）压在基底**之上**、瓦片层（z ≥ 0）之下。两张雾幕各自按
0.6 / 0.35 的世界速度滑移，于是大房间里能看到"前景雾快、远景雾慢"的层次。

雾幕不能做暗：底板本身很暗且有有序抖动量化，比它暗的雾幕会被量化到黑色，看起来像加了一层灰
滤镜。给到接近底板的亮度（×1.0 / ×1.2）并只改 tint，亮度留在底板身上，靠"错位的同一张图"产生空气感。

## offset 公式与 `1 - factor`

```
offset = round((camera_center - room_rect.get_center()) * (1 - factor))
```

`camera_center - room_center` 是相机离开房间中心的距离。系数 `factor` 表示这一层"跟随世界"
的比例：`factor = 1.0` 的基底本来就以房间速度移动，不需要补偿，offset 恒为 0。剩下的
`1 - factor` 才是这层必须自己滑掉的量，所以远层补偿更多、屏幕上走得更慢：
`屏幕位移 = 相机位移 - offset`。offset 一律 `round()` 到整像素，亚像素采样会让底板相对瓦片抖动。

shader 里是 `uv = fract(uv - parallax_offset * TEXTURE_PIXEL_SIZE)`：采样坐标右移等于画面
左移，所以取负。offset 为 0 时整段跳过，单屏房间连纹理环绕和取整都不做。

## 为什么用 region_rect + texture_repeat，而不是 scale

`scale` 拉伸贴图，像素不再 1:1，和房间里的瓦片对不上。`region_rect` 把 sprite 的绘制矩形设成
整间房，`texture_repeat` 让超出一张贴图的部分平铺，于是 1 个源像素仍是 1 个屏幕像素、也不露空。

## 实测数字（Vulkan 真渲染，640×184 房间，117,760 px）

相机推到房间右边缘（`camera_center = (800, 92)`，2x1 房间可动范围的右端），offset 取
`layer_offset()` 的返回值：

- 三层 offset = `(0,0) / (64,0) / (104,0)`；相机再右移 32 px 后 = `(0,0) / (77,0) / (125,0)`。
- 只加 `BackdropHazeNear`：相对只有基底时 **88.93% 像素变化**（平均通道差 0.0395）。
- 再加 `BackdropHazeFar`：相对上一层 **90.49% 像素变化**（0.0433）。
- 合成图相对纯基底 89.06% 变化；画面均值 `(0.050,0.150,0.213) → (0.043,0.132,0.238)`
  （红绿略降、蓝略升：更冷，不压暗）。
- 相机偏移 32 px 前后 **67.52% 像素变化**（0.0224）—— 雾幕确实在滚动。

## 用 `_mcp_state` 验证

`BackdropField._mcp_state()` 在旧字段之外加了：`layer_count`（单屏 1、大房间 3）、
`layer_names`、`last_offsets`（三层，如 `0,0 | 64,0 | 104,0`）、`room_size`（如 `640x184`）、
`camera_center`。相机移到房间左右两侧各看一次：`last_offsets` 应同号、随相机变大，基底恒为
`0,0`；相机离开房间后三层都回到 `0,0`。

## 已知限制

- 房间尺寸变了要重新 `world_ready`/`decorate_rooms()` 才会按新尺寸重建层；层不监听 `RoomData`。
- 雾幕参数（tint / brightness 比例 / alpha）在 `BackdropParallax` 里是常量，逐房间调色要另做开关。
