extends Node3D

const GRID := 160
const SPACING := 4.0
const AMPLITUDE := 18.0
const SEA_LEVEL := 0.05
var TREE_COUNT := 320
var _tree_container: Node3D
const CHUNK_DIV := 2
const CHUNK_GRID := 80
const COLLISION_GRID := 40
const COLLISION_USE_HEIGHTMAP := true
const TREE_CULL_DIST := 260.0
const TERRAIN_CULL_DIST := 560.0
const FAR_LOD_DISTANCE := 320.0
const PLATEAU_RADIUS := 42.0
const PLATEAU_HEIGHT := 0.20

var world_seed := 0
var height_noise := FastNoiseLite.new()
var moisture_noise := FastNoiseLite.new()
var detail_noise := FastNoiseLite.new()
var terrain_material: ShaderMaterial
var _chunks: Array[MeshInstance3D] = []
var _collision_body: StaticBody3D
var _water_node: MeshInstance3D
var _mm_trees: Array[MultiMeshInstance3D] = []
var _mm_rocks: MultiMeshInstance3D
var _mm_trunk: MultiMeshInstance3D
var _mm_crown: MultiMeshInstance3D
var chunk_aabb: AABB
var _terrain_ready := false
var _rng := RandomNumberGenerator.new()

func apply_graphics(cfg: Dictionary) -> void:
	var nt: int = int(cfg.get("tree_count", TREE_COUNT))
	var shadows_off: bool = str(cfg.get("shadows", "soft")) == "off"
	if nt != TREE_COUNT:
		TREE_COUNT = nt
		if _terrain_ready:
			_rebuild_trees()
	var cast_mode := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if shadows_off else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for ch in _chunks:
		if is_instance_valid(ch):
			ch.cast_shadow = cast_mode
	for mm in _mm_trees:
		if is_instance_valid(mm):
			mm.cast_shadow = cast_mode
	if _mm_rocks != null and is_instance_valid(_mm_rocks):
		_mm_rocks.cast_shadow = cast_mode

func _rebuild_trees() -> void:
	build_trees()

func _ready() -> void:
	_setup_noise()
	build_terrain()
	_terrain_ready = true

func _setup_noise() -> void:
	_rng.seed = world_seed if world_seed != 0 else 42077
	height_noise.seed = world_seed if world_seed != 0 else 42077
	height_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	height_noise.fractal_octaves = 5
	height_noise.fractal_gain = 0.48
	height_noise.frequency = 0.011
	height_noise.domain_warp_enabled = true
	height_noise.domain_warp_amplitude = 22.0
	moisture_noise.seed = height_noise.seed + 1013
	moisture_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	moisture_noise.frequency = 0.009
	detail_noise.seed = height_noise.seed + 3037
	detail_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	detail_noise.frequency = 0.045

func height_at(gx: float, gz: float) -> float:
	var h: float = height_noise.get_noise_2d(gx, gz) + detail_noise.get_noise_2d(gx, gz) * 0.05
	var half := (GRID - 1) * SPACING * 0.5
	var wx := -half + gx * SPACING
	var wz := -half + gz * SPACING
	var dist := Vector2(wx, wz).length()
	# Scenic flattened plateau around the capital so the keep & starter village sit nicely above water.
	if dist < PLATEAU_RADIUS * 2.1:
		var t := clampf((dist - PLATEAU_RADIUS * 0.65) / (PLATEAU_RADIUS * 1.45), 0.0, 1.0)
		t = t * t * (3.0 - 2.0 * t)
		h = lerpf(PLATEAU_HEIGHT, h, t)
	# Gentle coastal rim so outer edges form an island-continent feel.
	var edge := maxf(absf(wx), absf(wz)) / half
	if edge > 0.72:
		var et := clampf((edge - 0.72) / 0.28, 0.0, 1.0)
		h -= et * et * 0.55
	return clampf(h, -0.75, 0.95)

func moisture_at(gx: float, gz: float) -> float:
	return moisture_noise.get_noise_2d(gx, gz)

