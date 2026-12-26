extends Node3D
## Roads. People wear dirt paths from every building to the keep on their own;
## the player can draw better ones, which bridge streams, and curtain walls.
## The surface is a mask the terrain shader reads: red is dirt, green cobble.

signal changed

const KitMesh := preload("res://scripts/world/kit_mesh.gd")
const HeightField := preload("res://scripts/world/gen/height_field.gd")
const CS := "res://assets/models/kenney_castle/"
const MASK := 1024
const CELL := 8.0
const DEEP := 4.0 # metres of water nobody crosses
const MAX_SPAN := 46.0
const NEAR_ROAD := 9.0
## Cost is per metre. bonus is what buildings beside it gain.
const KINDS := {
	"dirt": {"name": "Dirt track", "icon": "🟫", "width": 1.7, "wear": Color(0.95, 0, 0), "cost": {"wood": 0.05}, "bonus": 1.0},
	"gravel": {"name": "Gravel road", "icon": "🛤", "width": 2.3, "wear": Color(1.0, 0.42, 0), "cost": {"stone": 0.12}, "bonus": 1.05},
	"cobble": {"name": "Cobbled road", "icon": "🧱", "width": 2.8, "wear": Color(0.6, 1.0, 0), "cost": {"stone": 0.3, "gold": 0.05}, "bonus": 1.1},
	"wall": {"name": "Curtain wall", "icon": "🏰", "width": 0.0, "wear": Color(0, 0, 0), "cost": {"stone": 0.7}, "bonus": 1.0},
}
const BRIDGE_COST := {"wood": 0.5}
## The founding village (building_manager's landmark cluster).
const VILLAGE := [Vector2(-17, 12), Vector2(17, 12), Vector2(-19, -9), Vector2(18, -10), Vector2(21, 2), Vector2(22, 18)]
const GATE := Vector2(0, 18)

## {from: Vector2, to: Vector2, y: float}
var bridges: Array[Dictionary] = []

var _terrain: Node3D
var _half := 512.0
var _mask := PackedByteArray()
var _texture: ImageTexture
var _grid: AStarGrid2D
var _structures: Node3D
var _paths_node: Node3D
var _stroke := PackedVector2Array()
var _preview: MeshInstance3D
var _undo: Array[Dictionary] = [] # cost per drawn road, for refunds
var _flush_queued := false

func setup(terrain: Node3D) -> void:
	_terrain = terrain
	_paths_node = Node3D.new()
	_paths_node.name = "PathBridges"
	add_child(_paths_node)
	_structures = Node3D.new()
	_structures.name = "Structures"
	add_child(_structures)
	_preview = MeshInstance3D.new()
	_preview.name = "Preview"
	_preview.mesh = ImmediateMesh.new()
	_preview.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_preview)

# ───────── Building the network ─────────

## Starts over for the terrain's current world: village paths, then a path per
## recorded building, then the roads the player drew.
func rebuild() -> void:
	_undo.clear()
	_half = _terrain.call("half_extent")
	_build_grid()
	_redraw()

func _redraw() -> void:
	_mask.resize(MASK * MASK * 2)
	_mask.fill(0)
	bridges.clear()
	for holder: Node in [_paths_node, _structures]:
		for child in holder.get_children():
			child.free()
	_grid.fill_weight_scale_region(_grid.region, 1.0)
	_weigh_grid()
	for spot: Vector2 in VILLAGE:
		_wear_home(spot)
	for entry: Dictionary in Game.placed_buildings:
		_wear_home(Vector2(float(entry["x"]), float(entry["z"])))
	for road: Dictionary in Game.roads:
		_lay(str(road["kind"]), _unpack(road["points"]))
	_queue_flush()

func _build_grid() -> void:
	_grid = AStarGrid2D.new()
	var n := int(_half * 2.0 / CELL)
	_grid.region = Rect2i(0, 0, n, n)
	_grid.cell_size = Vector2(CELL, CELL)
	_grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_grid.update()

func _weigh_grid() -> void:
	var f: HeightField = (_terrain.get("world") as RefCounted).get("field")
	var n := _grid.region.size.x
	for z in n:
		for x in n:
			var id := Vector2i(x, z)
			var at := _cell_centre(id)
			var depth := f.depth(at.x, at.y)
			_grid.set_point_solid(id, depth > DEEP or at.length() < 15.0)
			# Uphill is slow, wading is worse, so routes seek passes and narrows.
			_grid.set_point_weight_scale(id, 3.0 + f.slope(at.x, at.y) * 14.0 + (22.0 if depth > 0.02 else 0.0))

