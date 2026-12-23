extends Camera3D
## OrbitCamera — smooth damped touch/mouse orbit, pinch & wheel zoom, WASD/arrow pan, auto-orbit.

var target := Vector3(0, 3.5, 0)
var yaw := 0.55
var pitch := 0.58
var distance := 52.0
var auto_orbit := false

var _target_goal := Vector3(0, 3.5, 0)
var _yaw_goal := 0.55
var _pitch_goal := 0.58
var _dist_goal := 52.0

const MIN_DIST := 14.0
const MAX_DIST := 200.0
const MIN_PITCH := 0.22
const MAX_PITCH := 1.28
const WORLD_LIMIT := 210.0

var _touches := {}
var _drag := false
var _last_pinch_dist := 0.0

func apply_graphics(cfg: Dictionary) -> void:
	var rs: float = clampf(float(cfg.get("render_scale", 1.0)), 0.7, 1.0)
	if get_viewport() != null:
		get_viewport().scaling_3d_scale = rs
	far = 640.0 if rs > 0.9 else 460.0

func _ready() -> void:
	_target_goal = target
	_yaw_goal = yaw
	_pitch_goal = pitch
	_dist_goal = distance
	var gs: Node = get_node_or_null("/root/GraphicsSettings")
	if gs != null:
		if gs.has_signal("graphics_changed") and not gs.is_connected("graphics_changed", apply_graphics):
			gs.connect("graphics_changed", apply_graphics)
		if gs.has_method("get_config"):
			apply_graphics(gs.call("get_config") as Dictionary)
	update_camera()

func focus_on(pos: Vector3, dist: float = -1.0) -> void:
	_target_goal = Vector3(clampf(pos.x, -WORLD_LIMIT, WORLD_LIMIT), pos.y, clampf(pos.z, -WORLD_LIMIT, WORLD_LIMIT))
	if dist > 0.0:
		_dist_goal = clampf(dist, MIN_DIST, MAX_DIST)

func _is_over_ui() -> bool:
	var vp := get_viewport()
	if vp == null:
		return false
	return vp.gui_get_hovered_control() != null

func _is_building_placement_active() -> bool:
	var bm: Node = get_parent().get_node_or_null("BuildingManager") if get_parent() != null else null
	if bm != null and "selected_id" in bm and str(bm.get("selected_id")) != "":
		return true
	return false

func _input(event: InputEvent) -> void:
	if auto_orbit:
		return
	if _is_over_ui() and (event is InputEventScreenTouch or event is InputEventScreenDrag or event is InputEventMouseButton):
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_touches[st.index] = st.position
			_last_pinch_dist = _pinch_dist()
		else:
			_touches.erase(st.index)
			_last_pinch_dist = _pinch_dist()
	elif event is InputEventMagnifyGesture:
		var mg := event as InputEventMagnifyGesture
		_dist_goal = clampf(_dist_goal / maxf(mg.factor, 0.2), MIN_DIST, MAX_DIST)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		_touches[sd.index] = sd.position
		if _touches.size() >= 2:
			var d := _pinch_dist()
			if _last_pinch_dist > 0.0 and d > 0.0:
				var factor := d / _last_pinch_dist
				if absf(factor - 1.0) > 0.01:
					_dist_goal = clampf(_dist_goal / factor, MIN_DIST, MAX_DIST)
			_last_pinch_dist = d
			var dd := _dist_goal * 0.0014
			var fwd := Vector3(-sin(_yaw_goal), 0, -cos(_yaw_goal))
			var right := Vector3(cos(_yaw_goal), 0, -sin(_yaw_goal))
			_target_goal -= right * sd.relative.x * dd * 0.5
			_target_goal -= fwd * sd.relative.y * dd * 0.5
			_clamp_target()
			get_viewport().set_input_as_handled()
		elif not _is_building_placement_active():
			_yaw_goal -= sd.relative.x * 0.0055
			_pitch_goal = clampf(_pitch_goal - sd.relative.y * 0.005, MIN_PITCH, MAX_PITCH)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_dist_goal = clampf(_dist_goal * 0.86, MIN_DIST, MAX_DIST)
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_dist_goal = clampf(_dist_goal / 0.86, MIN_DIST, MAX_DIST)
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			_drag = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_LEFT and not _is_building_placement_active():
			_drag = mb.pressed
	elif event is InputEventMouseMotion and _drag:
		if _is_over_ui():
			return
		var mm := event as InputEventMouseMotion
		_yaw_goal -= mm.relative.x * 0.0045
		_pitch_goal = clampf(_pitch_goal - mm.relative.y * 0.0042, MIN_PITCH, MAX_PITCH)
		get_viewport().set_input_as_handled()

func _clamp_target() -> void:
	_target_goal.x = clampf(_target_goal.x, -WORLD_LIMIT, WORLD_LIMIT)
	_target_goal.z = clampf(_target_goal.z, -WORLD_LIMIT, WORLD_LIMIT)

func _pinch_dist() -> float:
	if _touches.size() < 2:
		return 0.0
	var vals: Array = _touches.values()
	return (vals[0] as Vector2).distance_to(vals[1] as Vector2)

func _process(delta: float) -> void:
	if auto_orbit:
		_yaw_goal += delta * 0.10
		_pitch_goal = 0.44
		_dist_goal = 48.0
		_target_goal = Vector3(0, 4.5, 0)
	else:
		var pan := _dist_goal * 0.9 * delta
		var fwd := Vector3(-sin(_yaw_goal), 0, -cos(_yaw_goal))
		var right := Vector3(cos(_yaw_goal), 0, -sin(_yaw_goal))
		var moved := false
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			_target_goal -= right * pan
			moved = true
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			_target_goal += right * pan
			moved = true
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			_target_goal += fwd * pan
			moved = true
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			_target_goal -= fwd * pan
			moved = true
		if moved:
			_clamp_target()
	var smooth := 1.0 - exp(-10.0 * delta)
	target = target.lerp(_target_goal, smooth)
	yaw = lerp_angle(yaw, _yaw_goal, smooth)
	pitch = lerpf(pitch, _pitch_goal, smooth)
	distance = lerpf(distance, _dist_goal, smooth)
	update_camera()

func update_camera() -> void:
	var offset := Vector3(
		cos(pitch) * sin(yaw),
		sin(pitch),
		cos(pitch) * cos(yaw)
	) * distance
	var cam_pos := target + offset
	var terrain := get_parent().get_node_or_null("TerrainSource") if get_parent() != null else null
	if terrain != null and terrain.has_method("ground_height"):
		var gh: float = float(terrain.call("ground_height", cam_pos.x, cam_pos.z))
		cam_pos.y = maxf(cam_pos.y, gh + 3.0)
	global_position = cam_pos
	look_at(target, Vector3.UP)