func ground_height(wx: float, wz: float) -> float:
	if not _terrain_ready:
		_setup_noise()
	var half := (GRID - 1) * SPACING * 0.5
	var nx := clampf((wx + half) / SPACING, 0.0, float(GRID - 1))
	var nz := clampf((wz + half) / SPACING, 0.0, float(GRID - 1))
	return height_at(nx, nz) * AMPLITUDE

func biome_color(h: float, m: float) -> Color:
	if h < -SEA_LEVEL - 0.05:
		return Color(0.11, 0.29, 0.48)
	if h < SEA_LEVEL - 0.01:
		return Color(0.18, 0.44, 0.62)
	if h < SEA_LEVEL + 0.045:
		return Color(0.79, 0.72, 0.51)
	var meadow := Color(0.39, 0.58, 0.26)
	var forest := Color(0.19, 0.39, 0.18)
	var steppe := Color(0.60, 0.59, 0.36)
	var c := meadow.lerp(forest, clampf(m * 1.35 + 0.1, 0.0, 1.0))
	c = c.lerp(steppe, clampf(-m * 1.1, 0.0, 0.85))
	if h > 0.32:
		var ht := clampf((h - 0.32) / 0.18, 0.0, 1.0)
		c = c.lerp(Color(0.47, 0.44, 0.40), ht * 0.8)
	if h > 0.52:
		var st := clampf((h - 0.52) / 0.16, 0.0, 1.0)
		c = c.lerp(Color(0.93, 0.94, 0.97), st * 0.95)
	return c

func build_terrain() -> void:
	_setup_noise()
	var gs: Node = get_node_or_null("/root/GraphicsSettings")
	if gs != null:
		if gs.has_method("get_config"):
			TREE_COUNT = int((gs.call("get_config") as Dictionary).get("tree_count", TREE_COUNT))
		if gs.has_signal("graphics_changed") and not gs.is_connected("graphics_changed", apply_graphics):
			gs.connect("graphics_changed", apply_graphics)
	for c in _chunks:
		if is_instance_valid(c):
			c.queue_free()
	_chunks.clear()
	if _collision_body != null and is_instance_valid(_collision_body):
		_collision_body.queue_free()
		_collision_body = null
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/terrain.gdshader")
	sm.set_shader_parameter("snow_amount", 0.0)
	sm.set_shader_parameter("season_tint", Color(1, 1, 1))
	sm.set_shader_parameter("snow_max_height", AMPLITUDE * 0.85)
	terrain_material = sm
	_build_chunks()
	_build_collision_simplified()
	build_water()
	build_trees()
	build_rocks()
	if gs != null and gs.has_method("get_config"):
		var cfg: Dictionary = gs.call("get_config") as Dictionary
		if not cfg.is_empty():
			apply_graphics(cfg)

func _build_chunks() -> void:
	for cz in CHUNK_DIV:
		for cx in CHUNK_DIV:
			var sx := cx * (CHUNK_GRID - 1)
			var sz := cz * (CHUNK_GRID - 1)
			var gw := GRID - sx if cx == CHUNK_DIV - 1 else CHUNK_GRID
			var gh := GRID - sz if cz == CHUNK_DIV - 1 else CHUNK_GRID
			var mesh := _build_mesh_chunk(sx, sz, gw, gh)
			var mi := MeshInstance3D.new()
			mi.name = "TerrainChunk_%d_%d" % [cx, cz]
			mi.mesh = mesh
			mi.material_override = terrain_material
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			mi.visibility_range_end = TERRAIN_CULL_DIST
			mi.visibility_range_begin = 0.0
			add_child(mi)
			_chunks.append(mi)
	if not _chunks.is_empty():
		var ab := _chunks[0].get_aabb()
		for i in range(1, _chunks.size()):
			ab = ab.merge(_chunks[i].get_aabb())
		chunk_aabb = ab

