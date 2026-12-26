extends CanvasLayer
## CameraDock — compass, photo mode, controls shortcut, and the small chip shown
## when a citizen or building is tapped (Follow / Focus).

const CameraController := preload("res://scripts/world/camera_controller.gd")
const FOLLOW_DIST := 26.0
const FOCUS_DIST := 32.0
const TOP_OFFSET := 112.0
const BTN := Vector2(52, 52)

var _camera: Camera3D
var _agents: Node
var _info: Dictionary = {}

var _dock: VBoxContainer
var _compass: DockButton
var _chip: PanelContainer
var _chip_name: Label
var _chip_detail: Label
var _chip_action: Button
var _photo_bar: HBoxContainer
var _drift_btn: Button

## Button with a drawn icon, so it stays crisp at any scale.
class DockButton extends Button:
	var icon_kind := ""
	var heading := 0.0

	func _draw() -> void:
		var c := size * 0.5
		var ink := UITheme.TEXT_MAIN
		match icon_kind:
			"compass":
				var up := Vector2.UP.rotated(heading)
				var side := up.orthogonal() * 5.0
				draw_arc(c, 19.0, 0.0, TAU, 40, UITheme.GOLD_DIM, 1.5, true)
				draw_colored_polygon(PackedVector2Array([c + up * 16.0, c + side, c - side]), UITheme.RED.lightened(0.15))
				draw_colored_polygon(PackedVector2Array([c - up * 16.0, c - side, c + side]), ink)
			"map":
				for i in 3:
					var x := c.x - 15.0 + i * 10.0
					var dip := 3.0 if i == 1 else -3.0
					draw_polyline(PackedVector2Array([Vector2(x, c.y - 10 - dip), Vector2(x + 10, c.y - 10 + dip), Vector2(x + 10, c.y + 10 + dip), Vector2(x, c.y + 10 - dip), Vector2(x, c.y - 10 - dip)]), ink, 2.0, true)
				draw_circle(c + Vector2(4, -1), 3.0, UITheme.RED.lightened(0.15))
			"photo":
				draw_rect(Rect2(c - Vector2(14, 8), Vector2(28, 19)), ink, false, 2.0)
				draw_rect(Rect2(c - Vector2(5, 13), Vector2(10, 5)), ink)
				draw_arc(c + Vector2(0, 1.5), 5.5, 0.0, TAU, 24, ink, 2.0, true)
			"controls":
				for i in 3:
					var y := c.y - 9.0 + i * 9.0
					draw_line(Vector2(c.x - 14, y), Vector2(c.x + 14, y), ink, 2.0, true)
					draw_circle(Vector2(c.x + [6.0, -6.0, 2.0][i], y), 4.0, UITheme.GOLD)

func _ready() -> void:
	layer = 9
	_build()

func setup(camera: Camera3D, build_mgr: Node, agents: Node) -> void:
	_camera = camera
	_agents = agents
	_camera.connect("mode_changed", _on_mode_changed)
	if build_mgr != null:
		build_mgr.connect("entity_tapped", _on_entity_tapped)
	_on_mode_changed(int(_camera.get("mode")))

func _build() -> void:
	var insets := UITheme.safe_insets()
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_dock = UITheme.vbox(8)
	_dock.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_dock.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_dock.offset_top = TOP_OFFSET + float(insets["top"])
	_dock.offset_right = -12.0 - float(insets["right"])
	_dock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_dock)
	_compass = _dock_button("compass", "Face north", func() -> void: _camera.call("reset_north"))
	_dock_button("photo", "Photo mode", func() -> void: _camera.call("set_photo", true))
	_dock_button("controls", "Camera & controls", _open_controls)
	_dock_button("map", "World map", func() -> void:
		var map := get_parent().get_node_or_null("WorldMap")
		if map != null:
			map.call("open"))

	_chip = PanelContainer.new()
	_chip.offset_left = 12.0 + float(insets["left"])
	_chip.offset_top = TOP_OFFSET + float(insets["top"])
	_chip.visible = false
	_chip.add_theme_stylebox_override("panel", UITheme.panel_style(UITheme.BG_PANEL, UITheme.RADIUS_M, UITheme.GOLD_DIM, 1))
	root.add_child(_chip)
	var m := UITheme.margins(14, 8, 8, 8)
	_chip.add_child(m)
	var row := UITheme.hbox(12)
	m.add_child(row)
	var names := UITheme.vbox(0)
	names.alignment = BoxContainer.ALIGNMENT_CENTER
	names.custom_minimum_size = Vector2(130, 0)
	row.add_child(names)
	_chip_name = UITheme.make_label("", 15, UITheme.GOLD_BRIGHT)
	names.add_child(_chip_name)
	_chip_detail = UITheme.make_label("", 13, UITheme.TEXT_DIM)
	names.add_child(_chip_detail)
	_chip_action = UITheme.make_button("Follow", "primary", Vector2(96, 48), 14)
	_chip_action.pressed.connect(_on_chip_action)
	row.add_child(_chip_action)
	var close := UITheme.make_button("✕", "ghost", Vector2(48, 48), 14)
	close.pressed.connect(_clear_selection)
	row.add_child(close)

	_photo_bar = UITheme.hbox(8)
	_photo_bar.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_photo_bar.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_photo_bar.offset_top = 12.0 + float(insets["top"])
	_photo_bar.offset_right = -12.0 - float(insets["right"])
	_photo_bar.modulate.a = 0.85
	_photo_bar.visible = false
	root.add_child(_photo_bar)
	_drift_btn = UITheme.make_button("Slow turn", "ghost", Vector2(110, 48), 14)
	_drift_btn.pressed.connect(func() -> void:
		var on := not bool(_camera.get("cinematic_drift"))
		_camera.set("cinematic_drift", on)
		UITheme.restyle_button(_drift_btn, "gold" if on else "ghost")
	)
	_photo_bar.add_child(_drift_btn)
	var done := UITheme.make_button("Done", "primary", Vector2(96, 48), 14)
	done.pressed.connect(func() -> void: _camera.call("set_photo", false))
	_photo_bar.add_child(done)

