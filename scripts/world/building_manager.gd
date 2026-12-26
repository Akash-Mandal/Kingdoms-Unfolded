extends Node3D
## BuildingManager — owns placed buildings, wires real Kenney 3D GLB medieval kits
## for all 40 building types, renders a starter Royal Keep centerpiece, handles
## placement and tap picking (gestures arrive from the camera controller), ghost
## preview, and CE economy recomputation.

signal place_failed(reason: String)
signal ghost_update(pos: Variant, can_afford: bool)
signal placement_changed(id: String)
## How the spot under the ghost suits the building: {mult, note}.
signal site_changed(bonus: Dictionary)
## A tap on the world. info: {kind: "citizen"|"building", name, detail, id, pos}, or empty for bare ground.
signal entity_tapped(info: Dictionary)

const Roads := preload("res://scripts/world/roads.gd")
const FT_DIR := "res://assets/models/kenney_fantasy_town/"
const CS_DIR := "res://assets/models/kenney_castle/"
const BUILDING_CULL_DIST := 420.0
const PICK_CITIZEN_PX := 34.0
const PICK_BUILDING_DIST := 4.5
const CLEAR_MARGIN := 2.0  # metres the camera keeps above roofs
const CLEAR_RAMP := 6.0  # metres over which it climbs to that height

## Catalog id being placed, or "" when not placing.
var selected_id: String = "":
	set(id):
		if id != selected_id:
			_ghost_pos = null
			_ghost_held = false
			_shown_site = {}
		selected_id = id
var _terrain: Node3D
var _camera: Camera3D

var _placed: Array[Node3D] = []
var _scene_cache: Dictionary = {}
var _mat_cache: Dictionary = {}
var _spinners: Array[Node3D] = []
var _keep_root: Node3D

var _ghost_root: Node3D
var _ghost_ring: MeshInstance3D
var _ghost_box: MeshInstance3D
var _ghost_mat_ok: StandardMaterial3D
var _ghost_mat_bad: StandardMaterial3D

var _ghost_pos: Variant = null  # Vector3 chosen by touch, or null
var _ghost_held := false  # true while touch, not the mouse, positions the ghost
var _shown_site: Dictionary = {}
var _landmark_volumes := 0
var _clear_volumes: Array[Vector4] = []  # x, z, radius, roof height

func setup(terrain: Node3D, camera: Camera3D) -> void:
	_terrain = terrain
	_camera = camera
	if _camera != null and _camera.has_signal("tapped"):
		_camera.connect("tapped", _on_tapped)
		_camera.connect("double_tapped", _on_double_tapped)
		_camera.connect("secondary_tapped", _on_secondary_tapped)
		_camera.connect("placement_moved", _on_placement_moved)
		_camera.connect("placement_released", _on_placement_released)
		_camera.connect("placement_aborted", _on_placement_aborted)
	if _terrain != null and not _terrain.is_inside_tree():
		await _terrain.ready
	_build_royal_keep_landmark()
	_landmark_volumes = _clear_volumes.size()
	_restore_saved()

func _restore_saved() -> void:
	clear_buildings()
	for entry in Game.placed_buildings:
		var id: String = str(entry.get("id", ""))
		var x: float = float(entry.get("x", 0.0))
		var z: float = float(entry.get("z", 0.0))
		if id != "":
			_spawn(id, Vector3(x, 0, z), false, false, false)
	_recompute()

## Removes every placed building's visuals, for a new or loaded kingdom.
func clear_buildings() -> void:
	for n in _placed:
		if is_instance_valid(n):
			n.free()
	_placed.clear()
	_spinners = _spinners.filter(func(s: Variant) -> bool: return is_instance_valid(s))
	_clear_volumes.resize(_landmark_volumes)

func _process(delta: float) -> void:
	for sp in _spinners:
		if is_instance_valid(sp):
			sp.rotate_x(delta * 0.9)
	if selected_id == "" or Roads.is_drawing_tool(selected_id):
		if _ghost_root != null:
			_ghost_root.visible = false
		return
	if _ghost_held and _using_touch():
		_update_ghost(_ghost_pos)
	elif _using_touch():
		# No hover on touch: preview at screen centre until the player taps or drags.
		_update_ghost(_ray_to_terrain(get_viewport().get_visible_rect().size * 0.5))
	else:
		_update_ghost(_ray_to_terrain(get_viewport().get_mouse_position()))

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE and selected_id != "":
		cancel_placement()
		get_viewport().set_input_as_handled()

func _using_touch() -> bool:
	return _camera != null and bool(_camera.get("using_touch"))

func cancel_placement() -> void:
	selected_id = ""
	placement_changed.emit("")

# ───────── Gestures from the camera controller ─────────

func _on_tapped(screen_pos: Vector2) -> void:
	if Roads.is_drawing_tool(selected_id):
		place_failed.emit("Drag along the ground to draw")
	elif selected_id != "":
		_place_at(screen_pos)
	else:
		entity_tapped.emit(pick_at(screen_pos))

