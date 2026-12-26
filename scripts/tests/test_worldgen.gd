extends SceneTree
## World generation (pure data): legacy reproduction, island shape, hydrology.

const SECTIONS := 6
const SEEDS := [1, 12345, 999999]
var _fails := 0
var _sections := 0
var _gen: GDScript
var _field: GDScript
var _worlds: Dictionary = {}

func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		printerr("FAIL: ", what)

func _init() -> void:
	_gen = load("res://scripts/world/gen/world_generator.gd")
	_field = load("res://scripts/world/gen/height_field.gd")
	_legacy()
	for s: int in SEEDS:
		_worlds[s] = _gen.generate(s, "medium", 2)
	_sizes()
	_shape()
	_rivers()
	_water()
	_surfaces()
	if _sections != SECTIONS:
		_fails += 1
		printerr("FAIL: only %d of %d sections completed" % [_sections, SECTIONS])
	if _fails > 0:
		printerr("WORLDGEN: %d failures" % _fails)
		quit(1)
		return
	print("OK: worldgen (legacy, sizes, island shape, rivers, water, surfaces)")
	quit(0)

## Heights captured from the previous release's terrain.gd for seed 12345.
func _legacy() -> void:
	var w: RefCounted = _gen.generate(12345, "huge", 1)
	_check(w.field.size == 160 and w.field.spacing == 4.0, "legacy grid ignores territory size")
	for g in [[0, 0, -9.9], [5, 9, 2.208260], [40, 40, 2.922577], [80, 80, 3.6], [100, 23, -1.167492],
			[140, 150, 0.207526], [159, 159, -11.392991], [79, 12, -0.657809], [12, 80, 6.148642], [66, 92, -4.763620]]:
		var at: Vector2 = w.field.vertex_position(g[0], g[1])
		_check(absf(w.field.height(at.x, at.y) - g[2]) < 0.001, "legacy height at %d,%d" % [g[0], g[1]])
	_check(w.rivers.is_empty() and w.field.is_water(317.0, 317.0), "legacy sea, no rivers")
	_sections += 1

func _sizes() -> void:
	for pair in [["small", 768.0], ["medium", 1024.0], ["large", 1280.0], ["huge", 1536.0]]:
		var started := Time.get_ticks_msec()
		var w: RefCounted = _gen.generate(7, pair[0], 2)
		var took := Time.get_ticks_msec() - started
		print("  %s generated in %d ms" % [pair[0], took])
		_check(w.field.half * 2.0 == pair[1], "%s is %d m" % [pair[0], pair[1]])
		_check(took < 6000, "%s generates in time" % pair[0])
	var again: RefCounted = _gen.generate(12345, "medium", 2)
	_check(again.field.heights == _worlds[12345].field.heights, "same seed, same land")
	_check(again.field.water == _worlds[12345].field.water, "same seed, same water")
	_check(_worlds[1].field.heights != _worlds[12345].field.heights, "seeds differ")
	_sections += 1

func _shape() -> void:
	for s: int in SEEDS:
		var f: RefCounted = _worlds[s].field
		var n: int = f.size
		var border_dry := 0
		for i in n:
			for v in [f.heights[i], f.heights[(n - 1) * n + i], f.heights[i * n], f.heights[i * n + n - 1]]:
				if v > _field.SEA_Y - 1.0:
					border_dry += 1
		_check(border_dry == 0, "seed %d: sea on every edge (%d dry)" % [s, border_dry])
		var land := 0
		var top := -INF
		for v: float in f.heights:
			if v > _field.SEA_Y:
				land += 1
			top = maxf(top, v)
		var share: float = float(land) / f.heights.size()
		_check(share > 0.2 and share < 0.65, "seed %d: land share %.2f" % [s, share])
		_check(top > 28.0, "seed %d: has mountains (%.1f)" % [s, top])
		for a in 16:
			for r in [0.0, 12.0, 24.0]:
				var p: Vector2 = Vector2.from_angle(TAU * a / 16.0) * float(r)
				_check(absf(f.height(p.x, p.y) - 3.6) < 0.05 and not f.is_water(p.x, p.y), "seed %d: flat dry capital" % s)
	var f0: RefCounted = _worlds[1].field
	var mid: Vector2 = f0.vertex_position(40, 60)
	_check(is_equal_approx(f0.height(mid.x, mid.y), f0.heights[60 * f0.size + 40]), "sample at a vertex")
	_check(is_equal_approx(f0.height(-99999.0, -99999.0), f0.heights[0]), "outside clamps")
	_sections += 1

