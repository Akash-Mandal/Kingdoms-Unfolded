extends Node
## Device settings: persists the Settings Matrix, applies engine-level values and
## announces the effective config. World nodes get it through main.gd.

signal graphics_changed(preset: String, config: Dictionary)

const Matrix := preload("res://scripts/core/settings_matrix.gd")
const Governor := preload("res://scripts/core/frame_governor.gd")
const VAULT_PATH := "user://settings/graphics.json"
const OVERRIDE_PATH := "user://override.cfg"

var current_preset := "balanced"
var current_config: Dictionary = {}
var device_tier := "mid"
var renderer_name := ""

var _governor: RefCounted = Governor.new()
var _sample_time := 0.0
var _benchmarking := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	renderer_name = RenderingServer.get_current_rendering_method()
	if FileAccess.file_exists(VAULT_PATH):
		_load()
	else:
		device_tier = auto_detect()
		current_preset = tier_to_preset(device_tier)
		current_config = Matrix.preset(current_preset)
		save()
		_write_renderer_override()
	_refresh.call_deferred()

func tier_to_preset(tier: String) -> String:
	return {"low": "potato", "entry": "low", "mid": "balanced", "high": "high"}.get(tier, "balanced")

func auto_detect() -> String:
	var cores: int = OS.get_processor_count()
	var mem_mb: float = _get_memory_mb()
	var screen_px: int = _get_screen_pixels()
	var rend: String = str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "")).to_lower()
	var adapter: String = ""
	if RenderingServer.has_method("get_video_adapter_name"):
		adapter = str(RenderingServer.get_video_adapter_name()).to_lower()
	var low_mem: bool = mem_mb > 0 and mem_mb < 2800
	var mid_mem: bool = mem_mb > 0 and mem_mb < 4500
	var small_screen: bool = screen_px > 0 and screen_px < 1000000
	var is_gl: bool = rend == "gl_compatibility" or adapter.contains("adreno 3") or adapter.contains("mali-4")
	if cores <= 3 or low_mem or small_screen or is_gl:
		return "low"
	if mid_mem:
		return "entry"
	if cores <= 6 or screen_px < 2073600:
		return "mid"
	return "high"

func _get_memory_mb() -> float:
	var info: Variant = null
	if OS.has_method("get_memory_info"):
		info = OS.call("get_memory_info")
		if typeof(info) == TYPE_DICTIONARY:
			var phys: Variant = (info as Dictionary).get("physical", null)
			if phys == null:
				phys = (info as Dictionary).get("ram", null)
			if phys != null:
				return float(phys) / 1048576.0
	if OS.has_method("get_static_memory_usage"):
		return float(OS.get_static_memory_usage()) / 1048576.0
	return 0.0

func _get_screen_pixels() -> int:
	if OS.has_feature("dedicated_server") or DisplayServer.get_name() == "headless":
		return 0
	var sz: Vector2i = Vector2i.ZERO
	if DisplayServer.get_screen_count() > 0:
		sz = DisplayServer.screen_get_size()
	if sz == Vector2i.ZERO:
		sz = DisplayServer.window_get_size()
	if sz == Vector2i.ZERO and get_viewport() != null:
		sz = Vector2i(get_viewport().get_visible_rect().size)
	return sz.x * sz.y

func _load() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(VAULT_PATH))
	var data: Dictionary = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	device_tier = str(data.get("device_tier", data.get("tier", "mid")))
	var loaded: Dictionary = Matrix.load_vault(data)
	current_preset = loaded["preset"]
	current_config = loaded["config"]

func save() -> void:
	DirAccess.make_dir_recursive_absolute(VAULT_PATH.get_base_dir())
	var f := FileAccess.open(VAULT_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({"schema": Matrix.SCHEMA, "preset": current_preset,
		"device_tier": device_tier, "config": current_config}, "\t"))
	f.close()

func get_preset_list() -> PackedStringArray:
	return PackedStringArray(Matrix.PRESET_NAMES)

## The config in force: saved choices, thermal throttling and derived values.
func get_config() -> Dictionary:
	var cfg: Dictionary = Matrix.throttle(current_config, _governor.thermal_level)
	cfg.merge(Matrix.derive(cfg), true)
	return cfg

func get_preset_config(name: String) -> Dictionary:
	return Matrix.preset(name)

