# Track 1 — Touch Camera, Input & Ergonomics Implementation Plan

> **For agentic workers:** Use superpowers:executing-plans to work through this task-by-task. Steps use checkbox (`- [x]`) syntax.

**Goal:** Make camera and placement input feel effortless and predictable on touch, with mouse/trackpad parity.

**Architecture:** A pure `GestureTracker` (no scene access) turns raw pointers into semantic gestures, once per frame. A pure `CameraPose` does projection math. `camera_controller.gd` is the only node that reads pointer input for the world; it applies gestures to the pose and re-emits taps and placement drags, which `building_manager.gd` consumes as signals instead of reading input itself.

**Tech Stack:** Godot 4.7.2, GDScript, headless `SceneTree` tests.

**Spec:** `docs/superpowers/specs/2026-12-25-grand-upgrade-design.md` §8 Track 1

## Global Constraints

- `snake_case`, past-tense signals, explicit types on `Variant` returns (`INFERENCE_ON_VARIANT` is an error in CI).
- `smoke_test.gd`, `test_catalogs.gd`, `test_systems.gd` pass unchanged.
- CI stays manual-only. No push until the track is finished; push with `[skip ci]`.
- No new assets or packages.
- Touch targets ≥ 48 units.

## Design decisions (refining the spec)

| Topic | Decision |
|---|---|
| Pointer ownership | A pointer belongs to the camera only if its *press* reaches `_unhandled_input` (no UI took it). Owned drags/releases are then read in `_input`, so a pan that slides over the HUD keeps working and a drag that starts on the HUD never moves the camera. |
| Emulated mouse | Mouse events with `device == InputEvent.DEVICE_ID_EMULATION` are ignored by the world; they exist only so Buttons work. |
| Coalescing | Finger moves are stored and applied in one `flush()` per frame. This removes the per-finger double-apply bug. |
| Pinning | Pan/pinch/twist share one solve: the ground point under the old centre must be under the new centre. Ground plane height is sampled where the gesture begins. |
| Extra states | `TWO_FINGER_PENDING` is added to the spec's list: two fingers down, intent not yet clear. |
| Twist + pinch | Whichever crosses its threshold first names the state; the other unlocks later at a higher threshold. Tilt is exclusive. |
| Placement | Tap places. One-finger drag moves the ghost (raised 64 units above the finger) and release places. Second finger, or release over UI, never places. |
| Pivot | When motion ends the pivot is re-seated on the terrain at screen centre, with no visible change, so orbiting stays natural after a long pan. |
| Observe Rival | Camera API and bounds ship now; the UI entry point arrives with rival islands in Track 3. |
| Follow Selected | Tapping a citizen or building shows a small chip with Follow / Focus. The full inspector is Track 9. |

## Review Focus

1. App loses focus or the OS cancels a touch mid-gesture → no stuck finger, no phantom tap.
2. Third finger or palm lands during a pinch → no jump.
3. Finger pauses before lifting → no fling.
4. A followed citizen is removed → camera returns to Free, no error.
5. `camera.json` is corrupt or holds out-of-range values → defaults/clamped, camera still usable.

---

### Task 1: GestureTracker

**Files:** Create `scripts/world/gesture_tracker.gd`; Test `scripts/tests/test_camera.gd`

**Produces:** `enum State {IDLE, TAP_CANDIDATE, PAN_1F, TWO_FINGER_PENDING, PINCH_ZOOM_2F, TWIST_ROTATE, TILT_2F, PLACEMENT_DRAG}`; `state`, `placement_mode: bool`; `press(id, pos, t_ms, slop := 12.0)`, `move(id, pos, t_ms)`, `release(id, pos, t_ms, canceled := false)`, `flush(t_ms)`, `reset()`, `owns(id) -> bool`; signals `began(pos)`, `panned(from, to)`, `pan_ended(pos, velocity)`, `two_finger_moved(from, to, scale, twist)`, `tilted(dy)`, `tapped(pos)`, `double_tapped(pos)`, `placement_moved(pos)`, `placement_released(pos)`, `placement_aborted()`, `ended()`.

- [x] Tests: tap inside slop; drag past slop is never a tap; both fingers moving in one frame give exactly one update; pinch, twist and tilt each classify correctly; pinch→one finger continues as pan with no tap; paused finger has zero velocity; cancel and reset produce no tap; third finger causes no update jump; placement drag, release and abort.
- [x] Run, see it fail (script missing); implement; run, see it pass.

### Task 2: CameraPose