func _rivers() -> void:
	for s: int in SEEDS:
		var w: RefCounted = _worlds[s]
		_check(w.rivers.size() >= 2, "seed %d: %d rivers" % [s, w.rivers.size()])
		for river: Dictionary in w.rivers:
			var pts: PackedVector3Array = river["points"]
			_check(pts.size() >= 4 and pts.size() == (river["widths"] as PackedFloat32Array).size(), "river data")
			var rises := 0
			var near_capital := 0
			for i in pts.size():
				if i > 0 and pts[i].y > pts[i - 1].y + 0.01:
					rises += 1
				if Vector2(pts[i].x, pts[i].z).length() < 45.0:
					near_capital += 1
			_check(rises == 0, "seed %d: water never flows uphill (%d)" % [s, rises])
			_check(near_capital == 0, "seed %d: rivers avoid the capital" % s)
			var last: Vector3 = pts[pts.size() - 1]
			_check(w.field.is_water(last.x, last.z), "seed %d: river ends in water" % s)
			_check(pts[0].y > last.y + 1.0, "river starts higher than it ends")
		# A river that does not reach a lake or the sea must meet another river.
		for k in w.rivers.size():
			var pts: PackedVector3Array = w.rivers[k]["points"]
			var last: Vector3 = pts[pts.size() - 1]
			if last.y <= _field.SEA_Y + 0.01:
				continue
			var nearest := INF
			for j in w.rivers.size():
				if j != k:
					for q: Vector3 in (w.rivers[j]["points"] as PackedVector3Array):
						nearest = minf(nearest, Vector2(q.x - last.x, q.z - last.z).length())
			_check(nearest < 4.0, "seed %d: river %d joins (%.1f m short)" % [s, k, nearest])
	_sections += 1

func _water() -> void:
	for s: int in SEEDS:
		var w: RefCounted = _worlds[s]
		var f: RefCounted = w.field
		_check(f.water_level(f.half - 1.0, 0.0) == _field.SEA_Y, "seed %d: open sea level" % s)
		var raised := 0
		for i in f.heights.size():
			if f.water[i] > _field.SEA_Y + 1.0 and f.heights[i] < _field.SEA_Y - 2.5:
				raised += 1
		_check(raised == 0, "seed %d: no water stacked above the sea (%d)" % [s, raised])
		var high := 0
		var open_sides := 0
		for i in f.heights.size():
			if f.water[i] <= _field.SEA_Y + 0.6:
				continue
			high += 1
			for n: int in [i - 1, i + 1, i - f.size, i + f.size]:
				if f.water[n] <= _field.NO_WATER and f.heights[n] < f.water[i] - 1.2:
					open_sides += 1
					break
		_check(open_sides <= high * 0.02, "seed %d: water has banks (%d open of %d)" % [s, open_sides, high])
		for lake: Dictionary in w.lakes:
			_check(lake["cells"] < 2500, "seed %d: lake fills its basin, not the map (%d)" % [s, lake["cells"]])
		var mid_wet := 0
		var checked := 0
		for river: Dictionary in w.rivers:
			var pts: PackedVector3Array = river["points"]
			for i in range(1, pts.size() - 1):
				checked += 1
				if f.depth(pts[i].x, pts[i].z) > 0.05:
					mid_wet += 1
		_check(mid_wet >= checked * 0.9, "seed %d: river beds hold water (%d/%d)" % [s, mid_wet, checked])
	_sections += 1

func _surfaces() -> void:
	var seen: Dictionary = {}
	for s: int in SEEDS:
		var f: RefCounted = _worlds[s].field
		var step := 12
		for z in range(0, f.size, step):
			for x in range(0, f.size, step):
				var p: Vector2 = f.vertex_position(x, z)
				seen[f.surface(p.x, p.y)] = true
	for kind in ["water", "sand", "grass", "forest", "rock", "snow"]:
		_check(seen.has(_field.SURFACES.find(kind)), "surface appears: " + kind)
	_sections += 1
