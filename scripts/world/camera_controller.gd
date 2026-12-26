extends Camera3D
## Camera controller — RTS pan, centre-anchored pinch, twist, tilt, inertia and
## camera modes. It is the only node that reads world pointer input; taps and
## placement drags are passed on as signals.
##
## Ownership rule: a pointer drives the world only if its press reached
## _unhandled_input (no UI control took it). After that its moves are read in
## _input, so sliding across the HUD does not interrupt the gesture.

const GestureTracker := preload("res://scripts/world/gesture_tracker.gd")
const CameraPose := preload("res://scripts/world/camera_pose.gd")
const UiHitTest := preload("res://scripts/ui/ui_hit_test.gd")

signal mode_changed(mode: Mode)
signal tapped(pos: Vector2)
signal double_tapped(pos: Vector2)
signal secondary_tapped(pos: Vector2)
signal placement_moved(pos: Vector2)
signal placement_released(pos: Vector2)
signal placement_aborted

enum Mode { FREE_RTS, OBSERVE_RIVAL, FOLLOW_SELECTED, PHOTO }

const MIN_DIST := 14.0
const MAX_DIST := 320.0
const MIN_PITCH := 0.22
const MAX_PITCH := 1.28
const PHOTO_MIN_DIST := 6.0
const PHOTO_MIN_PITCH := 0.06
const WORLD_LIMIT := 210.0
const SOFT_EDGE := 40.0
const SEA_Y := 0.75

const GROUND_CLEARANCE := 3.0
const PHOTO_CLEARANCE := 1.2

const MOUSE_POINTER := 1000
const MOUSE_SLOP := 4.0
const PLACEMENT_LIFT := 64.0  # keeps the ghost visible above the fingertip

const ORBIT_X := 0.0055
const ORBIT_Y := 0.005
const SMOOTHING := 10.0
const COAST_DAMPING := 4.5
const COAST_STOP := 0.02  # fraction of distance per second
const COAST_MAX := 3.0
const EDGE_SPRING := 8.0
const WHEEL_STEP := 0.86

var target := Vector3(0, 3.5, 0)
var yaw := 0.55
var pitch := 0.58
var distance := 52.0
var mode: Mode = Mode.FREE_RTS
## Slow automatic turn, available in photo mode.
var cinematic_drift := false
## Whether the player last used a finger (true) or a mouse (false).
var using_touch := DisplayServer.is_touchscreen_available()
var auto_orbit := false:
	set(on):
		auto_orbit = on
		if on:
			_drop_pointers()
			set_free()

var _target_goal := target
var _yaw_goal := yaw
var _pitch_goal := pitch
var _dist_goal := distance

var _tracker := GestureTracker.new()
var _orbit_button := MOUSE_BUTTON_NONE
var _orbit_press := Vector2.ZERO
var _orbit_moved := false

var _grabbing := false
var _anchor_y := 0.0
var _coast := Vector3.ZERO
var _springing := false
var _needs_reseat := false

var _follow_provider := Callable()
var _bounds_center := Vector3.ZERO
## How far the view may pan; follows the size of the island.
var world_limit := WORLD_LIMIT
var _bounds_half := WORLD_LIMIT

var _terrain: Node
var _buildings: Node
var _prefs: Node

func _ready() -> void:
	_target_goal = target
	_yaw_goal = yaw
	_pitch_goal = pitch
	_dist_goal = distance
	_prefs = get_node_or_null("/root/CameraSettings")
	_tracker.began.connect(func(_pos: Vector2) -> void: _coast = Vector3.ZERO)
	_tracker.panned.connect(_on_panned)
	_tracker.pan_ended.connect(_on_pan_ended)
	_tracker.two_finger_moved.connect(_on_two_finger_moved)
	_tracker.tilted.connect(_on_tilted)
	_tracker.ended.connect(_on_gesture_ended)
	_tracker.tapped.connect(func(pos: Vector2) -> void: tapped.emit(pos))
	_tracker.double_tapped.connect(func(pos: Vector2) -> void: double_tapped.emit(pos))
	_tracker.placement_moved.connect(func(pos: Vector2) -> void: placement_moved.emit(_ghost_point(pos)))
	_tracker.placement_released.connect(_on_placement_released)
	_tracker.placement_aborted.connect(func() -> void: placement_aborted.emit())
	# Graphics changes arrive through main.gd, which calls apply_graphics().
	var gs: Node = get_node_or_null("/root/GraphicsSettings")
	if gs != null and gs.has_method("get_config"):
		apply_graphics(gs.call("get_config") as Dictionary)
	update_camera()

