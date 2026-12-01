# Changelog

All notable Platformer Kit changes are recorded here. The project follows Semantic Versioning while the framework is developed as a reusable addon.

## [Unreleased]

### Added

- **Drone** (`scenes/world/drone.tscn`, `game/drone/`): a second controllable body.
  Hold `interact` for 0.55 s to pop it out four tiles above the player and hand it
  the camera and the movement input (the player is locked and parked); hold again
  to recall it, or short-press to switch between the two while it stays parked
  where it was left. It has no gravity, collides with terrain, is refused by water
  (`is_water_at` injected as a duck-typed blocker so the kit stays free of
  `fluid_kit`), and its parked pose is written into the save under the `drone`
  entity key so it reappears in place when the player walks back into that room.
  Handling is exported: `max_speed`, `acceleration`, `friction`, `body_radius`,
  `hover_bob`. `DroneLink` holds the pure state machine; `DroneMotion` the pure
  physics.
- **Foreground sheets** (`game/world/foreground_sheet.gd`,
  `game/shaders/foreground_cutout.gdshader`): pixel curtains that draw in front
  of the hero — falling water and drifting sand — with a circular hole punched
  around the player and a 4x4 Bayer dither ring 8 times a second re-rolled, so
  the hole reads as a shimmering edge instead of a hard circle. The curtain is
  built from falling vertical dashed lines: sand is a 1 px line every 2 px with a
  2 px/2 px dash, water is a 1 px line every 6 px with a 16 px/16 px dash, and
  every line has its own start offset and its own speed, so the lines fall in
  waves instead of marching down as one wall. Water adds two more layers: a dense
  grain tier whose dash phase rides a sine wave across the sheet, and a long
  horizontal wave that pushes the whole pattern one pixel sideways and travels
  downward with the water. The curtain is a field of independent strands, not a
  displaced copy of what is behind it, so the player behind the water is never
  warped.
- **Wide-room backdrop parallax** (`game/world/backdrop_parallax.gd`): a
  multi-chunk room now gets a tiled base plate plus two haze layers that scroll
  at 0.6x and 0.35x of the camera delta. One-screen rooms keep exactly one
  opaque plate and never write an offset.
- **Static water** (`addons/fluid_kit/runtime/water/static_water.gd`): a rectangle
  of water that never moves. Place it anywhere — against a wall, stacked, or in
  mid-air — and it stays exactly there, because nothing is simulated. `WaterGrid`
  answers the swimming, drone-blocking and splash queries for it, so a room built
  only from static blocks has no cell fluid, no step and no texture upload, yet the
  player still swims. The body draws itself with an undulating surface, a depth
  gradient and drifting caustics, and previews in the editor.
- Celeste-style movement rules: run acceleration with over-speed friction,
  variable jump with apex half gravity, dash freeze/end speed/dash-attack
  window, no-grab wall grab/climb/stamina, wall jump/climb jump conversion,
  super/hyper/wavedash/wallbounce, global hit-stop, and platform lift caps.
  Tuning lives in `MovementProfile` and the Dash resource; no grab action is
  required.
- Optional **Celeste Momentum** Game setting (off by default): a dash preserves
  a higher pre-dash horizontal speed, and a down-diagonal ground hit applies
  the 1.2x Ultra multiplier for chained-ultra speed growth.
- Climb is now an unlockable ability (`default_climb.tres`): wall grab, climb,
  wall slide, wall jump and wallbounce stay locked until it is granted, using
  the same pickup/progression path as Dash.
- Optional **Realtime Save** Game setting (off by default): captures the player
  position and velocity every two seconds and on quit, then resumes that exact
  spot next session. Death still returns to the last checkpoint.
- Debug-overlay input TAS (record/replay/save/slow motion) and a recorded
  dash-jump speed-cap demo. `Ctrl+R` records/stops, `Ctrl+P` plays/stops, and
  `Ctrl+S` saves; the original `F5`-`F12` shortcuts remain. The TAS status panel
  now lives in the HUD-space debug overlay, outside the gameplay SubViewport.
