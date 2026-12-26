extends CanvasLayer

signal start_requested(cfg: Dictionary)
signal continue_requested

var _step := 0
const STEP_TITLES: PackedStringArray = ["World", "Kingdom", "Ruler", "Starting"]

var _hero_view: Control
var _wizard_view: Control

const ChartJob := preload("res://scripts/ui/chart_job.gd")
const Atlas := preload("res://scripts/world/gen/atlas.gd")
const PREVIEW := 246.0
var _preview: TextureRect
var _preview_name: Label
var _preview_detail: Label
var _preview_wait: Timer
var _chart_job: ChartJob

var _seed_edit: LineEdit
var _era_btn: OptionButton
var _diff_btn: OptionButton
var _kingdom_name: LineEdit
var _banner_btn: ColorPickerButton
var _sigil_btn: OptionButton
var _gov_btn: OptionButton
var _religion_btn: OptionButton
var _culture_btn: OptionButton
var _ruler_name: LineEdit
var _ruler_age: SpinBox
var _ruler_gender: OptionButton
var _legacy_btn: OptionButton
var _trait_checks: Array[CheckBox] = []
var _trait_vals: PackedStringArray = []
var _territory_btn: OptionButton
var _rivals_spin: SpinBox
var _scenario_btn: OptionButton
var _season_btn: OptionButton
var _res_sliders: Dictionary = {}
var _res_labels: Dictionary = {}

var _panels: Array[Control] = []
var _step_pills: Array[Label] = []
var _back_btn: Button
var _next_btn: Button
var _apply_btn: Button
var _title_lbl: Label

const TRAITS_24: PackedStringArray = [
	"Industrious", "Charismatic", "Scholarly", "Warlord", "Just", "Pious",
	"Merchant's Eye", "Diplomat", "Hardy", "Wise", "Brave", "Generous",
	"Master Builder", "Horse Lord", "Iron Will", "Weaver's Friend",
	"Cruel", "Greedy", "Paranoid", "Sickly", "Slothful", "Arrogant",
	"Wasteful", "Cowardly"
]

const RES_KEYS_8: PackedStringArray = ["food", "gold", "wood", "stone", "iron", "cloth", "horses", "knowledge"]
const SIGILS: PackedStringArray = ["Eagle", "Lion", "Dragon", "Wolf", "Bear", "Stag", "Raven", "Sun"]
const GOVS: PackedStringArray = ["Feudal", "Tribal", "Theocratic", "Republic", "Autocracy", "Oligarchy"]
const RELIGIONS: PackedStringArray = ["Old Gods", "One Faith", "Ancestors", "Nature", "None"]
const CULTURES: PackedStringArray = ["Highland", "Lowland", "Desert", "Northern", "Riverfolk", "Imperial"]
const ERAS: PackedStringArray = ["Ancient", "Medieval", "Renaissance", "Custom"]
const DIFFS: PackedStringArray = ["Peaceful", "Iron", "Chaos", "Legendary"]
const GENDERS: PackedStringArray = ["Male", "Female", "Other"]
const LEGACIES: PackedStringArray = ["Conqueror", "Builder", "Sage", "Diplomat", "Explorer", "Guardian"]
const TERRITORIES: PackedStringArray = ["Small", "Medium", "Large", "Huge"]
const SCENARIOS: PackedStringArray = ["Default", "Fertile Lands", "Harsh Winter", "Raiders Nearby", "Rich Veins", "Isolated"]
const SEASONS: PackedStringArray = ["Spring", "Summer", "Autumn", "Winter"]

func _ready() -> void:
	layer = 100
	_build_ui()

func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Subtle translucent dark gradient veil over the live orbiting 3D kingdom!
	var veil := ColorRect.new()
	veil.color = Color(0.03, 0.04, 0.075, 0.42)
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(veil)

	_hero_view = _build_hero_view()
	root.add_child(_hero_view)

	_wizard_view = _build_wizard_view()
	_wizard_view.visible = false
	root.add_child(_wizard_view)