func _cell_centre(id: Vector2i) -> Vector2:
	return (Vector2(id) + Vector2(0.5, 0.5)) * CELL - Vector2(_half, _half)

func _cell_at(at: Vector2) -> Vector2i:
	var last := _grid.region.size - Vector2i.ONE
	return Vector2i(((at + Vector2(_half, _half)) / CELL).floor()).clamp(Vector2i.ZERO, last)

## The way people walk between two places; empty if there is none.
func route(from: Vector2, to: Vector2) -> PackedVector2Array:
	var a := _cell_at(from)
	var b := _cell_at(to)
	var out := PackedVector2Array()
	if _grid.is_point_solid(b):
		return out
	var was_solid := _grid.is_point_solid(a)
	_grid.set_point_solid(a, false)
	var cells := _grid.get_id_path(a, b)
	_grid.set_point_solid(a, was_solid)
	if cells.is_empty():
		return out
	out.append(from)
	for k in range(1, cells.size() - 1):
		out.append(_cell_centre(cells[k]))
	out.append(to)
	return _smooth(out)

static func _smooth(points: PackedVector2Array) -> PackedVector2Array:
	for _round in 2:
		if points.size() < 3:
			break
		var next := PackedVector2Array([points[0]])
		for k in points.size() - 1:
			next.append(points[k].lerp(points[k + 1], 0.25))
			next.append(points[k].lerp(points[k + 1], 0.75))
		next.append(points[points.size() - 1])
		points = next
	return points

## Called when a building goes up.
func add_building(at: Vector2) -> void:
	_wear_home(at)
	_queue_flush()

func _wear_home(at: Vector2) -> void:
	_dab(at, 5.5, Color(0.62, 0, 0))
	var path := route(at, GATE)
	_stroke_mask(path, 1.15, Color(0.8, 0, 0))
	_bridge_gaps(path, "dirt", _paths_node)
	_follow(path)

## Worn ground is easier to walk, so later paths join earlier ones.
func _follow(path: PackedVector2Array) -> void:
	for p in path:
		var id := _cell_at(p)
		_grid.set_point_weight_scale(id, 1.0)

# ───────── The mask ─────────

func wear_at(wx: float, wz: float) -> Color:
	var px := _pixel(Vector2(wx, wz))
	if _mask.is_empty() or px.x < 0 or px.y < 0 or px.x >= MASK or px.y >= MASK:
		return Color(0, 0, 0)
	var i := (px.y * MASK + px.x) * 2
	return Color(_mask[i] / 255.0, _mask[i + 1] / 255.0, 0)

func _pixel(at: Vector2) -> Vector2i:
	return Vector2i(((at / (_half * 2.0) + Vector2(0.5, 0.5)) * MASK).floor())

func _dab(at: Vector2, radius: float, colour: Color) -> void:
	_paint(at, at, radius, colour)

func _stroke_mask(points: PackedVector2Array, width: float, colour: Color) -> void:
	for k in points.size() - 1:
		_paint(points[k], points[k + 1], width, colour)

## A soft-edged capsule; overlapping strokes keep the stronger value.
func _paint(a: Vector2, b: Vector2, radius: float, colour: Color) -> void:
	var metres: float = _half * 2.0 / MASK
	var soft: float = maxf(radius * 0.5, metres * 1.2)
	var reach := Vector2.ONE * (radius + soft)
	var low := _pixel(a.min(b) - reach).clamp(Vector2i.ZERO, Vector2i(MASK - 1, MASK - 1))
	var high := _pixel(a.max(b) + reach).clamp(Vector2i.ZERO, Vector2i(MASK - 1, MASK - 1))
	var span := b - a
	var length_sq := maxf(span.length_squared(), 0.0001)
	for y in range(low.y, high.y + 1):
		for x in range(low.x, high.x + 1):
			var p := (Vector2(x, y) + Vector2(0.5, 0.5)) * metres - Vector2(_half, _half)
			var t := clampf((p - a).dot(span) / length_sq, 0.0, 1.0)
			var strength := 1.0 - smoothstep(radius, radius + soft, p.distance_to(a + span * t))
			if strength > 0.0:
				var i := (y * MASK + x) * 2
				_mask[i] = maxi(_mask[i], int(colour.r * strength * 255.0))
				_mask[i + 1] = maxi(_mask[i + 1], int(colour.g * strength * 255.0))

func _queue_flush() -> void:
	if not _flush_queued:
		_flush_queued = true
		_flush.call_deferred()

