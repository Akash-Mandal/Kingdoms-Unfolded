extends CanvasLayer
## Parchment map of the kingdom: named places, deposits, discoveries, rival
## realms at the edges. Tap anywhere to travel there.

const Atlas := preload("res://scripts/world/gen/atlas.gd")
const ChartJob := preload("res://scripts/ui/chart_job.gd")
const PIXELS := 384
const TRAVEL_DIST := 80.0
const PARCHMENT := Color(0.88, 0.80, 0.62)
const INK := Color(0.22, 0.15, 0.09)
const ORE_INK := {"stone": Color(0.95, 0.93, 0.88), "iron": Color(0.72, 0.30, 0.14), "salt": Color(1, 1, 1)}

var _terrain: Node3D
var _camera: Camera3D
var _archipelago: Node3D
var _sheet: Sheet
var _title: Label
var _footer: Label
var _job: ChartJob
var _charted: RefCounted
var _rival_buttons: Array[Button] = []

## The drawn chart; the island fills the middle, rival realms ring it.
class Sheet extends Control:
	var texture: Texture2D
	var terrain: Node3D
	var camera: Camera3D
	var _written: Array[Rect2] = []
	signal travelled(at: Vector2)

	func island_rect() -> Rect2:
		var side := minf(size.x * 0.66, size.y - 24.0)
		return Rect2((size - Vector2.ONE * side) * 0.5, Vector2.ONE * side)

	func to_sheet(at: Vector2) -> Vector2:
		var r := island_rect()
		return r.position + (at / (float(terrain.call("half_extent")) * 2.0) + Vector2(0.5, 0.5)) * r.size

	func to_world(point: Vector2) -> Vector2:
		var r := island_rect()
		return ((point - r.position) / r.size - Vector2(0.5, 0.5)) * float(terrain.call("half_extent")) * 2.0

	func _gui_input(event: InputEvent) -> void:
		var tapped: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
		if tapped and island_rect().has_point(event.position):
			accept_event()
			travelled.emit(to_world(event.position))

	func _draw() -> void:
		_written.clear()
		draw_rect(Rect2(Vector2.ZERO, size), PARCHMENT)
		var r := island_rect()
		if texture != null:
			draw_texture_rect(texture, r, false, Color(1.0, 0.95, 0.84))
		draw_rect(r, INK, false, 2.0)
		draw_rect(r.grow(5.0), Color(INK, 0.5), false, 1.0)
		var atlas: Atlas = terrain.get("atlas")
		if atlas == null:
			return
		for entry: Dictionary in Game.placed_buildings:
			draw_rect(Rect2(to_sheet(Vector2(float(entry["x"]), float(entry["z"]))) - Vector2(2, 2), Vector2(4, 4)), Color(0.45, 0.12, 0.08))
		var home := to_sheet(Vector2.ZERO)
		for k in 3:
			draw_rect(Rect2(home + Vector2(-9 + k * 7, -9), Vector2(4, 5)), INK)
		draw_rect(Rect2(home + Vector2(-9, -5), Vector2(18, 11)), INK)
		_write(home + Vector2(0, 22), str(Game.settings.kingdom_name), 15)
		for d in atlas.deposits:
			var c := to_sheet(d["at"])
			var gem := PackedVector2Array([c + Vector2(0, -7), c + Vector2(6, 0), c + Vector2(0, 7), c + Vector2(-6, 0)])
			draw_colored_polygon(gem, ORE_INK[d["kind"]])
			gem.append(gem[0])
			draw_polyline(gem, INK, 1.5, true)
			_write(c + Vector2(0, 19), str(d["kind"]).capitalize(), 12)
		for site in atlas.sites:
			if Game.story_flags.has(site["id"]):
				var c := to_sheet(site["at"])
				draw_line(c + Vector2(-5, -5), c + Vector2(5, 5), Color(0.65, 0.1, 0.08), 2.5, true)
				draw_line(c + Vector2(5, -5), c + Vector2(-5, 5), Color(0.65, 0.1, 0.08), 2.5, true)
				_write(c + Vector2(0, 19), str(site["name"]), 12)
		for place in atlas.places:
			var c := to_sheet(place["at"])
			if place["kind"] == "peak":
				draw_polyline(PackedVector2Array([c + Vector2(-8, 5), c + Vector2(0, -8), c + Vector2(8, 5)]), INK, 2.0, true)
				c.y += 11.0
			_write(c + Vector2(0, 7), str(place["name"]), 12)
		if camera != null:
			var target: Vector3 = camera.get("target")
			var here := to_sheet(Vector2(target.x, target.z))
			if r.has_point(here):
				var yaw := float(camera.get("yaw"))
				var ahead := Vector2(-sin(yaw), -cos(yaw))
				draw_arc(here, 11.0, 0.0, TAU, 32, Color(0.75, 0.12, 0.08), 2.5, true)
				draw_line(here + ahead * 11.0, here + ahead * 20.0, Color(0.75, 0.12, 0.08), 3.0, true)

	## Writes a label where it clears the others: below its mark, else above, else not at all.
	func _write(centre: Vector2, text: String, font_size: int) -> void:
		var font := get_theme_default_font()
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var at := centre - Vector2(width * 0.5, 0)
		var box := Rect2(at - Vector2(2, font_size - 1), Vector2(width + 4, font_size + 3))
		if _written.any(func(r: Rect2) -> bool: return r.intersects(box)):
			at.y -= 32.0
			box.position.y -= 32.0
			if _written.any(func(r: Rect2) -> bool: return r.intersects(box)):
				return
		_written.append(box)
		draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 5, Color(0.96, 0.90, 0.76, 0.9))
		draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, INK)