func _notification(what: int) -> void:
	# The OS does not send releases for touches it takes away.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_drop_pointers()

func apply_graphics(cfg: Dictionary) -> void:
	far = float(cfg.get("camera_far", 640.0))

# ───────── Public API ─────────

func set_world_extent(half: float) -> void:
	world_limit = maxf(WORLD_LIMIT, half * 0.75)
	_bounds_center = Vector3.ZERO
	_bounds_half = world_limit

func focus_on(pos: Vector3, dist: float = -1.0) -> void:
	if mode == Mode.FOLLOW_SELECTED:
		set_free()
	_stop_motion()
	_target_goal = _clamp_to_bounds(pos)
	if dist > 0.0:
		_dist_goal = clampf(dist, _min_dist(), MAX_DIST)

func reset_north() -> void:
	_yaw_goal = roundf(yaw / TAU) * TAU

## Tracks an entity. provider returns its Vector3 position, or null once it is gone.
func follow(provider: Callable, dist: float = -1.0) -> void:
	_stop_motion()
	_follow_provider = provider
	if dist > 0.0:
		_dist_goal = clampf(dist, MIN_DIST, MAX_DIST)
	_set_mode(Mode.FOLLOW_SELECTED)

## Moves the camera and its limits to another region, such as a rival island.
func observe_region(center: Vector3, radius: float, dist: float) -> void:
	_stop_motion()
	_bounds_center = center
	_bounds_half = maxf(radius, 1.0)
	_target_goal = center
	_dist_goal = clampf(dist, MIN_DIST, MAX_DIST)
	_set_mode(Mode.OBSERVE_RIVAL)

func set_photo(on: bool) -> void:
	if on:
		_set_mode(Mode.PHOTO)
	elif mode == Mode.PHOTO:
		set_free()

func set_free() -> void:
	_set_mode(Mode.FREE_RTS)

func is_gesturing() -> bool:
	return _tracker.is_active() or _orbit_button != MOUSE_BUTTON_NONE

## Where a screen point meets the terrain or sea, or null if it shows only sky.
func pick_ground(screen: Vector2) -> Variant:
	return _march(global_position, CameraPose.ray_dir(global_transform, screen, _view_size(), fov), 900.0)

# ───────── Input ─────────

func _unhandled_input(event: InputEvent) -> void:
	if auto_orbit or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed and not st.canceled:
			_press(st.index, st.position, true)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			return
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				_press(MOUSE_POINTER, mb.position, false)
			MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
				if _orbit_button == MOUSE_BUTTON_NONE:
					_orbit_button = mb.button_index
					_orbit_press = mb.position
					_orbit_moved = false
					_coast = Vector3.ZERO
			MOUSE_BUTTON_WHEEL_UP:
				_zoom_at(mb.position, 1.0 / WHEEL_STEP)
			MOUSE_BUTTON_WHEEL_DOWN:
				_zoom_at(mb.position, WHEEL_STEP)
			_:
				return
	elif event is InputEventMagnifyGesture:
		var mg := event as InputEventMagnifyGesture
		_zoom_at(mg.position, maxf(mg.factor, 0.2))
	elif event is InputEventPanGesture:
		var pg := event as InputEventPanGesture
		_grab(pg.position)
		_pan_view(pg.position, pg.position - pg.delta * 24.0)
		_grabbing = false
		_needs_reseat = true
	else:
		return
	get_viewport().set_input_as_handled()