func _flush() -> void:
	_flush_queued = false
	var image := Image.create_from_data(MASK, MASK, false, Image.FORMAT_RG8, _mask)
	if _texture == null:
		_texture = ImageTexture.create_from_image(image)
	else:
		_texture.update(image)
	var mat: ShaderMaterial = _terrain.get("terrain_material")
	mat.set_shader_parameter("wear_map", _texture)
	mat.set_shader_parameter("world_half", _half)
	changed.emit()

# ───────── Drawing ─────────

static func is_drawing_tool(id: String) -> bool:
	return id.begins_with("road:")

static func tool_info(id: String) -> Dictionary:
	return KINDS.get(id.trim_prefix("road:"), {})

## What a stroke would cost: {ok, reason, cost, length}.
func quote(tool_id: String, points: PackedVector2Array) -> Dictionary:
	var kind: Dictionary = tool_info(tool_id)
	var f: HeightField = (_terrain.get("world") as RefCounted).get("field")
	var length := 0.0
	var wet := 0.0
	var widest := 0.0
	var span := 0.0
	var reason := ""
	for p in _resample(points, 2.0):
		length += 2.0
		if maxf(absf(p.x), absf(p.y)) > _half - 6.0 or (f.is_water(p.x, p.y) and f.water_level(p.x, p.y) - f.height(p.x, p.y) > DEEP + 2.0):
			reason = "The water is too deep"
		if f.is_water(p.x, p.y):
			wet += 2.0
			span += 2.0
			widest = maxf(widest, span)
		else:
			span = 0.0
		if tool_id != "road:wall" and f.slope(p.x, p.y) > 1.1 and not f.is_water(p.x, p.y):
			reason = "Too steep for a road"
	if length < 4.0:
		reason = "Drag to draw"
	elif widest > MAX_SPAN:
		reason = "Too wide to bridge"
	elif tool_id == "road:wall" and wet > 0.0:
		reason = "Walls need dry ground"
	var cost: Dictionary = {}
	for key: String in kind["cost"]:
		cost[key] = ceilf(float(kind["cost"][key]) * length)
	for key: String in BRIDGE_COST:
		if wet > 0.0:
			cost[key] = float(cost.get(key, 0.0)) + ceilf(float(BRIDGE_COST[key]) * wet)
	if reason == "":
		for key: String in cost:
			if Game.get_stock(key) < float(cost[key]):
				reason = "Needs %d %s" % [int(cost[key]), key]
	return {"ok": reason == "", "reason": reason, "cost": cost, "length": length}

## Buys and lays a road along a drawn line.
func draw_road(tool_id: String, points: PackedVector2Array) -> bool:
	var line := _resample(_smooth(_snap(points)), 4.0)
	var price := quote(tool_id, line)
	if not price["ok"]:
		return false
	for key: String in price["cost"]:
		Game.resources[key]["stock"] = Game.get_stock(key) - float(price["cost"][key])
	var kind := tool_id.trim_prefix("road:")
	Game.roads.append({"kind": kind, "points": _pack(line)})
	_undo.append(price["cost"])
	_lay(kind, line)
	_queue_flush()
	Game.resources_changed.emit()
	return true

## Takes back the last road drawn since the kingdom was loaded, with a full refund.
func undo() -> bool:
	if _undo.is_empty() or Game.roads.is_empty():
		return false
	var cost: Dictionary = _undo.pop_back()
	for key: String in cost:
		Game.resources[key]["stock"] = Game.get_stock(key) + float(cost[key])
	Game.roads.pop_back()
	_redraw()
	Game.resources_changed.emit()
	return true

func can_undo() -> bool:
	return not _undo.is_empty()

## Stroke building: extend() while dragging, finish() on release.
func extend(tool_id: String, at: Vector2) -> Dictionary:
	if _stroke.is_empty() or _stroke[_stroke.size() - 1].distance_to(at) > 3.0:
		_stroke.append(at)
	var price := quote(tool_id, _smooth(_snap(_stroke)))
	_show_preview(_smooth(_snap(_stroke)), maxf(float(tool_info(tool_id)["width"]), 1.4), price["ok"])
	return price

func finish(tool_id: String) -> Dictionary:
	var line := _stroke
	var price := quote(tool_id, _resample(_smooth(_snap(line)), 4.0))
	cancel_stroke()
	if price["ok"]:
		draw_road(tool_id, line)
	return price

func cancel_stroke() -> void:
	_stroke = PackedVector2Array()
	(_preview.mesh as ImmediateMesh).clear_surfaces()

