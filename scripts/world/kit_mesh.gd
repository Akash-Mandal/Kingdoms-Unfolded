extends RefCounted
## Merges many kit parts into one mesh, so a whole castle costs a draw call or
## two instead of one per part.

static var _parts: Dictionary = {} # path -> Array of {mesh, surface, material, xform}

## parts: Array of [path, Transform3D], or [path, Transform3D, Color] to repaint. Extra boxes: [Color, Transform3D] with a
## unit cube scaled by the transform.
static func merge(parts: Array) -> ArrayMesh:
	var tools: Dictionary = {} # material key -> SurfaceTool
	var materials: Dictionary = {}
	for part: Array in parts:
		var at: Transform3D = part[1]
		var paint: Variant = part[0] if part[0] is Color else (part[2] if part.size() > 2 else null)
		if paint != null:
			var key: String = (paint as Color).to_html()
			if not tools.has(key):
				var mat := StandardMaterial3D.new()
				mat.albedo_color = paint
				mat.roughness = 0.9
				mat.cull_mode = BaseMaterial3D.CULL_DISABLED
				tools[key] = _tool()
				materials[key] = mat
			if part[0] is Color:
				(tools[key] as SurfaceTool).append_from(BoxMesh.new(), 0, at)
			else:
				for piece: Dictionary in _pieces(part[0]):
					(tools[key] as SurfaceTool).append_from(piece["mesh"], piece["surface"], at * (piece["xform"] as Transform3D))
			continue
		for piece: Dictionary in _pieces(part[0]):
			var key: String = piece["key"]
			if not tools.has(key):
				tools[key] = _tool()
				materials[key] = piece["material"]
			(tools[key] as SurfaceTool).append_from(piece["mesh"], piece["surface"], at * (piece["xform"] as Transform3D))
	var out := ArrayMesh.new()
	for key: String in tools:
		(tools[key] as SurfaceTool).commit(out)
		out.surface_set_material(out.get_surface_count() - 1, materials[key])
	return out

static func _tool() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st

static func _pieces(path: String) -> Array:
	if not _parts.has(path):
		var found: Array = []
		if ResourceLoader.exists(path):
			var root: Node = (load(path) as PackedScene).instantiate()
			_collect(root, Transform3D.IDENTITY, found)
			root.free()
		_parts[path] = found
	return _parts[path]

static func _collect(node: Node, xform: Transform3D, found: Array) -> void:
	if node is Node3D:
		xform = xform * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var mesh: Mesh = (node as MeshInstance3D).mesh
		for i in mesh.get_surface_count():
			var mat: Material = mesh.surface_get_material(i)
			# Every part of a kit shares one colour atlas.
			var key := "plain"
			if mat is BaseMaterial3D and (mat as BaseMaterial3D).albedo_texture != null:
				key = (mat as BaseMaterial3D).albedo_texture.resource_path
			found.append({"mesh": mesh, "surface": i, "material": mat, "xform": xform, "key": key})
	for child in node.get_children():
		_collect(child, xform, found)

## Shorthand for a part's placement.
static func at(pos: Vector3, scale: Vector3 = Vector3.ONE, yaw: float = 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw).scaled_local(scale), pos)
