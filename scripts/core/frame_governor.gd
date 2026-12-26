extends RefCounted
## Dynamic resolution and thermal auto-guard, driven by one FPS sample per
## second. Godot exposes no Android thermal API, so sustained low frame rate is
## the signal.

const Matrix := preload("res://scripts/core/settings_matrix.gd")
const STEP_DOWN := 0.07
const STEP_UP := 0.05
const LOW_SAMPLES := 2
const GOOD_SAMPLES := 8
const COOL_SAMPLES := 60

var scale := 1.0
var thermal_level := 0

var _goal := 60
var _max_scale := 1.0
var _dynamic := false
var _guard := "off"
var _low := 0
var _good := 0
var _hot := 0
var _cool := 0

func configure(target_fps: int, base_scale: float, dynamic_res: String, thermal_guard: String) -> void:
	_goal = target_fps if target_fps > 0 else 60
	_max_scale = base_scale
	_dynamic = dynamic_res == "auto"
	_guard = thermal_guard
	scale = base_scale
	thermal_level = 0
	_low = 0
	_good = 0
	_hot = 0
	_cool = 0

func sample(fps: float) -> void:
	if fps <= 1.0:
		return # Paused or backgrounded.
	var goal: float = minf(_goal, 30.0) if thermal_level >= 2 else float(_goal)
	if fps < goal * 0.85:
		_low += 1
		_good = 0
		_cool = 0
		# Heat is only suspected once resolution has nothing left to give.
		if not _dynamic or scale <= Matrix.SCALE_MIN + 0.001:
			_hot += 1
	elif fps >= goal * 0.95:
		_good += 1
		_cool += 1
		_low = 0
		_hot = 0
	else:
		_low = 0
		_good = 0
		_hot = 0
		_cool = 0
	if _dynamic and _low >= LOW_SAMPLES:
		_low = 0
		scale = maxf(Matrix.SCALE_MIN, scale - STEP_DOWN)
	if _dynamic and _good >= GOOD_SAMPLES:
		_good = 0
		scale = minf(_max_scale, scale + STEP_UP)
	_update_thermal()

func _update_thermal() -> void:
	if _guard == "off":
		return
	var needed: int = 10 if _guard == "aggressive" else 20
	var ceiling: int = 2 if _guard == "aggressive" else 1
	if _hot >= needed and thermal_level < ceiling:
		thermal_level += 1
		_hot = 0
		_cool = 0
	elif _cool >= COOL_SAMPLES and thermal_level > 0:
		thermal_level -= 1
		_cool = 0

## The frame rate a cap can actually deliver on this screen. With vsync a frame
## waits for a whole number of refreshes. 0 means uncapped (judged against 60).
static func reachable_fps(target_fps: int, refresh_hz: float, vsync: bool) -> int:
	var target: int = target_fps if target_fps > 0 else 60
	if refresh_hz <= 0.0 or not vsync:
		return target
	return roundi(refresh_hz / maxf(1.0, ceilf(refresh_hz / target - 0.01)))

## Preset suggestion from a short benchmark taken on `current`.
static func recommend(average_fps: float, current: String) -> String:
	var i: int = Matrix.PRESET_NAMES.find(current)
	if average_fps >= 58.0:
		i += 1
	elif average_fps < 28.0:
		i -= 2
	elif average_fps < 40.0:
		i -= 1
	return Matrix.PRESET_NAMES[clampi(i, 0, Matrix.PRESET_NAMES.size() - 1)]