func _on_double_tapped(screen_pos: Vector2) -> void:
	if selected_id == "":
		_focus_building_at(screen_pos)

func _on_secondary_tapped(_screen_pos: Vector2) -> void:
	if selected_id != "":
		cancel_placement()

## A stroke of the road tool changed: its quote, for the HUD.
signal road_quoted(quote: Dictionary)

func _roads() -> Roads:
	return get_parent().get_node_or_null("Roads") as Roads if get_parent() != null else null

func _on_placement_moved(screen_pos: Vector2) -> void:
	if Roads.is_drawing_tool(selected_id):
		var at: Variant = _ray_to_terrain(screen_pos)
		if at != null:
			road_quoted.emit(_roads().extend(selected_id, Vector2((at as Vector3).x, (at as Vector3).z)))
		return
	_ghost_held = true
	_ghost_pos = _ray_to_terrain(screen_pos)

func _on_placement_aborted() -> void:
	if _roads() != null:
		_roads().cancel_stroke()

func _on_placement_released(screen_pos: Vector2) -> void:
	if Roads.is_drawing_tool(selected_id):
		var result := _roads().finish(selected_id)
		if result["ok"]:
			_recompute()
			_play("build_place")
		else:
			place_failed.emit(str(result["reason"]))
		road_quoted.emit({})
	elif selected_id != "":
		_place_at(screen_pos)

func _place_at(screen_pos: Vector2) -> void:
	var world_pos: Variant = _ray_to_terrain(screen_pos)
	if _using_touch():
		_ghost_held = true
		_ghost_pos = world_pos
	else:
		_ghost_held = false
	if world_pos == null:
		place_failed.emit("Aim at open terrain to place")
		return
	var wp: Vector3 = world_pos as Vector3
	var site := _site_bonus(selected_id, wp)
	if float(site["mult"]) <= 0.0:
		place_failed.emit(str(site["note"]))
	elif not _on_buildable_ground(wp):
		place_failed.emit("Cannot build on water or steep ground")
	elif not can_afford(selected_id):
		place_failed.emit("Not enough resources")
	elif not _has_space(wp):
		place_failed.emit("Too close to another structure")
	elif not try_place(selected_id, wp):
		place_failed.emit("Could not place building")
	else:
		_ghost_pos = null

func _focus_building_at(screen_pos: Vector2) -> void:
	var wp: Variant = _ray_to_terrain(screen_pos)
	if wp == null:
		return
	var hp: Vector3 = wp as Vector3
	if _camera != null and _camera.has_method("focus_on"):
		_camera.call("focus_on", Vector3(hp.x, _terrain_ground_height(hp.x, hp.z), hp.z), 32.0)

## What a tap at screen_pos selects. Citizens win over buildings because they are smaller.
func pick_at(screen_pos: Vector2) -> Dictionary:
	if _camera == null:
		return {}
	var npc: Node = get_parent().get_node_or_null("AgentManager") if get_parent() != null else null
	if npc != null and npc.has_method("pick_agent"):
		var ag: Agent = npc.call("pick_agent", _camera, screen_pos, PICK_CITIZEN_PX)
		if ag != null:
			return {"kind": "citizen", "id": ag.id, "name": ag.agent_name, "detail": ag.job.capitalize(), "pos": ag.pos}
	var wp: Variant = _ray_to_terrain(screen_pos)
	var rivals: Node = get_parent().get_node_or_null("Archipelago") if get_parent() != null else null
	if rivals != null and (wp == null or _is_open_sea(wp)):
		var isle: Dictionary = rivals.call("pick", _camera, screen_pos)
		if not isle.is_empty():
			return rivals.call("describe", isle)
	if wp == null:
		return {}
	var at: Vector3 = wp as Vector3
	var best: Node3D = null
	var best_d := PICK_BUILDING_DIST
	for n in _placed:
		if not is_instance_valid(n):
			continue
		var d := Vector2(n.global_position.x - at.x, n.global_position.z - at.z).length()
		if d < best_d:
			best_d = d
			best = n
	if best == null:
		return {}
	var bid := str(best.get("building_id"))
	var def: Dictionary = Catalog.get_building(bid) if Catalog != null else {}
	return {"kind": "building", "id": bid, "name": str(def.get("name", bid.capitalize())), "detail": _site_text(best.get_meta("site", {})), "pos": best.global_position}

func _is_open_sea(at: Vector3) -> bool:
	return _terrain_ground_height(at.x, at.z) < 0.75

func _site_text(site: Dictionary) -> String:
	if str(site.get("note", "")) == "":
		return "Building"
	var percent: int = roundi((float(site["mult"]) - 1.0) * 100.0)
	return "%s %+d%%" % [site["note"], percent] if percent != 0 else str(site["note"])