func _input(event: InputEvent) -> void:
	if auto_orbit or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	var now := Time.get_ticks_msec()
	if event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if not _tracker.owns(sd.index):
			return
		_tracker.move(sd.index, sd.position, now)
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if (st.pressed and not st.canceled) or not _tracker.owns(st.index):
			return
		_tracker.release(st.index, st.position, now, st.canceled)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if not _tracker.is_active():
			using_touch = false
		if _orbit_button != MOUSE_BUTTON_NONE:
			if not _orbit_moved and mm.position.distance_to(_orbit_press) <= MOUSE_SLOP:
				return
			_orbit_moved = true
			_sync_goals()
			_orbit(mm.relative)
		elif _tracker.owns(MOUSE_POINTER):
			_tracker.move(MOUSE_POINTER, mm.position, now)
		else:
			return
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			return
		if mb.button_index == MOUSE_BUTTON_LEFT and _tracker.owns(MOUSE_POINTER):
			_tracker.release(MOUSE_POINTER, mb.position, now, mb.canceled)
		elif mb.button_index != MOUSE_BUTTON_NONE and mb.button_index == _orbit_button:
			_orbit_button = MOUSE_BUTTON_NONE
			if not _orbit_moved and mb.button_index == MOUSE_BUTTON_RIGHT:
				secondary_tapped.emit(mb.position)
		else:
			return
	else:
		return
	get_viewport().set_input_as_handled()

func _press(id: int, pos: Vector2, is_touch: bool) -> void:
	if not _tracker.is_active():
		using_touch = is_touch
		_tracker.placement_mode = _is_placing()
	_tracker.press(id, pos, Time.get_ticks_msec(), GestureTracker.TOUCH_SLOP if is_touch else MOUSE_SLOP)

func _drop_pointers() -> void:
	_tracker.reset()
	_orbit_button = MOUSE_BUTTON_NONE
	_coast = Vector3.ZERO

func _is_placing() -> bool:
	var bm := _building_manager()
	return bm != null and str(bm.get("selected_id")) != ""

func _ghost_point(pos: Vector2) -> Vector2:
	return pos - Vector2(0, PLACEMENT_LIFT) if using_touch else pos

func _on_placement_released(pos: Vector2) -> void:
	if UiHitTest.blocks(get_viewport(), pos):
		placement_aborted.emit()
	else:
		placement_released.emit(_ghost_point(pos))

# ───────── Gestures → goals ─────────

func _on_panned(from: Vector2, to: Vector2) -> void:
	if _pref_on("one_finger_orbit") and mode != Mode.OBSERVE_RIVAL:
		_sync_goals()
		_orbit(to - from)
		return
	if mode == Mode.FOLLOW_SELECTED:
		set_free()
	_grab(from)
	_pan_view(from, from + (to - from) * _pref_num("pan_sens"))

func _on_pan_ended(pos: Vector2, velocity: Vector2) -> void:
	if velocity == Vector2.ZERO or not _pref_on("inertia") or _pref_on("one_finger_orbit"):
		return
	_grab(pos)
	var dt := 0.016
	var step := velocity * dt * _pref_num("pan_sens")
	_coast = (_goal_point(pos) - _goal_point(pos + step)) / dt
	_coast = _coast.limit_length(_dist_goal * COAST_MAX)
	_grabbing = false

func _on_two_finger_moved(from: Vector2, to: Vector2, scale_by: float, twist: float) -> void:
	_grab(from)
	var held := _goal_point(from)
	_dist_goal = clampf(_dist_goal / pow(scale_by, _pref_num("zoom_sens")), _min_dist(), MAX_DIST)
	_yaw_goal += twist
	if mode != Mode.FOLLOW_SELECTED:
		_pin(held, to)

