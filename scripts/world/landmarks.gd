extends Node3D
## Resource deposits and sites to discover, as they stand on the island.

signal discovered(site: Dictionary)

const Atlas := preload("res://scripts/world/gen/atlas.gd")
const KitMesh := preload("res://scripts/world/kit_mesh.gd")
const CS := "res://assets/models/kenney_castle/"
const FT := "res://assets/models/kenney_fantasy_town/"
const FIND_RADIUS := 26.0
const FIND_ZOOM := 130.0 # The player has to actually look.
const ORE := {"stone": Color(0.72, 0.70, 0.66), "iron": Color(0.52, 0.30, 0.20), "salt": Color(0.95, 0.94, 0.90)}

var _terrain: Node3D
var _camera: Camera3D
var _wait := 0.0

func setup(terrain: Node3D, camera: Camera3D) -> void:
	_terrain = terrain
	_camera = camera

func rebuild() -> void:
	for child in get_children():
		child.free()
	var atlas: Atlas = _terrain.get("atlas")
	for d in atlas.deposits:
		_add("Deposit_" + str(d["kind"]), _outcrop(d), d["at"])
	for site in atlas.sites:
		_add(str(site["id"]), _site_parts(str(site["kind"])), site["at"])

func _add(label: String, parts: Array, at: Vector2) -> void:
	var node := MeshInstance3D.new()
	node.name = label
	node.mesh = KitMesh.merge(parts)
	node.position = _ground(at)
	node.visibility_range_end = 520.0
	add_child(node, true)
	_terrain.call("clear_vegetation", node.position, 7.0)

func _ground(at: Vector2) -> Vector3:
	return Vector3(at.x, _terrain.call("ground_height", at.x, at.y), at.y)

## Boulders ringing the deposit, leaving its middle free to build on.
func _outcrop(d: Dictionary) -> Array:
	var at: Vector2 = d["at"]
	var base: float = _ground(at).y
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(at)
	var parts: Array = []
	for k in 11:
		var p := Vector2.from_angle(k * TAU / 11.0 + rng.randf_range(-0.2, 0.2)) * rng.randf_range(7.5, 12.5)
		var y: float = _ground(at + p).y - base
		var s := rng.randf_range(1.6, 4.2)
		var tall: float = 0.25 if d["kind"] == "salt" else rng.randf_range(0.7, 1.2)
		var colour: Color = ORE[d["kind"]]
		parts.append([CS + ("rocks-large.glb" if k % 3 else "rocks-small.glb"),
				KitMesh.at(Vector3(p.x, y - 0.15, p.y), Vector3(s, s * tall, s), rng.randf() * TAU), colour if k % 2 else colour.darkened(0.16)])
	return parts

