extends SceneTree
## The generated world in the running main scene. Headless-safe.

const SECTIONS := 7
var _fails := 0
var _sections := 0
var _main: Node
var _terrain: Node3D
var _game: Node

func _initialize() -> void:
	_run.call_deferred()

func _expect(ok: bool, msg: String) -> void:
	if not ok:
		printerr("FAIL: " + msg)
		_fails += 1

func _run() -> void:
	root.size = Vector2i(1280, 720)
	_game = root.get_node("Game")
	_main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	for i in 5:
		await process_frame
	_main.call("_build_hud_and_overlays")
	_terrain = _main.get_node("TerrainSource")
	await _check_new_kingdom()
	await _check_collision()
	_check_buildable()
	_check_drawn()
	_check_vegetation()
	await _check_surface()
	await _check_legacy_save()
	_expect(_sections == SECTIONS, "every section ran to the end (%d of %d)" % [_sections, SECTIONS])
	if _fails > 0:
		printerr("FAILED: %d terrain scene checks" % _fails)
		quit(1)
		return
	print("OK: terrain scene (new kingdom, collision, building rules, meshes, vegetation, surface, legacy save)")
	quit(0)

func _check_new_kingdom() -> void:
	_main.call("_on_start_requested", {"world_seed": 12345, "territory_size": "large", "kingdom_name": "Testholm"})
	await process_frame
	_expect(_game.terrain_version == 2, "new kingdoms use the island generator")
	_expect(_terrain.half_extent() == 640.0, "large is 1280 m, got %s" % _terrain.half_extent())
	_expect(_game.season() != "winter" and _terrain.terrain_material.get_shader_parameter("snow_amount") == 0.0, "a spring founding has no winter snow")
	_expect(_terrain.world.rivers.size() >= 2, "has rivers")
	var cam: Camera3D = _main.get_node("MainCamera")
	_expect(cam.get("world_limit") > 400.0, "camera can cross the bigger island")
	_sections += 1

func _check_collision() -> void:
	await physics_frame
	await physics_frame
	var space: PhysicsDirectSpaceState3D = _terrain.get_world_3d().direct_space_state
	var off := 0
	for x in [-300.0, -123.0, 0.0, 87.0, 256.0]:
		for z in [-280.0, -61.0, 44.0, 301.0]:
			var q := PhysicsRayQueryParameters3D.create(Vector3(x, 300, z), Vector3(x, -100, z))
			var hit := space.intersect_ray(q)
			if hit.is_empty() or absf(hit.position.y - _terrain.ground_height(x, z)) > 0.8:
				off += 1
	_expect(off == 0, "collision matches the ground at %d of 20 points" % (20 - off))
	_sections += 1

func _check_buildable() -> void:
	_expect(_terrain.is_buildable(15.0, 0.0), "the capital is buildable")
	_expect(not _terrain.is_buildable(_terrain.half_extent() - 3.0, 0.0), "not the open sea")
	var river: PackedVector3Array = _terrain.world.rivers[0]["points"]
	var mid: Vector3 = river[river.size() / 2]
	_expect(not _terrain.is_buildable(mid.x, mid.z), "not in a river")
	var peak: Vector3 = _terrain.world.peaks[0]
	_expect(not _terrain.is_buildable(peak.x, peak.z), "not on a summit")
	var bm: Node = _main.get_node("BuildingManager")
	_expect(not bm.call("_on_buildable_ground", Vector3(mid.x, mid.y, mid.z)), "placement respects water")
	_expect(bm.call("_on_buildable_ground", Vector3(15.0, 3.6, 0.0)), "placement allows the capital")
	_sections += 1

func _check_drawn() -> void:
	var chunks := 0
	var tris := 0
	for c in _terrain.get_children():
		if c is MeshInstance3D and c.name.begins_with("Chunk"):
			chunks += 1
			tris += (c.mesh as ArrayMesh).surface_get_array_index_len(0) / 3
	_expect(chunks == 50, "25 chunks at two detail levels, got %d" % chunks)
	_expect(tris > 200000 and tris < 320000, "triangle budget: %d" % tris)
	var water := _terrain.get_node_or_null("Water")
	_expect(water != null and water.get_child_count() > 10, "water built in chunks")
	_expect(_terrain.terrain_material is ShaderMaterial, "terrain material kept for seasons")
	_sections += 1

func _check_vegetation() -> void:
	var trees: Array = _terrain.tree_positions()
	_expect(trees.size() > 1200, "forests: %d trees" % trees.size())
	for name in ["snow_amount", "season_tint"]:
		_expect(_terrain.terrain_material.get_shader_parameter(name) != null, "seasons can tween " + name)
	var bad := 0
	for p: Vector3 in trees:
		if _terrain.world.field.is_water(p.x, p.z) or Vector2(p.x, p.z).length() < 34.0:
			bad += 1
	_expect(bad == 0, "%d trees in water or the capital" % bad)
	var target: Vector3 = trees[0]
	_terrain.clear_vegetation(target, 6.0)
	for p: Vector3 in _terrain.tree_positions():
		_expect(Vector2(p.x - target.x, p.z - target.z).length() >= 6.0, "cleared for building")
	_sections += 1

func _check_surface() -> void:
	var mat: ShaderMaterial = _terrain.terrain_material
	for name in ["albedo_layers", "normal_layers"]:
		var tex: Variant = mat.get_shader_parameter(name)
		_expect(tex is TextureLayered and (tex as TextureLayered).get_layers() == 9, name + " has 9 layers")
	# Moisture travels in vertex alpha; the shader picks biomes from it.
	var chunk: MeshInstance3D = _terrain.get_node("Chunk0_0_0")
	var colours: PackedColorArray = (chunk.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var wet: float = clampf(_terrain.world.field.moisture[0], -1.0, 1.0)
	_expect(absf(colours[0].a * 2.0 - 1.0 - wet) < 0.02, "moisture reaches the shader")
	_terrain.apply_graphics({"terrain_detail": "coarse"})
	_expect(mat.get_shader_parameter("quality") == 0, "coarse ground is untextured")
	_terrain.apply_graphics({"terrain_detail": "fine"})
	_expect(mat.get_shader_parameter("quality") == 2, "fine ground has normals")
	_main.get_node("Weather").emit_signal("weather_changed", "rain")
	await create_timer(0.6).timeout
	_expect(float(mat.get_shader_parameter("wetness")) > 0.02, "rain wets the ground")
	_sections += 1

func _check_legacy_save() -> void:
	_game.terrain_version = 1
	_game.settings.world_seed = 12345
	_expect(_game.save_to_file("user://saves/slot_0.kingdom"), "save a legacy kingdom")
	_game.terrain_version = 2
	_main.call("_on_continue_requested")
	await process_frame
	_expect(_terrain.half_extent() == 318.0, "old kingdoms keep their old land")
	_expect(absf(_terrain.ground_height(0.0, 0.0) - 3.6) < 0.01, "old capital height")
	_sections += 1