func _dock_button(kind: String, tip: String, action: Callable) -> DockButton:
	var b := DockButton.new()
	b.icon_kind = kind
	b.tooltip_text = tip
	b.custom_minimum_size = BTN
	b.focus_mode = Control.FOCUS_NONE
	UITheme.restyle_button(b, "ghost")
	b.pressed.connect(action)
	_dock.add_child(b)
	return b

func _process(_delta: float) -> void:
	if _camera == null or not _dock.visible:
		return
	var heading := float(_camera.get("yaw"))
	if absf(heading - _compass.heading) > 0.004:
		_compass.heading = heading
		_compass.queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
	if _photo_bar.visible and event.is_action_pressed("ui_cancel"):
		_camera.call("set_photo", false)
		get_viewport().set_input_as_handled()

func _open_controls() -> void:
	var pnl := get_parent().get_node_or_null("CameraControls")
	if pnl != null:
		pnl.call("open")

func _on_entity_tapped(info: Dictionary) -> void:
	if int(_camera.get("mode")) == CameraController.Mode.PHOTO:
		return
	if info.is_empty():
		_clear_selection()
		return
	if int(_camera.get("mode")) == CameraController.Mode.FOLLOW_SELECTED:
		_camera.call("set_free")
	_info = info
	_chip_name.text = str(info["name"])
	_chip_detail.text = str(info["detail"])
	_chip.reset_size()
	_chip.visible = true
	_refresh_action()

func _on_chip_action() -> void:
	if _info.is_empty():
		return
	if str(_info["kind"]) == "rival":
		if int(_camera.get("mode")) == CameraController.Mode.OBSERVE_RIVAL:
			_camera.call("set_free")
			_camera.call("focus_on", Vector3(0, 3.5, 0), 60.0)
		else:
			get_parent().get_node("WorldMap").call("visit", str(_info["id"]))
	elif str(_info["kind"]) != "citizen":
		_camera.call("focus_on", _info["pos"], FOCUS_DIST)
	elif int(_camera.get("mode")) == CameraController.Mode.FOLLOW_SELECTED:
		_camera.call("set_free")
	else:
		var aid := int(_info["id"])
		_camera.call("follow", func() -> Variant: return _citizen_pos(aid), FOLLOW_DIST)

func _citizen_pos(aid: int) -> Variant:
	if _agents == null or not is_instance_valid(_agents):
		return null
	var ag: Agent = _agents.call("find_agent", aid)
	if ag == null:
		return null
	return ag.pos + Vector3(0, 1.0, 0)

func _clear_selection() -> void:
	_info = {}
	_chip.visible = false
	if _camera != null and int(_camera.get("mode")) == CameraController.Mode.FOLLOW_SELECTED:
		_camera.call("set_free")

func _refresh_action() -> void:
	if _info.is_empty():
		return
	var citizen := str(_info["kind"]) == "citizen"
	var following := int(_camera.get("mode")) == CameraController.Mode.FOLLOW_SELECTED
	_chip_action.text = ("Following" if following else "Follow") if citizen else "Focus"
	if str(_info["kind"]) == "rival":
		_chip_action.text = "Go home" if int(_camera.get("mode")) == CameraController.Mode.OBSERVE_RIVAL else "Visit"
	UITheme.restyle_button(_chip_action, "gold" if following else "primary")

func _on_mode_changed(mode: int) -> void:
	var photo := mode == CameraController.Mode.PHOTO
	_dock.visible = not photo
	# Visiting a rival shows who they are and the way home.
	if mode == CameraController.Mode.OBSERVE_RIVAL:
		var archipelago := get_parent().get_node_or_null("Archipelago")
		var rival: Dictionary = archipelago.call("nearest_info", _camera.get("_target_goal")) if archipelago != null else {}
		if not rival.is_empty():
			_on_entity_tapped(rival)
	elif not _info.is_empty() and str(_info["kind"]) == "rival":
		_info = {}
	_photo_bar.visible = photo
	_chip.visible = not photo and not _info.is_empty()
	UITheme.restyle_button(_drift_btn, "ghost")
	_refresh_action()
