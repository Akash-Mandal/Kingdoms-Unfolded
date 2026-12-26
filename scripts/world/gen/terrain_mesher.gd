extends RefCounted
## Builds chunk meshes from a HeightField: ground (any level of detail, with
## skirts hiding the seams) and water.

const HeightField := preload("res://scripts/world/gen/height_field.gd")
const SKIRT := 7.0
## Untextured ground colour (the Coarse setting) per HeightField.SURFACES entry ("water" is the bed below it).
const TINT := [
	Color(0.36, 0.33, 0.24), Color(0.55, 0.47, 0.32), Color(0.79, 0.71, 0.49), Color(0.38, 0.55, 0.24),
	Color(0.19, 0.36, 0.16), Color(0.33, 0.45, 0.19), Color(0.62, 0.58, 0.34), Color(0.45, 0.42, 0.38),
	Color(0.92, 0.94, 0.97),
]

## Ground between vertices `from` and `to` (inclusive), sampled every `step`,
## with positions relative to `origin`.
static func ground(field: HeightField, from: Vector2i, to: Vector2i, step: int, origin: Vector3) -> ArrayMesh:
	var xs := _axis(from.x, to.x, step)
	var zs := _axis(from.y, to.y, step)
	var w := xs.size()
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colours := PackedColorArray()
	var indices := PackedInt32Array()
	for z: int in zs:
		for x: int in xs:
			var at := field.vertex_position(x, z)
			var y: float = field.heights[z * field.size + x]
			verts.append(Vector3(at.x, y, at.y) - origin)
			normals.append(normal_at(field, x, z))
			colours.append(_colour(field, x, z, at))
	for z in zs.size() - 1:
		for x in w - 1:
			var i := z * w + x
			indices.append_array(PackedInt32Array([i, i + 1, i + w, i + w, i + 1, i + w + 1]))
	# Skirts: a strip hanging from each edge.
	var edges: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]
	for x in w:
		edges[0].append(x)
		edges[1].append((zs.size() - 1) * w + x)
	for z in zs.size():
		edges[2].append(z * w)
		edges[3].append(z * w + w - 1)
	for edge in edges:
		var base := verts.size()
		for i in edge:
			verts.append(verts[i] - Vector3(0.0, SKIRT, 0.0))
			normals.append(normals[i])
			colours.append(colours[i])
		for k in edge.size() - 1:
			var a := edge[k]
			var b := edge[k + 1]
			var c := base + k
			var d := base + k + 1
			# Both windings: a skirt is seen from whichever side the gap is on.
			indices.append_array(PackedInt32Array([a, b, c, c, b, d, a, c, b, c, d, b]))
	return _commit(verts, normals, colours, indices)

static func normal_at(field: HeightField, x: int, z: int) -> Vector3:
	var n := field.size
	var h := field.heights
	var dx: float = h[z * n + mini(x + 1, n - 1)] - h[z * n + maxi(x - 1, 0)]
	var dz: float = h[mini(z + 1, n - 1) * n + x] - h[maxi(z - 1, 0) * n + x]
	return Vector3(-dx, 2.0 * field.spacing, -dz).normalized()

static func _colour(field: HeightField, x: int, z: int, at: Vector2) -> Color:
	var colour: Color = TINT[field.surface(at.x, at.y)]
	# A little patchiness so large fields do not read as flat paint.
	var grain: float = sin(at.x * 0.137 + sin(at.y * 0.051) * 3.0) * sin(at.y * 0.119 + sin(at.x * 0.043) * 2.0)
	colour *= 1.0 + grain * 0.07
	colour.a = clampf(field.moisture[z * field.size + x], -1.0, 1.0) * 0.5 + 0.5
	return colour

static func _axis(from: int, to: int, step: int) -> PackedInt32Array:
	var out := PackedInt32Array(range(from, to, step))
	out.append(to)
	return out

## Water quads for the cells between `from` and `to`. Vertex alpha carries the
## depth (0 at the shore, 1 at 7 m). Returns null for a dry chunk.
static func water(field: HeightField, from: Vector2i, to: Vector2i, origin: Vector3) -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colours := PackedColorArray()
	var indices := PackedInt32Array()
	var index_of: Dictionary = {}
	var n := field.size
	var deep := true
	for z in range(from.y, to.y + 1):
		for x in range(from.x, to.x + 1):
			var i := z * n + x
			if field.water[i] <= HeightField.NO_WATER or field.water[i] - field.heights[i] < 7.0:
				deep = false
				break
		if not deep:
			break
	var step_x: int = to.x - from.x if deep else 1
	var step_z: int = to.y - from.y if deep else 1
	for z in range(from.y, to.y, step_z):
		for x in range(from.x, to.x, step_x):
			var corners: Array[int] = [z * n + x, z * n + x + step_x, (z + step_z) * n + x, (z + step_z) * n + x + step_x]
			var level := HeightField.NO_WATER
			for c in corners:
				if field.water[c] > field.heights[c]:
					level = maxf(level, field.water[c])
			if level <= HeightField.NO_WATER:
				continue
			var quad := PackedInt32Array()
			for c in corners:
				var own: float = field.water[c] if field.water[c] > HeightField.NO_WATER else level
				var key := Vector2i(c, roundi(own * 100.0))
				if not index_of.has(key):
					index_of[key] = verts.size()
					var at := field.vertex_position(c % n, c / n)
					verts.append(Vector3(at.x, own, at.y) - origin)
					normals.append(Vector3.UP)
					colours.append(Color(1, 1, 1, clampf((own - field.heights[c]) / 7.0, 0.0, 1.0)))
				quad.append(index_of[key])
			indices.append_array(PackedInt32Array([quad[0], quad[1], quad[2], quad[2], quad[1], quad[3]]))
	if indices.is_empty():
		return null
	return _commit(verts, normals, colours, indices)

static func _commit(verts: PackedVector3Array, normals: PackedVector3Array, colours: PackedColorArray, indices: PackedInt32Array) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colours
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
