extends Node3D
## Draws the generated world: chunked ground, water, collision, vegetation.

signal world_built

const Generator := preload("res://scripts/world/gen/world_generator.gd")
const HeightField := preload("res://scripts/world/gen/height_field.gd")
const Atlas := preload("res://scripts/world/gen/atlas.gd")
const Mesher := preload("res://scripts/world/gen/terrain_mesher.gd")

const CHUNK := 64 # Cells per chunk side.
const TREE_CHUNK := 512.0
const SEA_REACH := 3200.0
const CAPITAL_CLEAR := 34.0
## near step, far step, distance where the far mesh takes over.
const DETAIL := {"coarse": [2, 8, 240.0], "medium": [1, 4, 260.0], "fine": [1, 4, 420.0], "ultra": [1, 2, 700.0]}
## Ground shader tiers: 0 vertex colours, 1 textures, 2 normals and cliffs too.
const SHADER_QUALITY := {"coarse": 0, "medium": 1, "fine": 2, "ultra": 2}
## Chance that a random point of each surface grows a tree.
const TREE_CHANCE := {"forest": 1.0, "loam": 0.22, "grass": 0.1, "steppe": 0.025}
const TREE_MODELS := [
	"res://assets/models/kenney_fantasy_town/tree.glb",
	"res://assets/models/kenney_fantasy_town/tree-high.glb",
	"res://assets/models/kenney_castle/tree-large.glb",
]
## Pine to olive: brings the kit's turquoise foliage back to natural greens.
const TREE_TINT := [Color(0.55, 0.62, 0.42), Color(1.0, 0.74, 0.36)]
const ROCK_MODEL := "res://assets/models/kenney_castle/rocks-large.glb"

var world_seed := 0
var territory := "medium"
var version := 2
var world: Generator.World
var atlas: Atlas
## Rival islands; answers for ground beyond the generated square.
var archipelago: Node3D
var TREE_COUNT := 320
var terrain_material: ShaderMaterial
var water_material: ShaderMaterial

var _detail := "fine"
var _view_far := 640.0
var _shadows := true
var _chunks: Array[MeshInstance3D] = []
var _water_root: Node3D
var _plant_root: Node3D
var _collision_body: StaticBody3D
## {node: MultiMeshInstance3D, at: PackedVector3Array, tree: bool}
var _plants: Array[Dictionary] = []
## Vertices levelled for buildings: vertex -> true.
var _levelled: Dictionary = {}
var _dirty_chunks: Dictionary = {}
var _wet_tween: Tween
var _cleared: Array[Vector3] = [] # x, z, radius

func _ready() -> void:
	var gs: Node = get_node_or_null("/root/GraphicsSettings")
	if gs != null:
		_read_config(gs.call("get_config") as Dictionary)
	build_terrain()

func apply_graphics(cfg: Dictionary) -> void:
	var trees_before := TREE_COUNT
	var detail_before := _detail
	_read_config(cfg)
	if world == null:
		return
	if _detail != detail_before:
		_build_ground()
	if TREE_COUNT != trees_before:
		_build_plants()
	_apply_view()

func _read_config(cfg: Dictionary) -> void:
	TREE_COUNT = int(cfg.get("tree_count", TREE_COUNT))
	_detail = str(cfg.get("terrain_detail", _detail))
	_view_far = float(cfg.get("camera_far", _view_far))
	_shadows = str(cfg.get("shadows", "soft")) != "off"

## Generates the world for the current seed, territory and version.
func build_terrain() -> void:
	world = Generator.generate(world_seed, territory, version)
	_cleared.clear()
	_levelled.clear()
	if terrain_material == null:
		terrain_material = ShaderMaterial.new()
		terrain_material.shader = load("res://shaders/terrain.gdshader")
		# The environment rig tweens these, which needs them set.
		terrain_material.set_shader_parameter("snow_amount", 0.0)
		terrain_material.set_shader_parameter("season_tint", Color(1, 1, 1))
		terrain_material.set_shader_parameter("wetness", 0.0)
		terrain_material.set_shader_parameter("albedo_layers", load("res://assets/textures/terrain/albedo.jpg"))
		terrain_material.set_shader_parameter("normal_layers", load("res://assets/textures/terrain/normal_rough.jpg"))
		terrain_material.set_shader_parameter("macro_noise", _macro_noise())
		water_material = ShaderMaterial.new()
		water_material.shader = load("res://shaders/water.gdshader")
	terrain_material.set_shader_parameter("snow_line", world.field.snow_line)
	_build_ground()
	_build_water()
	_build_collision()
	_build_plants()
	_apply_view()
	world_built.emit()

