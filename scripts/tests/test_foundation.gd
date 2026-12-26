extends SceneTree
## Asset registry, simulation stores, Jolt bridge and engine flags.

const SECTIONS := 7
var _fails := 0
var _sections := 0

func _initialize() -> void:
	_run.call_deferred()

func _expect(ok: bool, msg: String) -> void:
	if not ok:
		printerr("FAIL: " + msg)
		_fails += 1

func _run() -> void:
	_check_registry()
	_check_file_sizes()
	_check_agents()
	_check_flora_and_transport()
	_check_grid()
	await _check_bridge()
	_check_engine_flags()
	_expect(_sections == SECTIONS, "every section ran to the end (%d of %d)" % [_sections, SECTIONS])
	if _fails > 0:
		printerr("FAILED: %d foundation checks" % _fails)
		quit(1)
		return
	print("OK: foundation (registry, file sizes, stores, influence grid, Jolt bridge, engine flags)")
	quit(0)

func _check_registry() -> void:
	var reg: RefCounted = (load("res://scripts/core/asset_registry.gd") as GDScript).new()
	_expect(reg.load_registry(), "assets.json loads")
	_expect(reg.validate().is_empty(), "registry valid: %s" % ", ".join(reg.validate()))
	var buildings: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/catalog/buildings.json"))
	for b: Dictionary in buildings:
		_expect(reg.has_asset("building/" + str(b["id"])), "entry for " + str(b["id"]))
	var house: Dictionary = reg.asset("building/house")
	_expect(house["era_tag"] == "medieval_early" and house["modernization_tier"] == 1, "era defaults")
	_expect(house["style_variants"] == ["timber_thatch", "plaster_slate", "stone_gable"], "variants")
	_expect(house["transition_months"] == 12 and house["upgrade_chain"]["next_id"] == "", "upgrade chain")
	_expect(reg.mesh_path("building/house", 0) == "", "procedural buildings have no mesh yet")
	var cart: String = reg.mesh_path("prop/cart", 0)
	_expect(cart.ends_with("cart.glb") and reg.mesh_path("prop/cart", 2) == cart, "missing LODs fall back")
	_expect(reg.asset("building/nope").is_empty() and not reg.has_asset("nope"), "unknown id")
	house["style_variants"].clear()
	_expect((reg.asset("building/house")["style_variants"] as Array).size() == 3, "asset() returns a copy")
	_sections += 1

## Assets are committed straight to git, so no file may reach 50 MB.
func _check_file_sizes() -> void:
	var too_big: PackedStringArray = []
	var seen := [0]
	_walk("res://", too_big, seen)
	_expect(seen[0] > 300, "walked the project (%d files)" % seen[0])
	_expect(too_big.is_empty(), "files over 50 MB: " + ", ".join(too_big))
	_sections += 1

func _walk(dir: String, too_big: PackedStringArray, seen: Array) -> void:
	for sub in DirAccess.get_directories_at(dir):
		var path := dir.path_join(sub)
		if not sub.begins_with(".") and path != "res://android" and path != "res://build":
			_walk(path, too_big, seen)
	for file in DirAccess.get_files_at(dir):
		var f := FileAccess.open(dir.path_join(file), FileAccess.READ)
		if f != null:
			seen[0] += 1
			if f.get_length() >= 50 * 1000 * 1000:
				too_big.append(dir.path_join(file))

func _check_agents() -> void:
	var store: RefCounted = (load("res://scripts/sim/agent_store.gd") as GDScript).new()
	var a: int = store.add(Vector2(0, 0), 2.0)
	var b: int = store.add(Vector2(50, 0), 1.0)
	store.set_target(a, Vector2(10, 0))
	store.step(2.0)
	_expect(store.position(a).is_equal_approx(Vector2(4, 0)), "moves at its speed")
	store.step(100.0)
	_expect(store.position(a) == Vector2(10, 0) and store.position(b) == Vector2(50, 0), "stops at target")
	_expect(store.query(Vector2(9, 0), 5.0) == PackedInt32Array([a]), "radius query")
	store.remove(a)
	store.remove(a)
	_expect(store.count() == 1 and store.query(Vector2(10, 0), 5.0).is_empty(), "removed")
	var c: int = store.add(Vector2(1, 1), 1.0)
	_expect(c == a and store.add(Vector2.ZERO, 1.0) != c, "slot reused once")
	_sections += 1