- Auto route: `character/autopilot/` plans a frame-accurate route over the live
  room collision (8 px footholds, ladders, wall grabs) with jumps, the
  eight-direction dash, dash-jump, jump-dash, wall climb and wall jump, and
  replays it through the character input seam. Tile one-way platforms are read
  from their collision polygons and modelled as pass-through-from-below surfaces.
  The search runs on a `WorkerThreadPool` task so the game keeps rendering while
  it plans, simulated legs are cached between plans (a replan is ~2 ms instead of
  ~100 ms), and only abilities the character actually owns are planned. The room
  is scanned in slices with a visible sweep, and only when the tool is opened —
  entering or leaving a room never rebuilds it. The raster, simulator and planner
  are behind an owner-counted lock (`autopilot_lock.gd`), so a playtest or editor
  probe cannot simulate over a running search; the tool exposes `get_lock_state()`
  and `try_simulate()` for that. `F4` in the shipped game opens the picker
  (`docs/systems/auto-route.md`).
- Benchmark: `tools/benchmark/` plans 16 solver rooms with two waypoints each,
  per-room dash/climb permissions and per-room frame budgets, reporting pass/fail,
  route length and mean landing clearance (`docs/benchmark.md`). The planner also
  gained an opt-in stability cost that prefers landings with head and elbow room;
  the benchmark measures the trade-off and it stays off by default.
- World-centric terrain: each world now owns one authored terrain scene
  (`scenes/worlds/<world_id>/terrain.tscn`) edited with the normal Godot TileMap
  tools; **Sync Terrain** slices it into per-room runtime terrain and re-bakes the
  rooms. `tools/migrate_world_terrain.gd` migrates existing worlds (with backups),
  and a room scene previews its baked slice as an unsaved node
  (`docs/authoring/world-painting.md`).
- Draw Room: drag a chunk rectangle in the World editor to create a new
  entities-only room source (center spawn, placement, first slice bake) without
  touching the world terrain.
- Merge / Split rooms in the World editor: merge requires a rectangular union and
  moves entities, connections and the start room into a new room; split cuts one
  room on a chunk boundary and distributes entities by world position. Both use
  new room ids, back up the world and the replaced room assets, and leave the
  world terrain untouched.
- Room cell alignment: a chunk is 22.5 cells tall, so room cell rectangles now
  snap to the global grid (alternating 23 / 22-cell rows, 45 cells per two rows).
  Runtime rooms, terrain, fog, camera, light/normal/dust/shadow/crumble, fluid and
  the map all use the canonical rectangle; the world editor draws a per-block cell
  frame over the room source, and baking crops terrain outside it with entity
  warnings (`docs/authoring/world-alignment.md`).
- Numbered collectibles: `scenes/world/number_pickup.tscn` bobs, glows and is
  collected on contact; the author fills only `number`. The `Collectibles`
  autoload scans the world's baked rooms so `scenes/ui/collection_screen.tscn`
  can list every number with a collected/total badge, persisting progress per
  world in the save (`collection_toggle`, default `J`).
- Interaction prompts: the player now carries an `InteractionDetector` and a
  `PlayerInteractionController`, so `INTERACT`-mode doors and checkpoints work
  with the rebindable `interact` action. `scenes/ui/interaction_prompt.tscn`
  draws the bound glyph above the selected interactable from the HUD, outside
  the game SubViewport, and switches between keyboard and gamepad glyphs.
- Components gallery (`scenes/levels/test_world/components_gallery.tscn`): a two-chunk
  room with one copyable station per platform and vision component (elevator,
  conveyor, waypoint + fog occluder, falling platform, door, phantom wall,
  one-way platform). Generated by `tools/build_components_gallery.gd`, baked into
  the test world at chunk `(3, 1)`; `docs/authoring/components-gallery.md` is the copy
  guide.
- `GasBrush`: paint gas at the cursor (hold left to pour, right to shove, 1/2/3 for the channel). `paint_at()` / `blow_at()` are public, so tools and tests can drive it without faking an OS cursor.
- Gas field lab (`scenes/levels/test_world/gas_field_lab_runner.tscn`): a 2x2 chunk room (640x360) with corridors and one brush, i.e. the first room where the camera scrolls over the gas field. Generated by `tools/build_gas_field_lab.gd`.
- Gas solver: vorticity confinement (`Atmosphere.gas_vorticity`), so the plumes keep their curls instead of being smoothed away by the trace-back. Measured on the light lab: curl energy falls 40% over 0.8 s without it and rises 16% at 10.
- Gas detail tracer: the mist's wisp pattern is a passive scalar advected by the flow (velocity field's blue channel) instead of screen-space noise, so the texture belongs to the gas.
- Gas volume shading: the density is marched towards the key light for self-shadowing, gated by the layer's own opacity so a faint veil does not lose brightness.
- Blue-noise stylised threshold for the mist (`resources/textures/blue_noise_64.png` + `tools/bake_blue_noise.gd`): the fade is grain instead of an ordered lattice. Measured on one gas state: lattice energy 15.7% → 0.12%, mean opacity −1.1%.
- `tools/gas_diagnostic.gd`: captures the density field, the velocity/tracer field and the mist's own opacity for one gas state, with `--stipple` and `--uniform` to A/B settings against identical gas.
- `FogOccluderComponent2D`: gives any platform or solid body a sight shadow. It
  reads the host's collision footprint, answers the fog's `is_occluding()` /
  `get_world_rect()` contract, and asks the fog to rebuild only when the
  footprint crosses an 8 px cell.
