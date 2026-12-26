extends RefCounted
## Settings Matrix v2 (design spec §9): the 20 device settings, their presets,
## validation, and the derived values the world nodes consume. Pure data.

const SCHEMA := 2
const PRESET_NAMES := ["potato", "low", "balanced", "high", "ultra", "max"]
const SCALE_MIN := 0.55
const SCALE_MAX := 1.0
const BASE_TREE_COUNT := 360

## `track` 0 means the setting works today; otherwise the track that will use it.
const OPTIONS := [
	{"key": "renderer", "label": "Renderer", "track": 0, "values": ["auto", "mobile", "compatibility"], "labels": ["Auto", "Vulkan Mobile", "OpenGL ES 3"]},
	{"key": "target_fps", "label": "Target FPS", "track": 0, "values": [30, 40, 60, 0], "labels": ["30", "40", "60", "Uncapped"]},
	{"key": "dynamic_res", "label": "Dynamic Resolution", "track": 0, "values": ["off", "auto"], "labels": ["Off", "Auto"]},
	{"key": "aa", "label": "Anti-Aliasing", "track": 0, "values": ["off", "fxaa", "msaa2", "msaa4"], "labels": ["Off", "FXAA", "MSAA 2×", "MSAA 4×"]},
	{"key": "texture_quality", "label": "Texture Quality", "track": 5, "values": ["quarter", "half", "half_normal", "full_1k", "full_2k", "full_2k_hd"], "labels": ["Quarter", "Half", "Half + Normals", "Full 1K", "Full 2K", "Full 2K+"]},
	{"key": "shadows", "label": "Shadows", "track": 0, "values": ["off", "hard1024", "soft2048", "soft4096", "pcss4096"], "labels": ["Off", "Hard 1024", "Soft 2048", "Soft 4096", "Soft 4096 PCSS"]},
	{"key": "terrain_detail", "label": "Terrain Detail", "track": 0, "values": ["coarse", "medium", "fine", "ultra"], "labels": ["Coarse", "Medium", "Fine", "Ultra"]},
	{"key": "water", "label": "Water", "track": 4, "values": ["flat", "simple", "foam_depth", "full"], "labels": ["Flat", "Simple", "Foam + Depth", "Full"]},
	{"key": "sky", "label": "Sky & Clouds", "track": 4, "values": ["gradient", "soft2d", "layered", "layered_shadows", "parallax_shadows"], "labels": ["Gradient", "Soft 2D", "Layered", "Layered + Shadows", "Parallax + Shadows"]},
	{"key": "flora_density", "label": "Flora Density", "track": 0, "values": [0.15, 0.4, 0.7, 1.0, 1.25, 1.5], "labels": ["15%", "40%", "70%", "100%", "125%", "150%"]},
	{"key": "draw_distance", "label": "Draw Distance", "track": 0, "values": ["near", "medium", "med_far", "far", "very_far", "max"], "labels": ["Near", "Medium", "Med-Far", "Far", "Very Far", "Max"]},
	{"key": "particles", "label": "Particles", "track": 0, "values": ["minimal", "balanced", "rich", "full"], "labels": ["Minimal", "Balanced", "Rich", "Full"]},
	{"key": "ui_blur", "label": "UI Glass Blur", "track": 11, "values": ["off", "low", "high"], "labels": ["Off", "Low", "High"]},
	{"key": "physics_fidelity", "label": "Physics Fidelity", "track": 6, "values": ["minimal", "lite", "balanced", "full"], "labels": ["Minimal", "Lite", "Balanced", "Full"]},
	{"key": "npc_cap", "label": "Detailed NPC Cap", "track": 0, "values": [50, 150, 350, 700, 1200, 2000], "labels": ["50", "150", "350", "700", "1200", "2000"]},
	{"key": "influence_res", "label": "Influence Grid", "track": 7, "values": [64, 128, 256], "labels": ["64", "128", "256"]},
	{"key": "sim_depth", "label": "Simulation Depth", "track": 8, "values": ["lite", "standard", "detailed", "deep"], "labels": ["Lite", "Standard", "Detailed", "Deep"]},
	{"key": "offline_depth", "label": "Offline AI Depth", "track": 10, "values": ["fast", "standard", "deep"], "labels": ["Fast", "Standard", "Deep"]},
	{"key": "thermal_guard", "label": "Thermal Auto-Guard", "track": 0, "values": ["off", "gentle", "aggressive"], "labels": ["Off", "Gentle", "Aggressive"]},
	{"key": "audio_voices", "label": "Audio Voices", "track": 0, "values": [8, 16, 32, 48, 64], "labels": ["8", "16", "32", "48", "64"]},
]

