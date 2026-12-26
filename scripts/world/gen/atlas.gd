extends RefCounted
## What is where in a world: named places, resource deposits, sites to discover,
## rival islands, and how well a spot suits a building. Pure data, deterministic.

const Generator := preload("res://scripts/world/gen/world_generator.gd")
const HeightField := preload("res://scripts/world/gen/height_field.gd")
## Half the width of a rival island.
const RIVAL_HALF := 256.0
const DEPOSIT_RADIUS := 16.0
const NEUTRAL := {"mult": 1.0, "note": ""}

const DEPOSITS := {
	"stone": {"building": "quarry", "label": "stone outcrop"},
	"iron": {"building": "iron_mine", "label": "iron vein"},
	"salt": {"building": "saltworks", "label": "salt flat"},
}
const SITES := [
	{"kind": "ruin", "name": "The Fallen Keep", "reward": {"stone": 40, "iron": 10},
		"text": "Roofless walls of a house nobody remembers. Your masons cart away good dressed stone."},
	{"kind": "stones", "name": "The Whispering Stones", "reward": {"knowledge": 30},
		"text": "Nine stones that mark the solstice. Your scholars copy the carvings by lamplight."},
	{"kind": "wreck", "name": "The Drowned Cog", "reward": {"wood": 35, "cloth": 15},
		"text": "A merchant ship broken on the shore, her sails still sound."},
	{"kind": "barrow", "name": "The King's Barrow", "reward": {"gold": 40},
		"text": "A green mound with a stone door. Inside, an older ruler left a crown to whoever came next."},
	{"kind": "camp", "name": "The Hermit's Camp", "reward": {"food": 25, "knowledge": 15},
		"text": "An old woman with a kettle, twelve goats and a lifetime of weather notes."},
	{"kind": "cairn", "name": "The Prospector's Cairn", "reward": {"iron": 30},
		"text": "A pile of stones with a map beneath it, and a cache of ore beneath that."},
]
const START := ["Al", "Bren", "Cael", "Dun", "Ele", "Fen", "Gal", "Har", "Isel", "Kel", "Lor", "Mor", "Nar", "Os", "Pen", "Rhu", "Sel", "Tar", "Ul", "Wen", "Yr", "Ash", "Thorn", "Hollow"]
const MIDDLE := ["", "", "a", "e", "o", "ar", "en", "il", "or", "un"]
const ISLAND_END := ["dor", "mere", "heim", "wyn", "ry", "land", "sey", "holm", "oth", "vane"]
const WATER_END := ["wick", "brook", "ow", "ash", "ell", "ith", "run", "den"]
const PEAK_END := ["horn", "tor", "fell", "spire", "gar", "crag"]

var world: Generator.World
var island_name := ""
## {kind: "river"|"lake"|"peak", name: String, at: Vector2}
var places: Array[Dictionary] = []
## {kind, building, label, at: Vector2}
var deposits: Array[Dictionary] = []
## A SITES entry plus {id: String, at: Vector2}
var sites: Array[Dictionary] = []
## {at: Vector2, seed: int}, in the order of Diplomacy's kingdoms.
var rivals: Array[Dictionary] = []

func _init(p_world: Generator.World, seed_value: int, rival_count: int) -> void:
	world = p_world
	island_name = name_island(seed_value)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 31 + 7
	_name_places(rng)
	_place_rivals(rng, rival_count)
	if world.version >= 2:
		_place_deposits(rng)
		_place_sites(rng)

static func name_island(seed_value: int) -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 97 + 13
	return _word(rng, ISLAND_END)

static func _word(rng: RandomNumberGenerator, ends: Array) -> String:
	return str(START[rng.randi() % START.size()]) + str(MIDDLE[rng.randi() % MIDDLE.size()]) + str(ends[rng.randi() % ends.size()])

func _name_places(rng: RandomNumberGenerator) -> void:
	for river in world.rivers:
		var points: PackedVector3Array = river["points"]
		var mid := points[points.size() / 2]
		places.append({"kind": "river", "name": "River " + _word(rng, WATER_END), "at": Vector2(mid.x, mid.z)})
	for lake in world.lakes:
		var centre: Vector3 = lake["center"]
		places.append({"kind": "lake", "name": "Lake " + _word(rng, WATER_END), "at": Vector2(centre.x, centre.z)})
	for peak in world.peaks:
		places.append({"kind": "peak", "name": "Mount " + _word(rng, PEAK_END), "at": Vector2(peak.x, peak.z)})

func _place_rivals(rng: RandomNumberGenerator, count: int) -> void:
	var turn := rng.randf_range(0.0, TAU)
	for i in count:
		var angle: float = turn + TAU * i / count + rng.randf_range(-0.12, 0.12)
		# Clear of the generated square's corners, whatever the direction.
		var out: float = world.field.half * 1.42 + RIVAL_HALF + rng.randf_range(20.0, 180.0)
		rivals.append({"at": Vector2.from_angle(angle) * out, "seed": rng.randi()})

# ───────── Deposits and sites ─────────

func _place_deposits(rng: RandomNumberGenerator) -> void:
	var f: HeightField = world.field
	var rich: int = 1 if f.half > 450.0 else 0
	var spots := _candidates(rng, 700, 62.0)
	var taken: Array[Vector2] = []
	_choose(spots, "stone", 2 + rich, taken, func(p: Vector2) -> float: return _rise(p, 28.0) - f.height(p.x, p.y) * 0.02)
	_choose(spots, "iron", 1 + rich, taken, func(p: Vector2) -> float: return _rise(p, 28.0) + f.height(p.x, p.y) * 0.12)
	_choose(spots, "salt", 1 + rich, taken, func(p: Vector2) -> float:
		return (5.0 if near_water(p.x, p.y, 26.0, "sea") else 0.0) - f.height(p.x, p.y))

