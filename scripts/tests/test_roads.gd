extends SceneTree
## Desire paths, drawn roads, bridges, curtain walls, terraces and loading, in
## the main scene. Headless-safe.

const SECTIONS := 5
var _fails := 0
var _sections := 0
var _main: Node
var _terrain: Node3D
var _roads: Node3D
var _bm: Node3D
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
	_main.call("_on_start_requested", {"world_seed": 12345, "territory_size": "medium", "kingdom_name": "Roadholm"})
	_terrain = _main.get_node("TerrainSource")
	_roads = _main.get_node("Roads")
	_bm = _main.get_node("BuildingManager")
	_rich()
	_check_paths()
	_check_drawing()
	_check_bridges()
	_check_terraces()
	await _check_loading()
	_expect(_sections == SECTIONS, "every section ran to the end (%d of %d)" % [_sections, SECTIONS])
	if _fails > 0:
		printerr("FAILED: %d road checks" % _fails)
		quit(1)
		return
	print("OK: roads (desire paths, drawing, bridges, terraces, loading)")
	quit(0)

func _rich() -> void:
	for key in ["wood", "stone", "gold", "food"]:
		_game.resources[key]["stock"] = 200.0

func _spot(near: Vector2) -> Vector3:
	for r in range(0, 60, 4):
		for k in 12:
			var p := near + Vector2.from_angle(k * TAU / 12.0) * r
			var at := Vector3(p.x, _terrain.ground_height(p.x, p.y), p.y)
			if _bm.call("_has_space", at) and _terrain.is_buildable(p.x, p.y):
				return at
	return Vector3.ZERO

func _check_paths() -> void:
	_expect(_roads.wear_at(150.0, 90.0).r < 0.05, "wild land has no paths")
	_expect(_roads.wear_at(-17.0, 12.0).r > 0.3, "ground is worn around the first cottages")
	var at := _spot(Vector2(70, 40))
	_expect(_bm.call("try_place", "house", at), "house placed")
	_expect(_roads.wear_at(at.x, at.z).r > 0.3, "a new building wears its ground")
	# Walk from the house home: a path must lead most of the way.
	var path: PackedVector2Array = _roads.route(Vector2(at.x, at.z), Vector2(0, 18))
	_expect(path.size() > 3, "a route exists")
	var worn := 0
	for p in path:
		if _roads.wear_at(p.x, p.y).r > 0.2:
			worn += 1
	_expect(worn > path.size() * 0.8, "people have worn a path home (%d of %d)" % [worn, path.size()])
	for p in path:
		_expect(p.length() > 11.0, "paths go round the keep")
	_sections += 1

func _check_drawing() -> void:
	_rich()
	_bm.set("selected_id", "road:cobble")
	_expect(_roads.is_drawing_tool("road:cobble") and not _roads.is_drawing_tool("farm"), "road tools are recognised")
	var stone: float = _game.get_stock("stone")
	var line := PackedVector2Array([Vector2(30, 40), Vector2(45, 46), Vector2(60, 44)])
	var quote: Dictionary = _roads.quote("road:cobble", line)
	_expect(quote["ok"] and float(quote["cost"]["stone"]) > 3.0, "a road has a price")
	_expect(_roads.draw_road("road:cobble", line), "road drawn")
	_expect(is_equal_approx(_game.get_stock("stone"), stone - float(quote["cost"]["stone"])), "the price is paid")
	_expect(_roads.wear_at(45.0, 46.0).g > 0.5, "cobbles on the ground")
	_expect(_game.roads.size() == 1, "the road is part of the kingdom")
	_expect(_roads.road_bonus(47.0, 52.0) > 1.05 and _roads.road_bonus(47.0, 90.0) == 1.0, "good roads help their neighbours")
	_expect(_roads.undo(), "undo")
	_expect(_game.roads.is_empty() and is_equal_approx(_game.get_stock("stone"), stone) and _roads.wear_at(45.0, 46.0).g < 0.05, "undo gives back the ground and the stone")
	_expect(not _roads.undo(), "nothing left to undo")
	_game.resources["stone"]["stock"] = 0.0
	_expect(not _roads.draw_road("road:cobble", line), "no stone, no road")
	_rich()
	_expect(_roads.draw_road("road:wall", line), "curtain wall drawn")
	_expect(_roads.get_node("Structures").get_child_count() >= 1, "the wall stands")
	_expect(_roads.undo() and _roads.get_node("Structures").get_child_count() == 0, "and can be undone")
	# Gestures: placement drags from the camera draw a stroke.
	var cam: Camera3D = _main.get_node("MainCamera")
	cam.call("focus_on", Vector3(40, 4, 40), 50.0)
	for i in 5:
		cam.call("_process", 1.0)
	var a := cam.unproject_position(Vector3(34, _terrain.ground_height(34, 40), 40))
	var b := cam.unproject_position(Vector3(52, _terrain.ground_height(52, 42), 42))
	_bm.set("selected_id", "road:dirt")
	for i in 9:
		_bm.call("_on_placement_moved", a.lerp(b, i / 8.0))
	_bm.call("_on_placement_released", b)
	_expect(_game.roads.size() == 1 and _game.roads[0]["kind"] == "dirt", "a drag draws a road")
	_roads.undo()
	_bm.set("selected_id", "")
	_sections += 1

