extends Node3D

const CameraController := preload("res://scripts/world/camera_controller.gd")

var _camera: Camera3D
var _sun: DirectionalLight3D
var _hemi: DirectionalLight3D
var _env: Environment
var _terrain: Node3D
var _rig: Node
var _archipelago: Node3D
var _landmarks: Node3D
var _roads: Node3D
var _build_mgr: Node3D
var _weather: Node
var _npc_mgr: Node3D
var _battle_scene: Node3D
var _court: Node
var _drawer: CanvasLayer
var _hud: CanvasLayer
var _has_built_world := false
var _start_screen: CanvasLayer
var _debug_overlay: CanvasLayer
var _tutorial: CanvasLayer
var _tutorial_hidden := false  # photo mode hid it and must bring it back
var _accessibility_ui: CanvasLayer
var _loading_cover: CanvasLayer
var _weather_tween: Tween

func _ready() -> void:
	if Game != null and Game.has_signal("game_over"):
		if not Game.is_connected("game_over", _on_game_over):
			Game.connect("game_over", _on_game_over)
	# Build the live 3D kingdom immediately so the Start Screen floats over it!
	_build_environment()
	_build_sun()
	_build_camera()
	_build_terrain_sync()
	_build_rig_guarded()
	_build_weather_guarded()
	_build_buildings()
	_build_npcs()
	_build_court()
	_has_built_world = true
	if _camera != null and "auto_orbit" in _camera:
		_camera.set("auto_orbit", true)
	call_deferred("_show_start_screen")

func _build_hud_and_overlays() -> void:
	if get_node_or_null("BuildingManager") == null:
		_build_buildings()
	if get_node_or_null("Accessibility") == null:
		_build_accessibility()
	if get_node_or_null("KingdomDrawer") == null:
		_build_drawer()
	if get_node_or_null("HUD") == null:
		_build_hud()
	if _hud != null and _drawer != null and _hud.has_method("set_drawer"):
		_hud.call("set_drawer", _drawer)
	if get_node_or_null("CameraDock") == null:
		_build_camera_ui()
	if get_node_or_null("DebugOverlay") == null:
		_build_debug_overlay()
	if get_node_or_null("Tutorial") == null:
		_build_tutorial()
	if get_node_or_null("NarrativeSettings") == null:
		_build_narrative_settings()
	if get_node_or_null("GraphicsSettings") == null:
		_build_graphics_settings()
	if get_node_or_null("AccessibilityUI") == null:
		_build_accessibility_ui()
	_build_military()

func _write_crash_log(msg: String) -> void:
	DirAccess.make_dir_recursive_absolute("user://logs")
	var f := FileAccess.open("user://logs/error.log", FileAccess.WRITE)
	if f != null:
		f.store_string("%s turn=%d msg=%s\n" % [Time.get_datetime_string_from_system(), Game.turn if Game != null else -1, msg])
		f.close()

func _on_game_over(result: Dictionary) -> void:
	var won: bool = bool(result.get("won", false))
	var title := "🏆 VICTORY" if won else "💀 REIGN ENDED"
	var text := str(result.get("text", "Your chapter in the chronicles concludes."))
	var cover := CanvasLayer.new()
	cover.name = "GameOverModal"
	cover.layer = 190
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	cover.add_child(root)
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.035, 0.06, 0.80)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(520, 0)
	card.add_theme_stylebox_override("panel", UITheme.panel_style(UITheme.BG_PANEL, 16, UITheme.GOLD if won else UITheme.RED, 2))
	center.add_child(card)
	var m := UITheme.margins(28, 24, 28, 24)
	card.add_child(m)
	var v := UITheme.vbox(14)
	m.add_child(v)
	v.add_child(UITheme.make_title(title, 28))
	var body := UITheme.make_label("%s\n\nReached Year %d · Month %d · Population %d" % [text, Game.year, Game.month, int(Game.pop_count)], 15, UITheme.TEXT_MAIN, HORIZONTAL_ALIGNMENT_CENTER)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(body)
	var btns := UITheme.hbox(10)
	btns.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(btns)
	var new_b := UITheme.make_button("👑 New Reign", "primary", Vector2(150, 46), 15)
	new_b.pressed.connect(func() -> void:
		cover.queue_free()
		_show_start_screen()
	)
	btns.add_child(new_b)
	var obs_b := UITheme.make_button("Continue", "ghost", Vector2(120, 46), 15)
	obs_b.pressed.connect(func() -> void: cover.queue_free())
	btns.add_child(obs_b)
	add_child(cover)

