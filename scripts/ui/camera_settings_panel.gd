extends CanvasLayer
## Camera & Controls panel — edits the CameraSettings autoload and shows the gesture list.

const TOGGLES := [
	["one_finger_orbit", "One finger turns the view instead of moving it"],
	["inertia", "Keep gliding after a swipe"],
	["invert_x", "Reverse left/right turning"],
	["invert_y", "Reverse up/down tilting"],
]
const SLIDERS := [
	["pan_sens", "Move speed"],
	["orbit_sens", "Turn & tilt speed"],
	["zoom_sens", "Zoom speed"],
]
const HELP := "Drag to move  ·  Pinch to zoom  ·  Twist to turn  ·  Two fingers up/down to tilt\nMouse: left-drag moves, right-drag turns, wheel zooms"

var _checks: Dictionary = {}
var _sliders: Dictionary = {}
var _values: Dictionary = {}

func _ready() -> void:
	visible = false
	_build()
	_sync()

func open() -> void:
	_sync()
	visible = true

func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.55)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.gui_input.connect(func(e: InputEvent) -> void:
		if UITheme.is_backdrop_tap(e):
			visible = false
	)
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(620, 0)
	card.add_theme_stylebox_override("panel", UITheme.panel_style(UITheme.BG_PANEL, UITheme.RADIUS_L, UITheme.GOLD_DIM, 2))
	center.add_child(card)
	var m := UITheme.margins(24, 16, 24, 16)
	card.add_child(m)
	var v := UITheme.vbox(4)
	m.add_child(v)

	v.add_child(UITheme.make_title("Camera & Controls", 22))
	v.add_child(UITheme.make_label(HELP, 13, UITheme.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(HSeparator.new())
	for t: Array in TOGGLES:
		var key: String = t[0]
		var check := CheckButton.new()
		check.text = t[1]
		check.custom_minimum_size = Vector2(0, 48)
		check.add_theme_font_size_override("font_size", UITheme.FONT_M)
		check.toggled.connect(func(on: bool) -> void: _store(key, on))
		v.add_child(check)
		_checks[key] = check
	for s: Array in SLIDERS:
		var key: String = s[0]
		var row := UITheme.hbox(12)
		v.add_child(row)
		var name_lbl := UITheme.make_label(s[1], UITheme.FONT_M)
		name_lbl.custom_minimum_size = Vector2(170, 0)
		row.add_child(name_lbl)
		var slider := HSlider.new()
		slider.min_value = 0.4
		slider.max_value = 2.5
		slider.step = 0.1
		slider.custom_minimum_size = Vector2(0, 48)
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.value_changed.connect(func(x: float) -> void:
			_store(key, x)
			_show_value(key, x)
		)
		row.add_child(slider)
		_sliders[key] = slider
		var val := UITheme.make_label("", UITheme.FONT_M, UITheme.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_RIGHT)
		val.custom_minimum_size = Vector2(52, 0)
		row.add_child(val)
		_values[key] = val
	var buttons := UITheme.hbox(10)
	buttons.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(buttons)
	var reset := UITheme.make_button("Reset", "ghost", Vector2(110, 48), 14)
	reset.pressed.connect(func() -> void:
		_prefs().call("reset_defaults")
		_sync()
	)
	buttons.add_child(reset)
	var close := UITheme.make_button("Done", "primary", Vector2(110, 48), 14)
	close.pressed.connect(func() -> void: visible = false)
	buttons.add_child(close)

func _prefs() -> Node:
	return get_node("/root/CameraSettings")

func _store(key: String, v: Variant) -> void:
	_prefs().call("set_value", key, v)

func _show_value(key: String, x: float) -> void:
	(_values[key] as Label).text = "×%.1f" % x

func _sync() -> void:
	for key: String in _checks:
		(_checks[key] as CheckButton).set_pressed_no_signal(bool(_prefs().call("value", key)))
	for key: String in _sliders:
		var x := float(_prefs().call("value", key))
		(_sliders[key] as HSlider).set_value_no_signal(x)
		_show_value(key, x)
