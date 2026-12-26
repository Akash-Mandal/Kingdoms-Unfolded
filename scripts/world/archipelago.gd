extends Node3D
## The rival kingdoms' islands on the horizon and the ships between them.
## Scenery only: rivals stay numbers in Diplomacy, nothing is simulated here.

const HeightField := preload("res://scripts/world/gen/height_field.gd")
const Mesher := preload("res://scripts/world/gen/terrain_mesher.gd")
const Atlas := preload("res://scripts/world/gen/atlas.gd")
const KitMesh := preload("res://scripts/world/kit_mesh.gd")
const CS := "res://assets/models/kenney_castle/"
const FT := "res://assets/models/kenney_fantasy_town/"
const GRID := 65
const CITY_Y := 9.0
const SHIP_SPEED := 9.0 # metres per second at normal speed

## {id, at: Vector2, field, node, dock: Vector3, harbour: Vector3}
var islands: Array[Dictionary] = []
var _terrain: Node3D
var _ships: Array[Dictionary] = [] # {node, from, to, phase, raider}
var _ship_mesh: Dictionary = {} # colour -> ArrayMesh

func setup(terrain: Node3D) -> void:
	_terrain = terrain
	terrain.set("archipelago", self)
	Diplomacy.treaty_changed.connect(func(_id: String, _t: String) -> void: refresh_ships())
	Diplomacy.relation_changed.connect(func(_id: String) -> void: refresh_ships())

## Rebuilds everything from the terrain's atlas and Diplomacy's kingdoms.
func rebuild() -> void:
	for child in get_children():
		child.free()
	islands.clear()
	_ships.clear()
	var ids: Array = Diplomacy.kingdom_ids()
	var atlas: Atlas = _terrain.get("atlas")
	for i in mini(ids.size(), atlas.rivals.size()):
		_build_island(str(ids[i]), atlas.rivals[i])
	refresh_ships()

func ground_height(wx: float, wz: float) -> float:
	for isle in islands:
		var local: Vector2 = Vector2(wx, wz) - (isle["at"] as Vector2)
		if maxf(absf(local.x), absf(local.y)) < Atlas.RIVAL_HALF:
			return (isle["field"] as HeightField).height(local.x, local.y)
	return -10.0

func island_of(id: String) -> Dictionary:
	for isle in islands:
		if isle["id"] == id:
			return isle
	return {}

## The rival whose city a screen point touches, or {}.
func pick(camera: Camera3D, screen_pos: Vector2) -> Dictionary:
	var from := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	for isle in islands:
		var centre := Vector3((isle["at"] as Vector2).x, CITY_Y + 14.0, (isle["at"] as Vector2).y)
		var along := (centre - from).dot(dir)
		if along > 0.0 and (from + dir * along).distance_to(centre) < 110.0:
			return isle
	return {}

## A tapped rival, described for the selection chip.
func describe(isle: Dictionary) -> Dictionary:
	var kingdom: Dictionary = Diplomacy.get_kingdom(isle["id"])
	var relation: Dictionary = Diplomacy.get_relation(isle["id"])
	var treaty := str(relation.get("treaty", "none"))
	var score := int(relation.get("score", 0))
	var mood := treaty.replace("_", " ").capitalize() if treaty != "none" else ("Hostile" if score <= -40 else ("Wary" if score < 0 else "Cordial"))
	return {"kind": "rival", "id": isle["id"], "name": str(kingdom.get("name", "Rival")), "detail": mood,
			"pos": Vector3((isle["at"] as Vector2).x, CITY_Y, (isle["at"] as Vector2).y)}

func nearest_info(at: Vector3) -> Dictionary:
	for isle in islands:
		if (isle["at"] as Vector2).distance_to(Vector2(at.x, at.z)) < Atlas.RIVAL_HALF:
			return describe(isle)
	return {}

# ───────── Islands ─────────

static func make_field(seed_value: int) -> HeightField:
	var f := HeightField.new(GRID, Atlas.RIVAL_HALF * 2.0 / (GRID - 1))
	var coast := FastNoiseLite.new()
	coast.seed = seed_value
	coast.frequency = 1.0 / 120.0
	coast.fractal_octaves = 4
	var damp := FastNoiseLite.new()
	damp.seed = seed_value + 5
	damp.frequency = 1.0 / 160.0
	var crag := FastNoiseLite.new()
	crag.seed = seed_value + 9
	crag.frequency = 1.0 / 60.0
	var peak := Vector2.from_angle(seed_value % 628 / 100.0) * 128.0
	for z in GRID:
		for x in GRID:
			var p: Vector2 = f.vertex_position(x, z)
			var r: float = p.length() / f.half
			var rough := coast.get_noise_2d(p.x, p.y)
			var land: float = smoothstep(0.92, 0.62, r + rough * 0.28) if r < 0.97 else 0.0
			var y: float = 5.0 + rough * 5.0 + 30.0 * exp(-p.distance_squared_to(peak) / 2600.0) * (0.75 + absf(crag.get_noise_2d(p.x, p.y)) * 1.5)
			y = lerpf(CITY_Y, y, smoothstep(52.0, 88.0, p.length()))
			var i := z * GRID + x
			f.heights[i] = lerpf(-10.0, y, land)
			f.moisture[i] = damp.get_noise_2d(p.x, p.y)
			if f.heights[i] < HeightField.SEA_Y:
				f.water[i] = HeightField.SEA_Y
	return f