func _build_mesh_chunk(sx: int, sz: int, gw: int, gh: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := (GRID - 1) * SPACING * 0.5
	for z in gh:
		for x in gw:
			var gx := sx + x
			var gz := sz + z
			var wx := -half + gx * SPACING
			var wz := -half + gz * SPACING
			var h := height_at(gx, gz)
			var m := moisture_at(gx, gz)
			st.set_color(biome_color(h, m))
			st.add_vertex(Vector3(wx, h * AMPLITUDE, wz))
	for z in (gh - 1):
		for x in (gw - 1):
			var i := z * gw + x
			st.add_index(i)
			st.add_index(i + 1)
			st.add_index(i + gw)
			st.add_index(i + gw)
			st.add_index(i + 1)
			st.add_index(i + gw + 1)
	st.generate_normals()
	return st.commit()

func build_mesh() -> ArrayMesh:
	return _build_mesh_chunk(0, 0, GRID, GRID)

func _build_collision_simplified() -> void:
	var body := StaticBody3D.new()
	body.name = "TerrainCollision"
	add_child(body)
	_collision_body = body
	if COLLISION_USE_HEIGHTMAP and ClassDB.class_exists("HeightMapShape3D"):
		var hmap := HeightMapShape3D.new()
		var w := COLLISION_GRID
		var h := COLLISION_GRID
		var step_x := float(GRID - 1) / float(w - 1)
		var step_z := float(GRID - 1) / float(h - 1)
		var heights := PackedFloat32Array()
		heights.resize(w * h)
		for z in h:
			for x in w:
				var gx := clampi(int(roundf(x * step_x)), 0, GRID - 1)
				var gz := clampi(int(roundf(z * step_z)), 0, GRID - 1)
				heights[z * w + x] = height_at(gx, gz) * AMPLITUDE
		hmap.map_width = w
		hmap.map_depth = h
		hmap.map_data = heights
		var shape_holder := CollisionShape3D.new()
		shape_holder.shape = hmap
		var world_size := (GRID - 1) * SPACING
		shape_holder.position = Vector3.ZERO
		body.add_child(shape_holder)
		shape_holder.scale = Vector3(world_size / float(w - 1), 1.0, world_size / float(h - 1))
		return
	var s_mesh := _build_mesh_chunk_decimated(COLLISION_GRID)
	var shape: Shape3D = s_mesh.create_trimesh_shape()
	if shape == null:
		shape = s_mesh.create_convex_shape(true, false)
	if shape != null:
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)