## Lowest height the camera may have at (x, z) to stay above nearby roofs.
func clearance_height(x: float, z: float) -> float:
	var need := -INF
	for v in _clear_volumes:
		var outside := Vector2(x - v.x, z - v.y).length() - v.z
		if outside < CLEAR_RAMP:
			var ground := _terrain_ground_height(v.x, v.y)
			var rise := smoothstep(CLEAR_RAMP, 0.0, outside)
			need = maxf(need, lerpf(ground, v.w + CLEAR_MARGIN, rise))
	return need

func _add_clear_volume(visual: Node3D, at: Vector3, radius: float = 0.0) -> void:
	var box := _bounds_of(visual, Transform3D.IDENTITY)
	if radius <= 0.0:
		radius = maxf(box.size.x, box.size.z) * 0.5
	_clear_volumes.append(Vector4(at.x, at.z, radius, at.y + box.end.y))

func _bounds_of(node: Node3D, xf: Transform3D) -> AABB:
	var box := AABB()
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		box = xf * (node as MeshInstance3D).mesh.get_aabb()
	for c in node.get_children():
		if c is Node3D:
			var sub := _bounds_of(c as Node3D, xf * (c as Node3D).transform)
			if sub.has_volume():
				box = box.merge(sub) if box.has_volume() else sub
	return box

func _ray_to_terrain(screen_pos: Vector2) -> Variant:
	if _camera == null:
		return null
	var from: Vector3 = _camera.project_ray_origin(screen_pos)
	var dir: Vector3 = _camera.project_ray_normal(screen_pos)
	if dir.y > -0.02:
		return null
	var space := get_world_3d().direct_space_state
	if space != null:
		var q := PhysicsRayQueryParameters3D.create(from, from + dir * 2000.0)
		q.collide_with_areas = false
		q.collide_with_bodies = true
		var hit: Dictionary = space.intersect_ray(q)
		if not hit.is_empty():
			var p: Vector3 = hit.position
			if p.distance_to(from) < 1800.0:
				return p
	var plane := Plane(Vector3.UP, 3.6)
	var hit2: Variant = plane.intersects_ray(from, dir)
	if hit2 == null:
		return null
	var hp: Vector3 = hit2 as Vector3
	var reach: float = _terrain.call("half_extent") if _terrain != null and _terrain.has_method("half_extent") else 260.0
	if hp.distance_to(from) > 1800.0 or absf(hp.x) > reach or absf(hp.z) > reach:
		return null
	hp.y = _terrain_ground_height(hp.x, hp.z)
	return hp

func _ensure_ghost() -> void:
	if _ghost_root != null:
		return
	_ghost_root = Node3D.new()
	_ghost_root.name = "Ghost"
	add_child(_ghost_root)
	_ghost_mat_ok = StandardMaterial3D.new()
	_ghost_mat_ok.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_mat_ok.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_mat_ok.albedo_color = Color(0.28, 0.92, 0.45, 0.50)
	_ghost_mat_bad = StandardMaterial3D.new()
	_ghost_mat_bad.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_mat_bad.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_mat_bad.albedo_color = Color(0.95, 0.28, 0.24, 0.50)
	_ghost_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 2.9
	torus.outer_radius = 3.5
	_ghost_ring.mesh = torus
	_ghost_ring.position.y = 0.25
	_ghost_root.add_child(_ghost_ring)
	_ghost_box = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(5.0, 4.0, 5.0)
	_ghost_box.mesh = bm
	_ghost_box.position.y = 2.0
	_ghost_root.add_child(_ghost_box)

func _update_ghost(world_pos: Variant) -> void:
	_ensure_ghost()
	if world_pos == null:
		_ghost_root.visible = false
		return
	var wp: Vector3 = world_pos as Vector3
	_ghost_root.visible = true
	var gy := _terrain_ground_height(wp.x, wp.z)
	_ghost_root.global_position = Vector3(wp.x, gy, wp.z)
	var site := _site_bonus(selected_id, wp)
	if site != _shown_site:
		_shown_site = site
		site_changed.emit(site)
	var ok := can_afford(selected_id) and _has_space(wp) and _on_buildable_ground(wp) and float(site["mult"]) > 0.0
	var mat := _ghost_mat_ok if ok else _ghost_mat_bad
	_ghost_ring.material_override = mat
	_ghost_box.material_override = mat
	ghost_update.emit(wp, ok)

func _on_buildable_ground(pos: Vector3) -> bool:
	if _terrain != null and is_instance_valid(_terrain) and _terrain.has_method("is_buildable"):
		return _terrain.call("is_buildable", pos.x, pos.z)
	return pos.y >= 0.85

func _site_bonus(id: String, pos: Vector3) -> Dictionary:
	if _terrain != null and _terrain.has_method("site_bonus"):
		return _terrain.call("site_bonus", id, pos.x, pos.z)
	return {"mult": 1.0, "note": ""}

func can_afford(id: String) -> bool:
	if Roads.is_drawing_tool(id):
		return true
	if Catalog == null or id.strip_edges() == "":
		return false
	var def: Dictionary = Catalog.get_building(id)
	if def.is_empty():
		return false
	var cost: Dictionary = def.get("cost", {})
	for key in cost:
		if Game.get_stock(str(key)) < float(cost[key]) - 0.001:
			return false
	return true