func _ready() -> void:
	layer = 54
	visible = false
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.04, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(ev: InputEvent) -> void:
		if UITheme.is_backdrop_tap(ev):
			close())
	root.add_child(dim)
	var insets := UITheme.safe_insets()
	var frame := UITheme.margins(24 + int(insets["left"]), 14 + int(insets["top"]), 24 + int(insets["right"]), 14 + int(insets["bottom"]))
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(frame)
	var column := UITheme.vbox(8)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(column)
	var head := UITheme.hbox(12)
	column.add_child(head)
	_title = UITheme.make_title("", 24)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	_footer = UITheme.make_label("", 14, UITheme.TEXT_DIM)
	head.add_child(_footer)
	var shut := UITheme.make_button("✕", "ghost", Vector2(48, 48), 16)
	shut.pressed.connect(close)
	head.add_child(shut)
	_sheet = Sheet.new()
	_sheet.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_sheet.clip_contents = true
	_sheet.travelled.connect(travel)
	_sheet.resized.connect(_place_rivals)
	column.add_child(_sheet)
	_job = ChartJob.new()
	add_child(_job)
	_job.painted.connect(func(image: Image, _world: RefCounted) -> void:
		_sheet.texture = ImageTexture.create_from_image(image)
		_sheet.queue_redraw())

func setup(terrain: Node3D, camera: Camera3D, archipelago: Node3D) -> void:
	_terrain = terrain
	_camera = camera
	_archipelago = archipelago
	_sheet.terrain = terrain
	_sheet.camera = camera

func open() -> void:
	visible = true
	var atlas: Atlas = _terrain.get("atlas")
	if _charted != _terrain.get("world"):
		_charted = _terrain.get("world")
		_sheet.texture = null
		_job.request(_charted, 0, "", PIXELS)
	_title.text = "The Isle of " + atlas.island_name
	var found: int = atlas.sites.filter(func(s: Dictionary) -> bool: return Game.story_flags.has(s["id"])).size()
	_footer.text = "Tap to travel  ·  Discoveries %d of %d" % [found, atlas.sites.size()] if not atlas.sites.is_empty() else "Tap to travel"
	_place_rivals()
	_sheet.queue_redraw()

func close() -> void:
	visible = false

func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()

func travel(at: Vector2) -> void:
	close()
	_camera.call("set_free")
	_camera.call("focus_on", Vector3(at.x, _terrain.call("ground_height", at.x, at.y), at.y), TRAVEL_DIST)

func visit(id: String) -> void:
	close()
	var isle: Dictionary = _archipelago.call("island_of", id)
	if not isle.is_empty():
		_camera.call("observe_region", Vector3((isle["at"] as Vector2).x, 12.0, (isle["at"] as Vector2).y), 170.0, 170.0)

## Rival realms stand at the edge of the sheet, in their true direction.
func _place_rivals() -> void:
	for b in _rival_buttons:
		b.queue_free()
	_rival_buttons.clear()
	if _archipelago == null or _sheet.size.x < 10.0:
		return
	var island := _sheet.island_rect()
	for isle: Dictionary in _archipelago.get("islands"):
		var kingdom: Dictionary = Diplomacy.get_kingdom(isle["id"])
		var button := UITheme.make_button("⚑ " + str(kingdom.get("name", "?")), "default", Vector2(128, 48), 14)
		var id: String = isle["id"]
		button.pressed.connect(func() -> void: visit(id))
		_sheet.add_child(button)
		var dir: Vector2 = (isle["at"] as Vector2).normalized()
		var on_left: bool = dir.x < 0.0
		var gap: float = (_sheet.size.x - island.size.x) * 0.5
		button.position = Vector2(gap * 0.5 - 64.0 if on_left else _sheet.size.x - gap * 0.5 - 64.0,
				clampf(_sheet.size.y * (0.5 + dir.y * 0.42) - 24.0, 8.0, _sheet.size.y - 56.0))
		_rival_buttons.append(button)
	# Two realms on one side in nearly the same direction: move the lower one down.
	_rival_buttons.sort_custom(func(a: Button, b: Button) -> bool: return a.position.y < b.position.y)
	for i in _rival_buttons.size():
		for j in i:
			if absf(_rival_buttons[i].position.x - _rival_buttons[j].position.x) < 10.0 and _rival_buttons[i].position.y < _rival_buttons[j].position.y + 56.0:
				_rival_buttons[i].position.y = _rival_buttons[j].position.y + 56.0