func apply_preset(name: String) -> void:
	var key := name.to_lower()
	if not Matrix.PRESET_NAMES.has(key):
		return
	current_preset = key
	current_config = Matrix.preset(key)
	_commit()

## Overrides individual settings on top of the current ones. `base_preset` is
## the preset the choices started from.
func apply_custom(cfg: Dictionary, base_preset: String = "") -> void:
	var merged: Dictionary = current_config.duplicate()
	merged.merge(cfg, true)
	if Matrix.PRESET_NAMES.has(base_preset):
		current_preset = base_preset
	current_config = Matrix.sanitize(merged, current_preset)
	_commit()

## True when the saved renderer choice needs a restart to take effect.
func restart_required() -> bool:
	var choice: String = current_config.get("renderer", "auto")
	if choice == "auto" or renderer_name == "" or renderer_name == "dummy":
		return false
	return renderer_name != ("mobile" if choice == "mobile" else "gl_compatibility")

## Measures the current scene uncapped and suggests a preset.
func run_benchmark(seconds: float = 3.0) -> Dictionary:
	_benchmarking = true
	Engine.max_fps = 0
	_set_vsync(0)
	var frames := Engine.get_frames_drawn()
	var started := Time.get_ticks_usec()
	await get_tree().create_timer(seconds, true, false, true).timeout
	var elapsed: float = maxf((Time.get_ticks_usec() - started) / 1000000.0, 0.001)
	var fps: float = (Engine.get_frames_drawn() - frames) / elapsed
	_benchmarking = false
	_apply_engine(get_config())
	return {"fps": fps, "preset": Governor.recommend(fps, current_preset)}

func _commit() -> void:
	save()
	_write_renderer_override()
	_refresh()

func _refresh() -> void:
	var saved: Dictionary = current_config
	var goal: int = Governor.reachable_fps(int(saved["target_fps"]), DisplayServer.screen_get_refresh_rate(), int(saved["vsync"]) != 0)
	_governor.configure(goal, float(saved["render_scale"]),
		saved["dynamic_res"], saved["thermal_guard"])
	var cfg: Dictionary = get_config()
	_apply_engine(cfg)
	graphics_changed.emit(current_preset, cfg)

func _process(delta: float) -> void:
	if _benchmarking or DisplayServer.get_name() == "headless" or get_tree().paused:
		return
	_sample_time += delta
	if _sample_time < 1.0:
		return
	_sample_time = 0.0
	if not DisplayServer.window_is_focused():
		return
	var level: int = _governor.thermal_level
	_governor.sample(Engine.get_frames_per_second())
	get_viewport().scaling_3d_scale = _governor.scale
	if _governor.thermal_level != level:
		var cfg: Dictionary = get_config()
		_apply_engine(cfg)
		graphics_changed.emit(current_preset, cfg)

func _apply_engine(cfg: Dictionary) -> void:
	Engine.max_fps = int(cfg["target_fps"])
	var vp: Viewport = get_viewport()
	vp.scaling_3d_scale = _governor.scale
	vp.msaa_3d = Matrix.msaa_mode(cfg["msaa"])
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if cfg["fxaa"] else Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_taa = false
	_set_vsync(int(cfg["vsync"]))
	RenderingServer.directional_shadow_atlas_set_size(int(cfg["shadow_atlas"]), true)
	var filters := [RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_HIGH]
	RenderingServer.directional_soft_shadow_filter_set_quality(filters[int(cfg["shadow_filter"])])
	var sfx: Node = get_node_or_null("/root/Sfx")
	if sfx != null:
		sfx.call("set_voice_count", int(cfg["audio_voices"]))

func _set_vsync(vsync: int) -> void:
	if OS.has_feature("dedicated_server") or DisplayServer.get_name() == "headless":
		return
	var mode: int = DisplayServer.VSYNC_ENABLED if vsync != 0 else DisplayServer.VSYNC_DISABLED
	if DisplayServer.window_get_vsync_mode(0) != mode:
		DisplayServer.window_set_vsync_mode(mode)

func _write_renderer_override() -> void:
	var text: String = Matrix.renderer_override(current_config["renderer"])
	if text == "":
		if FileAccess.file_exists(OVERRIDE_PATH):
			DirAccess.remove_absolute(OVERRIDE_PATH)
		return
	var f := FileAccess.open(OVERRIDE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()