func _choose(spots: Array[Vector2], kind: String, count: int, taken: Array[Vector2], score: Callable) -> void:
	var ranked: Array = spots.map(func(p: Vector2) -> Array: return [score.call(p), p])
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var placed := 0
	for entry: Array in ranked:
		var p: Vector2 = entry[1]
		if placed == count:
			return
		if taken.any(func(q: Vector2) -> bool: return q.distance_to(p) < 70.0):
			continue
		taken.append(p)
		placed += 1
		deposits.append({"kind": kind, "building": DEPOSITS[kind]["building"], "label": DEPOSITS[kind]["label"], "at": p})

func _place_sites(rng: RandomNumberGenerator) -> void:
	var f: HeightField = world.field
	var spots := _candidates(rng, 500, 110.0)
	var taken: Array[Vector2] = []
	for i in SITES.size():
		var kind: String = SITES[i]["kind"]
		for p in spots:
			var crowded: bool = taken.any(func(q: Vector2) -> bool: return q.distance_to(p) < 90.0) \
					or deposits.any(func(d: Dictionary) -> bool: return (d["at"] as Vector2).distance_to(p) < 40.0)
			if crowded or (kind == "wreck" and (f.height(p.x, p.y) > 2.4 or not near_water(p.x, p.y, 16.0, "sea"))):
				continue
			taken.append(p)
			var site: Dictionary = (SITES[i] as Dictionary).duplicate(true)
			site["id"] = "site_" + kind
			site["at"] = p
			sites.append(site)
			break

## Random buildable spots at least `clear` metres from the capital.
func _candidates(rng: RandomNumberGenerator, count: int, clear: float) -> Array[Vector2]:
	var f: HeightField = world.field
	var out: Array[Vector2] = []
	for _try in count * 8:
		var p := Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) * f.half * 0.92
		if p.length() > clear and f.is_buildable(p.x, p.y):
			out.append(p)
			if out.size() == count:
				break
	return out

## How much higher the surroundings stand, in metres.
func _rise(p: Vector2, reach: float) -> float:
	var top := -INF
	for k in 8:
		var q := p + Vector2.from_angle(k * TAU / 8.0) * reach
		top = maxf(top, world.field.height(q.x, q.y))
	return top - world.field.height(p.x, p.y)

# ───────── Queries ─────────

## kind: "sea", "fresh" or "any".
func near_water(x: float, z: float, reach: float, kind: String = "any") -> bool:
	var f: HeightField = world.field
	for ring: float in [0.35, 0.7, 1.0]:
		for k in 12:
			var q := Vector2(x, z) + Vector2.from_angle(k * TAU / 12.0) * reach * ring
			if f.is_water(q.x, q.y):
				var fresh: bool = f.water_level(q.x, q.y) > HeightField.SEA_Y + 0.05
				if kind == "any" or (kind == "fresh") == fresh:
					return true
	return false

## The closest deposit of a kind, or {}.
func nearest_deposit(kind: String, at: Vector2) -> Dictionary:
	var best: Dictionary = {}
	for d in deposits:
		if d["kind"] == kind and (best.is_empty() or (d["at"] as Vector2).distance_to(at) < (best["at"] as Vector2).distance_to(at)):
			best = d
	return best

## Output multiplier for a building at a spot, with the reason. 0 means it
## cannot work there at all.
func site_bonus(building: String, x: float, z: float) -> Dictionary:
	if world.version < 2:
		return NEUTRAL
	var f: HeightField = world.field
	match building:
		"farm":
			match HeightField.SURFACES[f.surface(x, z)]:
				"loam": return {"mult": 1.5, "note": "Fertile soil"}
				"forest": return {"mult": 1.2, "note": "Rich soil"}
				"steppe": return {"mult": 0.8, "note": "Dry soil"}
				"sand", "wet_sand", "rock", "snow": return {"mult": 0.5, "note": "Barren ground"}
		"sawmill", "apiary":
			var wooded := 0
			for k in 12:
				var q := Vector2(x, z) + Vector2.from_angle(k * TAU / 6.0) * (16.0 if k < 6 else 30.0)
				if HeightField.SURFACES[f.surface(q.x, q.y)] in ["forest", "loam"]:
					wooded += 1
			if wooded >= 9: return {"mult": 1.4, "note": "Deep woods"}
			if wooded >= 4: return {"mult": 1.15, "note": "Woodland"}
			return {"mult": 0.8, "note": "Few trees"}
		"fishery":
			if near_water(x, z, 14.0): return {"mult": 1.4, "note": "Good waters"}
			return {"mult": 0.4, "note": "Too far from water"}
		"mill":
			if near_water(x, z, 14.0, "fresh"): return {"mult": 1.4, "note": "River power"}
		"windmill":
			if f.height(x, z) > 9.0: return {"mult": 1.4, "note": "Windy heights"}
			if near_water(x, z, 40.0, "sea"): return {"mult": 1.2, "note": "Sea breeze"}
		"observatory":
			if f.height(x, z) > 12.0: return {"mult": 1.4, "note": "Clear high skies"}
		"trading_post", "lighthouse":
			if near_water(x, z, 30.0, "sea"): return {"mult": 1.4, "note": "Harbour trade"}
		"quarry", "iron_mine", "saltworks":
			for d in deposits:
				if d["building"] == building and (d["at"] as Vector2).distance_to(Vector2(x, z)) <= DEPOSIT_RADIUS:
					return {"mult": 1.0, "note": "On the " + str(d["label"])}
			return {"mult": 0.0, "note": "Needs a " + str(DEPOSITS[{"quarry": "stone", "iron_mine": "iron", "saltworks": "salt"}[building]]["label"])}
	return NEUTRAL