func _show_fatal_error(msg: String) -> void:
	_hide_loading_cover()
	_write_crash_log(msg)
	var cover := CanvasLayer.new()
	cover.name = "FatalError"
	cover.layer = 200
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	cover.add_child(root)
	var bg := ColorRect.new()
	bg.color = Color(0.055, 0.05, 0.075, 0.96)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var lbl := UITheme.make_label("Error: %s\n\nYour saves are preserved." % msg, 16, UITheme.TEXT_MAIN, HORIZONTAL_ALIGNMENT_CENTER)
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.custom_minimum_size = Vector2(560, 0)
	center.add_child(lbl)
	add_child(cover)

func _hide_loading_cover() -> void:
	if _loading_cover != null and is_instance_valid(_loading_cover):
		_loading_cover.queue_free()
		_loading_cover = null

func _connect_graphics() -> void:
	var gs := get_node_or_null("/root/GraphicsSettings")
	if gs != null and gs.has_signal("graphics_changed"):
		if not gs.is_connected("graphics_changed", _on_graphics_changed):
			gs.connect("graphics_changed", _on_graphics_changed)
	_apply_graphics_to_world()

func _on_graphics_changed(_preset: String, cfg: Dictionary) -> void:
	_apply_graphics_to_world_cfg(cfg)

func _apply_graphics_to_world() -> void:
	var gs := get_node_or_null("/root/GraphicsSettings")
	if gs != null and gs.has_method("get_config"):
		_apply_graphics_to_world_cfg(gs.call("get_config") as Dictionary)

func _apply_graphics_to_world_cfg(cfg: Dictionary) -> void:
	if _rig != null and _rig.has_method("apply_graphics"):
		_rig.call("apply_graphics", cfg)
	if _terrain != null and _terrain.has_method("apply_graphics"):
		_terrain.call("apply_graphics", cfg)
	if _npc_mgr != null and _npc_mgr.has_method("apply_graphics"):
		_npc_mgr.call("apply_graphics", cfg)
	if _weather != null and _weather.has_method("apply_graphics"):
		_weather.call("apply_graphics", cfg)
	if _camera != null and _camera.has_method("apply_graphics"):
		_camera.call("apply_graphics", cfg)
	if _sun != null:
		_sun.shadow_enabled = str(cfg.get("shadows", "soft")) != "off"
	if _env != null:
		_env.glow_enabled = bool(cfg.get("glow_enabled", true))

func _show_start_screen() -> void:
	if _camera != null and "auto_orbit" in _camera:
		_camera.set("auto_orbit", true)
	if _start_screen != null and is_instance_valid(_start_screen):
		_start_screen.visible = true
		return
	var start_script := load("res://scripts/ui/start_screen.gd") as Script
	if start_script == null:
		_show_fatal_error("Start screen script failed to load.")
		return
	var screen := start_script.new() as CanvasLayer
	if screen == null:
		_show_fatal_error("Start screen failed to initialize.")
		return
	screen.name = "StartScreen"
	screen.layer = 100
	screen.connect("start_requested", _on_start_requested)
	screen.connect("continue_requested", _on_continue_requested)
	add_child(screen)
	_start_screen = screen

func _on_start_requested(cfg: Dictionary) -> void:
	Game.apply_start_config(cfg)
	_refresh_world()
	if _camera != null and "auto_orbit" in _camera:
		_camera.set("auto_orbit", false)
		if _camera.has_method("focus_on"):
			_camera.call("focus_on", Vector3(0, 3.5, 0), 50.0)
	_build_hud_and_overlays()
	if _start_screen != null:
		_start_screen.queue_free()
		_start_screen = null
	var tut := get_node_or_null("Tutorial")
	if tut != null and tut.has_method("reset_tutorial"):
		tut.call("reset_tutorial")
	call_deferred("_save_early")

func _on_continue_requested() -> void:
	if not Game.load_from_file():
		_show_fatal_error("Save file could not be loaded.")
		return
	if _camera != null and "auto_orbit" in _camera:
		_camera.set("auto_orbit", false)
	_build_hud_and_overlays()
	if _start_screen != null:
		_start_screen.queue_free()
		_start_screen = null

## Any load, from the title screen or the Save menu, redraws the kingdom.
func _on_state_restored() -> void:
	_refresh_world()