- `DoorComponent2D`: a composable door leaf (size, open/closed state, collision,
  interaction, panel). It drives a `FogOccluderComponent2D` through
  `occluder_paths`, so the door itself never talks to the fog.
- `PhantomWallComponent2D`: a `TileMapLayer` that looks like terrain, never
  collides, blocks sight while it stands, and fades out when a character touches
  it. Ships as `scenes/world/phantom_wall.tscn`; state is runtime-only.
- Reusable contact/interaction checkpoints with nested respawn points and immediate persistence requests.
- Persistent generic ability pickups and a data-driven Dash definition/runtime.
- Reference-player ability loadout synchronized with Metroidvania progression and save restoration.
- Eight-way Dash: vertical and diagonal dashing, with direction deadzone, facing fallback, and 45-degree snapping (`DashAbilityDefinition.eight_directional`).
- Dash charges (`max_charges`, `refill()`): one dash per landing by default, unlimited while the game chooses to refill every frame (swimming).
- Interactive Ability Lab using the same player, pickup, and Dash resources as the reference game.
- Room backdrop plate layer (`BackdropField` + `backdrop_drift` shader) with per-scanline air shimmer behind every room.
- Screen-space CRT finish (`crt_screen` shader) that keeps bright pixels bright, with a `crt_enabled` video setting.

### Changed

- Tests are consolidated: 153 files became 70 per-feature suites, each original
  test kept as an isolated inner class with its own fixtures. The suite reports
  registered files; registration and directory guards keep the list honest.
- Project code now lives only under `game/`: `scripts/` is gone, its app, player,
  puzzle, save, ui, world, shaders, util and globals folders moved under `game/`.
  Scenes, resources, autoloads and tests were rewritten; the menu-less dev
  runner script moved to `game/dev/`.
- `Main` and the dev runner use typed collaborators instead of `call("method")`
  duck typing, so a renamed signal or method fails at compile time.
- `tests/tools/test_project_layout.gd` rejects scripts outside
  `game/`, `addons/`, `tests/`, `tools/` and any return of the `scripts/` root.
- Repository cleanup: the ability and combat runtimes moved from the separate
  `platformer_abilities` / `platformer_combat` plugins into
  `addons/platformer_kit/abilities/` and `addons/platformer_kit/combat/`, so the
  plugin set is now Platformer Kit plus six optional addons. Every scene,
  resource, test, tool and document was rewritten to the new paths.
- Room source scenes now live in `scenes/levels/<world_id>/` instead of
  `scenes/levels/{main,test,loop}` plus loose `room_*.tscn` files. The World
  Editor writes new, merged and split rooms to the same folder; bake
  fingerprints are content hashes and stay valid.
- Tests are grouped by owner (`tests/<owner>/`), the runtime suite accepts
  `--group=<owner>`, and `tests/tools/test_suite_registration.gd` fails when a
  test file is not registered or the suite lists a missing file.
- Documentation is grouped into `docs/{authoring,systems,rendering,design}` with
  `docs/README.md` as the index; `docs/architecture.md` now carries the
  directory map that used to live in `docs/project-structure.md`.
- Unreachable content removed: `shadow_world`, `gas_field_lab`, the dash stack
  fixtures, generated leftovers (`merged_room`, `part_a/b`, `s_one`), the loop
  world dev runner, the dead backdrop-shadow shader, the unused `FluidKit`
  facade, and the one-off capture/render harnesses.
