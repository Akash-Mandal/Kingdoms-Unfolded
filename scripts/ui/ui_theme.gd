class_name UITheme
extends RefCounted

# Royal Illuminated-Dark Strategy Palette
const BG_DEEP := Color(0.045, 0.052, 0.082, 1.0)
const BG_PANEL := Color(0.075, 0.085, 0.125, 0.95)
const BG_CARD := Color(0.105, 0.118, 0.172, 0.94)
const BG_CARD_ALT := Color(0.088, 0.098, 0.145, 0.92)
const BG_INPUT := Color(0.135, 0.148, 0.212, 1.0)
const BG_BAR := Color(0.055, 0.064, 0.098, 0.90)

const GOLD := Color(0.92, 0.76, 0.36, 1.0)
const GOLD_BRIGHT := Color(1.0, 0.88, 0.54, 1.0)
const GOLD_DIM := Color(0.58, 0.47, 0.22, 0.85)
const GOLD_LINE := Color(0.76, 0.62, 0.29, 0.42)

const TEXT_MAIN := Color(0.96, 0.94, 0.88, 1.0)
const TEXT_DIM := Color(0.72, 0.74, 0.80, 1.0)
const TEXT_FAINT := Color(0.50, 0.53, 0.60, 1.0)

const GREEN := Color(0.28, 0.76, 0.46, 1.0)
const GREEN_DARK := Color(0.16, 0.46, 0.28, 1.0)
const RED := Color(0.76, 0.26, 0.25, 1.0)
const RED_DARK := Color(0.48, 0.17, 0.18, 1.0)
const BLUE := Color(0.22, 0.42, 0.72, 1.0)
const BLUE_DARK := Color(0.16, 0.29, 0.52, 1.0)
const PURPLE := Color(0.42, 0.28, 0.62, 1.0)

const PAD_XS := 4
const PAD_S := 8
const PAD_M := 12
const PAD_L := 16
const PAD_XL := 24
const RADIUS_S := 6
const RADIUS_M := 10
const RADIUS_L := 14
const TOUCH_MIN := 44
const FONT_XS := 11
const FONT_S := 13
const FONT_M := 15
const FONT_L := 18
const FONT_XL := 24
const FONT_HERO := 36

static func panel_style(bg: Color = BG_PANEL, radius: int = RADIUS_L, border: Color = GOLD_LINE, border_w: int = 1) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	sb.content_margin_left = PAD_M
	sb.content_margin_right = PAD_M
	sb.content_margin_top = PAD_M
	sb.content_margin_bottom = PAD_M
	if border_w > 0:
		sb.border_color = border
		sb.border_width_left = border_w
		sb.border_width_right = border_w
		sb.border_width_top = border_w
		sb.border_width_bottom = border_w
	sb.shadow_color = Color(0, 0, 0, 0.52)
	sb.shadow_size = 10
	sb.shadow_offset = Vector2(0, 4)
	return sb

static func bar_style(bg: Color = BG_BAR, bottom_border: Color = GOLD_LINE) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = bottom_border
	sb.border_width_bottom = 1
	sb.border_width_top = 0
	sb.border_width_left = 0
	sb.border_width_right = 0
	sb.content_margin_left = PAD_S
	sb.content_margin_right = PAD_S
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	return sb

