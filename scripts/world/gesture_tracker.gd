extends RefCounted
## GestureTracker — turns raw pointers (fingers or a mouse button) into camera
## gestures. Holds no scene references, so it can be tested headlessly.
##
## Moves are only recorded; flush() applies them once per frame. Two fingers that
## move in the same frame therefore produce one combined update.

signal began(pos: Vector2)
signal ended
signal panned(from: Vector2, to: Vector2)
signal pan_ended(pos: Vector2, velocity: Vector2)
signal two_finger_moved(from: Vector2, to: Vector2, scale: float, twist: float)
signal tilted(dy: float)
signal tapped(pos: Vector2)
signal double_tapped(pos: Vector2)
signal placement_moved(pos: Vector2)
signal placement_released(pos: Vector2)
signal placement_aborted

enum State { IDLE, TAP_CANDIDATE, PAN_1F, TWO_FINGER_PENDING, PINCH_ZOOM_2F, TWIST_ROTATE, TILT_2F, PLACEMENT_DRAG }

const TOUCH_SLOP := 12.0
const TAP_MAX_MS := 450
const DOUBLE_TAP_MS := 320
const DOUBLE_TAP_DIST := 40.0

const PINCH_START := 12.0
const PINCH_JOIN := 26.0
const TWIST_START := 0.105  # 6°
const TWIST_JOIN := 0.175  # 10°
const TWIST_MIN_ARC := 8.0
const TILT_START := 10.0
const PENDING_MAX := 30.0

const VELOCITY_WINDOW_MS := 90
const VELOCITY_MIN_SPAN_MS := 24
const HOLD_STILL_MS := 60

var state: State = State.IDLE
## When true a one-finger drag moves the building ghost instead of the camera.
var placement_mode := false

var _points: Dictionary = {}  # id -> latest position
var _order: Array[int] = []  # ids, oldest first; the first two drive gestures
var _press_pos := Vector2.ZERO
var _press_ms := 0
var _slop := TOUCH_SLOP
var _last := Vector2.ZERO
var _samples: Array[Dictionary] = []

var _two_start_a := Vector2.ZERO
var _two_start_b := Vector2.ZERO
var _two_a := Vector2.ZERO
var _two_b := Vector2.ZERO
var _zoom_on := false
var _twist_on := false

var _last_tap_ms := -100000
var _last_tap_pos := Vector2.ZERO

func owns(id: int) -> bool:
	return _points.has(id)

func is_active() -> bool:
	return state != State.IDLE

func press(id: int, pos: Vector2, t_ms: int, slop: float = TOUCH_SLOP) -> void:
	if _points.has(id):
		return
	flush(t_ms)
	_points[id] = pos
	_order.append(id)
	match _order.size():
		1:
			_press_pos = pos
			_press_ms = t_ms
			_slop = slop
			_last = pos
			state = State.TAP_CANDIDATE
			began.emit(pos)
		2:
			var was_placing := state == State.PLACEMENT_DRAG
			_begin_two()
			if was_placing:
				placement_aborted.emit()

func move(id: int, pos: Vector2, _t_ms: int) -> void:
	if _points.has(id):
		_points[id] = pos

func release(id: int, pos: Vector2, t_ms: int, canceled: bool = false) -> void:
	if not _points.has(id):
		return
	if not canceled:
		_points[id] = pos
	flush(t_ms)
	var slot := _order.find(id)
	_points.erase(id)
	_order.remove_at(slot)
	if _order.is_empty():
		_finish(t_ms, canceled)
	elif _order.size() == 1:
		_begin_pan(_points[_order[0]], t_ms)
	elif slot < 2:
		_begin_two()

## Drops every pointer without emitting taps, drops or flings.
func reset() -> void:
	var was := state
	_points.clear()
	_order.clear()
	_samples.clear()
	state = State.IDLE
	if was == State.PLACEMENT_DRAG:
		placement_aborted.emit()
	if was != State.IDLE:
		ended.emit()

func flush(t_ms: int) -> void:
	match state:
		State.TAP_CANDIDATE:
			var pos: Vector2 = _points[_order[0]]
			if pos.distance_to(_press_pos) > _slop:
				if placement_mode:
					state = State.PLACEMENT_DRAG
					_last = pos
					placement_moved.emit(pos)
				else:
					_begin_pan(pos, t_ms)
		State.PLACEMENT_DRAG:
			var pos: Vector2 = _points[_order[0]]
			if pos != _last:
				_last = pos
				placement_moved.emit(pos)
		State.PAN_1F:
			var pos: Vector2 = _points[_order[0]]
			if pos != _last:
				var from := _last
				_last = pos
				_samples.append({"t": t_ms, "p": pos})
				panned.emit(from, pos)
		State.TWO_FINGER_PENDING, State.PINCH_ZOOM_2F, State.TWIST_ROTATE, State.TILT_2F:
			_flush_two()

