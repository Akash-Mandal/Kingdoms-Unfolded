extends CanvasLayer
var _panel: PanelContainer
var _text: Label
var _next_btn: Button
var _skip_btn: Button
var _progress: Label
var _step := 0
var _elapsed := 0.0
var _done := false
var _await_farm := false
var _await_advance := false
var _await_event := false
const MAX_SECONDS := 300.0
const STEPS: Array[Dictionary] = [
	{"title": "Welcome, Ruler", "hint": "Drag to look around, pinch to zoom, twist to turn. When ready, tap Farm and place it where the ghost turns green."},
	{"title": "Place a Farm", "hint": "Tap a field, or drag the ghost and let go where it is green. Farms feed the realm — grain→flour→bread."},
	{"title": "Mill & Bakery chain", "hint": "Next build a Mill then Bakery: grain→flour→food. Chain keeps winter alive."},
	{"title": "Tech & Build menu", "hint": "Open Build menu for housing, then Tech: unlocks boost yield. Try one research."},
	{"title": "Advance Time", "hint": "Great! Now press End Turn to let a month pass. Watch seasons change."},
	{"title": "Diplomacy & Help", "hint": "Rivals watch. Open ? Help (Build Chain / Tech / Diplomacy tabs) anytime."},
	{"title": "First Event", "hint": "The realm stirs… Resolve your first event by choosing an option when the banner appears."},
	{"title": "You’re Ready", "hint": "Basics mastered! Build mills & bakeries, research Tech, trade & rule. Hints fade now — good reign!"},
]

func _ready() -> void:
	layer = 8
	visible = false
	if FileAccess.file_exists("user://tutorial_done.flag"):
		return
	_build()
	visible = true
	_show_step(0)
	_connect_signals()
	set_process(true)

func _build() -> void:
	if _panel != null and is_instance_valid(_panel):
		return
	var margin := MarginContainer.new()
	margin.anchor_left = 0.0
	margin.anchor_right = 1.0
	margin.anchor_top = 1.0
	margin.anchor_bottom = 1.0
	margin.offset_top = -182.0
	margin.offset_bottom = -74.0
	margin.grow_vertical = Control.GROW_DIRECTION_BEGIN
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(margin)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.12, 0.10, 0.08, 0.92), 10, Color(0.9, 0.78, 0.35, 0.9), 2))
	margin.add_child(_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	_panel.add_child(v)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	v.add_child(top)
	_progress = Label.new()
	_progress.add_theme_font_size_override("font_size", 12)
	_progress.add_theme_color_override("font_color", Color(0.85, 0.8, 0.6))
	_progress.text = "Advisor 1/5"
	top.add_child(_progress)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(spacer)
	_skip_btn = UITheme.make_button("Skip", "ghost", Vector2(96, 44), 13)
	_skip_btn.pressed.connect(_finish)
	top.add_child(_skip_btn)
	_text = Label.new()
	_text.add_theme_font_size_override("font_size", 15)
	_text.add_theme_color_override("font_color", Color(1, 1, 0.92))
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size = Vector2(600, 0)
	v.add_child(_text)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(row)
	_next_btn = UITheme.make_button("Next →", "primary", Vector2(120, 48), 14)
	_next_btn.pressed.connect(_on_next)
	row.add_child(_next_btn)

func _connect_signals() -> void:
	if Game.has_signal("turned"):
		if not Game.turned.is_connected(_on_turned):
			Game.turned.connect(_on_turned)
	if Game.has_signal("event_occurred"):
		if not Game.event_occurred.is_connected(_on_event):
			Game.event_occurred.connect(_on_event)
	var bm: Node = get_parent().get_node_or_null("BuildingManager") if get_parent() != null else null
	if bm == null:
		bm = get_node_or_null("/root/Main/BuildingManager")
	if bm == null:
		push_warning("Tutorial: BuildingManager not found; farm step auto-detect disabled")
	call_deferred("_hook_building_signal")

func _hook_building_signal() -> void:
	if not Game.resources_changed.is_connected(_check_farm_placed):
		Game.resources_changed.connect(_check_farm_placed)

func _check_farm_placed() -> void:
	if _step == 1 or _step == 0:
		for b in Game.placed_buildings:
			if str(b.get("id", "")) == "farm":
				if _step < 2:
					_show_step(2)
				return

func _show_step(idx: int) -> void:
	_step = clampi(idx, 0, STEPS.size() - 1)
	var s: Dictionary = STEPS[_step]
	_progress.text = "Advisor %d/%d — %s" % [_step + 1, STEPS.size(), str(s.get("title", ""))]
	_text.text = str(s.get("hint", ""))
	_next_btn.text = "Done" if _step == STEPS.size() - 1 else "Next →"
	visible = true

func show_help() -> void:
	# Simple 3-tab help/codex: Build Chain / Tech / Diplomacy, ~200 words total.
	var help := "BUILD CHAIN: Farm grows grain, Mill grinds flour, Bakery bakes food. Keep stock >0 in winter (0.35x yield). Housing raises pop cap.\nTECH: Research boosts yield, caps, happiness. Cheap early techs snowball fastest.\nDIPLOMACY: Gifts raise trust, treaties block war 72%. Low army invites bigger raids. Tribute from vassals/trade funds you."
	_text.text = help
	_progress.text = "Codex — ? Help"
	visible = true

func _on_next() -> void:
	if _step == STEPS.size() - 1:
		_finish()
		return
	_show_step(_step + 1)

func _on_turned() -> void:
	if _step == 4:
		_show_step(5)

func _on_event(_ev: Dictionary) -> void:
	if _step == 6:
		_show_step(7)
		var t := get_tree().create_timer(4.0)
		t.timeout.connect(_finish)

func _process(delta: float) -> void:
	if _done:
		return
	_elapsed += delta
	if _elapsed >= MAX_SECONDS:
		_finish()
		return

func _finish() -> void:
	if _done:
		return
	_done = true
	visible = false
	var f := FileAccess.open("user://tutorial_done.flag", FileAccess.WRITE)
	if f != null:
		f.store_string(Time.get_datetime_string_from_system())
		f.close()
	set_process(false)

func reset_tutorial() -> void:
	_build()
	_connect_signals()
	_done = false
	_step = 0
	_elapsed = 0.0
	if FileAccess.file_exists("user://tutorial_done.flag"):
		DirAccess.remove_absolute("user://tutorial_done.flag")
	_show_step(0)
	visible = true
	set_process(true)
