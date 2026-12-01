# 无人机（Drone）

第二个可操控体：玩家长按 `interact` 把它从包里放出来，相机与控制权一起交给它；
短按在玩家和无人机之间来回切，长按再按一次收回。它不受重力、被水挡住、跨房间保持状态。

实现分四层：

| 文件 | 职责 |
| --- | --- |
| `addons/platformer_kit/character/drone/drone_motion.gd` | 纯数学：速度解算、探针、分轴水体拒绝。headless 可测。 |
| `addons/platformer_kit/character/drone/drone_actor.gd` | 机体 `CharacterBody2D`：三个状态、地形碰撞、水体阻挡、像素绘制。 |
| `game/drone/drone_link.gd` | 纯状态机：谁在开车、无人机在不在世界里。headless 可测。 |
| `game/drone/drone_relay.gd` | 会话级驱动器：读 `interact`、判长短按、换相机/换跟踪目标、写存档、喂 HUD 圆环。 |

机体场景是 `scenes/world/drone.tscn`（`CharacterBody2D` + 6×4 碰撞盒），在
`scenes/runtime/world_root.tscn` 里实例化为 `WorldRoot/Drone`，`DroneRelay` 是它的兄弟节点。

## 控制规则

| 你在开谁 | 短按 `interact`（E / C） | 长按 `interact`（0.55s） |
| --- | --- | --- |
| 玩家 | 切换：如果无人机就在**本房间**且已放出，接管它；否则什么都不做 | 放出无人机并接管（默认状态是"收回"，完全不显示）；如果它已经在外面，长按等于**收回** |
| 无人机 | 切回玩家，无人机**留在原地停放** | 收回：无人机消失，控制权回玩家 |

- **放出条件**：玩家必须稳稳站在地板上（`is_on_floor()`）。空中长按不生效，圆环会变红。
- **出现位置**：玩家位置**朝上 4 格（32px）**弹出；那里是实心就再上移 8px，最多三次，
  三次都不行就取消放出。
- **短按优先级**：玩家视角下如果面前有 `Interactable`（门、开关……），短按交给它，
  不会抢成"切换"。交互控制器因此改成被动（`route_input = false`），只由 relay 转发。
- **收回/停放的差别**：短按只是换视角，无人机作为实体留在原地并写进存档；长按是把它收回
  包里（`{deployed: false}`），下次要重新放。

## 三个状态

| 状态 | `deployed` | `active` | 表现 |
| --- | --- | --- | --- |
| 收回（默认） | false | false | 不显示、不模拟、不吃输入 |
| 停放 | true | false | 悬停不动，只在它自己房间是当前房间时可见，可被走过去、可短按接管 |
| 操控 | true | true | 吃方向键，相机跟随 |

## 参数（`DroneActor` 导出）

| 参数 | 默认值 | 含义 |
| --- | --- | --- |
| `max_speed` | 96 px/s | 巡航上限（玩家跑速 100） |
| `acceleration` | 900 px/s² | 起步 |
| `friction` | 700 px/s² | 松手后的减速度 |
| `body_radius` | 3 px | 探针半径 |
| `hover_bob` / `hover_period` | 1 px / 0.8 s | 悬停呼吸（只改 `_draw` 的偏移，不动碰撞） |
| `collision_mask` | 25 | 地形 + `void` + `one_way` |
| `collision_layer` | 32（第 6 层 `drone`） | 独立层，玩家撞不到它 |

## 跨房间与存档

- 房间跟随"当前受控体"：`DroneRelay` 切换时调用 `WorldRuntime.bind_player(actor)`，
  所以无人机飞进新房间会触发新房间加载、相机重新锁定；玩家停下的位置不受影响。
  存档的 respawn 仍然指向玩家，死亡不会把人拉到无人机那里。
- 停放状态写进 `SaveSnapshot` 的 entity_state，键固定为 `drone`：
  `{deployed, room_id, pos_x, pos_y}`。房间卸载/重载不丢；玩家再次进入那个房间时，
  无人机在存档坐标原位重新出现。
- 键固定、房间写在值里，所以无人机换房间不会留下旧键。

三条容易写错、都已经踩过的规则：

1. **一次会话只从存档读一次**（`world_ready` 之后）。换房间时不重新读——否则无人机会被
   "上次存档的位置"拽回去，看起来就是"位置不对"。房间变化的处理只有 `_persist()`。
2. **只在无人机真的在外面时才写存档**。存档管理器在激活存档槽时会先提交一次快照，
   那发生在 `world_ready` 之前；此时写 `{deployed:false}` 会把刚停好的无人机"吞掉"。
   收回动作单独走 `_mark_stowed()`。
3. **提交前抓一次实时位置**（连 `SaveManager.snapshot_committing`），否则飞行中存档记的
   是上一次切换时的坐标。
4. 停放时完全不跑物理（不积分、也不做重叠回弹），停在墙边的无人机不会每帧被推开一点点。

## 水体阻挡

kit 不 preload fluid_kit：`water_blocker_path` 指向的节点只要有
`is_water_at(point) -> bool` 就用（duck typing）。`DroneMotion.resolve_water()` 分轴判定
（先 x 后 y），落在水里的那一轴清零、另一轴保留，所以贴着水面能继续横移。
"已经被淹没就解除阻挡"只看**机体中心**——用四个探针判断会导致探针先碰到水面就把阻挡关掉，
无人机直接穿过整池水（这个 bug 已经修过）。

## HUD 圆环

`scenes/ui/hold_ring.tscn` / `game/ui/hold_ring.gd`，挂在 `HUD` 下（SubViewport 之外）。
按住时在受控体头顶 18px 画半径 11px、线宽 2.5px 的环：底轨 alpha 0.22，进度弧从 12 点方向
顺时针填充；长按不会生效时（玩家在空中）进度弧变红。松手立刻隐藏。

坐标换算：`actor.get_viewport().get_screen_transform() * (actor canvas origin + lift)`，
再用 HUD 自己视口的 `get_screen_transform()` 反算。**不要**把 ring 自己的
`get_global_transform_with_canvas()` 乘进去——那会让目标位置依赖正在计算的位置，
环会掉到角色下方一整个身位。

## 已知限制

- 水体模拟只对当前房间生效，所以无人机停在别的房间时那里的水不阻挡它。
- 一块屏幕一次只放一个无人机（`DroneRelay` 只持有一个 `link`）。
- 收回包里时不会记录"上次停哪"；重新放出总是从玩家头顶开始。