- `Atmosphere.gas_cell_pixels` makes the simulation cell size a tunable (1..8 world pixels) instead of a fixed 4, and the grid ceiling went from 512 to 1024 cells per axis so a 1 px field of a 2x2 room is not silently coarsened. Measured at 1 px on a 2x2 room (640x360 = 230400 cells): 0.084 ms of CPU submit per step, no frame-time change (1.45 vs 1.55 ms uncapped), 41 MB of HDR buffers; the dye needs `gas_diffusion` re-scaled (a still puff covers 880 / 804 / 724 px2 at 4 / 2 / 1 px cells).
- The gas simulation domain no longer depends on the room: the cell is always 4 world pixels and the grid ceiling is 512 cells, so a larger room gets more cells instead of a coarser field.
- Replaced two-point platform motion with paused multi-waypoint `PING_PONG` and `CYCLE` routes.
- `scenes/world/fog_door.tscn` is assembled from `DoorComponent2D` and
  `FogOccluderComponent2D` instead of a bespoke script; the fog is now refreshed
  per crossed cell instead of per moved frame.
- Routed entity save requests through room and world runtimes instead of direct singleton access.

### Fixed

- The room camera drifted one or two pixels inside a one-chunk room. It measured
  its own slack from the gameplay `SubViewport` (322x182) instead of the safe
  320x180 frame, and it decided "one screen" by comparing the room rect against
  320x180 — but a room rect is 8 px cell-snapped, so a one-chunk room is 320x184
  on an even chunk row and 320x176 on an odd one. Every even-row one-chunk room
  therefore took the multi-screen path and spent the SubViewport's 2 px bleed
  border on camera travel (`y` landed on 91 / 92 / 93 instead of a fixed centre).
  `PixelCamera2D` now composes `frame_size` (the safe frame, never the viewport)
  and derives its page count from the room's chunk span: a one-chunk room is
  locked to the room's content centre, and an n-chunk room pans exactly
  `(n - 1)` chunks, so a 2x1 room moves 480 -> 800 and a 1x2 room 90 -> 270.
- The drone forgot where it was parked, or came back at the wrong spot, for three
  separate reasons: every room change re-read the save and dragged the drone back
  to the last written position; activating a save slot commits the snapshot
  *before* the world starts, and the relay's commit handler overwrote a parked
  drone with `{deployed: false}`; and a save taken while flying stored the
  position from the last control switch. The relay now restores exactly once per
  session (retrying until a snapshot exists), only ever writes a drone that is
  actually out (recalls write the stowed state explicitly), and captures the live
  pose on `snapshot_committing`. A parked drone also stops running physics, so
  `move_and_slide` can no longer push it out of a wall a few pixels per frame.
- Short-press switching into a drone that was parked in the same room did
  nothing: the relay asked the drone's own `is_deployed()` flag, which a
  room-mismatch restore had already cleared. It now derives "is the drone in this
  room" from the live position through `WorldRuntime.get_room_id_at()`.
- The hold ring hovered below the actor instead of above it: its screen mapping
  multiplied the ring's own canvas transform into the chain, so the target
  depended on the position being computed.
- The player's water component stayed bound to whichever field it resolved first:
  it only re-resolved when the field node died, so a hero that booted in a room
  without water kept the 1D field for the whole session and never swam in a room
  whose water lives in the grid (static water included). It now re-resolves when
  the bound field is no longer ready for the current room.
- The drone no longer flies through water: the "already submerged, stop
  blocking so it cannot get stuck" escape hatch was testing the four body probes
  instead of the centre, so a probe touching the surface disabled blocking and
  the drone crossed the whole pool.
- CRT pass is now pixel-aligned: samples snap to window pixel centres, the
  scanline phase comes from the integer-scaled game grid (`screen_pixels`,
  `grid_origin`, `pixel_scale` pushed by `CrtOverlay`), and the window uses
  integer scaling with a kept aspect so the root canvas stays 1280x720.
- CRT now renders one elliptical phosphor dot per game pixel (dot strength, size,
  aspect and softness expose on CrtOverlay), with the average coverage computed on
  the CPU and energy-normalised. The dot is a horizontal ellipse (X radius larger
  than Y) with a soft radial falloff. The previously tuned scanline look is kept as
  a selectable CRT Grain mode (video setting `crt_mode`, default Phosphor Dots).
  Measured on a flat 50% frame: dot mean -0.197%, cell 223/130/87/67
  (centre/LR/TB/corner), scanline +0.000%; `the_world` dot mean -3.20%.
- CRT brightness is energy-neutral: the beam is normalised by its average
  transmission, bright pixels widen the beam, and the additive bloom, `lift`,
  bright-pixel bypass and default vignette were removed. Measured on a flat 50%
  frame: 0.000% mean delta; on `the_world`: -0.92% mean, p95 unchanged.