func _begin_pan(pos: Vector2, t_ms: int) -> void:
	state = State.PAN_1F
	_last = pos
	_samples.clear()
	_samples.append({"t": t_ms, "p": pos})

func _begin_two() -> void:
	state = State.TWO_FINGER_PENDING
	_two_start_a = _points[_order[0]]
	_two_start_b = _points[_order[1]]
	_two_a = _two_start_a
	_two_b = _two_start_b
	_zoom_on = false
	_twist_on = false

func _flush_two() -> void:
	var a: Vector2 = _points[_order[0]]
	var b: Vector2 = _points[_order[1]]
	if a == _two_a and b == _two_b:
		return
	var spread := absf(a.distance_to(b) - _two_start_a.distance_to(_two_start_b))
	var turn := absf((_two_start_b - _two_start_a).angle_to(b - a))
	if state == State.TWO_FINGER_PENDING:
		_classify_two(a, b, spread, turn)
		# Start from here so crossing the threshold never makes the view jump.
		_two_a = a
		_two_b = b
		return
	var old_mid := (_two_a + _two_b) * 0.5
	var new_mid := (a + b) * 0.5
	if state == State.TILT_2F:
		_two_a = a
		_two_b = b
		tilted.emit(new_mid.y - old_mid.y)
		return
	var scale := 1.0
	if _zoom_on:
		scale = maxf(a.distance_to(b), 1.0) / maxf(_two_a.distance_to(_two_b), 1.0)
	var twist := 0.0
	if _twist_on:
		twist = (_two_b - _two_a).angle_to(b - a)
	_zoom_on = _zoom_on or spread >= PINCH_JOIN
	_twist_on = _twist_on or turn >= TWIST_JOIN
	_two_a = a
	_two_b = b
	two_finger_moved.emit(old_mid, new_mid, scale, twist)

func _classify_two(a: Vector2, b: Vector2, spread: float, turn: float) -> void:
	var da := a - _two_start_a
	var db := b - _two_start_b
	var mid := (da + db) * 0.5
	var arc := turn * _two_start_a.distance_to(_two_start_b) * 0.5
	var together := da.y * db.y > 0.0 and minf(absf(da.y), absf(db.y)) >= TILT_START * 0.5
	if together and absf(mid.y) >= TILT_START and absf(mid.y) > absf(mid.x) * 2.0 \
			and spread < absf(mid.y) * 0.6 and arc < absf(mid.y) * 0.6:
		state = State.TILT_2F
	elif turn >= TWIST_START and arc >= TWIST_MIN_ARC and arc > spread:
		state = State.TWIST_ROTATE
		_twist_on = true
	elif spread >= PINCH_START:
		state = State.PINCH_ZOOM_2F
		_zoom_on = true
	elif (absf(mid.x) >= TOUCH_SLOP and absf(mid.x) >= absf(mid.y)) or maxf(da.length(), db.length()) > PENDING_MAX:
		state = State.PINCH_ZOOM_2F

func _finish(t_ms: int, canceled: bool) -> void:
	var was := state
	var pos := _last
	state = State.IDLE
	if canceled:
		if was == State.PLACEMENT_DRAG:
			placement_aborted.emit()
	else:
		match was:
			State.TAP_CANDIDATE:
				if placement_mode or t_ms - _press_ms <= TAP_MAX_MS:
					_emit_tap(_press_pos, t_ms)
			State.PLACEMENT_DRAG:
				placement_released.emit(pos)
			State.PAN_1F:
				pan_ended.emit(pos, _velocity(t_ms))
	_samples.clear()
	ended.emit()

func _emit_tap(pos: Vector2, t_ms: int) -> void:
	var is_double := t_ms - _last_tap_ms <= DOUBLE_TAP_MS and pos.distance_to(_last_tap_pos) <= DOUBLE_TAP_DIST
	_last_tap_ms = -100000 if is_double else t_ms
	_last_tap_pos = pos
	tapped.emit(pos)
	if is_double:
		double_tapped.emit(pos)

## Pointer speed in pixels per second over the last moments of a pan.
func _velocity(t_ms: int) -> Vector2:
	if _samples.size() < 2:
		return Vector2.ZERO
	var newest: Dictionary = _samples[-1]
	if t_ms - int(newest["t"]) > HOLD_STILL_MS:
		return Vector2.ZERO
	var oldest := newest
	for i in range(_samples.size() - 1, -1, -1):
		if int(newest["t"]) - int(_samples[i]["t"]) > VELOCITY_WINDOW_MS:
			break
		oldest = _samples[i]
	var span := int(newest["t"]) - int(oldest["t"])
	if span < VELOCITY_MIN_SPAN_MS:
		return Vector2.ZERO
	return ((newest["p"] as Vector2) - (oldest["p"] as Vector2)) / (float(span) * 0.001)