## Columns: potato, low, balanced, high, ultra, max.
const TABLE := {
	"renderer": ["compatibility", "auto", "auto", "auto", "auto", "auto"],
	"target_fps": [30, 30, 40, 60, 60, 0],
	"dynamic_res": ["auto", "auto", "auto", "off", "off", "off"],
	"render_scale": [0.65, 0.78, 0.88, 0.95, 1.0, 1.0],
	"aa": ["off", "fxaa", "fxaa", "msaa2", "msaa4", "msaa4"],
	"texture_quality": ["quarter", "half", "half_normal", "full_1k", "full_2k", "full_2k_hd"],
	"shadows": ["off", "hard1024", "soft2048", "soft2048", "soft4096", "pcss4096"],
	"terrain_detail": ["coarse", "medium", "fine", "fine", "ultra", "ultra"],
	"water": ["flat", "simple", "foam_depth", "foam_depth", "full", "full"],
	"sky": ["gradient", "soft2d", "layered", "layered_shadows", "parallax_shadows", "parallax_shadows"],
	"flora_density": [0.15, 0.4, 0.7, 1.0, 1.25, 1.5],
	"draw_distance": ["near", "medium", "med_far", "far", "very_far", "max"],
	"particles": ["minimal", "minimal", "balanced", "rich", "full", "full"],
	"ui_blur": ["off", "off", "low", "high", "high", "high"],
	"physics_fidelity": ["minimal", "lite", "balanced", "balanced", "full", "full"],
	"npc_cap": [50, 150, 350, 700, 1200, 2000],
	"influence_res": [64, 64, 128, 128, 256, 256],
	"sim_depth": ["lite", "standard", "standard", "detailed", "deep", "deep"],
	"offline_depth": ["fast", "fast", "standard", "standard", "deep", "deep"],
	"thermal_guard": ["aggressive", "aggressive", "aggressive", "gentle", "off", "off"],
	"audio_voices": [8, 16, 32, 48, 64, 64],
	# Not part of the 20: carried over from the previous panel.
	"fog_density_mult": [0.6, 0.75, 0.85, 1.0, 1.15, 1.15],
	"glow_enabled": [false, false, true, true, true, true],
	"vsync": [1, 1, 1, 1, 0, 0],
}

const _LOD := {"near": [20.0, 80.0, 460.0], "medium": [25.0, 100.0, 460.0], "med_far": [30.0, 120.0, 500.0],
	"far": [40.0, 150.0, 640.0], "very_far": [45.0, 180.0, 720.0], "max": [60.0, 240.0, 900.0]}
const _PARTICLE_SCALE := {"minimal": 0.35, "balanced": 0.7, "rich": 1.0, "full": 1.25}
## atlas size, soft filter quality (0 hard .. 2 high), sun angular size (PCSS)
const _SHADOW := {"off": [1024, 0, 0.0], "hard1024": [1024, 0, 0.0], "soft2048": [2048, 1, 0.0],
	"soft4096": [4096, 2, 0.0], "pcss4096": [4096, 2, 0.6]}

static func preset(name: String) -> Dictionary:
	var col: int = PRESET_NAMES.find(name)
	if col < 0:
		col = PRESET_NAMES.find("balanced")
	var out: Dictionary = {}
	for key in TABLE:
		out[key] = TABLE[key][col]
	return out

static func option(key: String) -> Dictionary:
	for opt: Dictionary in OPTIONS:
		if opt["key"] == key:
			return opt
	return {}

## Returns a complete config: known keys with legal values, everything else
## taken from `base_preset`. Restores int types lost by JSON.
static func sanitize(cfg: Dictionary, base_preset: String) -> Dictionary:
	var out: Dictionary = preset(base_preset)
	for opt: Dictionary in OPTIONS:
		var key: String = opt["key"]
		if not cfg.has(key):
			continue
		for v: Variant in opt["values"] as Array:
			if _same(v, cfg[key]):
				out[key] = v
				break
	if cfg.has("render_scale") and _is_number(cfg["render_scale"]):
		out["render_scale"] = clampf(float(cfg["render_scale"]), SCALE_MIN, SCALE_MAX)
	if cfg.has("fog_density_mult") and _is_number(cfg["fog_density_mult"]):
		out["fog_density_mult"] = clampf(float(cfg["fog_density_mult"]), 0.5, 1.4)
	if cfg.has("glow_enabled"):
		out["glow_enabled"] = bool(cfg["glow_enabled"])
	if cfg.has("vsync") and _is_number(cfg["vsync"]):
		out["vsync"] = 1 if int(cfg["vsync"]) != 0 else 0
	return out