**Files:** Create `scripts/world/camera_pose.gd`; extend `test_camera.gd`

**Produces:** static `offset(yaw, pitch, dist) -> Vector3`, `transform_for(eye, target) -> Transform3D`, `ray_dir(xf, screen, view_size, fov_deg) -> Vector3`, `plane_point(xf, screen, view_size, fov_deg, plane_y, max_range) -> Vector3`.

- [x] Tests: `ray_dir` matches `Camera3D.project_ray_normal`; `plane_point` is finite and range-limited for rays at or above the horizon.

### Task 3: CameraSettings

**Files:** Create `scripts/core/camera_settings.gd`; Modify `project.godot` (autoload); extend tests

**Produces:** autoload `CameraSettings`; keys `one_finger_orbit`, `inertia`, `invert_x`, `invert_y` (bool), `pan_sens`, `orbit_sens`, `zoom_sens` (0.4–2.5); `value(key) -> Variant`, `set_value(key, v)`, `reset_defaults()`, `changed` signal; persisted at `user://settings/camera.json`.

- [x] Tests: round-trip, clamping, wrong types, corrupt file.

### Task 4: Camera controller

**Files:** Rewrite `scripts/world/camera_controller.gd`; extend tests

**Produces:** `enum Mode {FREE_RTS, OBSERVE_RIVAL, FOLLOW_SELECTED, PHOTO}`; `mode`; `focus_on(pos, dist)`, `reset_north()`, `follow(provider: Callable, dist)`, `observe_region(center, radius, dist)`, `set_photo(on)`, `set_free()`; signals `mode_changed(mode)`, `tapped`, `double_tapped`, `placement_moved`, `placement_released`, `placement_aborted`, `secondary_tapped`; existing `auto_orbit`, `apply_graphics(cfg)` keep working.

- [x] Tests on a flat stand-in terrain: pan pins the ground point (< 1 px); pinch pins the centre (< 1 px) while distance changes by the scale; twist pins both fingers; fling coasts and stops; out-of-bounds pan springs back; clearance over terrain and buildings; north reset takes the short way; follow ends when its provider returns null; re-seating the pivot does not move the eye.

### Task 5: BuildingManager consumes gestures

**Files:** Modify `scripts/world/building_manager.gd`

**Produces:** `clearance_height(x, z) -> float` (`-INF` if clear), `pick_at(screen) -> Dictionary`, signal `entity_tapped(info)`; `_input` removed.

- [x] Integration tests against `main.tscn` using `Input.parse_input_event`: tap places one building; drag+release places one; second finger places none; release over HUD places none; drag starting on HUD does not move the camera.

### Task 6: UI

**Files:** Create `scripts/ui/camera_dock.gd`, `scripts/ui/camera_settings_panel.gd`, `scripts/ui/ui_hit_test.gd`; Modify `kingdom_drawer.gd`, `graphics_settings.gd`, `hud.gd`, `tutorial.gd`, `ui_theme.gd`, `main.gd`

- [x] Backdrops close on *release* of touch or mouse. Test: tapping the drawer backdrop closes it and sends no tap to the world.
- [x] Dock: compass (tap = north), photo mode, controls panel, selection chip with Follow/Focus.
- [x] Placement banner and tutorial copy describe the new gestures.
- [x] Screenshot the running game and look at it.

### Task 7: Gate

**Files:** Modify `.github/workflows/build.yml` (add the test step only; triggers untouched), `docs/superpowers/specs/2026-12-25-grand-upgrade-design.md` (status), `README.md`

- [x] All four suites pass; review the full diff; commit; push with `[skip ci]`.

## Outcome and deviations

- **Citizens were invisible before this track.** Two bugs in `agent_manager.gd` hid the whole crowd: an inverted frustum test, and hidden instances parked at y = -9999, which moved the crowd's bounds out of visibility range. Both fixed here because Follow is meaningless without visible people. Citizens now cost GPU time they did not before, so frame rate needs checking on a real device.
- Scene-level tests moved to their own file, `test_input_scene.gd`, because they need autoloads. Both new suites also fail if a script error stops a section early.
- Vertical orbit drag changed direction: dragging down now looks further down, matching the two-finger tilt. "Reverse up/down tilting" restores the old feel.
- Not verified: feel and frame rate on a physical Android device; `DebugOverlay` perf check.
- Known, left for Track 2: `terrain.gd`, `agent_manager.gd` and `environment_rig.gd` connect one-argument handlers to the two-argument `graphics_changed` signal. `main.gd` already forwards the change correctly.
