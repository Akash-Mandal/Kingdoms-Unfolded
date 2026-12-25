extends Node
## CameraSettings — player preferences for camera and touch controls.

signal changed

const SAVE_PATH := "user://settings/camera.json"
const SENS_MIN := 0.4
const SENS_MAX := 2.5
const DEFAULTS := {
	"one_finger_orbit": false,
	"inertia": true,
	"invert_x": false,
	"invert_y": false,
	"pan_sens": 1.0,
	"orbit_sens": 1.0,
	"zoom_sens": 1.0,
}

var save_path := SAVE_PATH
var _values: Dictionary = DEFAULTS.duplicate()

func _ready() -> void:
	load_settings()

func value(key: String) -> Variant:
	return _values.get(key, DEFAULTS.get(key))

func set_value(key: String, v: Variant) -> void:
	if not _apply(key, v):
		return
	save_settings()
	changed.emit()

func reset_defaults() -> void:
	_values = DEFAULTS.duplicate()
	save_settings()
	changed.emit()

func save_settings() -> void:
	DirAccess.make_dir_recursive_absolute(save_path.get_base_dir())
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f == null:
		push_warning("CameraSettings: could not write %s" % save_path)
		return
	f.store_string(JSON.stringify(_values))
	f.close()

func load_settings() -> void:
	_values = DEFAULTS.duplicate()
	if not FileAccess.file_exists(save_path):
		return
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(save_path)) != OK or not (json.data is Dictionary):
		push_warning("CameraSettings: ignoring unreadable %s" % save_path)
		return
	var saved: Dictionary = json.data
	for key: String in DEFAULTS:
		if saved.has(key):
			_apply(key, saved[key])

## Stores v if it has the right type for key. Returns false when rejected.
func _apply(key: String, v: Variant) -> bool:
	if not DEFAULTS.has(key):
		return false
	if DEFAULTS[key] is bool:
		if not (v is bool):
			return false
		_values[key] = v
		return true
	if not (v is float or v is int) or not is_finite(float(v)):
		return false
	_values[key] = clampf(float(v), SENS_MIN, SENS_MAX)
	return true