func _build_hero_view() -> Control:
	var c := Control.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(540, 0)
	card.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.05, 0.06, 0.10, 0.84), 18, UITheme.GOLD, 2))
	center.add_child(card)

	var m := UITheme.margins(34, 28, 34, 28)
	card.add_child(m)
	var v := UITheme.vbox(14)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	m.add_child(v)

	# Crest icon
	if ResourceLoader.exists("res://icon.png"):
		var tex := load("res://icon.png") as Texture2D
		if tex != null:
			var icon_wrap := CenterContainer.new()
			var tr := TextureRect.new()
			tr.texture = tex
			tr.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tr.custom_minimum_size = Vector2(96, 96)
			icon_wrap.add_child(tr)
			v.add_child(icon_wrap)

	var eyebrow := UITheme.make_label("ROYAL EDITION · 1.0", 12, UITheme.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(eyebrow)

	var title := UITheme.make_title("KINGDOMS UNFOLDED", 34)
	v.add_child(title)

	var subtitle := UITheme.make_label("Shape a living medieval realm, command armies,\nand forge a dynasty remembered for centuries.", 15, UITheme.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER)
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(subtitle)

	v.add_child(HSeparator.new())

	if SaveSlots.slot_exists(0):
		var cont_btn := UITheme.make_button("▶  Continue Reign", "gold", Vector2(0, 52), 18)
		cont_btn.pressed.connect(func() -> void: continue_requested.emit())
		UITheme.press_feedback(cont_btn)
		v.add_child(cont_btn)

	var new_btn := UITheme.make_button("👑  Found New Kingdom", "primary", Vector2(0, 52), 17)
	new_btn.pressed.connect(func() -> void:
		_hero_view.visible = false
		_wizard_view.visible = true
		if _preview.texture == null:
			_request_preview()
	)
	UITheme.press_feedback(new_btn)
	v.add_child(new_btn)

	var quick_btn := UITheme.make_button("⚡  Quick Start", "default", Vector2(0, 48), 16)
	quick_btn.pressed.connect(_quick_start)
	UITheme.press_feedback(quick_btn)
	v.add_child(quick_btn)

	var ver := UITheme.make_label("Offline-first · 40 Buildings · 60 Techs · 120 Events · Real 3D World", 12, UITheme.TEXT_FAINT, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(ver)
	return c

func _build_wizard_view() -> Control:
	var c := Control.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_STOP

	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.04, 0.075, 0.72)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(880, 560)
	panel.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.068, 0.078, 0.118, 0.96), 16, UITheme.GOLD_DIM, 2))
	center.add_child(panel)

	var margin := UITheme.margins(22, 18, 22, 18)
	panel.add_child(margin)
	var vbox := UITheme.vbox(12)
	margin.add_child(vbox)

	var head := UITheme.hbox(8)
	vbox.add_child(head)
	var home_btn := UITheme.make_button("← Title", "ghost", Vector2(96, 42), 14)
	home_btn.pressed.connect(func() -> void:
		_wizard_view.visible = false
		_hero_view.visible = true
	)
	head.add_child(home_btn)
	_title_lbl = UITheme.make_title("Found New Kingdom — World", 22)
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title_lbl)
	var quick_top := UITheme.make_button("⚡ Quick Start", "gold", Vector2(132, 42), 14)
	quick_top.pressed.connect(_quick_start)
	head.add_child(quick_top)

	var pills := UITheme.hbox(10)
	pills.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(pills)
	for i in 4:
		var lbl := UITheme.make_label("%d. %s" % [i + 1, STEP_TITLES[i]], 13, UITheme.GOLD_BRIGHT if i == 0 else UITheme.TEXT_FAINT, HORIZONTAL_ALIGNMENT_CENTER)
		lbl.custom_minimum_size = Vector2(110, 26)
		pills.add_child(lbl)
		_step_pills.append(lbl)

	vbox.add_child(HSeparator.new())

	var content := PanelContainer.new()
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.custom_minimum_size = Vector2(820, 360)
	content.add_theme_stylebox_override("panel", UITheme.panel_style(UITheme.BG_CARD_ALT, 12, UITheme.GOLD_LINE, 1))
	vbox.add_child(content)

	var cm := UITheme.margins(16, 12, 16, 12)
	content.add_child(cm)

	var body := Control.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cm.add_child(body)

	var s1 := _build_step1()
	var s2 := _build_step2()
	var s3 := _build_step3()
	var s4 := _build_step4()
	for p in [s1, s2, s3, s4]:
		p.set_anchors_preset(Control.PRESET_FULL_RECT)
		body.add_child(p)
		_panels.append(p)
		p.visible = false
	_panels[0].visible = true

	var nav := UITheme.hbox(10)
	nav.alignment = BoxContainer.ALIGNMENT_BEGIN
	vbox.add_child(nav)
	_back_btn = _btn("← Back", func() -> void: _go(-1), "ghost")
	_back_btn.custom_minimum_size = Vector2(130, 48)
	_back_btn.disabled = true
	nav.add_child(_back_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nav.add_child(spacer)

	_next_btn = _btn("Next Step →", func() -> void: _go(1), "default")
	_next_btn.custom_minimum_size = Vector2(160, 48)
	nav.add_child(_next_btn)

	_apply_btn = _btn("👑 Begin Reign", func() -> void: _apply(), "primary")
	_apply_btn.custom_minimum_size = Vector2(180, 48)
	_apply_btn.visible = false
	nav.add_child(_apply_btn)
	return c

func _btn(text: String, cb: Callable, kind: String = "default") -> Button:
	var b := UITheme.make_button(text, kind, Vector2(96, UITheme.TOUCH_MIN), 16)
	b.pressed.connect(cb)
	UITheme.press_feedback(b)
	return b

func _opt(items: PackedStringArray, selected: int = 0) -> OptionButton:
	return UITheme.make_option(items, selected)

func _label(t: String, sz: int = 14) -> Label:
	return UITheme.make_label(t, sz, UITheme.TEXT_MAIN)

func _make_step_scroll() -> Dictionary:
	var sc := ScrollContainer.new()
	sc.set_anchors_preset(Control.PRESET_FULL_RECT)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var v := UITheme.vbox(10)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(v)
	return {"scroll": sc, "vbox": v}

func _field_row(parent: VBoxContainer, label_text: String, control: Control) -> void:
	var row := UITheme.hbox(12)
	row.alignment = BoxContainer.ALIGNMENT_BEGIN
	var lab := _label(label_text, 15)
	lab.custom_minimum_size = Vector2(170, 44)
	lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lab.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	row.add_child(lab)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	parent.add_child(row)

func _build_step1() -> Control:
	var bag := _make_step_scroll()
	var sc: ScrollContainer = bag["scroll"]
	var v: VBoxContainer = bag["vbox"]
	var seed_row := UITheme.hbox(10)
	v.add_child(seed_row)
	var lab := _label("World Seed", 15)
	lab.custom_minimum_size = Vector2(170, 44)
	lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lab.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	seed_row.add_child(lab)
	_seed_edit = UITheme.make_input(Vector2(200, 44), 15)
	_seed_edit.placeholder_text = "e.g. 12345 or myworld"
	_seed_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	_seed_edit.text = str(rng.randi_range(1, 999999))
	seed_row.add_child(_seed_edit)
	var rnd := _btn("🎲 Random", func() -> void:
		var r := RandomNumberGenerator.new()
		r.randomize()
		_seed_edit.text = str(r.randi_range(1, 999999))
		_request_preview()
	, "gold")
	rnd.custom_minimum_size = Vector2(120, 44)
	seed_row.add_child(rnd)
	_territory_btn = _opt(TERRITORIES, 1)
	_field_row(v, "Territory Size", _territory_btn)
	_era_btn = _opt(ERAS, 1)
	_field_row(v, "Historical Era", _era_btn)
	_diff_btn = _opt(DIFFS, 0)
	_field_row(v, "Difficulty", _diff_btn)
	var hint := _label("Seed generates your terrain, forests, rivers, and rivals. Difficulty adjusts economy, plagues, and rival aggression.", 13)
	hint.add_theme_color_override("font_color", UITheme.TEXT_FAINT)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(hint)
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := UITheme.hbox(18)
	row.add_child(sc)
	row.add_child(_build_preview())
	return row

## A chart of the land the chosen seed and size will give.
func _build_preview() -> Control:
	var box := UITheme.vbox(6)
	box.custom_minimum_size = Vector2(PREVIEW, 0)
	_preview = TextureRect.new()
	_preview.custom_minimum_size = Vector2(PREVIEW, PREVIEW)
	_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	box.add_child(_preview)
	_preview_name = UITheme.make_label("", 17, UITheme.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_CENTER)
	box.add_child(_preview_name)
	_preview_detail = UITheme.make_label("Surveying…", 13, UITheme.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER)
	box.add_child(_preview_detail)
	_chart_job = ChartJob.new()
	add_child(_chart_job)
	_chart_job.painted.connect(_on_preview_painted)
	_preview_wait = Timer.new()
	_preview_wait.one_shot = true
	_preview_wait.wait_time = 0.35
	_preview_wait.timeout.connect(_request_preview)
	add_child(_preview_wait)
	_seed_edit.text_changed.connect(func(_t: String) -> void: _preview_wait.start())
	_territory_btn.item_selected.connect(func(_i: int) -> void: _request_preview())
	return box

func _request_preview() -> void:
	_preview_detail.text = "Surveying…"
	_chart_job.request(null, _seed_value(), TERRITORIES[_territory_btn.selected].to_lower(), 256)

func _on_preview_painted(image: Image, world: RefCounted) -> void:
	_preview.texture = ImageTexture.create_from_image(image)
	_preview_name.text = "Isle of " + Atlas.name_island(_seed_value())
	_preview_detail.text = "%d rivers · %d lakes · %d peaks" % [world.get("rivers").size(), world.get("lakes").size(), world.get("peaks").size()]

func _seed_value() -> int:
	var seed_text: String = _seed_edit.text.strip_edges()
	var value: int = int(seed_text) if seed_text.is_valid_int() else int(abs(hash(seed_text)) % 999999) + 1
	return value if value != 0 else 1

func _build_step2() -> Control:
	var bag := _make_step_scroll()
	var sc: ScrollContainer = bag["scroll"]
	var v: VBoxContainer = bag["vbox"]
	_kingdom_name = UITheme.make_input(Vector2(0, 44), 15)
	_kingdom_name.placeholder_text = "Kingdom name"
	_kingdom_name.text = "Eterna"
	_field_row(v, "Kingdom Name", _kingdom_name)
	_banner_btn = ColorPickerButton.new()
	_banner_btn.custom_minimum_size = Vector2(120, 44)
	_banner_btn.color = Color(0.24, 0.44, 0.72)
	_field_row(v, "Banner Color", _banner_btn)
	_sigil_btn = _opt(SIGILS, 0)
	_field_row(v, "Royal Sigil", _sigil_btn)
	_gov_btn = _opt(GOVS, 0)
	_field_row(v, "Government", _gov_btn)
	_religion_btn = _opt(RELIGIONS, 0)
	_field_row(v, "State Faith", _religion_btn)
	_culture_btn = _opt(CULTURES, 0)
	_field_row(v, "Culture", _culture_btn)
	return sc

func _build_step3() -> Control:
	var bag := _make_step_scroll()
	var sc: ScrollContainer = bag["scroll"]
	var v: VBoxContainer = bag["vbox"]
	_ruler_name = UITheme.make_input(Vector2(0, 44), 15)
	_ruler_name.placeholder_text = "Ruler name"
	_ruler_name.text = "Aurelia"
	_field_row(v, "Ruler Name", _ruler_name)
	_ruler_age = SpinBox.new()
	_ruler_age.min_value = 16
	_ruler_age.max_value = 80
	_ruler_age.step = 1
	_ruler_age.value = 28
	_ruler_age.custom_minimum_size = Vector2(0, 44)
	_field_row(v, "Age", _ruler_age)
	_ruler_gender = _opt(GENDERS, 1)
	_field_row(v, "Gender", _ruler_gender)
	_legacy_btn = _opt(LEGACIES, 1)
	_field_row(v, "Legacy Path", _legacy_btn)
	var tl := _label("Ruler Traits (choose up to 3):", 14)
	tl.add_theme_color_override("font_color", UITheme.GOLD)
	v.add_child(tl)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 6)
	v.add_child(grid)
	for t in TRAITS_24:
		var cb := CheckBox.new()
		cb.text = t
		cb.custom_minimum_size = Vector2(0, 40)
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cb.add_theme_font_size_override("font_size", 14)
		var cbt: CheckBox = cb
		cb.toggled.connect(func(pressed: bool) -> void: _on_trait_toggle(cbt, pressed))
		grid.add_child(cb)
		_trait_checks.append(cb)
		_trait_vals.append(t)
	return sc

