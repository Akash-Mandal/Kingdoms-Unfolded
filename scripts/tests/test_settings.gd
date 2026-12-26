extends SceneTree
## Settings Matrix v2 and frame governor (pure scripts, no autoloads).

const SECTIONS := 6
var _fails := 0
var _sections := 0

func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		printerr("FAIL: ", what)

func _init() -> void:
	var matrix: GDScript = load("res://scripts/core/settings_matrix.gd")
	var governor: GDScript = load("res://scripts/core/frame_governor.gd")
	_presets(matrix)
	_sanitize(matrix)
	_derive(matrix)
	_migrate(matrix)
	_dynamic_resolution(governor)
	_thermal(matrix, governor)
	if _sections != SECTIONS:
		_fails += 1
		printerr("FAIL: only %d of %d sections completed" % [_sections, SECTIONS])
	if _fails > 0:
		printerr("SETTINGS: %d failures" % _fails)
		quit(1)
		return
	print("OK: settings (matrix, sanitize, derive, migration, dynamic resolution, thermal)")
	quit(0)

func _presets(m: GDScript) -> void:
	_check(m.PRESET_NAMES == ["potato", "low", "balanced", "high", "ultra", "max"], "six presets")
	# 20 settings from spec §9; dynamic resolution has a mode and a scale.
	_check(m.OPTIONS.size() == 20, "20 matrix settings, got %d" % m.OPTIONS.size())
	for name in m.PRESET_NAMES:
		var p: Dictionary = m.preset(name)
		for opt in m.OPTIONS:
			var key: String = opt["key"]
			_check(p.has(key) and (opt["values"] as Array).has(p[key]), "%s.%s valid" % [name, key])
			_check((opt["values"] as Array).size() == (opt["labels"] as Array).size(), "%s labels" % key)
		_check(float(p["render_scale"]) >= 0.55 and float(p["render_scale"]) <= 1.0, name + " scale")
	_check(m.preset("potato")["target_fps"] == 30 and m.preset("balanced")["target_fps"] == 40, "fps caps")
	_check(m.preset("max")["target_fps"] == 0 and m.preset("max")["npc_cap"] == 2000, "max preset")
	_check(m.preset("balanced")["aa"] == "fxaa" and m.preset("balanced")["render_scale"] == 0.88, "balanced")
	# A preset copy must not alias the table.
	var copy: Dictionary = m.preset("low")
	copy["npc_cap"] = 50
	_check(m.preset("low")["npc_cap"] == 150, "preset() returns a copy")
	_sections += 1

func _sanitize(m: GDScript) -> void:
	# JSON turns every number into a float; values must come back canonical.
	var back: Dictionary = m.sanitize(JSON.parse_string(JSON.stringify(m.preset("high"))), "balanced")
	_check(typeof(back["target_fps"]) == TYPE_INT and back["target_fps"] == 60, "int restored")
	_check(back == m.preset("high"), "preset survives a JSON round-trip")
	var bad: Dictionary = m.sanitize({"aa": "msaa16", "npc_cap": 9999, "render_scale": 9.0, "shadows": 3, "junk": 1}, "balanced")
	_check(bad["aa"] == "fxaa" and bad["npc_cap"] == 350 and bad["shadows"] == "soft2048", "invalid falls back")
	_check(bad["render_scale"] == 1.0 and not bad.has("junk"), "scale clamped, unknown dropped")
	_check(m.closest_preset(m.preset("ultra")) == "ultra", "closest: exact")
	var tweaked: Dictionary = m.preset("low")
	tweaked["audio_voices"] = 64
	_check(m.closest_preset(tweaked) == "low" and m.is_custom(tweaked, "low"), "closest: one override")
	_check(not m.is_custom(m.preset("low"), "low"), "preset is not custom")
	_sections += 1

func _derive(m: GDScript) -> void:
	# The old mapping turned a stored 4 into 8x MSAA.
	_check(m.derive(m.preset("ultra"))["msaa"] == 4, "ultra is 4x")
	_check(m.msaa_mode(0) == Viewport.MSAA_DISABLED, "msaa off")
	_check(m.msaa_mode(2) == Viewport.MSAA_2X and m.msaa_mode(4) == Viewport.MSAA_4X, "msaa 2x/4x")
	var potato: Dictionary = m.derive(m.preset("potato"))
	_check(potato["shadows"] == "off" and potato["msaa"] == 0 and not potato["fxaa"], "potato cheap")
	var bal: Dictionary = m.derive(m.preset("balanced"))
	_check(bal["fxaa"] and bal["msaa"] == 0 and bal["shadows"] != "off", "balanced aa")
	_check(bal["tree_count"] == 252 and bal["max_tier_a"] == 350, "balanced counts")
	_check(potato["tree_count"] < bal["tree_count"], "density orders tree count")
	var last := 0.0
	for name in m.PRESET_NAMES:
		var d: Dictionary = m.derive(m.preset(name))
		_check(float(d["lod_tier_b"]) >= last and float(d["camera_far"]) >= 460.0, name + " draw distance")
		_check(float(d["lod_tier_a"]) < float(d["lod_tier_b"]), name + " lod order")
		last = float(d["lod_tier_b"])
	_check(m.derive(m.preset("max"))["shadow_soft_angle"] > 0.0, "pcss on max")
	_check(m.renderer_override("auto") == "", "auto writes no override")
	_check('rendering_method.mobile="gl_compatibility"' in m.renderer_override("compatibility"), "gl override")
	_check('rendering_method="mobile"' in m.renderer_override("mobile"), "mobile override")
	_sections += 1