## Large, soft variation that hides the repeat of the ground textures.
func _macro_noise() -> ImageTexture:
	var noise := FastNoiseLite.new()
	noise.seed = 5
	noise.frequency = 0.02
	noise.fractal_octaves = 4
	var image := noise.get_seamless_image(128, 128)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

## Rain soaks the ground quickly; it dries slowly.
func set_weather(state: String) -> void:
	var wet: float = {"rain": 1.0, "storm": 1.0, "snow": 0.25, "fog": 0.3}.get(state, 0.0)
	if _wet_tween != null:
		_wet_tween.kill()
	_wet_tween = create_tween()
	var now: float = terrain_material.get_shader_parameter("wetness")
	_wet_tween.tween_property(terrain_material, "shader_parameter/wetness", wet, 4.0 if wet > now else 14.0)

# ───────── Queries ─────────

## Names the land and lays out deposits, sites and rival islands.
func survey(rival_count: int) -> void:
	atlas = Atlas.new(world, world_seed if world_seed != 0 else 42077, rival_count)

## How well a spot suits a building: {mult, note}.
func site_bonus(building: String, wx: float, wz: float) -> Dictionary:
	return atlas.site_bonus(building, wx, wz) if atlas != null else Atlas.NEUTRAL

func half_extent() -> float:
	return world.field.half

func ground_height(wx: float, wz: float) -> float:
	if archipelago != null and maxf(absf(wx), absf(wz)) > world.field.half:
		return archipelago.call("ground_height", wx, wz)
	return world.field.height(wx, wz)

## Whether buildings have changed the land since it was generated.
func is_altered() -> bool:
	return not _levelled.is_empty() or not _cleared.is_empty()

func is_buildable(wx: float, wz: float) -> bool:
	return world.field.is_buildable(wx, wz)

# ───────── Ground and water ─────────

func _spans() -> Array[Array]:
	var out: Array[Array] = []
	var cells: int = world.field.size - 1
	for z in range(0, cells, CHUNK):
		for x in range(0, cells, CHUNK):
			out.append([Vector2i(x, z), Vector2i(mini(x + CHUNK, cells), mini(z + CHUNK, cells))])
	return out

func _centre(from: Vector2i, to: Vector2i) -> Vector3:
	var a: Vector2 = world.field.vertex_position(from.x, from.y)
	var b: Vector2 = world.field.vertex_position(to.x, to.y)
	return Vector3((a.x + b.x) * 0.5, 0.0, (a.y + b.y) * 0.5)

func _build_ground() -> void:
	for c in _chunks:
		c.free()
	_chunks.clear()
	var lod: Array = DETAIL[_detail]
	for span in _spans():
		var origin := _centre(span[0], span[1])
		for level in 2:
			var mi := MeshInstance3D.new()
			mi.set_meta("span", span)
			mi.set_meta("step", lod[level])
			mi.name = "Chunk%d_%d_%d" % [level, span[0].x, span[0].y]
			mi.mesh = Mesher.ground(world.field, span[0], span[1], lod[level], origin)
			mi.position = origin
			mi.material_override = terrain_material
			if level == 0:
				mi.visibility_range_end = lod[2]
			else:
				mi.visibility_range_begin = lod[2]
			add_child(mi)
			_chunks.append(mi)

const PAD := 5.7 # Flat radius under a building: reaches the 4 m grid's diagonal.
const PAD_EDGE := 12.0

## Cuts a level terrace for a building and returns how much the ground varied
## there before. The original generator's land is left alone.
func level_ground(wx: float, wz: float) -> float:
	var f: HeightField = world.field
	if world.version < 2:
		return 0.0
	var low := INF
	var high := -INF
	var level := f.height(wx, wz)
	var x0: int = maxi(0, int((wx - PAD_EDGE + f.half) / f.spacing))
	var x1: int = mini(f.size - 1, int((wx + PAD_EDGE + f.half) / f.spacing) + 1)
	var z0: int = maxi(0, int((wz - PAD_EDGE + f.half) / f.spacing))
	var z1: int = mini(f.size - 1, int((wz + PAD_EDGE + f.half) / f.spacing) + 1)
	for z in range(z0, z1 + 1):
		for x in range(x0, x1 + 1):
			var i := z * f.size + x
			var d := f.vertex_position(x, z).distance_to(Vector2(wx, wz))
			if d >= PAD_EDGE or f.water[i] > HeightField.NO_WATER:
				continue
			if d < PAD:
				low = minf(low, f.heights[i])
				high = maxf(high, f.heights[i])
			if _levelled.has(i): # A neighbour stands on it.
				continue
			f.heights[i] = lerpf(level, f.heights[i], smoothstep(PAD, PAD_EDGE, d))
			if d < PAD:
				_levelled[i] = true
			for cz: int in [(z - 1) / CHUNK, z / CHUNK]:
				for cx: int in [(x - 1) / CHUNK, x / CHUNK]:
					_dirty_chunks[Vector2i(cx, cz) * CHUNK] = true
	if not _dirty_chunks.is_empty():
		_rebuild_dirty.call_deferred()
	return maxf(0.0, high - low)