func _on_trait_toggle(cb: CheckBox, _pressed: bool) -> void:
	var count := 0
	for c in _trait_checks:
		if c.button_pressed:
			count += 1
	if count > 3:
		cb.button_pressed = false

func _build_step4() -> Control:
	var bag := _make_step_scroll()
	var sc: ScrollContainer = bag["scroll"]
	var v: VBoxContainer = bag["vbox"]
	_rivals_spin = SpinBox.new()
	_rivals_spin.min_value = 2
	_rivals_spin.max_value = 5
	_rivals_spin.step = 1
	_rivals_spin.value = 3
	_rivals_spin.custom_minimum_size = Vector2(0, 44)
	_field_row(v, "Rival Kingdoms (2–5)", _rivals_spin)
	_scenario_btn = _opt(SCENARIOS, 0)
	_field_row(v, "Scenario", _scenario_btn)
	_season_btn = _opt(SEASONS, 0)
	_field_row(v, "Starting Season", _season_btn)
	var res_title := _label("Starting Stockpiles (0–200):", 14)
	res_title.add_theme_color_override("font_color", UITheme.GOLD)
	v.add_child(res_title)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 6)
	v.add_child(grid)
	for key in RES_KEYS_8:
		var row := UITheme.hbox(8)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var lab := _label(key.capitalize(), 14)
		lab.custom_minimum_size = Vector2(88, 36)
		lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(lab)
		var slider := HSlider.new()
		slider.min_value = 0
		slider.max_value = 200
		slider.step = 5
		slider.value = 100
		slider.custom_minimum_size = Vector2(120, 36)
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(slider)
		var val := _label("100", 14)
		val.custom_minimum_size = Vector2(36, 36)
		val.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(val)
		var captured_val: Label = val
		slider.value_changed.connect(func(v2: float) -> void: captured_val.text = str(int(v2)))
		_res_sliders[key] = slider
		_res_labels[key] = val
		grid.add_child(row)
	return sc