func _check_flora_and_transport() -> void:
	var flora: RefCounted = (load("res://scripts/sim/flora_store.gd") as GDScript).new()
	var oak: int = flora.add(Vector2(3, 3), 0, 100.0)
	flora.step(25.0)
	_expect(is_equal_approx(flora.growth(oak), 0.25), "grows by day")
	flora.step(1000.0)
	_expect(flora.growth(oak) == 1.0, "growth caps")
	_expect(flora.query(Vector2.ZERO, 10.0) == PackedInt32Array([oak]), "flora query")
	flora.remove(oak)
	_expect(flora.count() == 0, "felled")
	var roads: RefCounted = (load("res://scripts/sim/transport_store.gd") as GDScript).new()
	var a: int = roads.add_node(Vector2(0, 0))
	var b: int = roads.add_node(Vector2(10, 0))
	var c: int = roads.add_node(Vector2(20, 0))
	var d: int = roads.add_node(Vector2(10, 30))
	roads.connect_nodes(a, b)
	roads.connect_nodes(b, c)
	roads.connect_nodes(a, d)
	roads.connect_nodes(d, c)
	_expect(roads.find_path(a, c) == PackedInt32Array([a, b, c]), "shortest path")
	roads.disconnect_nodes(a, b)
	_expect(roads.find_path(a, c) == PackedInt32Array([a, d, c]), "reroutes")
	roads.disconnect_nodes(a, d)
	_expect(roads.find_path(a, c).is_empty() and roads.find_path(a, 99).is_empty(), "no path")
	_sections += 1

func _check_grid() -> void:
	var script: GDScript = load("res://scripts/sim/influence_field_grid.gd")
	_expect(script.LAYERS.size() == 18, "18 layers")
	var grid: RefCounted = script.new(64, 640.0)
	_expect(grid.layer_data("fire_risk").size() == 64 * 64, "resolution")
	grid.clear_dirty("beauty_prestige")
	grid.add_source("beauty_prestige", Vector2(0, 0), 40.0, 1.0)
	_expect(grid.query(0.0, 0.0, "beauty_prestige") > 0.8, "strong at the source")
	var edge: float = grid.query(30.0, 0.0, "beauty_prestige")
	_expect(edge > 0.0 and edge < 0.5, "falls off")
	_expect(grid.query(200.0, 0.0, "beauty_prestige") == 0.0, "nothing far away")
	_expect(grid.query(0.0, 0.0, "fire_risk") == 0.0, "layers are separate")
	_expect(grid.is_dirty("beauty_prestige"), "writing marks dirty")
	_expect(grid.query(9999.0, -9999.0, "fire_risk") == 0.0 and grid.query(0.0, 0.0, "nope") == 0.0, "out of range")
	grid.add_source("beauty_prestige", Vector2(319, 319), 40.0, 1.0)
	_expect(grid.query(319.0, 319.0, "beauty_prestige") > 0.0, "edge of the map")
	grid.reset()
	_expect(grid.query(0.0, 0.0, "beauty_prestige") == 0.0 and grid.is_dirty("fire_risk"), "reset for rebuild")
	_sections += 1

func _check_bridge() -> void:
	var bridge: Node3D = (load("res://scripts/world/jolt_bridge.gd") as GDScript).new()
	root.add_child(bridge)
	bridge.set_fidelity("lite")
	var ids := PackedInt32Array()
	var at := PackedVector3Array()
	for i in 100:
		ids.append(i)
		at.append(Vector3(i * 3.0, 5.0, 0.0))
	bridge.sync(ids, at)
	_expect(bridge.body_count() == 32, "fidelity caps bodies")
	await physics_frame
	await physics_frame
	var q := PhysicsRayQueryParameters3D.create(Vector3(0, 20, 0), Vector3(0, -20, 0))
	_expect(not bridge.get_world_3d().direct_space_state.intersect_ray(q).is_empty(), "bodies exist in the world")
	bridge.sync(PackedInt32Array([0]), PackedVector3Array([Vector3(0, 5, 0)]))
	_expect(bridge.body_count() == 1, "stale bodies freed")
	bridge.set_fidelity("minimal")
	_expect(bridge.body_count() == 0, "minimal has none")
	bridge.queue_free()
	_sections += 1

func _check_engine_flags() -> void:
	_expect(ProjectSettings.get_setting("physics/3d/physics_engine") == "Jolt Physics", "Jolt selected")
	var presets := ConfigFile.new()
	_expect(presets.load("res://export_presets.cfg") == OK, "presets parse")
	for i in [0, 1]:
		_expect(presets.get_value("preset.%d.options" % i, "shader_baker/enabled", false), "shader baker %d" % i)
	_sections += 1
