extends RefCounted
## Layered scalar fields over the map (spec Track 7), one float per cell per
## layer. Not saved: it is rebuilt after a load.

const LAYERS := ["soil_fertility", "moisture", "shade_windbreak", "beauty_prestige", "pollution_smoke",
	"noise_odor", "fire_risk", "water_access", "sanitation", "disease_risk", "road_access",
	"traffic_congestion", "safety_patrol", "crime_risk", "faith_aura", "education_aura", "land_value",
	"modernization_pressure"]

var resolution := 128
var world_size := 640.0
var _cell := 5.0
var _data: Dictionary = {}
var _dirty: Dictionary = {}

func _init(p_resolution: int = 128, p_world_size: float = 640.0) -> void:
	resolution = p_resolution
	world_size = p_world_size
	_cell = world_size / resolution
	reset()

## Clears every layer and marks it for rebuilding.
func reset() -> void:
	for layer: String in LAYERS:
		var values := PackedFloat32Array()
		values.resize(resolution * resolution)
		_data[layer] = values
		_dirty[layer] = true

func layer_data(layer: String) -> PackedFloat32Array:
	return _data.get(layer, PackedFloat32Array())

func is_dirty(layer: String) -> bool:
	return _dirty.get(layer, false)

func clear_dirty(layer: String) -> void:
	_dirty[layer] = false

## The value at a world position (the map is centred on the origin).
func query(x: float, z: float, layer: String) -> float:
	var cx: int = floori((x + world_size * 0.5) / _cell)
	var cz: int = floori((z + world_size * 0.5) / _cell)
	if not _data.has(layer) or cx < 0 or cz < 0 or cx >= resolution or cz >= resolution:
		return 0.0
	return (_data[layer] as PackedFloat32Array)[cz * resolution + cx]

## Adds `strength` at `at`, fading linearly to nothing at `radius`.
func add_source(layer: String, at: Vector2, radius: float, strength: float) -> void:
	if not _data.has(layer) or radius <= 0.0:
		return
	var values: PackedFloat32Array = _data[layer]
	var half: float = world_size * 0.5
	var x0: int = maxi(0, floori((at.x - radius + half) / _cell))
	var x1: int = mini(resolution - 1, floori((at.x + radius + half) / _cell))
	var z0: int = maxi(0, floori((at.y - radius + half) / _cell))
	var z1: int = mini(resolution - 1, floori((at.y + radius + half) / _cell))
	for cz in range(z0, z1 + 1):
		for cx in range(x0, x1 + 1):
			var centre := Vector2((cx + 0.5) * _cell - half, (cz + 0.5) * _cell - half)
			var falloff: float = 1.0 - centre.distance_to(at) / radius
			if falloff > 0.0:
				values[cz * resolution + cx] += strength * falloff
	_data[layer] = values
	_dirty[layer] = true
