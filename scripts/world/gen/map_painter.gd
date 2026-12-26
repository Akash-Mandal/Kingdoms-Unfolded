extends RefCounted
## Paints a top-down, hill-shaded chart of a world: used by the world map and
## the founding preview.

const HeightField := preload("res://scripts/world/gen/height_field.gd")
## Colour per HeightField.SURFACES entry.
const INK := [
	Color(0.33, 0.55, 0.66), Color(0.72, 0.66, 0.50), Color(0.85, 0.77, 0.55), Color(0.55, 0.66, 0.36),
	Color(0.30, 0.48, 0.27), Color(0.45, 0.60, 0.28), Color(0.70, 0.66, 0.42), Color(0.55, 0.51, 0.46),
	Color(0.94, 0.95, 0.97),
]
const DEEP := Color(0.13, 0.27, 0.40)

static func paint(field: HeightField, pixels: int) -> Image:
	var image := Image.create(pixels, pixels, false, Image.FORMAT_RGB8)
	var step: float = field.half * 2.0 / pixels
	for py in pixels:
		for px in pixels:
			var x: float = -field.half + (px + 0.5) * step
			var z: float = -field.half + (py + 0.5) * step
			var kind := field.surface(x, z)
			var colour: Color = INK[kind]
			if kind == 0:
				colour = colour.lerp(DEEP, clampf(field.depth(x, z) / 9.0, 0.0, 1.0))
			else:
				# Light from the north-west.
				var fall: float = field.height(x - step, z - step) - field.height(x + step, z + step)
				var shade: float = clampf(1.0 - fall / (step * 3.2), 0.62, 1.28)
				colour = Color(colour.r * shade, colour.g * shade, colour.b * shade)
			image.set_pixel(px, py, colour)
	return image