- `SaveManager.copy_slot()` now refuses a source snapshot that fails validation
  instead of writing a default snapshot over the target slot.
- `SaveManager.set_respawn()` validates the room id, spawn id and position through
  `SaveSnapshot.set_respawn()`; invalid checkpoint data no longer reaches the
  snapshot or the disk.
- `SaveSnapshot` rejects a non-finite respawn position on load (previously only
  the setter checked it), so a corrupt save cannot inject `INF`/`NaN`.
- `SaveStorage.write_slot()` restores the backup when promoting the staged file
  fails, and removes the staged file instead of leaving a stray `.tmp`.
- `Hurtbox.receive_damage()` ignores freed health/invulnerability/knockback
  components instead of calling into a freed object.
- The New Room wizard and `create_room()` normalize the room id before writing
  (an id with spaces or uppercase no longer produced a source scene that failed
  to import).
- Two stale resource UIDs (dash layer 1 world, test world runner) were corrected;
  opening those scenes no longer logs an invalid-UID warning.
- World cleanup: the project-built addons now each have a README
  (`platformer_debug`, `metroidvania_kit`, `world_editor` added; `platformer_kit`
  and `fluid_kit` extended), with a shared inventory in `docs/addons.md`.

- World editor preview at high zoom: the terrain clip container was positioned at
  the world origin and sized to the viewport, so once the origin left the view its
  right/bottom edges cut the terrain off along a straight line (a rectangular bite
  that grew as you zoomed in). The containers now cover the whole preview layer and
  the terrain instance carries the world transform.
- World stacks: a saved world referenced its own `WorldStack` while the stack
  referenced the world back, and Godot's text loader cannot resolve that cycle —
  loading either file failed with "referenced non-existent resource", which took
  the world catalog and the world-select screen down with it. The stack link is
  now resolved by convention (`<world>_stack.tres` next to the world) and
  `WorldData.world_stack` is removed.
- World select: a missing/unloadable catalog fell into the untyped `[]` branch of
  a typed-array assignment, so the screen crashed instead of showing its empty
  state.
- World editor 3D stack: the **Add World** menu only listed `world_catalog.tres`,
  so a world created with **New World** (which does not register in the catalog)
  could never be layered. The menu and `add_layer` now also accept any
  `WorldData` saved in `resources/worlds/`, catalog worlds first, deduplicated by
  `world_id`.
- World editor 3D stack: **Focus All** and **Reset View** drove the hidden 2D
  canvas, so they did nothing while the 3D view was open. They now drive the
  stack view, and `WorldStack3DLayer.reset_view()` restores the default orbit and
  reframes the stack.
- The fading mist read as a regular grid of dots that resolves into vertical dashed bars on the 4x screen: the ordered dither was a lattice, not a mistake in its balance. The shipped kernel is a blue-noise tile now.
- The gas detail tracer was briefly stored in the density field's alpha channel, which a transparent viewport premultiplies, so the gas lost half its density every step (measured: field mean 0.022 to 0.0004 over 172 steps).

### Removed

- Removed `WaterSource` and `WaterDrain`. Building water by injecting volume at one
  point and deleting it at another is gone: place a `StaticWater` block where the
  water should be (it can hang in mid-air), or a `FluidRegion` when it has to flow.
  `room_00_00` now shows both a floating block and a floor pool. The source/drain
  gizmos, the `implicit_region_cells` fallback in `WaterGrid` and the three tests
  that covered them are gone with them.
- Removed `game/world/fog_door.gd` and its unused `door_id` export; migrate
  room overrides to the component prefab (`MIGRATION.md`).
- Removed `PingPongMotionComponent2D`; migrate authored platforms to `WaypointMotionComponent2D`.

## [0.1.0] - 2026-09-09

### Added

- Data-driven character motor, intent, sensors, movement profiles, and camera bounds.
- Composable moving, falling, rider-triggered, and conveyor platform behaviors.
- Generic interaction, stable-ID save, room, world graph, streaming, and transition contracts.
- Optional abilities, combat, Metroidvania, diagnostics, and World Editor addons.
- Independent movement, ability, combat, and Metroidvania example scenes.

### Changed

- Separated reusable framework code from reference game content.
- Moved map discovery and room authoring into optional addons.
- Defined relative, platform, and world velocity as distinct diagnostics.

### Removed

- Concrete one-way, moving, falling, and conveyor platform scripts in favor of native collision settings and composable components.