## Remeshes changed chunks once per frame, however many terraces were cut.
func _rebuild_dirty() -> void:
	if _dirty_chunks.is_empty():
		return
	for c in _chunks:
		var span: Array = c.get_meta("span")
		if _dirty_chunks.has(span[0]):
			c.mesh = Mesher.ground(world.field, span[0], span[1], c.get_meta("step"), c.position)
	_dirty_chunks.clear()
	((_collision_body.get_child(0) as CollisionShape3D).shape as HeightMapShape3D).map_data = world.field.heights

func _build_water() -> void:
	if _water_root != null:
		_water_root.free()
	_water_root = Node3D.new()
	_water_root.name = "Water"
	add_child(_water_root)
	for span in _spans():
		var origin := _centre(span[0], span[1])
		var mesh := Mesher.water(world.field, span[0], span[1], origin)
		if mesh != null:
			_add_water(mesh, origin)
	# The ocean beyond the generated square.
	var h: float = world.field.half
	for rect: Rect2 in [Rect2(-SEA_REACH, -SEA_REACH, SEA_REACH * 2.0, SEA_REACH - h),
			Rect2(-SEA_REACH, h, SEA_REACH * 2.0, SEA_REACH - h),
			Rect2(-SEA_REACH, -h, SEA_REACH - h, h * 2.0), Rect2(h, -h, SEA_REACH - h, h * 2.0)]:
		var quad := PlaneMesh.new()
		quad.size = rect.size
		var arrays := quad.get_mesh_arrays()
		var colours := PackedColorArray()
		colours.resize((arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size())
		colours.fill(Color(1, 1, 1, 1))
		arrays[Mesh.ARRAY_COLOR] = colours
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var centre := rect.get_center()
		_add_water(mesh, Vector3(centre.x, HeightField.SEA_Y, centre.y))

func _add_water(mesh: ArrayMesh, at: Vector3) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = at
	mi.material_override = water_material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_water_root.add_child(mi)

func _build_collision() -> void:
	if _collision_body != null:
		_collision_body.free()
	_collision_body = StaticBody3D.new()
	_collision_body.name = "TerrainCollision"
	add_child(_collision_body)
	var shape := HeightMapShape3D.new()
	shape.map_width = world.field.size
	shape.map_depth = world.field.size
	shape.map_data = world.field.heights
	var holder := CollisionShape3D.new()
	holder.shape = shape
	holder.scale = Vector3(world.field.spacing, 1.0, world.field.spacing)
	_collision_body.add_child(holder)

func _apply_view() -> void:
	var cast := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	terrain_material.set_shader_parameter("quality", SHADER_QUALITY[_detail])
	for c in _chunks:
		c.cast_shadow = cast
	for p in _plants:
		var node: MultiMeshInstance3D = p["node"]
		node.cast_shadow = cast
		node.visibility_range_end = _view_far * 0.6 + TREE_CHUNK * 0.5

# ───────── Vegetation ─────────

func _build_plants() -> void:
	if _plant_root != null:
		_plant_root.free()
	_plant_root = Node3D.new()
	_plant_root.name = "Plants"
	add_child(_plant_root)
	_plants.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = (world_seed if world_seed != 0 else 42077) + 99
	# Bigger islands grow more trees, within a budget.
	var area: float = clampf(pow(world.field.half / 318.0, 2.0) * 1.8, 1.8, 8.0)
	var models: Array[Dictionary] = []
	for path: String in TREE_MODELS:
		var info := _mesh_of(path)
		if not info.is_empty():
			models.append(info)
	if not models.is_empty():
		_scatter(rng, models, roundi(TREE_COUNT * area), true)
	var rock := _mesh_of(ROCK_MODEL)
	if not rock.is_empty():
		if rock["mat"] is BaseMaterial3D:
			rock["mat"] = (rock["mat"] as BaseMaterial3D).duplicate()
			rock["mat"].albedo_color = Color(0.74, 0.66, 0.54) # The kit's rocks are blue.
		_scatter(rng, [rock], roundi(70 * area), false)
	for c in _cleared:
		_hide_plants(c)
	_apply_view()

func _scatter(rng: RandomNumberGenerator, models: Array[Dictionary], count: int, trees: bool) -> void:
	var f: HeightField = world.field
	var reach: float = f.half * 0.94
	var buckets: Dictionary = {} # Vector3i(chunk x, chunk z, model) -> Array[Transform3D]
	var placed := 0
	var attempts := 0
	while placed < count and attempts < count * 30:
		attempts += 1
		var x := rng.randf_range(-reach, reach)
		var z := rng.randf_range(-reach, reach)
		if Vector2(x, z).length() < CAPITAL_CLEAR or f.is_water(x, z):
			continue
		var surface: String = HeightField.SURFACES[f.surface(x, z)]
		var slope := f.slope(x, z)
		if trees:
			if rng.randf() > TREE_CHANCE.get(surface, 0.0) or slope > 0.6:
				continue
		elif not (surface == "rock" or surface == "steppe" or (surface == "sand" and slope > 0.3)):
			continue
		var s := rng.randf_range(2.2, 4.0) if trees else rng.randf_range(2.0, 5.5)
		var sy := rng.randf_range(2.4, 4.6) if trees else s * rng.randf_range(0.7, 1.3)
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(s, sy, s))
		var at := Vector3(x, f.height(x, z) - (0.1 if trees else 0.3), z)
		var key := Vector3i(floori(x / TREE_CHUNK), floori(z / TREE_CHUNK), rng.randi_range(0, models.size() - 1))
		if not buckets.has(key):
			buckets[key] = []
		(buckets[key] as Array).append(Transform3D(basis, at))
		placed += 1
	for key: Vector3i in buckets:
		var list: Array = buckets[key]
		var origin := Vector3((key.x + 0.5) * TREE_CHUNK, 0.0, (key.y + 0.5) * TREE_CHUNK)
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.use_colors = trees
		multi.mesh = models[key.z]["mesh"]
		multi.instance_count = list.size()
		var at := PackedVector3Array()
		for i in list.size():
			var t: Transform3D = list[i]
			at.append(t.origin)
			t.origin -= origin
			multi.set_instance_transform(i, t)
			if trees:
				multi.set_instance_color(i, TREE_TINT[0].lerp(TREE_TINT[1], rng.randf()) * rng.randf_range(0.85, 1.1))
		var node := MultiMeshInstance3D.new()
		node.multimesh = multi
		node.position = origin
		if models[key.z]["mat"] != null:
			node.material_override = _tinted(models[key.z]["mat"]) if trees else models[key.z]["mat"]
		_plant_root.add_child(node)
		_plants.append({"node": node, "at": at, "tree": trees, "gone": {}})