func _on_tilted(dy: float) -> void:
	_sync_goals()
	_orbit(Vector2(0, dy))

func _on_gesture_ended() -> void:
	_grabbing = false

func _orbit(delta: Vector2) -> void:
	var sens := _pref_num("orbit_sens")
	var sx := -1.0 if _pref_on("invert_x") else 1.0
	var sy := -1.0 if _pref_on("invert_y") else 1.0
	_yaw_goal -= delta.x * ORBIT_X * sens * sx
	_pitch_goal = clampf(_pitch_goal + delta.y * ORBIT_Y * sens * sy, _min_pitch(), MAX_PITCH)

func _pan_view(from: Vector2, to: Vector2) -> void:
	_pin(_goal_point(from), to)

func _zoom_at(screen: Vector2, scale_by: float) -> void:
	_coast = Vector3.ZERO
	var under: Variant = pick_ground(screen)
	_dist_goal = clampf(_dist_goal / pow(scale_by, _pref_num("zoom_sens")), _min_dist(), MAX_DIST)
	if under != null and mode != Mode.FOLLOW_SELECTED:
		_pin(under as Vector3, screen)
	_needs_reseat = true

## Starts direct manipulation: the view now tracks the goals exactly.
func _grab(screen: Vector2) -> void:
	if _grabbing:
		return
	_sync_goals()
	_grabbing = true
	_springing = false
	_needs_reseat = true
	var hit: Variant = pick_ground(screen)
	_anchor_y = (hit as Vector3).y if hit != null else target.y

## Cancels any easing still in flight so a gesture starts from what is on screen.
func _sync_goals() -> void:
	_coast = Vector3.ZERO
	if _grabbing or is_zero_approx(_settle_error()):
		return
	_target_goal = target
	_yaw_goal = yaw
	_pitch_goal = pitch
	_dist_goal = distance

func _stop_motion() -> void:
	_coast = Vector3.ZERO
	_springing = false
	_needs_reseat = false

## Shifts the pivot so world point `held` appears at `screen`. Terrain clearance
## can bend the eye position, hence the few refinement passes.
func _pin(held: Vector3, screen: Vector2) -> void:
	var goal := _target_goal
	for i in 4:
		var seen := CameraPose.plane_point(_view_for(goal), screen, _view_size(), fov, held.y, _pick_range())
		var miss := Vector3(held.x - seen.x, 0.0, held.z - seen.z)
		goal += miss
		if miss.length_squared() < 0.000001:
			break
	_target_goal = _soften(_target_goal, goal)

func _goal_point(screen: Vector2) -> Vector3:
	return CameraPose.plane_point(_view_for(_target_goal), screen, _view_size(), fov, _anchor_y, _pick_range())

func _view_for(at: Vector3) -> Transform3D:
	return CameraPose.transform_for(_eye(at, _yaw_goal, _pitch_goal, _dist_goal), at)

func _pick_range() -> float:
	return maxf(_dist_goal * 4.0, 200.0)

# ───────── Bounds ─────────

func _clamp_to_bounds(p: Vector3) -> Vector3:
	return Vector3(
		clampf(p.x, _bounds_center.x - _bounds_half, _bounds_center.x + _bounds_half),
		p.y,
		clampf(p.z, _bounds_center.z - _bounds_half, _bounds_center.z + _bounds_half))

func _soften(old: Vector3, new: Vector3) -> Vector3:
	return Vector3(
		_soft_axis(old.x - _bounds_center.x, new.x - _bounds_center.x) + _bounds_center.x,
		new.y,
		_soft_axis(old.z - _bounds_center.z, new.z - _bounds_center.z) + _bounds_center.z)

## Outward movement meets growing resistance past the limit.
func _soft_axis(old: float, new: float) -> float:
	var side := signf(new)
	var o := old * side
	var n := new * side
	if n <= _bounds_half or n <= o:
		return new
	var base := maxf(o, _bounds_half)
	var room := maxf(0.0, _bounds_half + SOFT_EDGE - base)
	return (base + room * (1.0 - exp(-(n - base) / SOFT_EDGE))) * side