func _refresh_world() -> void:
	_sync_world()
	if _build_mgr != null:
		_build_mgr.call("_restore_saved")
	_roads.call("rebuild")

## Regenerates the land when the kingdom's seed, size or generator differ.
func _sync_world() -> void:
	if _terrain == null:
		return
	var wanted := [int(Game.settings.world_seed), str(Game.settings.territory_size), Game.terrain_version]
	var same: bool = wanted == [_terrain.get("world_seed"), _terrain.get("territory"), _terrain.get("version")]
	if not same or _terrain.call("is_altered"):
		_terrain.set("world_seed", wanted[0])
		_terrain.set("territory", wanted[1])
		_terrain.set("version", wanted[2])
		_terrain.call("build_terrain")
	_terrain.call("survey", Diplomacy.kingdom_ids().size())
	_archipelago.call("rebuild")
	_landmarks.call("rebuild")
	if _rig != null:
		_rig.call("sync_season")
	if _camera != null and _camera.has_method("set_world_extent"):
		_camera.call("set_world_extent", _terrain.call("half_extent"))

func _build_environment() -> void:
	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.16, 0.36, 0.68)
	sm.sky_horizon_color = Color(0.76, 0.78, 0.84)
	sm.ground_horizon_color = Color(0.54, 0.56, 0.52)
	sm.ground_bottom_color = Color(0.16, 0.18, 0.16)
	sky.sky_material = sm
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.ambient_light_energy = 0.62
	_env.fog_enabled = true
	_env.fog_light_color = Color(0.74, 0.79, 0.86)
	_env.fog_density = 0.00032
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_env.tonemap_exposure = 0.85
	_env.glow_enabled = true
	_env.glow_intensity = 0.14
	var wenv := WorldEnvironment.new()
	wenv.environment = _env
	add_child(wenv)

func _build_sun() -> void:
	_sun = DirectionalLight3D.new()
	_sun.name = "Sun"
	_sun.light_color = Color(1.0, 0.94, 0.82)
	_sun.light_energy = 1.25
	_sun.shadow_enabled = true
	_sun.rotation_degrees = Vector3(-42, 38, 0)
	add_child(_sun)
	_hemi = DirectionalLight3D.new()
	_hemi.name = "SkyFill"
	_hemi.light_color = Color(0.58, 0.72, 0.94)
	_hemi.light_energy = 0.28
	_hemi.rotation_degrees = Vector3(78, -45, 0)
	add_child(_hemi)

func _build_camera() -> void:
	var cam := Camera3D.new()
	cam.name = "MainCamera"
	cam.far = 640.0
	cam.near = 0.2
	cam.fov = 52.0
	cam.set_script(load("res://scripts/world/camera_controller.gd"))
	add_child(cam)
	cam.make_current()
	_camera = cam

func _build_terrain_sync() -> void:
	if _terrain != null and is_instance_valid(_terrain):
		return
	var terrain := Node3D.new()
	terrain.name = "TerrainSource"
	terrain.set_script(load("res://scripts/world/terrain.gd"))
	terrain.set("world_seed", int(Game.settings.get("world_seed", 0)))
	terrain.set("territory", str(Game.settings.get("territory_size", "medium")))
	terrain.set("version", Game.terrain_version)
	add_child(terrain)
	_terrain = terrain
	terrain.call("survey", Diplomacy.kingdom_ids().size())
	_archipelago = Node3D.new()
	_archipelago.name = "Archipelago"
	_archipelago.set_script(load("res://scripts/world/archipelago.gd"))
	add_child(_archipelago)
	_archipelago.call("setup", terrain)
	_archipelago.call("rebuild")
	_landmarks = Node3D.new()
	_landmarks.name = "Landmarks"
	_landmarks.set_script(load("res://scripts/world/landmarks.gd"))
	add_child(_landmarks)
	_landmarks.call("setup", terrain, _camera)
	_landmarks.call("rebuild")
	_roads = Node3D.new()
	_roads.name = "Roads"
	_roads.set_script(load("res://scripts/world/roads.gd"))
	add_child(_roads)
	_roads.call("setup", terrain)
	_roads.call("rebuild")
	Game.state_restored.connect(_on_state_restored)
	_landmarks.connect("discovered", func(site: Dictionary) -> void:
		if _hud != null and is_instance_valid(_hud):
			_hud.call("show_discovery", site))
	if _camera != null and _camera.has_method("set_world_extent"):
		_camera.call("set_world_extent", terrain.call("half_extent"))

