extends CanvasLayer
## Settings panel generated from the Settings Matrix: one row per setting.

const Matrix := preload("res://scripts/core/settings_matrix.gd")

var _preset_opt: OptionButton
var _rows: Dictionary = {} # key -> OptionButton
var _scale_slider: HSlider
var _scale_label: Label
var _fog_slider: HSlider
var _fog_label: Label
var _glow_check: CheckButton
var _vsync_check: CheckButton
var _bench_button: Button
var _status: Label
var _pending: Dictionary = {}
var _pending_preset := "balanced"

func _ready() -> void:
	layer = 30
	visible = false
	_build_ui()
	_load_from_autoload()

func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.55)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	bg.gui_input.connect(func(e: InputEvent) -> void:
		if UITheme.is_backdrop_tap(e):
			visible = false
	)
	root.add_child(bg)
	var panel := PanelContainer.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -420
	panel.offset_right = 420
	panel.offset_top = -360
	panel.offset_bottom = 360
	panel.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.09, 0.09, 0.12, 0.98), 14))
	root.add_child(panel)
	var mv := MarginContainer.new()
	mv.add_theme_constant_override("margin_left", 14)
	mv.add_theme_constant_override("margin_right", 14)
	mv.add_theme_constant_override("margin_top", 12)
	mv.add_theme_constant_override("margin_bottom", 12)
	panel.add_child(mv)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	mv.add_child(vbox)
	var header := HBoxContainer.new()
	vbox.add_child(header)
	var title := Label.new()
	title.text = "🎮 Graphics & Performance"
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color(1, 1, 1))
	header.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var close := UITheme.make_button("✕", "danger", Vector2(44, 44))
	close.pressed.connect(func() -> void: visible = false)
	header.add_child(close)
	vbox.add_child(HSeparator.new())
	var preset_row := HBoxContainer.new()
	preset_row.add_theme_constant_override("separation", 8)
	vbox.add_child(preset_row)
	var plab := Label.new()
	plab.text = "Preset"
	plab.custom_minimum_size = Vector2(90, 0)
	preset_row.add_child(plab)
	_preset_opt = OptionButton.new()
	_preset_opt.custom_minimum_size = Vector2(220, 44)
	for p: String in Matrix.PRESET_NAMES:
		_preset_opt.add_item(p.capitalize())
	_preset_opt.item_selected.connect(_on_preset_picked)
	preset_row.add_child(_preset_opt)
	var auto_btn := UITheme.make_button("Auto-Detect", "ghost", Vector2(120, 44), 13)
	auto_btn.pressed.connect(_on_auto_detect)
	preset_row.add_child(auto_btn)
	_bench_button = UITheme.make_button("Benchmark (3 s)", "ghost", Vector2(140, 44), 13)
	_bench_button.pressed.connect(_on_benchmark)
	preset_row.add_child(_bench_button)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(sc)
	var form := VBoxContainer.new()
	form.add_theme_constant_override("separation", 6)
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(form)
	for opt: Dictionary in Matrix.OPTIONS:
		_add_option_row(form, opt)
		if opt["key"] == "dynamic_res":
			_scale_slider = _add_slider(form, "Render Scale", Matrix.SCALE_MIN, Matrix.SCALE_MAX, 0.01, "render_scale")
			_scale_label = _scale_slider.get_meta("value_label")
	_fog_slider = _add_slider(form, "Fog Density", 0.5, 1.4, 0.05, "fog_density_mult")
	_fog_label = _fog_slider.get_meta("value_label")
	_glow_check = _add_check(form, "Glow", func(on: bool) -> void: _pending["glow_enabled"] = on)
	_vsync_check = _add_check(form, "VSync", func(on: bool) -> void: _pending["vsync"] = 1 if on else 0)
	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 12)
	_status.add_theme_color_override("font_color", Color(0.7, 0.85, 0.9))
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_status)
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	btn_row.add_theme_constant_override("separation", 8)
	vbox.add_child(btn_row)
	var cancel := UITheme.make_button("Cancel", "ghost", Vector2(96, 44))
	cancel.pressed.connect(func() -> void: visible = false)
	btn_row.add_child(cancel)
	var apply := UITheme.make_button("Apply", "primary", Vector2(110, 48))
	apply.pressed.connect(_on_apply)
	btn_row.add_child(apply)