func _site_parts(kind: String) -> Array:
	var grey := Color(0.60, 0.59, 0.55)
	var parts: Array = []
	match kind:
		"ruin":
			parts.append([CS + "tower-square-mid-open.glb", KitMesh.at(Vector3(0, -0.4, 0), Vector3(5, 3.6, 5)), grey])
			parts.append([CS + "tower-square-arch.glb", KitMesh.at(Vector3(5.6, -0.3, 1.0), Vector3(3.6, 3.2, 3.6), 0.2), grey.darkened(0.1)])
			parts.append([CS + "wall-half.glb", KitMesh.at(Vector3(-5.0, -0.5, 1.2), Vector3(4.0, 2.6, 3.0), 0.25), grey])
			for k in 5:
				parts.append([grey, KitMesh.at(Vector3(cos(k * 2.1) * 5.5, 0.2, sin(k * 2.1) * 5.0), Vector3(1.1, 0.7, 0.8), k)])
		"stones":
			for k in 9:
				var a := k * TAU / 9.0
				parts.append([grey.darkened(0.06 * (k % 3)), Transform3D(Basis(Vector3.UP, a) * Basis(Vector3.RIGHT, 0.08 * (k % 3 - 1)).scaled_local(Vector3(0.7, 3.4 + (k % 4) * 0.4, 1.3)), Vector3(cos(a) * 5.0, 1.3, sin(a) * 5.0))])
			parts.append([grey, KitMesh.at(Vector3(0, 0.3, 0), Vector3(2.4, 0.7, 1.4), 0.6)])
		"wreck":
			var wood := Color(0.37, 0.27, 0.18)
			var lean := Basis(Vector3.FORWARD, 0.45)
			parts.append([wood, Transform3D(lean.scaled_local(Vector3(3.2, 1.8, 9.0)), Vector3(0, 0.5, 0))])
			for k in 6:
				parts.append([wood.darkened(0.2), Transform3D(lean.scaled_local(Vector3(0.25, 3.2, 0.3)), Vector3(1.3 if k % 2 == 0 else -1.5, 1.9, k * 1.5 - 3.8))])
			parts.append([wood, Transform3D(Basis(Vector3.FORWARD, 1.1).scaled_local(Vector3(0.3, 8.0, 0.3)), Vector3(3.6, 1.6, 0.5))])
			parts.append([Color(0.80, 0.76, 0.66), Transform3D(Basis(Vector3.FORWARD, 1.4).scaled_local(Vector3(0.1, 3.6, 3.0)), Vector3(4.6, 0.7, 0.6))])
		"barrow":
			for k in 4:
				parts.append([Color(0.36, 0.48, 0.24).darkened(k * 0.03), KitMesh.at(Vector3(0, 0.3 + k * 0.8, 0), Vector3(11.0 - k * 2.6, 0.9, 8.5 - k * 2.0), k * 0.4)])
			parts.append([grey, KitMesh.at(Vector3(0, 1.2, 4.4), Vector3(2.6, 2.6, 0.7))])
			parts.append([Color(0.12, 0.10, 0.09), KitMesh.at(Vector3(0, 1.0, 4.72), Vector3(1.3, 1.9, 0.2))])
		"camp":
			parts.append([Color(0.70, 0.60, 0.44), Transform3D(Basis(Vector3.FORWARD, 0.65).scaled_local(Vector3(0.15, 3.6, 4.0)), Vector3(-1.1, 1.3, 0))])
			parts.append([Color(0.64, 0.54, 0.40), Transform3D(Basis(Vector3.FORWARD, -0.65).scaled_local(Vector3(0.15, 3.6, 4.0)), Vector3(1.1, 1.3, 0))])
			parts.append([FT + "cart.glb", KitMesh.at(Vector3(4.2, 0, -1.0), Vector3.ONE * 2.2, 0.7)])
			parts.append([FT + "fence.glb", KitMesh.at(Vector3(-4.5, 0, 2.0), Vector3.ONE * 2.4, 0.3)])
			for k in 5:
				parts.append([grey.darkened(0.3), KitMesh.at(Vector3(cos(k * 1.26) * 0.8, 0.15, 4.2 + sin(k * 1.26) * 0.8), Vector3.ONE * 0.4, k)])
		"cairn":
			for k in 6:
				parts.append([ORE["iron"].lerp(grey, k / 6.0), KitMesh.at(Vector3(sin(k * 2.0) * 0.2, 0.3 + k * 0.6, 0), Vector3(3.4 - k * 0.5, 0.7, 3.0 - k * 0.42), k * 0.7)])
	return parts

# ───────── Discovery ─────────

func _process(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0 or _camera == null or bool(_camera.get("auto_orbit")):
		return
	_wait = 0.25
	if float(_camera.get("distance")) <= FIND_ZOOM:
		look_at_spot(_camera.get("target"))

## Finds an undiscovered site near a spot the player is looking at.
func look_at_spot(at: Vector3) -> void:
	var atlas: Atlas = _terrain.get("atlas")
	if atlas == null:
		return
	for site in atlas.sites:
		if not Game.story_flags.has(site["id"]) and (site["at"] as Vector2).distance_to(Vector2(at.x, at.z)) < FIND_RADIUS:
			Game.story_flags[site["id"]] = true
			for key: String in site["reward"]:
				Game.resources[key]["stock"] = Game.get_stock(key) + float(site["reward"][key])
			Game.resources_changed.emit()
			discovered.emit(site)
			return