func _build_island(id: String, rival: Dictionary) -> void:
	var kingdom: Dictionary = Diplomacy.get_kingdom(id)
	var at: Vector2 = rival["at"]
	var root := Node3D.new()
	root.name = "Rival_" + id
	root.position = Vector3(at.x, 0.0, at.y)
	add_child(root)
	var field := make_field(int(rival["seed"]) % 100000)
	var ground := MeshInstance3D.new()
	ground.name = "Ground"
	ground.mesh = Mesher.ground(field, Vector2i.ZERO, Vector2i(GRID - 1, GRID - 1), 1, Vector3.ZERO)
	ground.material_override = _terrain.get("terrain_material")
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ground)
	# The harbour faces the player's island.
	var home := -at.normalized()
	var dock := _shore(field, home)
	var city := MeshInstance3D.new()
	city.name = "City"
	city.mesh = _city(field, int(rival["seed"]), float(kingdom.get("power", 80.0)), Color.from_string(str(kingdom.get("banner_color", "#7a2a2a")), Color.DARK_RED), dock, home)
	city.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(city)
	islands.append({
		"id": id, "at": at, "field": field, "node": root,
		"dock": Vector3(at.x + dock.x + home.x * 26.0, HeightField.SEA_Y, at.y + dock.y + home.y * 26.0),
		"harbour": _own_harbour(-home),
	})

## Walks in from open water to the first dry ground along a direction.
static func _shore(field: HeightField, dir: Vector2) -> Vector2:
	var r := field.half - 4.0
	while r > 0.0 and field.height(dir.x * r, dir.y * r) < HeightField.SEA_Y + 0.2:
		r -= 3.0
	return dir * r

func _own_harbour(dir: Vector2) -> Vector3:
	var shore := _shore((_terrain.get("world") as RefCounted).get("field"), dir) + dir * 22.0
	return Vector3(shore.x, HeightField.SEA_Y, shore.y)

## A walled city whose size follows the kingdom's power.
func _city(field: HeightField, seed_value: int, power: float, banner: Color, dock: Vector2, home: Vector2) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var parts: Array = []
	var y := CITY_Y - 0.4
	var facing := atan2(home.x, home.y)
	# The keep.
	parts.append([CS + "tower-square-base.glb", KitMesh.at(Vector3(0, y, 0), Vector3(13, 11, 13), facing)])
	parts.append([CS + "tower-square-mid-windows.glb", KitMesh.at(Vector3(0, y + 11, 0), Vector3(12, 10, 12), facing)])
	parts.append([CS + "tower-square-top-roof-high.glb", KitMesh.at(Vector3(0, y + 21, 0), Vector3(12, 10, 12), facing)])
	parts.append([Color(0.3, 0.22, 0.15), KitMesh.at(Vector3(0, y + 40, 0), Vector3(0.5, 12, 0.5))])
	parts.append([banner, KitMesh.at(Vector3(0, y + 43, 0) + Vector3(3.4, 0, 0), Vector3(6.4, 4.4, 0.2))])
	# Ring wall: a tower at each corner, stronger kingdoms have more.
	var corners: int = clampi(5 + int(power / 40.0), 5, 8)
	var radius := 40.0
	for k in corners:
		var a := facing + TAU * (k + 0.5) / corners
		var b := facing + TAU * (k + 1.5) / corners
		var p := Vector3(sin(a), 0, cos(a)) * radius
		var q := Vector3(sin(b), 0, cos(b)) * radius
		parts.append([CS + "tower-hexagon-base.glb", KitMesh.at(p + Vector3(0, y, 0), Vector3(6, 8, 6))])
		parts.append([CS + "tower-hexagon-roof.glb", KitMesh.at(p + Vector3(0, y + 10.4, 0), Vector3(6.4, 7, 6.4))])
		parts.append([banner, KitMesh.at(p + Vector3(0, y + 8.0, 0) + p.normalized() * 3.4, Vector3(2.4, 4.6, 0.3), a)])
		var gate: bool = k == corners - 1
		var middle := (p + q) * 0.5 + Vector3(0, y, 0)
		var along := atan2((q - p).x, (q - p).z) + PI * 0.5
		if gate:
			parts.append([CS + "gate.glb", KitMesh.at(middle, Vector3(10, 7, 10), along + PI * 0.5)])
		parts.append([CS + "wall.glb", KitMesh.at(middle + (Vector3(0, 4.0, 0) if gate else Vector3.ZERO), Vector3(p.distance_to(q), 3.0 if gate else 6.5, 4.0), along)])
	# Houses inside and outside the walls.
	var walls := [Color(0.80, 0.73, 0.60), Color(0.72, 0.62, 0.48), Color(0.86, 0.80, 0.70)]
	for k in 8 + int(power / 8.0):
		var spread: float = rng.randf_range(17.0, 32.0) if k < 8 else rng.randf_range(50.0, 95.0)
		var p := Vector2.from_angle(rng.randf_range(0.0, TAU)) * spread
		var h := field.height(p.x, p.y)
		if h < 2.0 or field.slope(p.x, p.y) > 0.5:
			continue
		var yaw := rng.randf_range(0.0, TAU)
		parts.append([walls[k % 3], KitMesh.at(Vector3(p.x, h + 1.8, p.y), Vector3(5.4, 4.6, 4.8), yaw)])
		parts.append([FT + "roof-gable.glb", KitMesh.at(Vector3(p.x, h + 4.0, p.y), Vector3(5.8, 5.2, 5.4), yaw)])
	# A pier out to sea.
	var pier := dock + home * 12.0
	parts.append([Color(0.42, 0.30, 0.19), KitMesh.at(Vector3(pier.x, HeightField.SEA_Y + 0.8, pier.y), Vector3(5.0, 0.6, 34.0), facing)])
	return KitMesh.merge(parts)