func _add_row(parent: VBoxContainer, label_text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var l := Label.new()
	l.text = label_text
	l.custom_minimum_size = Vector2(200, 0)
	row.add_child(l)
	return row

func _add_option_row(parent: VBoxContainer, opt: Dictionary) -> void:
	var row := _add_row(parent, opt["label"])
	var button := OptionButton.new()
	button.custom_minimum_size = Vector2(220, 44)
	for item: String in opt["labels"] as Array:
		button.add_item(item)
	button.item_selected.connect(_on_option_picked.bind(opt["key"]))
	row.add_child(button)
	if int(opt["track"]) > 0:
		var note := Label.new()
		note.text = "  used from Track %d" % opt["track"]
		note.add_theme_font_size_override("font_size", 11)
		note.add_theme_color_override("font_color", Color(0.6, 0.62, 0.68))
		row.add_child(note)
	_rows[opt["key"]] = button

func _add_slider(parent: VBoxContainer, label_text: String, low: float, high: float, step: float, key: String) -> HSlider:
	var row := _add_row(parent, label_text)
	var slider := HSlider.new()
	slider.min_value = low
	slider.max_value = high
	slider.step = step
	slider.custom_minimum_size = Vector2(0, 32)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var value_label := Label.new()
	value_label.custom_minimum_size = Vector2(44, 0)
	slider.set_meta("value_label", value_label)
	slider.value_changed.connect(func(v: float) -> void:
		value_label.text = "%.2f" % v
		_pending[key] = v
	)
	row.add_child(slider)
	row.add_child(value_label)
	return slider

func _add_check(parent: VBoxContainer, label_text: String, on_toggled: Callable) -> CheckButton:
	var row := _add_row(parent, label_text)
	var check := CheckButton.new()
	check.text = "Enabled"
	check.toggled.connect(on_toggled)
	row.add_child(check)
	return check

func _load_from_autoload() -> void:
	_pending_preset = GraphicsSettings.current_preset
	_pending = GraphicsSettings.current_config.duplicate()
	_sync_ui()
	var custom := " (custom)" if Matrix.is_custom(_pending, _pending_preset) else ""
	_status.text = "Device: %s · Renderer: %s · Preset: %s%s" % [GraphicsSettings.device_tier,
		GraphicsSettings.renderer_name, _pending_preset.capitalize(), custom]
	if GraphicsSettings.restart_required():
		_status.text += " · Restart to switch renderer"

func _sync_ui() -> void:
	_preset_opt.select(Matrix.PRESET_NAMES.find(_pending_preset))
	for opt: Dictionary in Matrix.OPTIONS:
		var key: String = opt["key"]
		(_rows[key] as OptionButton).select((opt["values"] as Array).find(_pending[key]))
	# set_value_no_signal keeps the exact preset value instead of the snapped one.
	for pair in [[_scale_slider, _scale_label, "render_scale"], [_fog_slider, _fog_label, "fog_density_mult"]]:
		(pair[0] as HSlider).set_value_no_signal(float(_pending[pair[2]]))
		(pair[1] as Label).text = "%.2f" % float(_pending[pair[2]])
	_glow_check.set_pressed_no_signal(bool(_pending["glow_enabled"]))
	_vsync_check.set_pressed_no_signal(int(_pending["vsync"]) != 0)

func _pick_preset(name: String) -> void:
	_pending_preset = name
	_pending = Matrix.preset(name)
	_sync_ui()

func _on_preset_picked(index: int) -> void:
	_pick_preset(Matrix.PRESET_NAMES[index])

func _on_option_picked(index: int, key: String) -> void:
	_pending[key] = Matrix.option(key)["values"][index]

func _on_auto_detect() -> void:
	var tier: String = GraphicsSettings.auto_detect()
	var name: String = GraphicsSettings.tier_to_preset(tier)
	_pick_preset(name)
	_status.text = "Detected a %s device → %s (press Apply)" % [tier, name.capitalize()]

func _on_benchmark() -> void:
	_bench_button.disabled = true
	_status.text = "Benchmarking for 3 seconds…"
	var result: Dictionary = await GraphicsSettings.run_benchmark(3.0)
	_bench_button.disabled = false
	_pick_preset(result["preset"])
	_status.text = "Measured %.0f FPS → %s (press Apply)" % [result["fps"], String(result["preset"]).capitalize()]

func _on_apply() -> void:
	GraphicsSettings.apply_custom(_pending, _pending_preset)
	if GraphicsSettings.restart_required():
		_load_from_autoload() # Keep the panel open to say so.
		return
	visible = false

func open() -> void:
	_load_from_autoload()
	visible = true