func _build_rig_guarded() -> void:
	if get_node_or_null("EnvironmentRig") != null:
		_rig = get_node("EnvironmentRig")
		return
	var rig := Node.new()
	rig.name = "EnvironmentRig"
	rig.set_script(load("res://scripts/world/environment_rig.gd"))
	add_child(rig)
	_rig = rig
	var mat: ShaderMaterial = _terrain.get("terrain_material") as ShaderMaterial if _terrain != null else null
	rig.call("setup", _sun, _hemi, _env, mat)
	_connect_graphics()

func _build_weather_guarded() -> void:
	if get_node_or_null("Weather") != null:
		_weather = get_node("Weather")
		return
	var w := Node.new()
	w.name = "Weather"
	w.set_script(load("res://scripts/world/weather.gd"))
	add_child(w)
	_weather = w
	if _env != null:
		w.connect("weather_changed", func(state: String) -> void:
			if _terrain != null:
				_terrain.call("set_weather", state)
			var target := 0.00032
			if state == "fog": target = 0.00072
			elif state == "rain" or state == "snow": target = 0.00048
			if _weather_tween != null and _weather_tween.is_valid():
				_weather_tween.kill()
			_weather_tween = create_tween()
			_weather_tween.tween_property(_env, "fog_density", target, 1.8)
		)

func _build_buildings() -> void:
	if get_node_or_null("BuildingManager") != null:
		_build_mgr = get_node("BuildingManager") as Node3D
		return
	var mgr := Node3D.new()
	mgr.name = "BuildingManager"
	mgr.set_script(load("res://scripts/world/building_manager.gd"))
	add_child(mgr)
	_build_mgr = mgr
	mgr.call("setup", _terrain, _camera)

func _build_npcs() -> void:
	if get_node_or_null("AgentManager") != null:
		_npc_mgr = get_node("AgentManager") as Node3D
		return
	var mgr := Node3D.new()
	mgr.name = "AgentManager"
	mgr.set_script(load("res://scripts/npc/agent_manager.gd"))
	add_child(mgr)
	_npc_mgr = mgr
	mgr.call("setup", _terrain, _camera)

func _build_court() -> void:
	if get_node_or_null("Court") != null:
		_court = get_node("Court")
		return
	var c := Node.new()
	c.name = "Court"
	c.set_script(load("res://scripts/world/court.gd"))
	add_child(c)
	_court = c

func _build_drawer() -> void:
	var dr := CanvasLayer.new()
	dr.name = "KingdomDrawer"
	dr.layer = 40
	dr.set_script(load("res://scripts/ui/kingdom_drawer.gd"))
	add_child(dr)
	dr.call("setup", _build_mgr)
	dr.connect("battle_requested", trigger_test_battle)
	_drawer = dr

func _build_hud() -> void:
	var hud := CanvasLayer.new()
	hud.name = "HUD"
	hud.layer = 10
	hud.set_script(load("res://scripts/ui/hud.gd"))
	hud.set_meta("build_mgr", _build_mgr)
	add_child(hud)
	_hud = hud

func _build_camera_ui() -> void:
	var pnl := CanvasLayer.new()
	pnl.name = "CameraControls"
	pnl.layer = 55
	pnl.set_script(load("res://scripts/ui/camera_settings_panel.gd"))
	add_child(pnl)
	var dock := CanvasLayer.new()
	dock.name = "CameraDock"
	dock.set_script(load("res://scripts/ui/camera_dock.gd"))
	add_child(dock)
	dock.call("setup", _camera, _build_mgr, _npc_mgr)
	var map := CanvasLayer.new()
	map.name = "WorldMap"
	map.set_script(load("res://scripts/ui/world_map.gd"))
	add_child(map)
	map.call("setup", _terrain, _camera, _archipelago)
	_camera.connect("mode_changed", _on_camera_mode_changed)

## Photo mode shows only the world.
func _on_camera_mode_changed(mode: int) -> void:
	var photo := mode == CameraController.Mode.PHOTO
	if _hud != null:
		_hud.visible = not photo
	if _tutorial == null:
		return
	if photo:
		_tutorial_hidden = _tutorial.visible
		_tutorial.visible = false
	elif _tutorial_hidden:
		_tutorial_hidden = false
		_tutorial.visible = true

func _build_graphics_settings() -> void:
	var pnl := CanvasLayer.new()
	pnl.name = "GraphicsSettings"
	pnl.layer = 55
	pnl.set_script(load("res://scripts/ui/graphics_settings.gd"))
	pnl.visible = false
	add_child(pnl)