## Ends that nearly touch a road or a building join it.
func _snap(points: PackedVector2Array) -> PackedVector2Array:
	var out := points.duplicate()
	if out.size() < 2:
		return out
	for end: int in [0, out.size() - 1]:
		var best := 6.0
		var target := out[end]
		for road: Dictionary in Game.roads:
			for p in _unpack(road["points"]):
				if p.distance_to(out[end]) < best:
					best = p.distance_to(out[end])
					target = p
		out[end] = target
	return out

static func _resample(points: PackedVector2Array, step: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	if points.is_empty():
		return out
	out.append(points[0])
	var left := step
	for k in points.size() - 1:
		var a := points[k]
		var b := points[k + 1]
		var length := a.distance_to(b)
		var at := left
		while at <= length:
			out.append(a.lerp(b, at / length))
			at += step
		left = at - length
	if out[out.size() - 1].distance_to(points[points.size() - 1]) > 0.5:
		out.append(points[points.size() - 1])
	return out

static func _pack(points: PackedVector2Array) -> Array:
	var out: Array = []
	for p in points:
		out.append(snappedf(p.x, 0.01))
		out.append(snappedf(p.y, 0.01))
	return out

static func _unpack(flat: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for k in range(0, flat.size() - 1, 2):
		out.append(Vector2(float(flat[k]), float(flat[k + 1])))
	return out

func _lay(kind: String, line: PackedVector2Array) -> void:
	if not KINDS.has(kind):
		return
	if kind == "wall":
		_build_wall(line)
		return
	_stroke_mask(line, float(KINDS[kind]["width"]), KINDS[kind]["wear"])
	_bridge_gaps(line, kind, _structures)
	_follow(line)
	for p in _resample(line, 6.0):
		_terrain.call("clear_vegetation", Vector3(p.x, 0, p.y), 3.0)

## Output multiplier for a building beside a made road.
func road_bonus(wx: float, wz: float) -> float:
	var best := 1.0
	var at := Vector2(wx, wz)
	for road: Dictionary in Game.roads:
		var bonus: float = (KINDS.get(road["kind"], {}) as Dictionary).get("bonus", 1.0)
		if bonus <= best:
			continue
		for p in _unpack(road["points"]):
			if p.distance_to(at) < NEAR_ROAD:
				best = bonus
				break
	return best

func _show_preview(line: PackedVector2Array, width: float, ok: bool) -> void:
	var mesh: ImmediateMesh = _preview.mesh
	mesh.clear_surfaces()
	if line.size() < 2:
		return
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = true
	mat.albedo_color = Color(0.4, 0.95, 0.5, 0.6) if ok else Color(0.95, 0.3, 0.25, 0.6)
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP, mat)
	for k in line.size():
		var dir := (line[mini(k + 1, line.size() - 1)] - line[maxi(k - 1, 0)]).normalized().orthogonal() * width
		for side: Vector2 in [line[k] + dir, line[k] - dir]:
			mesh.surface_add_vertex(Vector3(side.x, _surface_y(side) + 0.35, side.y))
	mesh.surface_end()

func _surface_y(at: Vector2) -> float:
	var f: HeightField = (_terrain.get("world") as RefCounted).get("field")
	return maxf(f.height(at.x, at.y), f.water_level(at.x, at.y))

# ───────── Bridges and walls ─────────

func _bridge_gaps(line: PackedVector2Array, kind: String, holder: Node3D) -> void:
	var f: HeightField = (_terrain.get("world") as RefCounted).get("field")
	var fine := _resample(line, 1.0)
	var start := -1
	for k in fine.size():
		var wet := f.is_water(fine[k].x, fine[k].y)
		if wet and start < 0:
			start = k
		elif not wet and start >= 0:
			_build_bridge(fine[maxi(start - 3, 0)], fine[mini(k + 2, fine.size() - 1)], kind, holder)
			start = -1

func _build_bridge(from: Vector2, to: Vector2, kind: String, holder: Node3D) -> void:
	var length := from.distance_to(to)
	if length < 3.0 or length > MAX_SPAN + 8.0:
		return
	for b in bridges:
		# Paths that share a crossing share its bridge.
		if ((b["from"] as Vector2) + (b["to"] as Vector2)).distance_to(from + to) < 18.0:
			return
	var middle := (from + to) * 0.5
	var level: float = -INF
	for k in 7:
		var p := from.lerp(to, k / 6.0)
		var f: HeightField = (_terrain.get("world") as RefCounted).get("field")
		if f.is_water(p.x, p.y):
			level = maxf(level, f.water_level(p.x, p.y))
	var ends := [_terrain.call("ground_height", from.x, from.y), _terrain.call("ground_height", to.x, to.y)]
	var stone := kind == "cobble"
	var colour := Color(0.62, 0.59, 0.53) if stone else Color(0.45, 0.32, 0.20)
	var width := 4.6 if kind != "dirt" else 2.8
	var yaw := atan2(to.x - from.x, to.y - from.y)
	var parts: Array = []
	var pieces := maxi(4, roundi(length / 1.6))
	var rise: float = maxf(0.7, length * (0.075 if stone else 0.04))
	var top := -INF
	var deck_y := func(t: float) -> float:
		return maxf(lerpf(ends[0], ends[1], t) + 0.15, lerpf(ends[0], maxf(ends[0], level + 0.9), smoothstep(0.0, 0.25, t)) if t < 0.5 else lerpf(ends[1], maxf(ends[1], level + 0.9), smoothstep(1.0, 0.75, t))) + sin(t * PI) * rise
	for k in pieces:
		var t := (k + 0.5) / pieces
		var at := from.lerp(to, t)
		var y: float = deck_y.call(t)
		var tilt := atan2(float(deck_y.call(t + 0.5 / pieces)) - float(deck_y.call(t - 0.5 / pieces)), length / pieces)
		var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -tilt)
		var slab := length / pieces * (1.08 if stone else 0.9)
		parts.append([colour.darkened(0.07 * (k % 2)), Transform3D(basis.scaled_local(Vector3(width, 0.7 if stone else 0.22, slab)), Vector3(at.x, y, at.y))])
		for side: float in [-1.0, 1.0]:
			var edge := at + Vector2(cos(yaw), -sin(yaw)) * side * width * 0.48
			parts.append([colour.darkened(0.2), Transform3D(basis.scaled_local(Vector3(0.28 if stone else 0.14, 0.9 if stone else 0.14, slab * 1.15)), Vector3(edge.x, y + (0.6 if stone else 0.95), edge.y))])
			if not stone or k % 4 == 1:
				var foot: float = _terrain.call("ground_height", edge.x, edge.y)
				var deep: bool = k % 4 == 1
				var bottom: float = foot - 0.4 if deep else y
				parts.append([colour.darkened(0.28), Transform3D(Basis(Vector3.UP, yaw).scaled_local(Vector3(0.9 if stone else 0.22, y + (0.0 if stone else 1.0) - bottom, 0.9 if stone else 0.22)), Vector3(edge.x, (y + (0.0 if stone else 1.0) + bottom) * 0.5, edge.y))])
		top = maxf(top, y)
	var node := MeshInstance3D.new()
	node.name = "Bridge"
	node.mesh = KitMesh.merge(parts)
	node.visibility_range_end = 700.0
	holder.add_child(node, true)
	bridges.append({"from": from, "to": to, "middle": middle, "y": top})