func _has_space(pos: Vector3) -> bool:
	# Keep clear of the central Royal Keep footprint.
	if Vector2(pos.x, pos.z).length() < 9.5:
		return false
	for n in _placed:
		if is_instance_valid(n) and Vector2(n.global_position.x - pos.x, n.global_position.z - pos.z).length() < 6.0:
			return false
	return true

func try_place(id: String, pos: Vector3) -> bool:
	if not can_afford(id) or not _has_space(pos) or not _on_buildable_ground(pos) or float(_site_bonus(id, pos)["mult"]) <= 0.0:
		return false
	var def: Dictionary = Catalog.get_building(id)
	var cost: Dictionary = def.get("cost", {})
	for key in cost:
		var r: Dictionary = Game.resources.get(key, {})
		if not r.is_empty():
			r["stock"] = maxf(0.0, float(r.get("stock", 0.0)) - float(cost[key]))
	_spawn(id, pos, true, true, true)
	_play("build_place")
	var an: Node = get_node_or_null("/root/Analytics")
	if an != null and an.has_method("track"):
		an.call("track", "building_placed", {"id": id})
	return true

func _play(sound: String) -> void:
	var sx: Node = get_node_or_null("/root/Sfx")
	if sx != null and sx.has_method("play"):
		sx.call("play", sound, 1.0)

func _spawn(id: String, pos: Vector3, record: bool, recompute: bool, animate: bool) -> void:
	var node: Node3D = Node3D.new()
	node.name = "Building_%s_%d" % [id, _placed.size()]
	node.set_script(load("res://scripts/world/building.gd"))
	var h: float = _terrain_ground_height(pos.x, pos.z)
	node.position = Vector3(pos.x, h, pos.z)
	add_child(node)
	var relief: float = _terrain.call("level_ground", pos.x, pos.z) if _terrain != null and _terrain.has_method("level_ground") else 0.0
	node.set("building_id", id)
	node.set_meta("site", _site_bonus(id, node.position))
	if _terrain != null and _terrain.has_method("clear_vegetation"):
		_terrain.call("clear_vegetation", node.position, 6.0)
	var visual := _build_building_visual(id)
	node.add_child(visual)
	if relief > 0.9:
		# A retaining wall where the slope fell away under the terrace.
		_add_cyl(node, 5.0, 5.4, 1.6, Vector3(0, -0.76, 0), Color(0.55, 0.52, 0.46), "retaining", 8)
	_add_clear_volume(visual, node.position)
	if animate:
		visual.scale = Vector3(0.1, 0.1, 0.1)
		var tw := create_tween()
		tw.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(visual, "scale", Vector3.ONE, 0.34)
	_placed.append(node)
	if record:
		Game.record_building(id, pos.x, pos.z)
		if _roads() != null:
			_roads().add_building(Vector2(pos.x, pos.z))
	if recompute:
		_recompute()
		Game.resources_changed.emit()

func _terrain_ground_height(wx: float, wz: float) -> float:
	if _terrain != null and is_instance_valid(_terrain) and _terrain.has_method("ground_height"):
		return float(_terrain.call("ground_height", wx, wz))
	return 0.0

func _recompute() -> void:
	var prod: Dictionary = {}
	var cons: Dictionary = {}
	var cap: Dictionary = {}
	for n in _placed:
		if not is_instance_valid(n):
			continue
		var bid: String = str(n.get("building_id"))
		var def: Dictionary = Catalog.get_building(bid)
		var yield_mult: float = (n.get_meta("site", {"mult": 1.0}) as Dictionary)["mult"]
		if _roads() != null:
			yield_mult *= _roads().road_bonus(n.position.x, n.position.z)
		for key in def.get("prod", {}):
			prod[key] = float(prod.get(key, 0.0)) + float(def["prod"][key]) * yield_mult
		for key in def.get("cons", {}):
			cons[key] = float(cons.get(key, 0.0)) + float(def["cons"][key])
		for key in def.get("capacity", {}):
			cap[key] = float(cap.get(key, 0.0)) + float(def["capacity"][key])
	Game.set_building_contributions(prod, cons, cap)
	var npc: Node = get_parent().get_node_or_null("AgentManager") if get_parent() != null else null
	if npc != null and npc.has_method("notify_buildings_changed"):
		npc.call("notify_buildings_changed")

func _load_scene(full_path: String) -> PackedScene:
	if _scene_cache.has(full_path):
		return _scene_cache[full_path] as PackedScene
	if not ResourceLoader.exists(full_path):
		return null
	var ps := load(full_path) as PackedScene
	if ps != null:
		_scene_cache[full_path] = ps
	return ps

func _add_part(parent: Node3D, glb_path: String, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO, sc: Vector3 = Vector3.ONE) -> Node3D:
	var ps := _load_scene(glb_path)
	if ps == null:
		return null
	var inst := ps.instantiate() as Node3D
	if inst == null:
		return null
	inst.position = pos
	inst.rotation_degrees = rot_deg
	inst.scale = sc
	parent.add_child(inst)
	return inst