func _check_bridges() -> void:
	_rich()
	var river: Dictionary = _terrain.world.rivers[0]
	var points: PackedVector3Array = river["points"]
	var k := points.size() / 2
	var mid := Vector2(points[k].x, points[k].z)
	var along := (Vector2(points[k + 2].x, points[k + 2].z) - Vector2(points[k - 2].x, points[k - 2].z)).normalized()
	var across := along.orthogonal() * 24.0
	_expect(_roads.draw_road("road:gravel", PackedVector2Array([mid - across, mid, mid + across])), "road over the river")
	var decks: Array = _roads.get("bridges")
	_expect(decks.size() >= 1, "a bridge carries it")
	if not decks.is_empty():
		var deck: Dictionary = decks[0]
		_expect(float(deck["y"]) > _terrain.world.field.water_level(mid.x, mid.y) + 0.5, "above the water")
		_expect(_terrain.is_buildable((deck["from"] as Vector2).x, (deck["from"] as Vector2).y) or not _terrain.world.field.is_water((deck["from"] as Vector2).x, (deck["from"] as Vector2).y), "from dry land")
	var half: float = _terrain.half_extent()
	var sea: Dictionary = _roads.quote("road:gravel", PackedVector2Array([Vector2(half * 0.95, 0), Vector2(half * 0.99, 60)]))
	_expect(not sea["ok"], "no road across the open sea")
	_roads.undo()
	_sections += 1

func _check_terraces() -> void:
	_rich()
	# The steepest spot that still takes a building.
	var best := Vector3.ZERO
	var steepest := 0.0
	for x in range(-300, 300, 12):
		for z in range(-300, 300, 12):
			var s: float = _terrain.world.field.slope(x, z)
			if s > steepest and _terrain.is_buildable(x, z) and Vector2(x, z).length() > 60.0:
				steepest = s
				best = Vector3(x, 0, z)
	_expect(steepest > 0.3, "found a slope (%.2f)" % steepest)
	_expect(_bm.call("try_place", "library", best), "built on the slope")
	var low := INF
	var high := -INF
	for k in 8:
		var p := Vector2(best.x, best.z) + Vector2.from_angle(k * TAU / 8.0) * 3.0
		low = minf(low, _terrain.ground_height(p.x, p.y))
		high = maxf(high, _terrain.ground_height(p.x, p.y))
	_expect(high - low < 0.7, "the ground was levelled (%.2f m)" % (high - low))
	var node: Node3D = (_bm.get("_placed") as Array).back()
	_expect(absf(node.position.y - _terrain.ground_height(best.x, best.z)) < 0.2, "the building stands on it")
	_sections += 1

func _check_loading() -> void:
	_rich()
	_expect(_roads.draw_road("road:cobble", PackedVector2Array([Vector2(30, 40), Vector2(60, 44)])), "a road to save")
	var count: int = _game.placed_buildings.size()
	var level: float = _terrain.ground_height((_bm.get("_placed") as Array).back().position.x, (_bm.get("_placed") as Array).back().position.z)
	_expect(_game.save_to_file("user://saves/slot_3.kingdom"), "saved")
	_main.call("_on_start_requested", {"world_seed": 9, "territory_size": "small"})
	_expect(_game.roads.is_empty() and _terrain.half_extent() == 384.0, "a different kingdom")
	# As the Save menu does it, with nothing else told to refresh.
	_expect(_game.load_from_file("user://saves/slot_3.kingdom"), "loaded")
	await process_frame
	_expect(_terrain.half_extent() == 512.0, "the land follows the save")
	_expect((_bm.get("_placed") as Array).size() == count, "every building returns once")
	_expect(_roads.wear_at(45.0, 42.0).g > 0.5, "roads return")
	var last: Node3D = (_bm.get("_placed") as Array).back()
	_expect(absf(_terrain.ground_height(last.position.x, last.position.z) - level) < 0.05, "terraces return")
	_sections += 1
