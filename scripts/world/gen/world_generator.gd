extends RefCounted
## Deterministic world from a seed. Version 1 reproduces the original terrain so
## old kingdoms keep their land; version 2 is the island with hydrology.

const HeightField := preload("res://scripts/world/gen/height_field.gd")
const SPACING := 4.0
const SIZES := {"small": 768.0, "medium": 1024.0, "large": 1280.0, "huge": 1536.0}
const CAPITAL_Y := 3.6
const CAPITAL_RADIUS := 42.0
## Hydrology runs on every second vertex; rivers are carved at full detail.
const COARSE := 2

class World extends RefCounted:
	var version := 2
	var field: RefCounted
	var rivers: Array[Dictionary] = [] # {points: PackedVector3Array, widths: PackedFloat32Array}
	var lakes: Array[Dictionary] = [] # {center: Vector3, cells: int}
	var waterfalls := PackedVector3Array()
	var peaks := PackedVector3Array()

static func generate(seed_value: int, territory: String, version: int) -> World:
	var world := World.new()
	world.version = version
	var actual_seed: int = seed_value if seed_value != 0 else 42077
	if version <= 1:
		_legacy(world, actual_seed)
	else:
		_land(world, actual_seed, SIZES.get(territory, SIZES["medium"]))
		_hydrology(world)
		_flood_sea(world.field)
		_raise_banks(world.field)
		_find_peaks(world)
	return world