static func chip_style(bg: Color = Color(0.12, 0.14, 0.21, 0.90), border: Color = Color(0.75, 0.62, 0.30, 0.28)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.corner_radius_top_left = 8
	sb.corner_radius_top_right = 8
	sb.corner_radius_bottom_left = 8
	sb.corner_radius_bottom_right = 8
	sb.border_color = border
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_top = 1
	sb.border_width_bottom = 1
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb

static func button_style(kind: String, state: String) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	var r := RADIUS_M
	sb.corner_radius_top_left = r
	sb.corner_radius_top_right = r
	sb.corner_radius_bottom_left = r
	sb.corner_radius_bottom_right = r
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	var base := BLUE_DARK
	var rim := Color(0.45, 0.65, 0.95, 0.55)
	match kind:
		"primary":
			base = GREEN_DARK
			rim = Color(0.42, 0.88, 0.58, 0.65)
		"danger":
			base = RED_DARK
			rim = Color(0.95, 0.46, 0.44, 0.60)
		"ghost":
			base = Color(0.135, 0.148, 0.21, 0.92)
			rim = Color(0.55, 0.58, 0.68, 0.30)
		"gold":
			base = Color(0.46, 0.35, 0.12, 1.0)
			rim = GOLD
		"tab_active":
			base = Color(0.28, 0.23, 0.12, 1.0)
			rim = GOLD_BRIGHT
		"purple":
			base = PURPLE
			rim = Color(0.70, 0.54, 0.94, 0.55)
		_:
			base = BLUE_DARK
			rim = Color(0.45, 0.65, 0.95, 0.50)
	match state:
		"normal":
			sb.bg_color = base
			sb.border_color = rim
			sb.border_width_left = 1
			sb.border_width_right = 1
			sb.border_width_top = 1
			sb.border_width_bottom = 2
		"hover":
			sb.bg_color = base.lightened(0.14)
			sb.border_color = rim.lightened(0.2)
			sb.border_width_left = 1
			sb.border_width_right = 1
			sb.border_width_top = 1
			sb.border_width_bottom = 2
		"pressed":
			sb.bg_color = base.darkened(0.18)
			sb.border_color = rim
			sb.border_width_left = 1
			sb.border_width_right = 1
			sb.border_width_top = 1
			sb.border_width_bottom = 1
		"focus":
			sb.bg_color = base.lightened(0.08)
			sb.border_color = GOLD_BRIGHT
			sb.border_width_left = 2
			sb.border_width_right = 2
			sb.border_width_top = 2
			sb.border_width_bottom = 2
		"disabled":
			sb.bg_color = Color(0.12, 0.125, 0.16, 0.7)
			sb.border_color = Color(0.30, 0.30, 0.36, 0.35)
			sb.border_width_left = 1
			sb.border_width_right = 1
			sb.border_width_top = 1
			sb.border_width_bottom = 1
	return sb

static func make_button(text: String, kind: String = "default", min_size: Vector2 = Vector2(88, TOUCH_MIN), font_size: int = FONT_M) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_color_override("font_color", GOLD_BRIGHT if kind == "gold" or kind == "tab_active" else TEXT_MAIN)
	b.add_theme_color_override("font_hover_color", Color(1, 1, 1))
	b.add_theme_color_override("font_pressed_color", GOLD_BRIGHT)
	b.add_theme_color_override("font_disabled_color", TEXT_FAINT)
	b.add_theme_color_override("font_focus_color", TEXT_MAIN)
	b.add_theme_stylebox_override("normal", button_style(kind, "normal"))
	b.add_theme_stylebox_override("hover", button_style(kind, "hover"))
	b.add_theme_stylebox_override("pressed", button_style(kind, "pressed"))
	b.add_theme_stylebox_override("focus", button_style(kind, "focus"))
	b.add_theme_stylebox_override("disabled", button_style(kind, "disabled"))
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return b

static func restyle_button(b: Button, kind: String) -> void:
	b.add_theme_color_override("font_color", GOLD_BRIGHT if kind == "gold" or kind == "tab_active" else TEXT_MAIN)
	b.add_theme_stylebox_override("normal", button_style(kind, "normal"))
	b.add_theme_stylebox_override("hover", button_style(kind, "hover"))
	b.add_theme_stylebox_override("pressed", button_style(kind, "pressed"))
	b.add_theme_stylebox_override("focus", button_style(kind, "focus"))

static func make_label(text: String, size: int = FONT_M, color: Color = TEXT_MAIN, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = align
	return l

static func make_title(text: String, size: int = FONT_XL) -> Label:
	var l := make_label(text, size, GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_CENTER)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 2)
	return l

static func make_card(min_size: Vector2 = Vector2.ZERO, bg: Color = BG_CARD) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", panel_style(bg, RADIUS_M, GOLD_LINE, 1))
	if min_size != Vector2.ZERO:
		p.custom_minimum_size = min_size
	return p

static func make_input(min_size: Vector2 = Vector2(0, TOUCH_MIN), font_size: int = FONT_M) -> LineEdit:
	var e := LineEdit.new()
	e.custom_minimum_size = min_size
	e.add_theme_font_size_override("font_size", font_size)
	e.add_theme_color_override("font_color", TEXT_MAIN)
	e.add_theme_color_override("font_placeholder_color", TEXT_FAINT)
	e.add_theme_stylebox_override("normal", panel_style(BG_INPUT, RADIUS_S, Color(0.55, 0.58, 0.72, 0.35), 1))
	e.add_theme_stylebox_override("focus", panel_style(BG_INPUT, RADIUS_S, GOLD, 2))
	e.add_theme_stylebox_override("read_only", panel_style(BG_INPUT, RADIUS_S))
	return e

static func make_option(items: PackedStringArray, selected: int = 0, min_size: Vector2 = Vector2(170, TOUCH_MIN)) -> OptionButton:
	var o := OptionButton.new()
	o.custom_minimum_size = min_size
	o.add_theme_font_size_override("font_size", FONT_M)
	o.add_theme_color_override("font_color", TEXT_MAIN)
	for it in items:
		o.add_item(it)
	o.selected = selected
	o.add_theme_stylebox_override("normal", button_style("ghost", "normal"))
	o.add_theme_stylebox_override("hover", button_style("ghost", "hover"))
	o.add_theme_stylebox_override("pressed", button_style("ghost", "pressed"))
	o.add_theme_stylebox_override("focus", button_style("ghost", "focus"))
	return o

static func make_progress(val: float, max_val: float, fill_col: Color = GOLD, height: float = 10.0) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.max_value = maxf(max_val, 0.001)
	bar.value = clampf(val, 0.0, bar.max_value)
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, height)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.05, 0.06, 0.10, 0.9)
	bg.corner_radius_top_left = 5
	bg.corner_radius_top_right = 5
	bg.corner_radius_bottom_left = 5
	bg.corner_radius_bottom_right = 5
	var fg := StyleBoxFlat.new()
	fg.bg_color = fill_col
	fg.corner_radius_top_left = 5
	fg.corner_radius_top_right = 5
	fg.corner_radius_bottom_left = 5
	fg.corner_radius_bottom_right = 5
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fg)
	return bar