# ───────── Per-frame update ─────────

func _process(delta: float) -> void:
	_tracker.flush(Time.get_ticks_msec())
	var direct := false
	if auto_orbit:
		_yaw_goal += delta * 0.10
		_pitch_goal = 0.44
		_dist_goal = 48.0
		_target_goal = Vector3(0, 4.5, 0)
	else:
		if mode == Mode.FOLLOW_SELECTED:
			_update_follow()
		if mode == Mode.PHOTO and cinematic_drift and not is_gesturing():
			_yaw_goal += delta * 0.06
		_keyboard_pan(delta)
		direct = _grabbing or _update_coast(delta)
		direct = _update_edges(delta) or direct
	if direct:
		target = _target_goal
		yaw = _yaw_goal
		pitch = _pitch_goal
		distance = _dist_goal
	else:
		var smooth := 1.0 - exp(-SMOOTHING * delta)
		target = target.lerp(_target_goal, smooth)
		yaw = lerpf(yaw, _yaw_goal, smooth)
		pitch = lerpf(pitch, _pitch_goal, smooth)
		distance = lerpf(distance, _dist_goal, smooth)
		if _needs_reseat and not is_gesturing() and _settle_error() < 0.02:
			_needs_reseat = false
			_reseat_pivot()
	update_camera()

func _update_follow() -> void:
	var p: Variant = _follow_provider.call() if _follow_provider.is_valid() else null
	if p is Vector3:
		_target_goal = p
	else:
		set_free()

func _update_coast(delta: float) -> bool:
	if _coast == Vector3.ZERO:
		return false
	var decay := exp(-COAST_DAMPING * delta)
	_target_goal = _soften(_target_goal, _target_goal + _coast * (1.0 - decay) / COAST_DAMPING)
	_coast *= decay
	if _coast.length() < _dist_goal * COAST_STOP:
		_coast = Vector3.ZERO
	return true

func _update_edges(delta: float) -> bool:
	if _grabbing or _coast != Vector3.ZERO or mode == Mode.FOLLOW_SELECTED:
		return false
	var home := _clamp_to_bounds(_target_goal)
	if home.is_equal_approx(_target_goal):
		var was := _springing
		_springing = false
		return was
	# Ease from what is on screen; far-away returns use normal smoothing.
	if not _springing and _settle_error() > 0.02:
		_target_goal = home
		return false
	_springing = true
	_target_goal = _target_goal.lerp(home, 1.0 - exp(-EDGE_SPRING * delta))
	if _target_goal.distance_to(home) < 0.02:
		_target_goal = home
	return true

func _keyboard_pan(delta: float) -> void:
	var dir := Vector2.ZERO
	if not (get_viewport().gui_get_focus_owner() is LineEdit):
		dir.x = float(Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)) - float(Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT))
		dir.y = float(Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)) - float(Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN))
	if dir == Vector2.ZERO:
		return
	if mode == Mode.FOLLOW_SELECTED:
		set_free()
	_coast = Vector3.ZERO
	var fwd := Vector3(-sin(_yaw_goal), 0, -cos(_yaw_goal))
	var right := Vector3(cos(_yaw_goal), 0, -sin(_yaw_goal))
	_target_goal = _clamp_to_bounds(_target_goal + (right * dir.x + fwd * dir.y).normalized() * _dist_goal * 0.9 * delta)
	_needs_reseat = true

func update_camera() -> void:
	global_transform = CameraPose.transform_for(_eye(target, yaw, pitch, distance), target)