func _go(dir: int) -> void:
	var nxt := clampi(_step + dir, 0, 3)
	if nxt == _step:
		return
	_panels[_step].visible = false
	_step = nxt
	_panels[_step].visible = true
	_refresh_nav()

func _refresh_nav() -> void:
	_title_lbl.text = "Found New Kingdom — %s" % STEP_TITLES[_step]
	for i in _step_pills.size():
		var col := UITheme.GOLD_BRIGHT if i == _step else (UITheme.GREEN if i < _step else UITheme.TEXT_FAINT)
		_step_pills[i].add_theme_color_override("font_color", col)
	_back_btn.disabled = _step == 0
	_next_btn.visible = _step < 3
	_apply_btn.visible = _step == 3

func _apply() -> void:
	start_requested.emit(_collect())

func _quick_start() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	start_requested.emit({
		"world_seed": rng.randi_range(1, 999999),
		"era": "medieval", "difficulty": "peaceful",
		"kingdom_name": "Eterna", "banner_color": "#3d70b8",
		"sigil": "eagle", "gov": "feudal", "religion": "old_gods",
		"culture": "highland", "ruler_name": "Aurelia",
		"ruler_age": 28, "ruler_gender": "female", "traits": ["Wise", "Industrious"],
		"legacy_path": "builder", "territory_size": "medium",
		"rivals": 3, "scenario": "default", "starting_season": "spring",
		"resources": {"food": 130, "gold": 110, "wood": 110, "stone": 90, "iron": 60, "cloth": 60, "horses": 40, "knowledge": 45},
	})