static func _is_number(v: Variant) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT

static func _same(a: Variant, b: Variant) -> bool:
	if _is_number(a) and _is_number(b):
		return is_equal_approx(float(a), float(b))
	return typeof(a) == typeof(b) and a == b

static func closest_preset(cfg: Dictionary) -> String:
	var best := "balanced"
	var best_diff := 1000000
	for name: String in PRESET_NAMES:
		var p: Dictionary = preset(name)
		var diff := 0
		for key in p:
			if not _same(p[key], cfg.get(key)):
				diff += 1
		if diff < best_diff:
			best_diff = diff
			best = name
	return best

static func is_custom(cfg: Dictionary, name: String) -> bool:
	return sanitize(cfg, name) != preset(name)

## Reads the saved settings file, upgrading the pre-matrix format.
static func load_vault(data: Dictionary) -> Dictionary:
	var name: String = str(data.get("preset", "balanced")).to_lower()
	if not PRESET_NAMES.has(name):
		name = "balanced"
	var saved: Variant = data.get("config", {})
	var cfg: Dictionary = saved if typeof(saved) == TYPE_DICTIONARY else {}
	if int(data.get("schema", 1)) < SCHEMA:
		cfg = _from_v1(cfg, name)
	return {"preset": name, "config": sanitize(cfg, name)}

## The old panel always stored a whole preset, so only carry clear user choices.
static func _from_v1(old: Dictionary, name: String) -> Dictionary:
	# The renderer choice is new, so existing players keep what they run today.
	var out: Dictionary = {"renderer": "auto"}
	for key in ["fog_density_mult", "glow_enabled", "vsync"]:
		if old.has(key):
			out[key] = old[key]
	if str(old.get("shadows", "")) == "off":
		out["shadows"] = "off"
	var old_scale: float = {"potato": 0.7, "balanced": 0.85, "high": 0.95, "ultra": 1.0}.get(name, -1.0)
	if old.has("render_scale") and not is_equal_approx(float(old["render_scale"]), old_scale):
		out["render_scale"] = old["render_scale"]
	return out

## Values consumed by the viewport and world nodes.
static func derive(cfg: Dictionary) -> Dictionary:
	var aa: String = cfg["aa"]
	var lod: Array = _LOD[cfg["draw_distance"]]
	var shadow: Array = _SHADOW[cfg["shadows"]]
	return {
		"msaa": 2 if aa == "msaa2" else (4 if aa == "msaa4" else 0),
		"fxaa": aa == "fxaa",
		"shadows": cfg["shadows"],
		"shadow_atlas": shadow[0],
		"shadow_filter": shadow[1],
		"shadow_soft_angle": shadow[2],
		"tree_count": roundi(BASE_TREE_COUNT * float(cfg["flora_density"])),
		"max_tier_a": int(cfg["npc_cap"]),
		"lod_tier_a": lod[0],
		"lod_tier_b": lod[1],
		"camera_far": lod[2],
		"particle_scale": _PARTICLE_SCALE[cfg["particles"]],
	}

static func msaa_mode(samples: int) -> int:
	match samples:
		2: return Viewport.MSAA_2X
		4: return Viewport.MSAA_4X
		_: return Viewport.MSAA_DISABLED

## Temporary reductions while the thermal guard is active. Never saved.
static func throttle(cfg: Dictionary, level: int) -> Dictionary:
	var out: Dictionary = cfg.duplicate()
	if level >= 1:
		if out["shadows"] != "off":
			out["shadows"] = "hard1024"
		out["particles"] = "minimal"
	if level >= 2:
		out["target_fps"] = 30
		out["flora_density"] = _step_down("flora_density", out["flora_density"])
		out["npc_cap"] = _step_down("npc_cap", out["npc_cap"])
	return out

static func _step_down(key: String, value: Variant) -> Variant:
	var values: Array = option(key)["values"]
	return values[maxi(values.find(value) - 1, 0)]

## Contents of the project-settings override file for a renderer choice.
## "auto" returns "" (no override); the engine then picks and, on devices
## without Vulkan, falls back to OpenGL by itself.
static func renderer_override(choice: String) -> String:
	var method: String = {"mobile": "mobile", "compatibility": "gl_compatibility"}.get(choice, "")
	if method == "":
		return ""
	return "[rendering]\n\nrenderer/rendering_method=\"%s\"\nrenderer/rendering_method.mobile=\"%s\"\n" % [method, method]