## The kit's turquoise foliage, multiplied by each tree's own colour.
func _tinted(mat: Material) -> Material:
	if not mat is BaseMaterial3D:
		return mat
	var copy: BaseMaterial3D = mat.duplicate()
	copy.vertex_color_use_as_albedo = true
	return copy

func _mesh_of(path: String) -> Dictionary:
	if not ResourceLoader.exists(path):
		return {}
	var instance := (load(path) as PackedScene).instantiate()
	var found := _first_mesh(instance)
	instance.free()
	return found

func _first_mesh(node: Node) -> Dictionary:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		return {"mesh": (node as MeshInstance3D).mesh, "mat": (node as MeshInstance3D).get_active_material(0)}
	for child in node.get_children():
		var found := _first_mesh(child)
		if not found.is_empty():
			return found
	return {}

## Removes trees and rocks within `radius` of `at`, to make room for building.
func clear_vegetation(at: Vector3, radius: float) -> void:
	var area := Vector3(at.x, at.z, radius)
	_cleared.append(area)
	_hide_plants(area)

func _hide_plants(area: Vector3) -> void:
	var centre := Vector2(area.x, area.y)
	for p in _plants:
		var positions: PackedVector3Array = p["at"]
		for i in positions.size():
			if Vector2(positions[i].x, positions[i].z).distance_to(centre) < area.z:
				p["gone"][i] = true
				(p["node"] as MultiMeshInstance3D).multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))

## Standing trees, for queries and tests.
func tree_positions() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for p in _plants:
		if p["tree"]:
			var positions: PackedVector3Array = p["at"]
			for i in positions.size():
				if not (p["gone"] as Dictionary).has(i):
					out.append(positions[i])
	return out