func _collect() -> Dictionary:
	var seed_val := _seed_value()
	var traits: PackedStringArray = []
	for i in _trait_checks.size():
		if _trait_checks[i].button_pressed:
			traits.append(_trait_vals[i])
	var res: Dictionary = {}
	for k in RES_KEYS_8:
		var s: HSlider = _res_sliders[k]
		res[k] = int(s.value) if s != null else 100
	var kname := _kingdom_name.text.strip_edges()
	var rname := _ruler_name.text.strip_edges()
	return {
		"world_seed": seed_val,
		"era": ERAS[_era_btn.selected].to_lower(),
		"difficulty": DIFFS[_diff_btn.selected].to_lower(),
		"kingdom_name": kname if kname != "" else "Eterna",
		"banner_color": _banner_btn.color.to_html(false),
		"sigil": SIGILS[_sigil_btn.selected].to_lower(),
		"gov": GOVS[_gov_btn.selected].to_lower(),
		"religion": RELIGIONS[_religion_btn.selected].to_lower(),
		"culture": CULTURES[_culture_btn.selected].to_lower(),
		"ruler_name": rname if rname != "" else "Aurelia",
		"ruler_age": int(_ruler_age.value),
		"ruler_gender": GENDERS[_ruler_gender.selected].to_lower(),
		"traits": traits,
		"legacy_path": LEGACIES[_legacy_btn.selected].to_lower(),
		"territory_size": TERRITORIES[_territory_btn.selected].to_lower(),
		"rivals": int(_rivals_spin.value),
		"scenario": SCENARIOS[_scenario_btn.selected].to_lower().replace(" ", "_"),
		"starting_season": SEASONS[_season_btn.selected].to_lower(),
		"resources": res,
	}