# ───────── Ships ─────────

## Traders sail while a treaty holds; raiders prowl when relations are bitter.
func refresh_ships() -> void:
	for ship in _ships:
		(ship["node"] as Node).free()
	_ships.clear()
	for isle in islands:
		var relation: Dictionary = Diplomacy.get_relation(isle["id"])
		var treaty := str(relation.get("treaty", "none"))
		if treaty != "none":
			for k in 2:
				_launch(isle, k * 0.5, false)
		elif int(relation.get("score", 0)) <= -40:
			_launch(isle, 0.35, true)

func ship_count(raiders: bool) -> int:
	return _ships.filter(func(s: Dictionary) -> bool: return s["raider"] == raiders).size()

func _launch(isle: Dictionary, phase: float, raider: bool) -> void:
	var colour := Color(0.24, 0.05, 0.06) if raider \
			else Color.from_string(str(Diplomacy.get_kingdom(isle["id"]).get("banner_color", "#2a5a8a")), Color.STEEL_BLUE).lightened(0.35)
	var key := colour.to_html()
	if not _ship_mesh.has(key):
		_ship_mesh[key] = _make_ship(colour)
	var node := MeshInstance3D.new()
	node.mesh = _ship_mesh[key]
	add_child(node)
	var ship := {"node": node, "from": isle["harbour"], "to": isle["dock"], "phase": phase, "raider": raider}
	_ships.append(ship)
	_sail(ship)

static func _make_ship(sail: Color) -> ArrayMesh:
	var wood := Color(0.40, 0.27, 0.16)
	var parts: Array = [
		[wood, KitMesh.at(Vector3(0, 0.7, 0), Vector3(3.4, 2.2, 9.0))],
		[wood, Transform3D(Basis(Vector3.UP, PI * 0.25).scaled_local(Vector3(2.4, 2.2, 2.4)), Vector3(0, 0.7, 4.5))],
		[wood.lightened(0.12), KitMesh.at(Vector3(0, 2.4, -3.4), Vector3(3.6, 1.6, 2.6))],
		[wood.darkened(0.2), KitMesh.at(Vector3(0, 6.0, 0.4), Vector3(0.35, 9.0, 0.35))],
		[sail, KitMesh.at(Vector3(0, 6.6, 0.75), Vector3(6.4, 5.4, 0.25))],
	]
	return KitMesh.merge(parts)

func _process(delta: float) -> void:
	if _ships.is_empty() or TimeClock.speed == 0:
		return
	var pace: float = SHIP_SPEED * minf(TimeClock.speed, 3.0) * delta
	for ship in _ships:
		var length: float = (ship["from"] as Vector3).distance_to(ship["to"])
		ship["phase"] = fposmod(float(ship["phase"]) + pace / (length * 2.0), 1.0)
		_sail(ship)

## phase 0..0.5 sails out, 0.5..1 sails home on a parallel course.
func _sail(ship: Dictionary) -> void:
	var from: Vector3 = ship["from"]
	var to: Vector3 = ship["to"]
	var phase: float = ship["phase"]
	var out: float = phase * 2.0 if phase < 0.5 else 2.0 - phase * 2.0
	if ship["raider"]:
		out = 0.25 + out * 0.4 # Never makes port.
	var side := (to - from).normalized().cross(Vector3.UP)
	var bow := sin(out * PI) * (26.0 if phase < 0.5 else -26.0)
	var node: Node3D = ship["node"]
	var at := from.lerp(to, out) + side * bow + Vector3(0, sin(phase * 700.0) * 0.18, 0)
	var ahead := (to - from).normalized() * (1.0 if phase < 0.5 else -1.0)
	node.transform = Transform3D(Basis.looking_at(-ahead), at)