func _mat(key: String, col: Color, rough: float = 0.85) -> StandardMaterial3D:
	if _mat_cache.has(key):
		return _mat_cache[key] as StandardMaterial3D
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	_mat_cache[key] = m
	return m

func _add_box(parent: Node3D, size: Vector3, pos: Vector3, col: Color, key: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = _mat(key, col)
	mi.mesh = bm
	mi.position = pos
	parent.add_child(mi)
	return mi

func _add_cyl(parent: Node3D, r_top: float, r_bot: float, h: float, pos: Vector3, col: Color, key: String, segs: int = 10) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = segs
	cm.material = _mat(key, col)
	mi.mesh = cm
	mi.position = pos
	parent.add_child(mi)
	return mi

func _build_royal_keep_landmark() -> void:
	if _keep_root != null and is_instance_valid(_keep_root):
		return
	var gy := _terrain_ground_height(0.0, 0.0)
	_keep_root = Node3D.new()
	_keep_root.name = "RoyalKeep"
	_keep_root.position = Vector3(0, gy - 0.1, 0)
	add_child(_keep_root)
	# Cobblestone courtyard base.
	_add_cyl(_keep_root, 12.0, 13.0, 0.45, Vector3(0, 0.2, 0), Color(0.56, 0.52, 0.45), "plaza_stone", 16)
	var has_cs := _load_scene(CS_DIR + "tower-square.glb") != null
	if has_cs:
		# Central Grand Keep (exact measured GLB heights: base=1.01, mid=1.01, roof=1.35)
		_add_part(_keep_root, CS_DIR + "tower-square-base.glb", Vector3(0, 0.4, 0), Vector3.ZERO, Vector3(5.2, 4.4, 5.2))
		_add_part(_keep_root, CS_DIR + "tower-square-mid-windows.glb", Vector3(0, 4.78, 0), Vector3.ZERO, Vector3(5.0, 4.0, 5.0))
		_add_part(_keep_root, CS_DIR + "tower-square-top-roof-high.glb", Vector3(0, 8.76, 0), Vector3.ZERO, Vector3(5.0, 4.2, 5.0))
		# Four corner bastion towers (hex base=1.31)
		var corners := [Vector3(-6.2, 0.4, -6.2), Vector3(6.2, 0.4, -6.2), Vector3(-6.2, 0.4, 6.2), Vector3(6.2, 0.4, 6.2)]
		for c in corners:
			_add_part(_keep_root, CS_DIR + "tower-hexagon-base.glb", c, Vector3.ZERO, Vector3(2.8, 3.0, 2.8))
			_add_part(_keep_root, CS_DIR + "tower-hexagon-roof.glb", c + Vector3(0, 3.88, 0), Vector3.ZERO, Vector3(2.9, 3.0, 2.9))
		# Curtain walls & front gate
		_add_part(_keep_root, CS_DIR + "wall.glb", Vector3(0, 0.4, -6.2), Vector3.ZERO, Vector3(9.8, 2.5, 1.8))
		_add_part(_keep_root, CS_DIR + "wall.glb", Vector3(-6.2, 0.4, 0), Vector3(0, 90, 0), Vector3(9.8, 2.5, 1.8))
		_add_part(_keep_root, CS_DIR + "wall.glb", Vector3(6.2, 0.4, 0), Vector3(0, 90, 0), Vector3(9.8, 2.5, 1.8))
		_add_part(_keep_root, CS_DIR + "gate.glb", Vector3(0, 0.4, 6.2), Vector3.ZERO, Vector3(5.6, 3.5, 5.6))
		_add_part(_keep_root, CS_DIR + "flag-banner-long.glb", Vector3(-2.6, 3.0, 6.6), Vector3(0, 90, 0), Vector3(2.3, 2.3, 2.3))
		_add_part(_keep_root, CS_DIR + "flag-banner-long.glb", Vector3(2.6, 3.0, 6.6), Vector3(0, 90, 0), Vector3(2.3, 2.3, 2.3))
		_add_clear_volume(_keep_root, _keep_root.position, 8.5)
		# Decorative starter village cluster around the courtyard
		var cottages := [Vector3(-17, 0, 12), Vector3(17, 0, 12), Vector3(-19, 0, -9), Vector3(18, 0, -10)]
		for i in cottages.size():
			var cp: Vector3 = cottages[i]
			var v := _build_building_visual("house")
			v.position = Vector3(cp.x, _terrain_ground_height(cp.x, cp.z) - gy, cp.z)
			v.rotation_degrees.y = float(i * 65 + 20)
			_keep_root.add_child(v)
			_add_clear_volume(v, _keep_root.position + v.position)
		var wm := _build_building_visual("windmill")
		wm.position = Vector3(21, _terrain_ground_height(21, 2) - gy, 2)
		wm.rotation_degrees.y = -35.0
		_keep_root.add_child(wm)
		_add_clear_volume(wm, _keep_root.position + wm.position)
		var fm := _build_building_visual("farm")
		fm.position = Vector3(22, _terrain_ground_height(22, 18) - gy, 18)
		_keep_root.add_child(fm)
		_add_part(_keep_root, FT_DIR + "fountain-round.glb", Vector3(0, 0.35, 16.0), Vector3.ZERO, Vector3(2.4, 2.4, 2.4))
		_add_part(_keep_root, FT_DIR + "stall-red.glb", Vector3(-7.0, 0.05, 15.0), Vector3(0, 20, 0), Vector3(2.6, 2.6, 2.6))
		_add_part(_keep_root, FT_DIR + "stall-green.glb", Vector3(7.0, 0.05, 15.0), Vector3(0, -25, 0), Vector3(2.6, 2.6, 2.6))
		_add_part(_keep_root, FT_DIR + "cart.glb", Vector3(-12.0, 0.05, 10.5), Vector3(0, 40, 0), Vector3(2.4, 2.4, 2.4))
	else:
		_add_box(_keep_root, Vector3(10, 9, 10), Vector3(0, 4.5, 0), Color(0.68, 0.65, 0.60), "keep_stone")
		_add_cyl(_keep_root, 0.0, 7.2, 5.0, Vector3(0, 11.5, 0), Color(0.45, 0.20, 0.18), "keep_roof", 4)
		_add_clear_volume(_keep_root, _keep_root.position, 8.5)

func _build_building_visual(id: String) -> Node3D:
	var root := Node3D.new()
	var s := 3.2
	match id:
		"house", "pilgrim_rest", "bathhouse":
			_add_box(root, Vector3(4.0, 0.25, 4.0), Vector3(0, 0.12, 0), Color(0.48, 0.45, 0.39), "pad")
			_add_box(root, Vector3(3.4, 2.85, 3.2), Vector3(0, 1.65, 0), Color(0.84, 0.77, 0.64) if id == "house" else Color(0.76, 0.70, 0.62), "plaster_" + id)
			_add_part(root, FT_DIR + "roof-gable.glb", Vector3(0, 3.05, 0), Vector3.ZERO, Vector3(s * 1.12, s * 1.15, s * 1.08))
			_add_part(root, FT_DIR + "chimney.glb", Vector3(1.1, 3.35, 0.6), Vector3.ZERO, Vector3(2.2, 2.2, 2.2))
		"farm":
			_add_box(root, Vector3(9.0, 0.22, 9.0), Vector3(0, 0.11, 0), Color(0.46, 0.34, 0.19), "soil")
			for row in range(-3, 4, 2):
				_add_box(root, Vector3(7.6, 0.45, 1.1), Vector3(0, 0.35, float(row)), Color(0.85, 0.72, 0.28), "wheat")
			_add_part(root, FT_DIR + "fence.glb", Vector3(-3.8, 0.1, 3.5), Vector3.ZERO, Vector3(2.5, 2.5, 2.5))
			_add_part(root, FT_DIR + "cart.glb", Vector3(3.0, 0.1, 3.0), Vector3(0, 35, 0), Vector3(2.4, 2.4, 2.4))
		"windmill", "mill":
			_add_box(root, Vector3(4.5, 0.25, 4.5), Vector3(0, 0.12, 0), Color(0.52, 0.49, 0.44), "pad")
			_add_cyl(root, 1.4, 2.1, 6.2, Vector3(0, 3.1, 0), Color(0.76, 0.71, 0.62), "mill_tower", 10)
			_add_cyl(root, 0.0, 1.85, 2.2, Vector3(0, 7.2, 0), Color(0.48, 0.26, 0.18), "mill_cap", 10)
			var blade := _add_part(root, FT_DIR + "windmill.glb", Vector3(1.55, 5.2, 0), Vector3.ZERO, Vector3(2.0, 2.0, 2.0))
			if blade != null:
				_spinners.append(blade)
		"bakery", "tavern", "guild_hall", "trading_post":
			_add_box(root, Vector3(5.2, 0.3, 4.8), Vector3(0, 0.15, 0), Color(0.50, 0.47, 0.42), "pad")
			_add_box(root, Vector3(4.4, 3.3, 3.8), Vector3(0, 1.8, 0), Color(0.78, 0.68, 0.54) if id != "guild_hall" else Color(0.68, 0.66, 0.62), "wall_" + id)
			_add_part(root, FT_DIR + "roof-high-gable.glb", Vector3(0, 3.4, 0), Vector3.ZERO, Vector3(s * 1.45, s * 1.2, s * 1.3))
			_add_part(root, FT_DIR + "chimney-top.glb", Vector3(-1.3, 4.4, -0.8), Vector3.ZERO, Vector3(2.4, 2.4, 2.4))
			_add_part(root, FT_DIR + "lantern.glb", Vector3(2.4, 0.2, 1.8), Vector3.ZERO, Vector3(2.4, 2.4, 2.4))
		"market", "festival_ground":
			_add_cyl(root, 4.5, 4.8, 0.25, Vector3(0, 0.12, 0), Color(0.58, 0.54, 0.46), "mkt_pad", 12)
			_add_part(root, FT_DIR + "stall-red.glb", Vector3(-2.0, 0.2, -1.2), Vector3(0, 15, 0), Vector3(2.6, 2.6, 2.6))
			_add_part(root, FT_DIR + "stall-green.glb", Vector3(2.0, 0.2, -1.2), Vector3(0, -15, 0), Vector3(2.6, 2.6, 2.6))
			_add_part(root, FT_DIR + "fountain-round.glb", Vector3(0, 0.25, 1.8), Vector3.ZERO, Vector3(1.6, 1.6, 1.6))
		"fishery", "drydock":
			_add_box(root, Vector3(5.6, 0.35, 4.0), Vector3(0, 0.18, 0), Color(0.49, 0.36, 0.23), "dock")
			var wheel := _add_part(root, FT_DIR + "watermill.glb", Vector3(2.2, 1.8, 0), Vector3.ZERO, Vector3(2.0, 2.0, 2.0))
			if wheel != null:
				_spinners.append(wheel)
			_add_box(root, Vector3(3.4, 2.6, 3.0), Vector3(-0.6, 1.5, 0), Color(0.62, 0.49, 0.34), "dock_shed")
			_add_part(root, FT_DIR + "roof-gable.glb", Vector3(-0.6, 2.8, 0), Vector3.ZERO, Vector3(3.4, 2.8, 3.2))
		"sawmill", "granary", "apiary", "stable", "armory":
			_add_box(root, Vector3(5.4, 0.25, 4.6), Vector3(0, 0.12, 0), Color(0.48, 0.42, 0.34), "pad")
			_add_box(root, Vector3(4.6, 2.8, 3.6), Vector3(0, 1.55, 0), Color(0.58, 0.44, 0.28) if id != "armory" else Color(0.50, 0.50, 0.54), "barn_" + id)
			_add_part(root, FT_DIR + "roof-gable.glb", Vector3(0, 2.95, 0), Vector3.ZERO, Vector3(4.4, 3.0, 3.8))
			_add_part(root, FT_DIR + "cart-high.glb", Vector3(2.7, 0.2, 1.5), Vector3(0, -40, 0), Vector3(2.2, 2.2, 2.2))
		"quarry", "iron_mine", "saltworks":
			var tone := {"quarry": Color(0.70, 0.68, 0.63), "iron_mine": Color(0.48, 0.33, 0.25), "saltworks": Color(0.93, 0.93, 0.90)}[id] as Color
			_add_cyl(root, 3.9, 4.3, 0.3, Vector3(0, 0.12, 0), tone.darkened(0.15), "pit_" + id, 9)
			for k in 5:
				var a := k * 1.25 + 0.4
				_add_box(root, Vector3(1.3, 0.8 + 0.25 * (k % 3), 1.1), Vector3(cos(a) * 2.7, 0.55, sin(a) * 2.7), tone, "ore_" + id)
			_add_box(root, Vector3(2.4, 2.0, 2.0), Vector3(-0.4, 1.2, -0.6), Color(0.50, 0.38, 0.25), "shed_wood")
			_add_part(root, FT_DIR + "roof-gable.glb", Vector3(-0.4, 2.2, -0.6), Vector3.ZERO, Vector3(2.7, 2.2, 2.3))
			_add_part(root, FT_DIR + "cart.glb", Vector3(1.6, 0.25, 1.4), Vector3(0, 30, 0), Vector3(2.0, 2.0, 2.0))
		"barracks", "garrison", "archery_range", "war_college":
			_add_box(root, Vector3(6.2, 0.3, 6.2), Vector3(0, 0.15, 0), Color(0.50, 0.48, 0.44), "pad")
			_add_part(root, CS_DIR + "tower-square-base.glb", Vector3(0, 0.25, 0), Vector3.ZERO, Vector3(4.4, 3.0, 4.4))
			_add_part(root, CS_DIR + "tower-square-roof.glb", Vector3(0, 3.24, 0), Vector3.ZERO, Vector3(4.5, 2.2, 4.5))
			_add_part(root, CS_DIR + "flag-banner-long.glb", Vector3(2.6, 0.2, 2.6), Vector3.ZERO, Vector3(2.4, 2.4, 2.4))
		"walls":
			_add_part(root, CS_DIR + "wall.glb", Vector3(0, 0, 0), Vector3.ZERO, Vector3(6.0, 3.4, 2.2))
		"watchtower", "lighthouse":
			_add_part(root, CS_DIR + "tower-hexagon-base.glb", Vector3(0, 0, 0), Vector3.ZERO, Vector3(3.0, 3.2, 3.0))
			_add_part(root, CS_DIR + "tower-hexagon-mid.glb", Vector3(0, 4.15, 0), Vector3.ZERO, Vector3(2.9, 3.2, 2.9))
			_add_part(root, CS_DIR + "tower-hexagon-roof.glb", Vector3(0, 5.58, 0), Vector3.ZERO, Vector3(3.0, 3.2, 3.0))
			if id == "lighthouse":
				var beacon := _add_cyl(root, 0.65, 0.65, 1.0, Vector3(0, 6.4, 0), Color(1.0, 0.88, 0.45), "beacon", 8)
				if beacon.mesh != null and beacon.mesh.material is StandardMaterial3D:
					var bm := (beacon.mesh.material as StandardMaterial3D)
					bm.emission_enabled = true
					bm.emission = Color(1.0, 0.82, 0.35)
					bm.emission_energy_multiplier = 2.5
		"siege_workshop":
			_add_box(root, Vector3(6.5, 0.25, 6.5), Vector3(0, 0.12, 0), Color(0.47, 0.40, 0.32), "pad")
			_add_part(root, CS_DIR + "siege-trebuchet.glb", Vector3(-1.4, 0.9, 0), Vector3(0, 25, 0), Vector3(1.8, 1.8, 1.8))
			_add_part(root, CS_DIR + "siege-catapult.glb", Vector3(2.0, 0.4, 1.2), Vector3(0, -15, 0), Vector3(1.8, 1.8, 1.8))
		"chapel", "temple", "monastery", "cathedral", "shrine":
			var tall := 1.65 if id == "cathedral" else (1.3 if id == "temple" or id == "monastery" else 1.0)
			_add_box(root, Vector3(5.8, 0.35, 6.8), Vector3(0, 0.18, 0), Color(0.58, 0.56, 0.52), "stone_pad")
			_add_box(root, Vector3(4.2, 4.0 * tall, 5.4), Vector3(0, 2.15 * tall, 0), Color(0.84, 0.81, 0.75), "marble_" + id)
			_add_part(root, CS_DIR + "tower-square-top-roof-high.glb", Vector3(0, 4.0 * tall, 1.4), Vector3.ZERO, Vector3(2.5, 2.8 * tall, 2.5))
			_add_part(root, FT_DIR + "roof-high-gable.glb", Vector3(0, 4.05 * tall, -0.5), Vector3(0, 90, 0), Vector3(4.9, 2.9, 4.4))
		"observatory":
			_add_part(root, CS_DIR + "tower-hexagon-base.glb", Vector3(0, 0, 0), Vector3.ZERO, Vector3(3.2, 3.2, 3.2))
			var dome := MeshInstance3D.new()
			var sp := SphereMesh.new()
			sp.radius = 1.9
			sp.height = 3.0
			sp.material = _mat("obs_dome", Color(0.32, 0.48, 0.70), 0.35)
			dome.mesh = sp
			dome.position = Vector3(0, 4.7, 0)
			root.add_child(dome)
		"town_hall", "courthouse", "school", "library", "hospital":
			_add_box(root, Vector3(6.2, 0.35, 5.6), Vector3(0, 0.18, 0), Color(0.56, 0.54, 0.49), "civic_pad")
			_add_box(root, Vector3(5.2, 4.0, 4.4), Vector3(0, 2.2, 0), Color(0.82, 0.78, 0.70), "civic_wall")
			_add_part(root, CS_DIR + "tower-square-roof.glb", Vector3(0, 4.2, 0), Vector3.ZERO, Vector3(5.2, 3.0, 4.6))
			_add_part(root, FT_DIR + "banner-red.glb", Vector3(2.2, 0.4, 2.6), Vector3.ZERO, Vector3(2.2, 2.2, 2.2))
		"monument":
			_add_cyl(root, 3.2, 3.8, 0.8, Vector3(0, 0.4, 0), Color(0.62, 0.60, 0.55), "mon_base", 8)
			_add_cyl(root, 0.4, 1.3, 9.0, Vector3(0, 5.2, 0), Color(0.88, 0.84, 0.76), "mon_obelisk", 4)
		"park":
			_add_cyl(root, 4.2, 4.4, 0.2, Vector3(0, 0.1, 0), Color(0.29, 0.56, 0.25), "park_lawn", 12)
			_add_part(root, FT_DIR + "fountain-round.glb", Vector3(0, 0.2, 0), Vector3.ZERO, Vector3(1.8, 1.8, 1.8))
			_add_part(root, FT_DIR + "tree.glb", Vector3(-2.6, 0.1, -2.0), Vector3.ZERO, Vector3(2.0, 2.0, 2.0))
			_add_part(root, FT_DIR + "tree-high.glb", Vector3(2.6, 0.1, 1.8), Vector3.ZERO, Vector3(2.0, 2.0, 2.0))
		_:
			_add_box(root, Vector3(4.0, 3.0, 4.0), Vector3(0, 1.5, 0), Color(0.72, 0.62, 0.45), "default_wall")
			_add_part(root, FT_DIR + "roof-gable.glb", Vector3(0, 3.0, 0), Vector3.ZERO, Vector3(3.8, 3.0, 3.8))
	return root
