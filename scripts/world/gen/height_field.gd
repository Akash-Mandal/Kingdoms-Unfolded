extends RefCounted
## A square grid of ground heights, water surfaces and moisture, centred on the
## origin. All values are in metres.

const SEA_Y := 0.75
const NO_WATER := -1000.0
const SURFACES := ["water", "wet_sand", "sand", "grass", "forest", "loam", "steppe", "rock", "snow"]

var size := 0 # Vertices per side.
var spacing := 4.0
var half := 0.0
var snow_line := 30.0
var heights := PackedFloat32Array()
var water := PackedFloat32Array() # Water surface height, or NO_WATER.
var moisture := PackedFloat32Array() # -1 dry .. 1 wet.

func _init(p_size: int = 2, p_spacing: float = 4.0) -> void:
	size = p_size
	spacing = p_spacing
	half = (size - 1) * spacing * 0.5
	heights.resize(size * size)
	moisture.resize(size * size)
	water.resize(size * size)
	water.fill(NO_WATER)

func vertex_position(x: int, z: int) -> Vector2:
	return Vector2(x * spacing - half, z * spacing - half)

func _nearest(wx: float, wz: float) -> int:
	var x: int = clampi(roundi((wx + half) / spacing), 0, size - 1)
	var z: int = clampi(roundi((wz + half) / spacing), 0, size - 1)
	return z * size + x

## Bilinear ground height; positions outside the grid take the edge value.
func height(wx: float, wz: float) -> float:
	var fx: float = clampf((wx + half) / spacing, 0.0, size - 1.0)
	var fz: float = clampf((wz + half) / spacing, 0.0, size - 1.0)
	var x0: int = mini(int(fx), size - 2)
	var z0: int = mini(int(fz), size - 2)
	var tx: float = fx - x0
	var tz: float = fz - z0
	var i: int = z0 * size + x0
	var near_row: float = lerpf(heights[i], heights[i + 1], tx)
	var far_row: float = lerpf(heights[i + size], heights[i + size + 1], tx)
	return lerpf(near_row, far_row, tz)

func water_level(wx: float, wz: float) -> float:
	return water[_nearest(wx, wz)]

func depth(wx: float, wz: float) -> float:
	var level := water_level(wx, wz)
	return 0.0 if level <= NO_WATER else maxf(0.0, level - height(wx, wz))

func is_water(wx: float, wz: float) -> bool:
	return depth(wx, wz) > 0.02

func moisture_at(wx: float, wz: float) -> float:
	return moisture[_nearest(wx, wz)]

## Rise over run of the ground.
func slope(wx: float, wz: float) -> float:
	var dx: float = height(wx + spacing, wz) - height(wx - spacing, wz)
	var dz: float = height(wx, wz + spacing) - height(wx, wz - spacing)
	return Vector2(dx, dz).length() / (2.0 * spacing)

## Ground a building can stand on: dry, not too steep, below the summits.
func is_buildable(wx: float, wz: float) -> bool:
	if absf(wx) > half - 8.0 or absf(wz) > half - 8.0:
		return false
	for offset: Vector2 in [Vector2.ZERO, Vector2(3, 0), Vector2(-3, 0), Vector2(0, 3), Vector2(0, -3)]:
		if is_water(wx + offset.x, wz + offset.y):
			return false
	var y := height(wx, wz)
	return y >= SEA_Y + 0.1 and y < snow_line * 0.68 and slope(wx, wz) < 0.55

## Index into SURFACES.
func surface(wx: float, wz: float) -> int:
	if is_water(wx, wz):
		return 0
	var y := height(wx, wz)
	if y > snow_line:
		return 8
	if slope(wx, wz) > 0.72 or y > snow_line * 0.68:
		return 7
	if y < SEA_Y + 0.35:
		return 1
	if y < SEA_Y + 1.1:
		return 2
	var wet := moisture_at(wx, wz)
	if wet > 0.3 and y < 5.0:
		return 5
	if wet > 0.06:
		return 4
	if wet < -0.22:
		return 6
	return 3