func _build_narrative_settings() -> void:
	var pnl := CanvasLayer.new()
	pnl.name = "NarrativeSettings"
	pnl.layer = 55
	pnl.set_script(load("res://scripts/ui/narrative_settings.gd"))
	pnl.visible = false
	add_child(pnl)

func _build_accessibility() -> void:
	var ac := Node.new()
	ac.name = "Accessibility"
	ac.set_script(load("res://scripts/core/accessibility.gd"))
	add_child(ac)

func _build_accessibility_ui() -> void:
	var pnl := CanvasLayer.new()
	pnl.name = "AccessibilityUI"
	pnl.layer = 55
	pnl.set_script(load("res://scripts/ui/accessibility.gd"))
	pnl.visible = false
	add_child(pnl)

func _build_military() -> void:
	if Military != null and Military.has_method("ensure_unit"):
		if Game.military.is_empty():
			Game._init_military_defaults()
		Military.restore(Game.military)

func _build_debug_overlay() -> void:
	var dbg := CanvasLayer.new()
	dbg.name = "DebugOverlay"
	dbg.layer = 90
	dbg.set_script(load("res://scripts/ui/debug_overlay.gd"))
	add_child(dbg)
	_debug_overlay = dbg

func _build_tutorial() -> void:
	var tut := CanvasLayer.new()
	tut.name = "Tutorial"
	tut.layer = 30
	tut.set_script(load("res://scripts/ui/tutorial.gd"))
	add_child(tut)
	_tutorial = tut

func trigger_test_battle() -> void:
	if _battle_scene != null and is_instance_valid(_battle_scene):
		return
	var center := Vector3(0, 0, 26)
	var gy := 0.0
	if _terrain != null and _terrain.has_method("ground_height"):
		gy = float(_terrain.call("ground_height", center.x, center.z))
	var battle := Node3D.new()
	battle.name = "BattleScene"
	battle.set_script(load("res://scripts/world/battle_scene.gd"))
	add_child(battle)
	_battle_scene = battle
	var atk: Dictionary = {}
	var def: Dictionary = {}
	if Military != null and not Military.units.is_empty():
		for id in Military.units.keys():
			var c: int = int(Military.units[id].get("count", 0))
			if c > 0:
				atk[id] = {"count": maxi(1, c / 2), "morale": 0.8, "supply": 1.0, "experience": 0.2, "commander": "veteran"}
				def[id] = {"count": maxi(1, c / 3), "morale": 0.7, "supply": 0.9, "experience": 0.1, "commander": "novice"}
	if atk.is_empty():
		atk = {"infantry_t1": {"count": 18, "morale": 0.75, "supply": 1.0, "experience": 0.1, "commander": "veteran"}, "archers_t1": {"count": 12, "morale": 0.7, "supply": 1.0, "experience": 0.05, "commander": "novice"}}
		def = {"infantry_t1": {"count": 16, "morale": 0.7, "supply": 0.9, "experience": 0.05, "commander": "novice"}, "archers_t1": {"count": 10, "morale": 0.65, "supply": 0.9, "experience": 0.0, "commander": "none"}}
	battle.call("setup", center, gy, atk, def, "plains")
	battle.connect("battle_finished", _on_battle_finished)
	battle.call("launch")
	if _camera != null and _camera.has_method("focus_on"):
		_camera.call("focus_on", Vector3(center.x, gy + 2.0, center.z), 46.0)

func _on_battle_finished(outcome: Dictionary) -> void:
	_battle_scene = null
	var winner := str(outcome.get("winner", "attacker"))
	var text := "Battle Concluded: %s victorious! (%.0f vs %.0f)" % [winner.capitalize(), float(outcome.get("attacker_power", 0)), float(outcome.get("defender_power", 0))]
	var ev := {"id": Game.events.size(), "turn": Game.turn, "type": "battle", "category": "military", "severity": 2, "name": "Battle Report", "text": text, "choices": [{"id": "ack", "label": "Acknowledge", "effects": {"happiness": 0.03 if winner == "attacker" else -0.02}}]}
	Game.events.push_front(ev)
	Game.event_occurred.emit(ev)
	var an := get_node_or_null("/root/Analytics")
	if an != null and an.has_method("track"):
		an.call("track", "battle_resolved", {"winner": winner})
	Game.save_to_file()

func _save_early() -> void:
	Game.save_to_file()
