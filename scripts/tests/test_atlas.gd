extends SceneTree
## Places on the island: names, deposits, sites, rival islands, site bonuses.

const Generator := preload("res://scripts/world/gen/world_generator.gd")
const Atlas := preload("res://scripts/world/gen/atlas.gd")
const HeightField := preload("res://scripts/world/gen/height_field.gd")
const SECTIONS := 5
var _fails := 0
var _sections := 0

func _initialize() -> void:
	for s in [1, 12345, 999999, 77]:
		_world(s)
	_names()
	_expect(_sections == SECTIONS, "every section ran to the end (%d of %d)" % [_sections, SECTIONS])
	if _fails > 0:
		printerr("FAILED: %d atlas checks" % _fails)
		quit(1)
		return
	print("OK: atlas (names, deposits, sites, rivals, bonuses)")
	quit(0)

func _expect(ok: bool, msg: String) -> void:
	if not ok:
		printerr("FAIL: " + msg)
		_fails += 1

func _world(s: int) -> void:
	var w := Generator.generate(s, "medium", 2)
	var f: HeightField = w.field
	var a := Atlas.new(w, s, 4)
	var b := Atlas.new(w, s, 4)
	_expect(a.island_name == b.island_name and str(a.deposits) == str(b.deposits) and str(a.sites) == str(b.sites), "seed %d is deterministic" % s)
	for kind: String in ["stone", "iron", "salt"]:
		var found := a.deposits.filter(func(d: Dictionary) -> bool: return d["kind"] == kind)
		_expect(found.size() >= 1, "seed %d has %s" % [s, kind])
		for d: Dictionary in found:
			var at: Vector2 = d["at"]
			_expect(f.is_buildable(at.x, at.y) and at.length() > 60.0, "seed %d: %s can be built on" % [s, kind])
			_expect(a.site_bonus(d["building"], at.x, at.y)["mult"] > 0.9, "seed %d: %s suits its building" % [s, kind])
			_expect(a.nearest_deposit(kind, at) == d, "nearest %s" % kind)
	_expect(a.site_bonus("quarry", 15.0, 0.0)["mult"] == 0.0, "no quarry away from stone")
	_expect(a.sites.size() >= 4, "seed %d: %d sites" % [s, a.sites.size()])
	for site: Dictionary in a.sites:
		var at: Vector2 = site["at"]
		_expect(at.length() > 90.0 and not f.is_water(at.x, at.y), "seed %d: site on land" % s)
		_expect(not (site["reward"] as Dictionary).is_empty() and str(site["text"]) != "", "site has a story and reward")
	_expect(a.rivals.size() == 4, "four rival islands")
	for i in a.rivals.size():
		var r: Dictionary = a.rivals[i]
		_expect((r["at"] as Vector2).length() - Atlas.RIVAL_HALF > f.half, "rival %d is outside our waters" % i)
		for j in i:
			_expect((r["at"] as Vector2).distance_to(a.rivals[j]["at"]) > Atlas.RIVAL_HALF * 2.0, "rivals do not overlap")
	# Soil: somewhere is better for farming than somewhere else.
	var best := 0.0
	var worst := 9.0
	for k in 400:
		var p := Vector2.from_angle(k * 0.7) * (60.0 + k)
		if f.is_buildable(p.x, p.y):
			var mult: float = a.site_bonus("farm", p.x, p.y)["mult"]
			best = maxf(best, mult)
			worst = minf(worst, mult)
	_expect(best >= 1.3 and worst <= 0.85, "seed %d: soil matters (%.2f to %.2f)" % [s, worst, best])
	_expect(a.site_bonus("library", 50.0, 0.0)["mult"] == 1.0, "a library works anywhere")
	_sections += 1

func _names() -> void:
	var seen: Dictionary = {}
	for s in range(1, 60):
		var w := Generator.generate(3, "small", 2) if seen.is_empty() else null
		if w != null:
			var a := Atlas.new(w, 3, 2)
			_expect(a.places.size() >= w.rivers.size() + w.lakes.size() + w.peaks.size(), "all features are named")
		seen[Atlas.name_island(s)] = true
	_expect(seen.size() > 45, "island names vary (%d of 59)" % seen.size())
	# Kingdoms from before the island generator keep their economy unchanged.
	var old := Atlas.new(Generator.generate(5, "medium", 1), 5, 3)
	_expect(old.site_bonus("farm", 40.0, 40.0)["mult"] == 1.0 and old.site_bonus("fishery", 0.0, 0.0)["mult"] == 1.0, "legacy bonuses are neutral")
	_expect(old.deposits.is_empty() and old.sites.is_empty(), "legacy land has no deposits")
	_sections += 1