func _migrate(m: GDScript) -> void:
	var old := {"preset": "balanced", "device_tier": "mid", "config": {"render_scale": 0.85, "msaa": 1,
		"shadows": "off", "fog_density_mult": 1.2, "glow_enabled": false, "vsync": 0.0}}
	var got: Dictionary = m.load_vault(old)
	_check(got["preset"] == "balanced", "preset kept")
	var cfg: Dictionary = got["config"]
	_check(cfg["render_scale"] == 0.88, "untouched old scale follows the new preset")
	_check(cfg["shadows"] == "off", "shadows-off choice kept")
	_check(cfg["fog_density_mult"] == 1.2 and cfg["glow_enabled"] == false and cfg["vsync"] == 0, "extras kept")
	var old_potato: Dictionary = m.load_vault({"preset": "potato", "config": {}})["config"]
	_check(old_potato["renderer"] == "auto", "upgrading never switches the renderer")
	old["config"]["render_scale"] = 0.75
	_check((m.load_vault(old)["config"] as Dictionary)["render_scale"] == 0.75, "chosen scale kept")
	var v2 := {"schema": 2, "preset": "high", "config": {"npc_cap": 50}}
	_check((m.load_vault(v2)["config"] as Dictionary)["npc_cap"] == 50, "v2 override kept")
	_check(m.load_vault({"preset": "nonsense"})["preset"] == "balanced", "unknown preset")
	_sections += 1

func _dynamic_resolution(g: GDScript) -> void:
	var gov: RefCounted = g.new()
	gov.configure(60, 0.95, "auto", "off")
	gov.sample(30.0)
	_check(gov.scale == 0.95, "one slow second is not enough")
	gov.sample(30.0)
	_check(gov.scale < 0.95, "scale steps down")
	for i in 60:
		gov.sample(20.0)
	_check(is_equal_approx(gov.scale, 0.55), "floor 0.55")
	for i in 200:
		gov.sample(60.0)
	_check(is_equal_approx(gov.scale, 0.95), "recovers to the chosen scale, not above")
	_check(gov.thermal_level == 0, "guard off stays 0")
	gov.configure(30, 0.8, "off", "off")
	for i in 30:
		gov.sample(10.0)
	_check(gov.scale == 0.8, "off keeps the scale")
	gov.configure(30, 0.8, "auto", "off")
	for i in 30:
		gov.sample(30.0)
	_check(gov.scale == 0.8, "running at the cap is not slow")
	gov.sample(0.0)
	gov.sample(0.0)
	_check(gov.scale == 0.8, "paused samples ignored")
	# A frame held for vsync waits for a whole refresh, so 40 on 60 Hz can read 30.
	_check(g.reachable_fps(40, 60.0, true) == 30, "40 cap on 60 Hz")
	_check(g.reachable_fps(40, 120.0, true) == 40, "40 cap on 120 Hz")
	_check(g.reachable_fps(60, 60.0, true) == 60 and g.reachable_fps(30, 60.0, true) == 30, "even caps")
	_check(g.reachable_fps(0, 90.0, true) == 45 and g.reachable_fps(0, 48.0, true) == 48, "uncapped")
	_check(g.reachable_fps(40, 60.0, false) == 40 and g.reachable_fps(40, -1.0, true) == 40, "no vsync / unknown")
	_check(g.recommend(60.0, "balanced") == "high", "headroom steps up")
	_check(g.recommend(35.0, "balanced") == "low", "slow steps down")
	_check(g.recommend(20.0, "balanced") == "potato", "very slow steps down twice")
	_check(g.recommend(50.0, "balanced") == "balanced", "fine stays")
	_check(g.recommend(90.0, "max") == "max" and g.recommend(5.0, "potato") == "potato", "ends clamp")
	_sections += 1

func _thermal(m: GDScript, g: GDScript) -> void:
	var gov: RefCounted = g.new()
	gov.configure(60, 1.0, "off", "aggressive")
	for i in 9:
		gov.sample(20.0)
	_check(gov.thermal_level == 0, "needs sustained load")
	gov.sample(20.0)
	_check(gov.thermal_level == 1, "aggressive steps at 10 s")
	for i in 40:
		gov.sample(20.0)
	_check(gov.thermal_level == 2, "caps at level 2")
	# A throttled cap of 30 must still count as healthy.
	for i in 60:
		gov.sample(30.0)
	_check(gov.thermal_level == 1, "cools one level after a minute")
	gov.configure(60, 1.0, "off", "gentle")
	for i in 200:
		gov.sample(20.0)
	_check(gov.thermal_level == 1, "gentle stops at level 1")
	var high: Dictionary = m.preset("high")
	_check(m.throttle(high, 0) == high, "level 0 unchanged")
	var one: Dictionary = m.throttle(high, 1)
	_check(one["shadows"] == "hard1024" and one["particles"] == "minimal", "level 1 sheds effects")
	var two: Dictionary = m.throttle(high, 2)
	_check(two["target_fps"] == 30 and two["flora_density"] < high["flora_density"], "level 2 caps fps")
	_check(m.throttle(m.preset("potato"), 1)["shadows"] == "off", "never turns features on")
	_sections += 1