static func vbox(separation: int = PAD_S) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", separation)
	return v

static func hbox(separation: int = PAD_S) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", separation)
	return h

static func margins(left: int = PAD_M, top: int = PAD_M, right: int = PAD_M, bottom: int = PAD_M) -> MarginContainer:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", left)
	m.add_theme_constant_override("margin_right", right)
	m.add_theme_constant_override("margin_top", top)
	m.add_theme_constant_override("margin_bottom", bottom)
	return m

static func safe_insets() -> Dictionary:
	var t := 0
	var b := 0
	var l := 0
	var r := 0
	if OS.has_feature("mobile") or DisplayServer.get_name() == "Android":
		var sa: Rect2i = DisplayServer.get_display_safe_area()
		var vp: Vector2i = DisplayServer.window_get_size()
		if sa.position.y > 0: t = mini(sa.position.y, 48)
		if sa.size.y < vp.y: b = mini(maxi(0, vp.y - (sa.position.y + sa.size.y)), 32)
		if sa.position.x > 0: l = mini(sa.position.x, 48)
		if sa.size.x < vp.x: r = mini(maxi(0, vp.x - (sa.position.x + sa.size.x)), 48)
	return {"top": t, "bottom": b, "left": l, "right": r}

## True when a press on a dimmed backdrop is let go. Closing on release rather
## than on press keeps the same touch from reaching the world behind it.
static func is_backdrop_tap(ev: InputEvent) -> bool:
	if ev is InputEventScreenTouch:
		return not (ev as InputEventScreenTouch).pressed and not (ev as InputEventScreenTouch).canceled
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		return mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed and not mb.canceled
	return false

static func press_feedback(btn: Button) -> void:
	if not is_instance_valid(btn) or btn.has_meta("_press_fb"):
		return
	btn.set_meta("_press_fb", true)
	var cb := func() -> void:
		if is_instance_valid(btn):
			btn.pivot_offset = btn.size * 0.5
	btn.resized.connect(cb)
	btn.tree_exiting.connect(func() -> void:
		if is_instance_valid(btn) and btn.resized.is_connected(cb):
			btn.resized.disconnect(cb)
	)
	btn.pivot_offset = btn.size * 0.5