func _build_mesh_chunk_decimated(target_grid: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := (GRID - 1) * SPACING * 0.5
	var step_f := float(GRID - 1) / float(target_grid - 1)
	for z in target_grid:
		for x in target_grid:
			var gx := int(roundf(x * step_f))
			var gz := int(roundf(z * step_f))
			var wx := -half + gx * SPACING
			var wz := -half + gz * SPACING
			var h := height_at(gx, gz)
			st.add_vertex(Vector3(wx, h * AMPLITUDE, wz))
	for z in (target_grid - 1):
		for x in (target_grid - 1):
			var i := z * target_grid + x
			st.add_index(i)
			st.add_index(i + 1)
			st.add_index(i + target_grid)
			st.add_index(i + target_grid)
			st.add_index(i + 1)
			st.add_index(i + target_grid + 1)
	return st.commit()

func build_water() -> void:
	if _water_node != null and is_instance_valid(_water_node):
		_water_node.queue_free()
	var water := MeshInstance3D.new()
	water.name = "Water"
	var plan := PlaneMesh.new()
	plan.size = Vector2((GRID + 40) * SPACING, (GRID + 40) * SPACING)
	water.mesh = plan
	water.position = Vector3(0, SEA_LEVEL * AMPLITUDE - 0.15, 0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.14, 0.39, 0.58, 0.80)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.12
	mat.metallic = 0.18
	water.material_override = mat
	water.visibility_range_end = TERRAIN_CULL_DIST + 120.0
	add_child(water)
	_water_node = water

func _extract_mesh_and_mat(glb_path: String) -> Dictionary:
	if not ResourceLoader.exists(glb_path):
		return {}
	var ps := load(glb_path) as PackedScene
	if ps == null:
		return {}
	var inst := ps.instantiate()
	var result := _find_first_mesh(inst)
	inst.free()
	return result

func _find_first_mesh(node: Node) -> Dictionary:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var mi := node as MeshInstance3D
		return {"mesh": mi.mesh, "mat": mi.get_active_material(0)}
	for c in node.get_children():
		var r := _find_first_mesh(c)
		if not r.is_empty():
			return r
	return {}

func build_trees_deferred() -> void:
	call_deferred("build_trees")

func build_trees() -> void:
	for mm in _mm_trees:
		if is_instance_valid(mm):
			mm.queue_free()
	_mm_trees.clear()
	_mm_trunk = null
	_mm_crown = null
	var half := (GRID - 1) * SPACING * 0.48
	var tree_paths: Array[String] = [
		"res://assets/models/kenney_fantasy_town/tree.glb",
		"res://assets/models/kenney_fantasy_town/tree-high.glb",
		"res://assets/models/kenney_castle/tree-large.glb",
	]
	var loaded_meshes: Array[Dictionary] = []
	for p in tree_paths:
		var info := _extract_mesh_and_mat(p)
		if not info.is_empty():
			loaded_meshes.append(info)
	if not loaded_meshes.is_empty():
		var buckets: Array = []
		for _i in loaded_meshes.size():
			buckets.append([] as Array[Transform3D])
		var placed := 0
		var attempts := 0
		while placed < TREE_COUNT and attempts < TREE_COUNT * 10:
			attempts += 1
			var wx := _rng.randf_range(-half, half)
			var wz := _rng.randf_range(-half, half)
			# Keep starter capital plateau clear for keep & player buildings.
			if Vector2(wx, wz).length() < 34.0:
				continue
			var h := height_at((wx + half) / SPACING, (wz + half) / SPACING)
			var m := moisture_at((wx + half) / SPACING, (wz + half) / SPACING)
			if h < SEA_LEVEL + 0.055 or h > 0.46 or m < -0.18:
				continue
			var y := h * AMPLITUDE - 0.1
			var s := _rng.randf_range(2.2, 4.0)
			var sy := _rng.randf_range(2.4, 4.6)
			var basis := Basis.IDENTITY.rotated(Vector3.UP, _rng.randf_range(0.0, TAU)).scaled(Vector3(s, sy, s))
			var bidx := _rng.randi_range(0, loaded_meshes.size() - 1)
			(buckets[bidx] as Array).append(Transform3D(basis, Vector3(wx, y, wz)))
			placed += 1
		for i in loaded_meshes.size():
			var xforms: Array = buckets[i]
			if xforms.is_empty():
				continue
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "MM_Trees_GLB_%d" % i
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			mmi.visibility_range_end = TREE_CULL_DIST
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = loaded_meshes[i]["mesh"]
			if loaded_meshes[i]["mat"] != null:
				mmi.material_override = loaded_meshes[i]["mat"]
			mm.instance_count = xforms.size()
			for j in xforms.size():
				mm.set_instance_transform(j, xforms[j] as Transform3D)
			mmi.multimesh = mm
			add_child(mmi)
			_mm_trees.append(mmi)
		return
	# Fallback procedural pine trees if GLB packs are absent.
	var positions: Array[Transform3D] = []
	var scales: Array[Vector3] = []
	var placed2 := 0
	var attempts2 := 0
	while placed2 < TREE_COUNT and attempts2 < TREE_COUNT * 8:
		attempts2 += 1
		var wx2 := _rng.randf_range(-half, half)
		var wz2 := _rng.randf_range(-half, half)
		if Vector2(wx2, wz2).length() < 34.0:
			continue
		var h2 := height_at((wx2 + half) / SPACING, (wz2 + half) / SPACING)
		var m2 := moisture_at((wx2 + half) / SPACING, (wz2 + half) / SPACING)
		if h2 < SEA_LEVEL + 0.055 or h2 > 0.46 or m2 < -0.18:
			continue
		var y2 := h2 * AMPLITUDE
		var s2 := _rng.randf_range(0.9, 1.8)
		var sy2 := _rng.randf_range(1.1, 1.9)
		var t2 := Transform3D(Basis.IDENTITY.scaled(Vector3(s2, sy2, s2)).rotated(Vector3.UP, _rng.randf_range(0, TAU)), Vector3(wx2, y2, wz2))
		positions.append(t2)
		scales.append(Vector3(s2, sy2, s2))
		placed2 += 1
	_mm_trunk = _create_tree_multimesh("MM_Trees_Trunk", _make_trunk_mesh(), positions, scales, 2.0)
	_mm_crown = _create_tree_multimesh("MM_Trees_Crown", _make_crown_mesh(), positions, scales, 2.6)
	add_child(_mm_trunk)
	add_child(_mm_crown)
	_mm_trees.append(_mm_trunk)
	_mm_trees.append(_mm_crown)

func build_rocks() -> void:
	if _mm_rocks != null and is_instance_valid(_mm_rocks):
		_mm_rocks.queue_free()
		_mm_rocks = null
	var info := _extract_mesh_and_mat("res://assets/models/kenney_castle/rocks-large.glb")
	if info.is_empty():
		return
	var half := (GRID - 1) * SPACING * 0.46
	var xforms: Array[Transform3D] = []
	var attempts := 0
	while xforms.size() < 65 and attempts < 650:
		attempts += 1
		var wx := _rng.randf_range(-half, half)
		var wz := _rng.randf_range(-half, half)
		if Vector2(wx, wz).length() < 36.0:
			continue
		var h := height_at((wx + half) / SPACING, (wz + half) / SPACING)
		if h < SEA_LEVEL + 0.03 or h > 0.58:
			continue
		var s := _rng.randf_range(2.0, 5.5)
		var b := Basis.IDENTITY.rotated(Vector3.UP, _rng.randf_range(0, TAU)).scaled(Vector3(s, s * _rng.randf_range(0.7, 1.3), s))
		xforms.append(Transform3D(b, Vector3(wx, h * AMPLITUDE - 0.3, wz)))
	if xforms.is_empty():
		return
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "MM_Rocks"
	mmi.visibility_range_end = TREE_CULL_DIST + 60.0
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = info["mesh"]
	if info["mat"] != null:
		mmi.material_override = info["mat"]
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	mmi.multimesh = mm
	add_child(mmi)
	_mm_rocks = mmi

func _create_tree_multimesh(p_name: String, mesh: Mesh, xforms: Array[Transform3D], scales: Array[Vector3], y_off: float) -> MultiMeshInstance3D:
	var mmi := MultiMeshInstance3D.new()
	mmi.name = p_name
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	mmi.visibility_range_end = TREE_CULL_DIST
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		var t: Transform3D = xforms[i]
		var adj := Transform3D(t.basis, t.origin + Vector3(0, y_off * scales[i].y * 0.5, 0))
		if p_name.contains("Crown"):
			adj.origin = t.origin + Vector3(0, 2.2 * scales[i].y, 0)
		mm.set_instance_transform(i, adj)
	mmi.multimesh = mm
	return mmi

func _make_trunk_mesh() -> Mesh:
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.16
	trunk.bottom_radius = 0.28
	trunk.height = 2.0
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.36, 0.24, 0.14)
	mat.roughness = 0.92
	trunk.material = mat
	return trunk

func _make_crown_mesh() -> Mesh:
	var crown := CylinderMesh.new()
	crown.top_radius = 0.0
	crown.bottom_radius = 1.35
	crown.height = 3.2
	crown.radial_segments = 7
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.16, 0.36, 0.17)
	mat.roughness = 0.92
	crown.material = mat
	return crown
