extends SceneTree
## Settings apply to the engine and the running main scene. Headless-safe.

const SECTIONS := 4
var _fails := 0
var _sections := 0
var _main: Node
var _gs: Node

func _initialize() -> void:
	_run.call_deferred()

func _expect(ok: bool, msg: String) -> void:
	if not ok:
		printerr("FAIL: " + msg)
		_fails += 1

func _run() -> void:
	root.size = Vector2i(1280, 720)
	_gs = root.get_node("GraphicsSettings")
	_main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	for i in 5:
		await process_frame
	_main.call("_build_hud_and_overlays")
	_check_engine()
	_check_world()
	_check_persistence()
	await _check_panel()
	_expect(_sections == SECTIONS, "every section ran to the end (%d of %d)" % [_sections, SECTIONS])
	if _fails > 0:
		printerr("FAILED: %d graphics scene checks" % _fails)
		quit(1)
		return
	print("OK: graphics scene (engine, world consumers, persistence, panel)")
	quit(0)

func _check_engine() -> void:
	_gs.call("apply_preset", "ultra")
	_expect(root.msaa_3d == Viewport.MSAA_4X, "ultra gives 4x MSAA, not 8x")
	_expect(root.screen_space_aa == Viewport.SCREEN_SPACE_AA_DISABLED, "ultra no FXAA")
	_expect(Engine.max_fps == 60, "ultra caps at 60")
	_gs.call("apply_preset", "low")
	_expect(Engine.max_fps == 30, "low caps at 30")
	_expect(is_equal_approx(root.scaling_3d_scale, 0.78), "low render scale")
	_expect(root.screen_space_aa == Viewport.SCREEN_SPACE_AA_FXAA and root.msaa_3d == Viewport.MSAA_DISABLED, "low FXAA")
	_expect(root.get_node("Sfx").get("_pool").size() == 16, "low has 16 voices")
	_gs.call("apply_custom", {"audio_voices": 48, "target_fps": 0})
	_expect(root.get_node("Sfx").get("_pool").size() == 48 and Engine.max_fps == 0, "overrides apply")
	_sections += 1

func _check_world() -> void:
	var sun: DirectionalLight3D = _main.get_node("Sun")
	var agents: Node = _main.get_node("AgentManager")
	var cam: Camera3D = _main.get_node("MainCamera")
	var terrain: Node = _main.get_node("TerrainSource")
	_gs.call("apply_preset", "potato")
	_expect(not sun.shadow_enabled, "potato has no shadows")
	_expect(agents.get("MAX_TIER_A") == 50, "potato npc cap")
	_expect(terrain.get("TREE_COUNT") == 54, "potato flora")
	_expect(terrain.get("_view_far") == 460.0, "potato draw distance")
	_gs.call("apply_preset", "max")
	_expect(sun.shadow_enabled and sun.light_angular_distance > 0.0, "max has PCSS shadows")
	_expect(agents.get("MAX_TIER_A") == 2000 and terrain.get("TREE_COUNT") == 540, "max counts")
	_expect(terrain.get("_view_far") == 900.0 and cam.far > 3000.0, "max draw distance")
	var rain: CPUParticles3D = _main.get_node("Weather/RainParticles")
	_expect(rain.amount == 300, "max particle count")
	_sections += 1

func _check_persistence() -> void:
	_gs.call("apply_preset", "balanced")
	_gs.call("apply_custom", {"npc_cap": 1200})
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("user://settings/graphics.json"))
	_expect(int(saved.get("schema", 0)) == 2 and saved.get("preset") == "balanced", "vault schema and preset")
	var fresh: Node = (load("res://scripts/core/graphics_settings.gd") as GDScript).new()
	root.add_child(fresh)
	_expect((fresh.call("get_config") as Dictionary).get("max_tier_a") == 1200, "override reloads")
	fresh.free()
	_gs.call("apply_custom", {"renderer": "compatibility"})
	_expect("gl_compatibility" in FileAccess.get_file_as_string("user://override.cfg"), "renderer override written")
	_gs.call("apply_custom", {"renderer": "auto"})
	_expect(not FileAccess.file_exists("user://override.cfg"), "auto removes the override")
	_sections += 1

func _check_panel() -> void:
	var panel: CanvasLayer = _main.get_node("GraphicsSettings")
	_gs.call("apply_preset", "balanced")
	panel.call("open")
	await process_frame
	var rows: Dictionary = panel.get("_rows")
	_expect(rows.size() == 20, "a control for every matrix setting, got %d" % rows.size())
	panel.call("_on_preset_picked", 0)
	panel.call("_on_option_picked", 4, "npc_cap")
	panel.call("_on_apply")
	_expect(_gs.get("current_preset") == "potato", "panel applies the preset")
	_expect((_gs.call("get_config") as Dictionary)["npc_cap"] == 1200, "panel applies an override")
	_sections += 1