## Eye position for a pose, lifted over terrain, water and buildings.
func _eye(at: Vector3, at_yaw: float, at_pitch: float, at_dist: float) -> Vector3:
	var eye := at + CameraPose.offset(at_yaw, at_pitch, at_dist)
	var clearance := PHOTO_CLEARANCE if mode == Mode.PHOTO else GROUND_CLEARANCE
	eye.y = maxf(eye.y, _surface(eye.x, eye.z) + clearance)
	var bm := _building_manager()
	if bm != null and bm.has_method("clearance_height"):
		eye.y = maxf(eye.y, float(bm.call("clearance_height", eye.x, eye.z)))
	return eye

## Moves the pivot along the view axis onto the terrain. The picture does not
## change, but later orbits turn around what is actually at screen centre.
func _reseat_pivot() -> void:
	if mode == Mode.FOLLOW_SELECTED:
		return
	var eye := _eye(target, yaw, pitch, distance)
	if eye.distance_to(target + CameraPose.offset(yaw, pitch, distance)) > 0.01:
		return
	var hit: Variant = _march(eye, (target - eye).normalized(), MAX_DIST)
	if hit == null:
		return
	var d := eye.distance_to(hit as Vector3)
	if d < _min_dist() or d > MAX_DIST:
		return
	target = hit
	distance = d
	_target_goal = target
	_yaw_goal = yaw
	_pitch_goal = pitch
	_dist_goal = distance

func _settle_error() -> float:
	return target.distance_to(_target_goal) + absf(distance - _dist_goal) + absf(yaw - _yaw_goal) * 20.0 + absf(pitch - _pitch_goal) * 20.0

# ───────── Helpers ─────────

func _set_mode(next: Mode) -> void:
	if next != Mode.FOLLOW_SELECTED:
		_follow_provider = Callable()
	if next == mode:
		return
	var had := mode
	mode = next
	if had == Mode.OBSERVE_RIVAL:
		_bounds_center = Vector3.ZERO
		_bounds_half = world_limit
		_target_goal = _clamp_to_bounds(_target_goal)
	if had == Mode.PHOTO:
		cinematic_drift = false
		_dist_goal = maxf(_dist_goal, MIN_DIST)
		_pitch_goal = maxf(_pitch_goal, MIN_PITCH)
	mode_changed.emit(mode)

func _min_dist() -> float:
	return PHOTO_MIN_DIST if mode == Mode.PHOTO else MIN_DIST

func _min_pitch() -> float:
	return PHOTO_MIN_PITCH if mode == Mode.PHOTO else MIN_PITCH

func _pref_on(key: String) -> bool:
	return _prefs != null and bool(_prefs.call("value", key))

func _pref_num(key: String) -> float:
	return float(_prefs.call("value", key)) if _prefs != null else 1.0

func _view_size() -> Vector2:
	return get_viewport().get_visible_rect().size

func _surface(x: float, z: float) -> float:
	if _terrain == null or not is_instance_valid(_terrain):
		_terrain = get_parent().get_node_or_null("TerrainSource") if get_parent() != null else null
	if _terrain == null or not _terrain.has_method("ground_height"):
		return SEA_Y
	return maxf(float(_terrain.call("ground_height", x, z)), SEA_Y)

func _building_manager() -> Node:
	if _buildings == null or not is_instance_valid(_buildings):
		_buildings = get_parent().get_node_or_null("BuildingManager") if get_parent() != null else null
	return _buildings

## Walks a ray until it drops below the surface, then refines the crossing.
func _march(from: Vector3, dir: Vector3, max_range: float) -> Variant:
	var t := 0.0
	var above := from.y - _surface(from.x, from.z)
	if above <= 0.0:
		return null
	while t < max_range:
		var next := minf(t + clampf(above * 0.5, 0.5, 12.0), max_range)
		var p := from + dir * next
		above = p.y - _surface(p.x, p.z)
		if above <= 0.0:
			var lo := t
			var hi := next
			for i in 14:
				var m := (lo + hi) * 0.5
				var q := from + dir * m
				if q.y > _surface(q.x, q.z):
					lo = m
				else:
					hi = m
			var hit := from + dir * hi
			hit.y = _surface(hit.x, hit.z)
			return hit
		t = next
	return null