static func _noise(noise_seed: int, frequency: float, octaves: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = noise_seed
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = frequency
	n.fractal_octaves = octaves
	return n

# ───────── Version 1: the original island ─────────

static func _legacy(world: World, seed_value: int) -> void:
	var height_noise := _noise(seed_value, 0.011, 5)
	height_noise.fractal_gain = 0.48
	height_noise.domain_warp_enabled = true
	height_noise.domain_warp_amplitude = 22.0
	var moisture_noise := _noise(seed_value + 1013, 0.009, 5)
	var detail_noise := _noise(seed_value + 3037, 0.045, 5)
	var f := HeightField.new(160, SPACING)
	f.snow_line = 0.52 * 18.0
	for gz in f.size:
		for gx in f.size:
			var at: Vector2 = f.vertex_position(gx, gz)
			var h: float = height_noise.get_noise_2d(gx, gz) + detail_noise.get_noise_2d(gx, gz) * 0.05
			var dist := at.length()
			if dist < CAPITAL_RADIUS * 2.1:
				var t := clampf((dist - CAPITAL_RADIUS * 0.65) / (CAPITAL_RADIUS * 1.45), 0.0, 1.0)
				h = lerpf(0.2, h, t * t * (3.0 - 2.0 * t))
			var edge := maxf(absf(at.x), absf(at.y)) / f.half
			if edge > 0.72:
				var et := clampf((edge - 0.72) / 0.28, 0.0, 1.0)
				h -= et * et * 0.55
			var i: int = gz * f.size + gx
			f.heights[i] = clampf(h, -0.75, 0.95) * 18.0
			f.moisture[i] = moisture_noise.get_noise_2d(gx, gz)
	_flood_sea(f)
	world.field = f

static func _flood_sea(f: HeightField) -> void:
	for i in f.heights.size():
		if f.heights[i] < HeightField.SEA_Y:
			f.water[i] = maxf(f.water[i], HeightField.SEA_Y)

## Where raised water would meet lower dry ground, build up the bank.
static func _raise_banks(f: HeightField) -> void:
	for i in range(f.size, f.heights.size() - f.size):
		var level := f.water[i]
		if level <= HeightField.SEA_Y + 0.3:
			continue
		for n: int in [i - 1, i + 1, i - f.size, i + f.size]:
			if f.water[n] <= HeightField.NO_WATER and f.heights[n] < level + 0.15:
				f.heights[n] = level + 0.15

# ───────── Version 2: island ─────────

static func _land(world: World, seed_value: int, metres: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var coast := _noise(seed_value + 11, 1.0 / 230.0, 4)
	var cliffs := _noise(seed_value + 23, 1.0 / 190.0, 2)
	var hills := _noise(seed_value + 37, 1.0 / 130.0, 4)
	var detail := _noise(seed_value + 41, 1.0 / 34.0, 3)
	var ridge := _noise(seed_value + 53, 1.0 / 120.0, 4)
	ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	var wet := _noise(seed_value + 67, 1.0 / 260.0, 3)
	var bend := _noise(seed_value + 71, 1.0 / 150.0, 3)
	var f := HeightField.new(int(metres / SPACING) + 1, SPACING)

	# Ranges away from the capital: they feed the rivers.
	var massifs: Array[Vector4] = [] # x, z, width, height
	var axes: Array[Vector2] = [] # Half-length and direction of each range.
	var first_angle := rng.randf() * TAU
	for k in (2 if metres < 1200.0 else 3):
		var angle := first_angle + k * TAU / 2.6 + rng.randf_range(-0.3, 0.3)
		var at := Vector2.from_angle(angle) * f.half * rng.randf_range(0.34, 0.46)
		massifs.append(Vector4(at.x, at.y, f.half * rng.randf_range(0.11, 0.15), rng.randf_range(40.0, 52.0)))
		var along := Vector2.from_angle(angle + PI * 0.5 + rng.randf_range(-0.5, 0.5))
		axes.append(along * f.half * rng.randf_range(0.14, 0.24))

	for z in f.size:
		for x in f.size:
			var p: Vector2 = f.vertex_position(x, z)
			var from_centre := p.length()
			# The coast noise stays within ±0.16, so the map edge is always sea.
			var r: float = from_centre / f.half + clampf(coast.get_noise_2d(p.x, p.y) * 0.3, -0.16, 0.16)
			var cliffy: float = smoothstep(0.12, 0.3, cliffs.get_noise_2d(p.x, p.y))
			var seaward: float = lerpf(smoothstep(0.60, 0.82, r), smoothstep(0.715, 0.75, r), cliffy)
			var small: float = detail.get_noise_2d(p.x, p.y)
			# The interior stands higher, so water finds its way to the coast.
			var inland: float = clampf(1.0 - r / 0.75, 0.0, 1.0)
			var land: float = maxf(1.5, 2.2 + inland * 9.0 + hills.get_noise_2d(p.x, p.y) * 4.5 + small * 0.9)
			land += cliffy * smoothstep(0.55, 0.7, r) * 5.0
			var crags: float = 0.72 + 0.28 * clampf(ridge.get_noise_2d(p.x, p.y), -1.0, 1.0)
			var warped: Vector2 = p + Vector2(bend.get_noise_2d(p.x, p.y), bend.get_noise_2d(p.y + 517.0, p.x)) * 70.0
			for k in massifs.size():
				var m := massifs[k]
				var centre := Vector2(m.x, m.y)
				var spine: Vector2 = Geometry2D.get_closest_point_to_segment(warped, centre - axes[k], centre + axes[k])
				var d: float = warped.distance_to(spine) / m.z
				if d < 2.2:
					# The spine dips into saddles between its summits.
					var summit: float = 0.82 + 0.18 * cos(spine.distance_to(centre) / m.z * 3.0)
					land += m.w * exp(-d * d * 1.5) * crags * summit
			var h: float = lerpf(land, -10.0 + small * 1.5, seaward)
			h = lerpf(CAPITAL_Y, h, smoothstep(CAPITAL_RADIUS * 0.65, CAPITAL_RADIUS * 2.1, from_centre))
			var i: int = z * f.size + x
			f.heights[i] = h
			f.moisture[i] = wet.get_noise_2d(p.x, p.y) * 1.6
	world.field = f

# ───────── Hydrology ─────────

static func _hydrology(world: World) -> void:
	var f: HeightField = world.field
	var m: int = (f.size - 1) / COARSE + 1
	var cells := m * m
	var ground := PackedFloat32Array()
	var route := PackedFloat32Array() # Ground, raised around the capital so water goes round.
	ground.resize(cells)
	route.resize(cells)
	for z in m:
		for x in m:
			var i := z * m + x
			ground[i] = f.heights[z * COARSE * f.size + x * COARSE]
			var from_centre := f.vertex_position(x * COARSE, z * COARSE).length()
			route[i] = ground[i] + (60.0 if from_centre < 75.0 else 0.0)

	# Priority flood from the map edge: every cell gets a downhill way out, and
	# `filled` rises above the ground wherever water would pool.
	var filled := PackedFloat32Array()
	var parent := PackedInt32Array()
	var seen := PackedByteArray()
	filled.resize(cells)
	parent.resize(cells)
	parent.fill(-1)
	seen.resize(cells)
	var heap: Array[Vector2] = [] # (level, cell)
	var order := PackedInt32Array()
	for k in m:
		for i: int in [k, (m - 1) * m + k, k * m, k * m + m - 1]:
			if seen[i] == 0:
				seen[i] = 1
				filled[i] = route[i]
				_push(heap, Vector2(filled[i], i))
	while not heap.is_empty():
		var cell := int(_pop(heap).y)
		order.append(cell)
		var cx := cell % m
		var cz := cell / m
		for dz in [-1, 0, 1]:
			for dx in [-1, 0, 1]:
				var nx: int = cx + dx
				var nz: int = cz + dz
				if nx < 0 or nz < 0 or nx >= m or nz >= m:
					continue
				var next := nz * m + nx
				if seen[next] != 0:
					continue
				seen[next] = 1
				parent[next] = cell
				filled[next] = maxf(route[next], filled[cell] + 0.002)
				_push(heap, Vector2(filled[next], next))

	var flow := PackedFloat32Array()
	flow.resize(cells)
	for i in cells:
		var dry_capital := f.vertex_position((i % m) * COARSE, (i / m) * COARSE).length() < 80.0
		flow[i] = 0.0 if dry_capital or ground[i] <= HeightField.SEA_Y else 1.0
	for k in range(order.size() - 1, -1, -1):
		var cell := order[k]
		if parent[cell] >= 0:
			flow[parent[cell]] += flow[cell]

	var threshold := 150.0
	var paths := _trace(m, ground, filled, flow, parent, threshold)
	while paths.size() < 3 and threshold > 30.0:
		threshold *= 0.7
		paths = _trace(m, ground, filled, flow, parent, threshold)
	for path: PackedInt32Array in paths:
		_carve(world, m, path, filled, flow)
	_lakes(world, m, ground, filled)

## River courses as coarse cell paths, longest first. A tributary ends on the
## cell where it joins an earlier one.
static func _trace(m: int, ground: PackedFloat32Array, filled: PackedFloat32Array, flow: PackedFloat32Array, parent: PackedInt32Array, threshold: float) -> Array[PackedInt32Array]:
	var fed := PackedByteArray()
	fed.resize(m * m)
	var river := PackedByteArray()
	river.resize(m * m)
	for i in m * m:
		if flow[i] >= threshold and ground[i] > HeightField.SEA_Y:
			river[i] = 1
	for i in m * m:
		if river[i] == 1 and parent[i] >= 0:
			fed[parent[i]] = 1
	var sources: Array[PackedInt32Array] = []
	for i in m * m:
		if river[i] == 1 and fed[i] == 0:
			var path := PackedInt32Array()
			var cell := i
			while cell >= 0:
				path.append(cell)
				if ground[cell] <= HeightField.SEA_Y and filled[cell] <= HeightField.SEA_Y + 0.5:
					break
				cell = parent[cell]
			sources.append(path)
	sources.sort_custom(func(a: PackedInt32Array, b: PackedInt32Array) -> bool: return a.size() > b.size())
	var used := PackedByteArray()
	used.resize(m * m)
	var out: Array[PackedInt32Array] = []
	for full in sources:
		var path := PackedInt32Array()
		for cell in full:
			path.append(cell)
			if used[cell] == 1:
				break
		# A course with no real fall is a ditch, not a river.
		var fall: float = filled[path[0]] - maxf(filled[path[path.size() - 1]], HeightField.SEA_Y + 0.35)
		if path.size() >= 5 and fall > 1.5:
			out.append(path)
			for cell in path:
				used[cell] = 1
	return out

static func _carve(world: World, m: int, path: PackedInt32Array, filled: PackedFloat32Array, flow: PackedFloat32Array) -> void:
	var f: HeightField = world.field
	var points := PackedVector3Array()
	var widths := PackedFloat32Array()
	for cell in path:
		var at: Vector2 = f.vertex_position((cell % m) * COARSE, (cell / m) * COARSE)
		# Flood levels fall strictly downstream, so the surface never climbs.
		var y: float = maxf(HeightField.SEA_Y, filled[cell] - 0.35)
		points.append(Vector3(at.x, y, at.y))
		widths.append(clampf(4.0 + sqrt(flow[cell]) * 0.28, 4.0, 15.0))
	_meander(points, widths)
	# Each vertex follows the nearest stretch of river only, so the banks come
	# out as one smooth contour however the course bends.
	var nearest: Dictionary = {} # vertex -> Vector3(distance past the bank, surface, bed depth)
	const REACH := 9.0
	for k in points.size() - 1:
		var a := Vector2(points[k].x, points[k].z)
		var b := Vector2(points[k + 1].x, points[k + 1].z)
		var half_width: float = maxf(widths[k] * 0.5, 4.2)
		var outer: float = half_width + REACH
		var x0: int = maxi(0, int((minf(a.x, b.x) - outer + f.half) / f.spacing))
		var x1: int = mini(f.size - 1, int((maxf(a.x, b.x) + outer + f.half) / f.spacing) + 1)
		var z0: int = maxi(0, int((minf(a.y, b.y) - outer + f.half) / f.spacing))
		var z1: int = mini(f.size - 1, int((maxf(a.y, b.y) + outer + f.half) / f.spacing) + 1)
		for z in range(z0, z1 + 1):
			for x in range(x0, x1 + 1):
				var p: Vector2 = f.vertex_position(x, z)
				var along: float = clampf((p - a).dot(b - a) / maxf((b - a).length_squared(), 0.001), 0.0, 1.0)
				var past: float = p.distance_to(a.lerp(b, along)) - half_width
				var i: int = z * f.size + x
				if past < REACH and (not nearest.has(i) or past < (nearest[i] as Vector3).x):
					nearest[i] = Vector3(past, lerpf(points[k].y, points[k + 1].y, along), 1.1 + widths[k] * 0.09)
		if points[k].y - points[k + 1].y > 2.6:
			world.waterfalls.append(points[k].lerp(points[k + 1], 0.5))
	for i: int in nearest:
		var past: float = nearest[i].x
		var surface: float = nearest[i].y
		var natural: float = f.heights[i]
		var profile: float = surface + maxf(past * 0.5, -nearest[i].z)
		f.moisture[i] = maxf(f.moisture[i], 0.55 * (1.0 - smoothstep(0.0, REACH, past)))
		if past <= 0.0:
			f.heights[i] = minf(natural, profile)
			f.water[i] = maxf(f.water[i], surface)
			continue
		# Leave the sea and other rivers' beds alone.
		if natural < surface and (f.water[i] > HeightField.NO_WATER or surface < HeightField.SEA_Y + 0.3):
			continue
		f.heights[i] = lerpf(profile, maxf(natural, surface + 0.2), smoothstep(0.0, REACH, past))
	world.rivers.append({"points": points, "widths": widths})

## Bends a course and rounds its corners. The offset depends only on position,
## so a tributary still meets the river it joins. Heights are only ever
## averaged, so the water still never climbs.
static func _meander(points: PackedVector3Array, widths: PackedFloat32Array) -> void:
	var wander := _noise(8713, 1.0 / 46.0, 2)
	for k in points.size():
		var p := points[k]
		points[k] += Vector3(wander.get_noise_2d(p.x, p.z), 0.0, wander.get_noise_2d(p.z + 311.0, p.x)) * 10.0
	for _round in 2:
		var smooth := PackedVector3Array([points[0]])
		var smooth_w := PackedFloat32Array([widths[0]])
		for k in points.size() - 1:
			for t: float in [0.25, 0.75]:
				smooth.append(points[k].lerp(points[k + 1], t))
				smooth_w.append(lerpf(widths[k], widths[k + 1], t))
		smooth.append(points[points.size() - 1])
		smooth_w.append(widths[widths.size() - 1])
		points.clear()
		points.append_array(smooth)
		widths.clear()
		widths.append_array(smooth_w)

static func _lakes(world: World, m: int, ground: PackedFloat32Array, filled: PackedFloat32Array) -> void:
	var f: HeightField = world.field
	var visited := PackedByteArray()
	visited.resize(m * m)
	var pooled := func(i: int) -> bool:
		if filled[i] - ground[i] < 1.0 or ground[i] <= HeightField.SEA_Y:
			return false
		return f.vertex_position((i % m) * COARSE, (i / m) * COARSE).length() > 80.0
	var pools: Array[PackedInt32Array] = []
	for start in m * m:
		if visited[start] != 0 or not pooled.call(start):
			continue
		var members := PackedInt32Array([start])
		visited[start] = 1
		var head := 0
		while head < members.size():
			var cell := members[head]
			head += 1
			for next: int in [cell - 1, cell + 1, cell - m, cell + m]:
				if next >= 0 and next < m * m and visited[next] == 0 and pooled.call(next):
					visited[next] = 1
					members.append(next)
		if members.size() >= 8:
			pools.append(members)
	pools.sort_custom(func(a: PackedInt32Array, b: PackedInt32Array) -> bool: return a.size() > b.size())
	var keep: int = 3 if f.size < 300 else 5
	for k in mini(keep, pools.size()):
		_fill_lake(world, m, pools[k], filled)

## Floods from the pool's cells across every vertex below the spill level.
static func _fill_lake(world: World, m: int, members: PackedInt32Array, filled: PackedFloat32Array) -> void:
	var f: HeightField = world.field
	var level: float = filled[members[0]]
	for cell in members:
		level = minf(level, filled[cell])
	level -= 0.35 # Level with the rivers running through it.
	var queue := PackedInt32Array()
	var wet: Dictionary = {}
	for cell in members:
		var i: int = (cell / m) * COARSE * f.size + (cell % m) * COARSE
		if f.heights[i] < level:
			wet[i] = true
			queue.append(i)
	var head := 0
	var centre := Vector3.ZERO
	while head < queue.size() and queue.size() < 2600:
		var i := queue[head]
		head += 1
		f.water[i] = maxf(f.water[i], level)
		f.moisture[i] = maxf(f.moisture[i], 0.6)
		var at: Vector2 = f.vertex_position(i % f.size, i / f.size)
		centre += Vector3(at.x, level, at.y)
		for next: int in [i - 1, i + 1, i - f.size, i + f.size]:
			if next >= 0 and next < f.heights.size() and not wet.has(next) and f.heights[next] < level \
					and f.heights[next] > HeightField.SEA_Y \
					# Ground past the spill point was flooded from a lower level:
					# it drains away and does not belong to this basin.
					and filled[roundi(float(next / f.size) / COARSE) * m + roundi(float(next % f.size) / COARSE)] >= level + 0.3 \
					# Nor does the river leaving the lake, once it drops away.
					and (f.water[next] <= HeightField.NO_WATER or f.water[next] >= level - 0.2) \
					and f.vertex_position(next % f.size, next / f.size).length() > 80.0:
				wet[next] = true
				queue.append(next)
	if head >= 12:
		world.lakes.append({"center": centre / head, "cells": head})

static func _find_peaks(world: World) -> void:
	var f: HeightField = world.field
	var found: Array[Vector3] = []
	for z in range(4, f.size - 4, 4):
		for x in range(4, f.size - 4, 4):
			var h := f.heights[z * f.size + x]
			if h > 24.0:
				var at: Vector2 = f.vertex_position(x, z)
				found.append(Vector3(at.x, h, at.y))
	found.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.y > b.y)
	for p in found:
		var apart := true
		for q in world.peaks:
			if Vector2(p.x - q.x, p.z - q.z).length() < 160.0:
				apart = false
				break
		if apart and world.peaks.size() < 4:
			world.peaks.append(p)

static func _push(heap: Array[Vector2], item: Vector2) -> void:
	heap.append(item)
	var i := heap.size() - 1
	while i > 0:
		var up := (i - 1) / 2
		if heap[up].x <= item.x:
			break
		heap[i] = heap[up]
		i = up
	heap[i] = item

static func _pop(heap: Array[Vector2]) -> Vector2:
	var top := heap[0]
	var last: Vector2 = heap.pop_back()
	var n := heap.size()
	if n == 0:
		return top
	var i := 0
	while true:
		var child := i * 2 + 1
		if child >= n:
			break
		if child + 1 < n and heap[child + 1].x < heap[child].x:
			child += 1
		if heap[child].x >= last.x:
			break
		heap[i] = heap[child]
		i = child
	heap[i] = last
	return top