func _build_wall(line: PackedVector2Array) -> void:
	var posts := _resample(line, 7.0)
	var parts: Array = []
	for k in posts.size():
		var y: float = _terrain.call("ground_height", posts[k].x, posts[k].y)
		var turning: bool = k == 0 or k == posts.size() - 1 \
				or absf((posts[k] - posts[k - 1]).angle_to(posts[k + 1] - posts[k])) > 0.35 or k % 5 == 0
		if turning:
			parts.append([CS + "tower-hexagon-base.glb", KitMesh.at(Vector3(posts[k].x, y - 0.8, posts[k].y), Vector3(2.6, 4.2, 2.6))])
			parts.append([CS + "tower-hexagon-roof.glb", KitMesh.at(Vector3(posts[k].x, y + 4.6, posts[k].y), Vector3(2.8, 3.0, 2.8))])
		if k + 1 < posts.size():
			var next_y: float = _terrain.call("ground_height", posts[k + 1].x, posts[k + 1].y)
			var middle := (posts[k] + posts[k + 1]) * 0.5
			var run := posts[k + 1] - posts[k]
			var foot := minf(y, next_y) - 0.8
			parts.append([CS + "wall.glb", KitMesh.at(Vector3(middle.x, foot, middle.y), Vector3(run.length() + 0.3, maxf(y, next_y) - foot + 3.4, 2.2), atan2(run.x, run.y) + PI * 0.5)])
		_terrain.call("clear_vegetation", Vector3(posts[k].x, 0, posts[k].y), 4.0)
	var node := MeshInstance3D.new()
	node.name = "Wall"
	node.mesh = KitMesh.merge(parts)
	node.visibility_range_end = 900.0
	_structures.add_child(node, true)
