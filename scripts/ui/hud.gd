extends CanvasLayer
## HUD — clean, uncluttered royal strategy interface with slim top status/resource bar,
## placement indicator, bottom quick-build & time dock, interactive Event Choice modal,
## and integration with the unified KingdomDrawer.

signal drawer_requested(tab_id: String)

const Roads := preload("res://scripts/world/roads.gd")

var _res_labels := {}
var _kingdom_label: Label
var _turn_label: Label
var _time_label: Label
var _season_label: Label
var _pop_label: Label
var _banner_dot: ColorRect
var _speed_btns: Dictionary = {}
var _build_btns: Dictionary = {}
var _build_mgr: Node3D
var _drawer: CanvasLayer
var _selected_id: String = ""

var _toast_panel: PanelContainer
var _toast_label: Label
var _toast_tween: Tween
var _place_banner: PanelContainer
var _place_label: Label
var _undo_btn: Button
var _month_card: PanelContainer
var _month_text: Label
var _event_modal: Control
var _event_title: Label
var _event_body: Label
var _event_choices: VBoxContainer
var _current_event: Dictionary = {}

var _dirty_resources := true
var _dirty_pop := true
var _dirty_time := true
var _dirty_build := true

const RES_META := {
	"food": ["🌾", Color(0.55, 0.88, 0.45)],
	"gold": ["💰", Color(0.96, 0.80, 0.36)],
	"wood": ["🪵", Color(0.82, 0.62, 0.42)],
	"stone": ["🪨", Color(0.76, 0.80, 0.86)],
	"iron": ["⚙️", Color(0.68, 0.78, 0.92)],
	"cloth": ["🧶", Color(0.88, 0.66, 0.82)],
	"horses": ["🐎", Color(0.84, 0.68, 0.48)],
	"knowledge": ["📜", Color(0.64, 0.82, 0.98)],
}

const QUICK_BUILD := ["house", "farm", "mill", "bakery", "market", "barracks"]

func _haptic(kind: String) -> void:
	var ac: Node = get_parent().get_node_or_null("Accessibility") if get_parent() != null else null
	if ac != null and ac.has_method("haptic_for_event"):
		ac.call("haptic_for_event", kind)
	elif DisplayServer.get_name() == "Android":
		Input.vibrate_handheld(30)

func _sfx(name: String, pitch: float = 1.0) -> void:
	var sx := get_node_or_null("/root/Sfx")
	if sx != null and sx.has_method("play"):
		sx.call("play", name, pitch)

func _ready() -> void:
	layer = 10
	if has_meta("build_mgr"):
		var mb: Variant = get_meta("build_mgr")
		if mb is Node3D:
			_build_mgr = mb as Node3D
	elif get_parent() != null:
		_build_mgr = get_parent().get_node_or_null("BuildingManager") as Node3D
	if _build_mgr != null:
		if _build_mgr.has_signal("place_failed") and not _build_mgr.place_failed.is_connected(_on_place_failed):
			_build_mgr.place_failed.connect(_on_place_failed)
		if _build_mgr.has_signal("placement_changed") and not _build_mgr.placement_changed.is_connected(_on_placement_changed):
			_build_mgr.placement_changed.connect(_on_placement_changed)
		if _build_mgr.has_signal("site_changed") and not _build_mgr.site_changed.is_connected(_on_site_changed):
			_build_mgr.site_changed.connect(_on_site_changed)
			_build_mgr.road_quoted.connect(_on_road_quoted)
	_build_hud()
	_connect_signals()
	_update_all()

func set_drawer(drawer: CanvasLayer) -> void:
	_drawer = drawer
	if _drawer != null and _drawer.has_signal("building_selected"):
		if not _drawer.building_selected.is_connected(_select_building):
			_drawer.building_selected.connect(_select_building)

func _connect_signals() -> void:
	if not Game.turned.is_connected(_on_turned):
		Game.turned.connect(_on_turned)
	if not Game.resources_changed.is_connected(_on_resources_changed):
		Game.resources_changed.connect(_on_resources_changed)
	if not Game.population_changed.is_connected(_on_pop_changed):
		Game.population_changed.connect(_on_pop_changed)
	if not Game.event_occurred.is_connected(_on_event):
		Game.event_occurred.connect(_on_event)
	if not TimeClock.hour_changed.is_connected(_on_hour):
		TimeClock.hour_changed.connect(_on_hour)
	if not TimeClock.speed_changed.is_connected(_on_speed):
		TimeClock.speed_changed.connect(_on_speed)
	var tn := get_node_or_null("/root/Tech")
	if tn != null and tn.has_signal("tech_unlocked"):
		tn.tech_unlocked.connect(func(id: String) -> void: _show_toast("✨ Unlocked: %s" % id.replace("_", " ").capitalize()))
	var ss := get_node_or_null("/root/SaveSlots")
	if ss != null and ss.has_signal("autosaved"):
		ss.autosaved.connect(func(_p: String) -> void: _show_toast("💾 Autosaved"))

func _open_drawer(tab: String) -> void:
	_sfx("ui_click")
	_haptic("tap")
	if _drawer != null and _drawer.has_method("toggle_tab"):
		_drawer.call("toggle_tab", tab)
	else:
		drawer_requested.emit(tab)

func _open_child_overlay(node_name: String) -> void:
	_sfx("ui_click")
	_haptic("tap")
	var parent := get_parent()
	if parent == null:
		return
	var pnl := parent.get_node_or_null(node_name) as CanvasLayer
	if pnl != null:
		pnl.visible = not pnl.visible
		if pnl.visible and pnl.has_method("open"):
			pnl.call("open")
	else:
		_show_toast("%s unavailable" % node_name)

func _build_hud() -> void:
	var insets := UITheme.safe_insets()
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# ───────── TOP BAR ─────────
	var top_panel := PanelContainer.new()
	top_panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	top_panel.add_theme_stylebox_override("panel", UITheme.bar_style(UITheme.BG_BAR, UITheme.GOLD_DIM))
	root.add_child(top_panel)

	var top_m := UITheme.margins(10 + int(insets["left"]), 6 + int(insets["top"]), 10 + int(insets["right"]), 6)
	top_panel.add_child(top_m)

	var top_v := UITheme.vbox(6)
	top_m.add_child(top_v)

	# Row 1: Kingdom identity + date + pop + quick kingdom tabs + settings
	var r1 := UITheme.hbox(8)
	top_v.add_child(r1)

	var banner_wrap := PanelContainer.new()
	banner_wrap.add_theme_stylebox_override("panel", UITheme.chip_style(Color(0.08, 0.095, 0.145, 0.96), UITheme.GOLD_DIM))
	var bh := UITheme.hbox(8)
	banner_wrap.add_child(bh)
	_banner_dot = ColorRect.new()
	_banner_dot.custom_minimum_size = Vector2(14, 14)
	_banner_dot.color = Color.html(str(Game.settings.get("banner_color", "#3d70b8")))
	bh.add_child(_banner_dot)
	_kingdom_label = UITheme.make_label(str(Game.settings.get("kingdom_name", "Eterna")), 15, UITheme.GOLD_BRIGHT)
	bh.add_child(_kingdom_label)
	r1.add_child(banner_wrap)

	_turn_label = UITheme.make_label("Y0 · M1", 14, UITheme.TEXT_MAIN)
	r1.add_child(_turn_label)
	_time_label = UITheme.make_label("06:00", 13, UITheme.TEXT_DIM)
	r1.add_child(_time_label)
	_season_label = UITheme.make_label("Spring · Clear", 13, UITheme.GREEN)
	r1.add_child(_season_label)
	_pop_label = UITheme.make_label("👥 50/60 · 60%", 13, UITheme.TEXT_MAIN)
	r1.add_child(_pop_label)

	var sp1 := Control.new()
	sp1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r1.add_child(sp1)

	var nav_defs := [
		["research", "🔬", "Research (60)"],
		["military", "⚔", "Military (18)"],
		["diplomacy", "🤝", "Diplomacy"],
		["quests", "🎯", "Quests"],
		["court", "👑", "Court"],
		["chronicle", "📜", "Chronicle"],
		["saves", "💾", "Save / Load"],
	]
	for nd in nav_defs:
		var tid: String = nd[0]
		var nb := UITheme.make_button(nd[1], "ghost", Vector2(40, 38), 15)
		nb.tooltip_text = nd[2]
		nb.pressed.connect(func() -> void: _open_drawer(tid))
		r1.add_child(nb)

	var ai_btn := UITheme.make_button("AI", "ghost", Vector2(40, 38), 12)
	ai_btn.tooltip_text = "Narrative AI Provider"
	ai_btn.pressed.connect(func() -> void: _open_child_overlay("NarrativeSettings"))
	r1.add_child(ai_btn)

	var gfx_btn := UITheme.make_button("GFX", "ghost", Vector2(44, 38), 12)
	gfx_btn.tooltip_text = "Graphics Settings"
	gfx_btn.pressed.connect(func() -> void: _open_child_overlay("GraphicsSettings"))
	r1.add_child(gfx_btn)

	var a11y_btn := UITheme.make_button("⚙", "ghost", Vector2(40, 38), 15)
	a11y_btn.tooltip_text = "Audio & Accessibility"
	a11y_btn.pressed.connect(func() -> void: _open_child_overlay("AccessibilityUI"))
	r1.add_child(a11y_btn)

	var menu_btn := UITheme.make_button("☰", "gold", Vector2(42, 38), 16)
	menu_btn.tooltip_text = "Kingdom Hall"
	menu_btn.pressed.connect(func() -> void: _open_drawer("build"))
	r1.add_child(menu_btn)

	# Row 2: Scrollable Resource Pills with stock + net flow
	var r2_sc := ScrollContainer.new()
	r2_sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	r2_sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	r2_sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r2_sc.custom_minimum_size = Vector2(0, 32)
	top_v.add_child(r2_sc)

	var r2 := UITheme.hbox(6)
	r2_sc.add_child(r2)
	for key in Game.RESOURCE_KEYS:
		var meta: Array = RES_META.get(key, ["•", UITheme.TEXT_MAIN])
		var chip := PanelContainer.new()
		chip.add_theme_stylebox_override("panel", UITheme.chip_style())
		var lbl := UITheme.make_label("%s 0" % meta[0], 13, meta[1])
		lbl.tooltip_text = str(key).capitalize()
		chip.add_child(lbl)
		r2.add_child(chip)
		_res_labels[key] = lbl

	# ───────── PLACEMENT BANNER ─────────
	_place_banner = PanelContainer.new()
	_place_banner.anchor_left = 0.5
	_place_banner.anchor_right = 0.5
	_place_banner.anchor_top = 0.0
	_place_banner.offset_left = -210.0
	_place_banner.offset_right = 210.0
	_place_banner.offset_top = 104.0
	_place_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_place_banner.visible = false
	_place_banner.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.08, 0.16, 0.11, 0.94), 12, UITheme.GREEN, 2))
	var pm := UITheme.margins(12, 6, 12, 6)
	_place_banner.add_child(pm)
	var ph := UITheme.hbox(10)
	pm.add_child(ph)
	_place_label = UITheme.make_label("Placing building…", 14, UITheme.TEXT_MAIN)
	_place_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ph.add_child(_place_label)
	_undo_btn = UITheme.make_button("Undo", "ghost", Vector2(72, 34), 12)
	_undo_btn.pressed.connect(func() -> void:
		var roads := get_parent().get_node_or_null("Roads")
		if roads != null and not roads.call("undo"):
			_show_toast("Nothing to undo"))
	_undo_btn.visible = false
	ph.add_child(_undo_btn)
	var pc := UITheme.make_button("✕ Cancel", "danger", Vector2(88, 34), 12)
	pc.pressed.connect(func() -> void: _select_building(""))
	ph.add_child(pc)
	root.add_child(_place_banner)

	# ───────── MONTH SUMMARY CARD (top-center, non-blocking) ─────────
	_month_card = PanelContainer.new()
	_month_card.anchor_left = 0.5
	_month_card.anchor_right = 0.5
	_month_card.anchor_top = 0.0
	_month_card.offset_left = -190.0
	_month_card.offset_right = 190.0
	_month_card.offset_top = 104.0
	_month_card.visible = false
	_month_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_month_card.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.07, 0.08, 0.13, 0.92), 12, UITheme.GOLD, 1))
	_month_text = UITheme.make_label("", 14, UITheme.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_CENTER)
	_month_card.add_child(_month_text)
	root.add_child(_month_card)

	# ───────── TOAST ─────────
	_toast_panel = PanelContainer.new()
	_toast_panel.anchor_left = 0.5
	_toast_panel.anchor_right = 0.5
	_toast_panel.anchor_bottom = 1.0
	_toast_panel.offset_left = -220.0
	_toast_panel.offset_right = 220.0
	_toast_panel.offset_top = -126.0
	_toast_panel.offset_bottom = -86.0
	_toast_panel.modulate.a = 0.0
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.add_theme_stylebox_override("panel", UITheme.panel_style(Color(0.06, 0.07, 0.11, 0.94), 10, UITheme.GOLD_DIM, 1))
	_toast_label = UITheme.make_label("", 14, UITheme.GOLD_BRIGHT, HORIZONTAL_ALIGNMENT_CENTER)
	_toast_panel.add_child(_toast_label)
	root.add_child(_toast_panel)

	# ───────── BOTTOM DOCK ─────────
	var bot_panel := PanelContainer.new()
	bot_panel.anchor_left = 0.0
	bot_panel.anchor_right = 1.0
	bot_panel.anchor_top = 1.0
	bot_panel.anchor_bottom = 1.0
	bot_panel.offset_left = 0.0
	bot_panel.offset_right = 0.0
	bot_panel.offset_top = -66.0 - float(insets["bottom"])
	bot_panel.offset_bottom = 0.0
	bot_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bot_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var bsb := UITheme.bar_style(UITheme.BG_BAR, Color.TRANSPARENT)
	bsb.border_width_top = 1
	bsb.border_color = UITheme.GOLD_DIM
	bot_panel.add_theme_stylebox_override("panel", bsb)
	root.add_child(bot_panel)

	var bot_m := UITheme.margins(10 + int(insets["left"]), 8, 10 + int(insets["right"]), 8 + int(insets["bottom"]))
	bot_panel.add_child(bot_m)

	var bh2 := UITheme.hbox(8)
	bot_m.add_child(bh2)

	# Quick-build buttons in scrollable left section
	var qb_sc := ScrollContainer.new()
	qb_sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	qb_sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	qb_sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bh2.add_child(qb_sc)

	var qb_row := UITheme.hbox(6)
	qb_sc.add_child(qb_row)

	var all_build_btn := UITheme.make_button("🏗 Build (%d)" % Catalog.building_ids().size(), "gold", Vector2(126, 48), 14)
	all_build_btn.pressed.connect(func() -> void: _open_drawer("build"))
	qb_row.add_child(all_build_btn)

	for bid in QUICK_BUILD:
		var def: Dictionary = Catalog.get_building(bid) if Catalog != null else {}
		var icon := str(def.get("icon", "🏠"))
		var nm := str(def.get("name", bid.capitalize()))
		var btn := UITheme.make_button("%s %s" % [icon, nm], "default", Vector2(98, 48), 13)
		btn.tooltip_text = _cost_tooltip(bid)
		var captured: String = str(bid)
		btn.pressed.connect(func() -> void: _select_building(captured))
		_build_btns[bid] = btn
		qb_row.add_child(btn)

	# Time & End Turn controls on the right thumb zone
	var right_row := UITheme.hbox(6)
	bh2.add_child(right_row)

	for s in [0, 1, 4, 12]:
		var lbl := "⏸" if s == 0 else "×%d" % s
		var sb := UITheme.make_button(lbl, "ghost", Vector2(44, 48), 14)
		var sv: int = int(s)
		sb.pressed.connect(func() -> void:
			TimeClock.set_speed(sv)
			_sfx("ui_click")
			_haptic("tap")
		)
		_speed_btns[s] = sb
		right_row.add_child(sb)

	var end_btn := UITheme.make_button("► End Turn", "primary", Vector2(124, 48), 15)
	end_btn.pressed.connect(func() -> void:
		TimeClock.end_turn_now()
		_sfx("door", 1.1)
		_haptic("turn")
	)
	right_row.add_child(end_btn)

	# ───────── INTERACTIVE EVENT CHOICE MODAL ─────────
	_build_event_modal(root)

func _build_event_modal(root: Control) -> void:
	_event_modal = Control.new()
	_event_modal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_event_modal.visible = false
	_event_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(_event_modal)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.04, 0.58)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_event_modal.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_event_modal.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(540, 0)
	card.add_theme_stylebox_override("panel", UITheme.panel_style(UITheme.BG_PANEL, 16, UITheme.GOLD, 2))
	center.add_child(card)

	var m := UITheme.margins(22, 18, 22, 18)
	card.add_child(m)

	var v := UITheme.vbox(12)
	m.add_child(v)

	_event_title = UITheme.make_title("Royal Dispatch", 20)
	v.add_child(_event_title)

	_event_body = UITheme.make_label("", 15, UITheme.TEXT_MAIN, HORIZONTAL_ALIGNMENT_CENTER)
	_event_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_event_body)

	v.add_child(HSeparator.new())

	_event_choices = UITheme.vbox(8)
	v.add_child(_event_choices)

func _show_event_modal(ev: Dictionary) -> void:
	if _event_modal == null or ev.is_empty():
		return
	var choices: Array = ev.get("choices", []) if typeof(ev.get("choices", [])) == TYPE_ARRAY else []
	if choices.is_empty():
		_show_toast("📜 %s" % str(ev.get("text", "An event occurred.")).substr(0, 60))
		return
	_current_event = ev
	var cat := str(ev.get("category", ev.get("type", "event"))).capitalize()
	var nm := str(ev.get("name", cat))
	_event_title.text = "📜 %s" % nm
	_event_body.text = str(ev.get("text", ""))
	for c in _event_choices.get_children():
		c.queue_free()
	for raw_ch in choices:
		if not (raw_ch is Dictionary):
			continue
		var ch := raw_ch as Dictionary
		var cid := str(ch.get("id", ""))
		var lbl := str(ch.get("label", "Proceed"))
		var eff_txt := _fmt_effects(ch.get("effects", {}))
		var full_txt := "%s   (%s)" % [lbl, eff_txt] if eff_txt != "" else lbl
		var btn := UITheme.make_button(full_txt, "gold", Vector2(0, 46), 14)
		btn.pressed.connect(func() -> void:
			Game.apply_event_choice(ev.get("id", ""), cid)
			_event_modal.visible = false
			_sfx("coin", 1.05)
			_show_toast("Decision enacted: %s" % lbl)
		)
		_event_choices.add_child(btn)
	_event_modal.visible = true

func _fmt_effects(eff: Variant) -> String:
	if typeof(eff) != TYPE_DICTIONARY:
		return ""
	var parts: PackedStringArray = []
	for k in (eff as Dictionary).keys():
		var val := float(eff[k])
		if k == "happiness":
			parts.append("♥%+.0f%%" % (val * 100.0))
		else:
			parts.append("%s %+.0f" % [str(k).capitalize(), val])
	return ", ".join(parts)

func _select_building(id: String) -> void:
	_selected_id = id
	_undo_btn.visible = Roads.is_drawing_tool(id)
	_place_label.add_theme_color_override("font_color", UITheme.TEXT_MAIN)
	if _build_mgr != null:
		_build_mgr.selected_id = id
	_update_build_buttons_immediate()
	_sfx("ui_click", 1.0 if id != "" else 0.8)
	_haptic("tap")
	if id == "":
		if _place_banner != null:
			_place_banner.visible = false
	else:
		var def: Dictionary = Catalog.get_building(id) if Catalog != null else {}
		if Roads.is_drawing_tool(id):
			_on_road_quoted({})
			_place_banner.visible = true
		elif _place_banner != null:
			_place_label.text = "%s %s (%s) · tap or drag to place" % [str(def.get("icon", "🏠")), str(def.get("name", id)), _cost_tooltip(id)]
			_place_banner.visible = true

func _on_placement_changed(id: String) -> void:
	_selected_id = id
	if _place_banner != null:
		_place_banner.visible = (id != "")
	_update_build_buttons_immediate()

## Price of the road being drawn; {} between strokes.
func _on_road_quoted(quote: Dictionary) -> void:
	var info: Dictionary = Roads.tool_info(_selected_id)
	if info.is_empty():
		return
	var title := "%s %s" % [info["icon"], info["name"]]
	if quote.is_empty():
		_place_label.text = title + " · drag to draw"
		return
	var parts: PackedStringArray = []
	for key: String in quote["cost"]:
		parts.append("%d %s" % [int(quote["cost"][key]), key.capitalize()])
	_place_label.text = "%s · %d m · %s" % [title, int(quote["length"]), ", ".join(parts) if quote["ok"] else str(quote["reason"])]
	_place_label.add_theme_color_override("font_color", UITheme.TEXT_MAIN if quote["ok"] else UITheme.RED.lightened(0.4))

## Says how the ground under the ghost suits the building.
func _on_site_changed(site: Dictionary) -> void:
	if _selected_id == "" or _place_label == null:
		return
	var def: Dictionary = Catalog.get_building(_selected_id)
	var title := "%s %s" % [str(def.get("icon", "🏠")), str(def.get("name", _selected_id))]
	var note := str(site["note"])
	var percent: int = roundi((float(site["mult"]) - 1.0) * 100.0)
	if note == "":
		_place_label.text = "%s (%s) · tap or drag to place" % [title, _cost_tooltip(_selected_id)]
	elif float(site["mult"]) <= 0.0:
		_place_label.text = "%s · %s — see the map" % [title, note]
	else:
		_place_label.text = "%s · %s%s" % [title, note, " %+d%%" % percent if percent != 0 else ""]
	var colour: Color = UITheme.TEXT_MAIN if note == "" or percent == 0 else (UITheme.GREEN.lightened(0.3) if percent > 0 else UITheme.RED.lightened(0.4))
	_place_label.add_theme_color_override("font_color", colour)

## A found site: its story, and what it gave.
func show_discovery(site: Dictionary) -> void:
	_event_title.text = "🧭 %s" % str(site["name"])
	_event_body.text = str(site["text"])
	for c in _event_choices.get_children():
		c.queue_free()
	var btn := UITheme.make_button("Claim  (%s)" % _fmt_effects(site["reward"]), "gold", Vector2(0, 48), 14)
	btn.pressed.connect(func() -> void: _event_modal.visible = false)
	_event_choices.add_child(btn)
	_event_modal.visible = true
	_sfx("coin", 1.05)

func _cost_tooltip(id: String) -> String:
	var def: Dictionary = Catalog.get_building(id) if Catalog != null else {}
	var cost: Dictionary = def.get("cost", {})
	if cost.is_empty():
		return "Free"
	var parts: PackedStringArray = []
	for k in cost:
		parts.append("%s %s" % [str(cost[k]), str(k).capitalize()])
	return ", ".join(parts)

func _flush_dirty() -> void:
	if _dirty_resources:
		_dirty_resources = false
		if _kingdom_label != null:
			_kingdom_label.text = str(Game.settings.get("kingdom_name", "Eterna"))
		if _banner_dot != null:
			_banner_dot.color = Color.html(str(Game.settings.get("banner_color", "#3d70b8")))
		for key in Game.RESOURCE_KEYS:
			var lab: Label = _res_labels.get(key)
			if lab == null: continue
			var stock := int(maxf(0.0, Game.get_stock(key)))
			var r: Dictionary = Game.resources.get(key, {})
			var net := (float(r.get("prod", 0.0)) + float(Game.building_prod.get(key, 0.0))) - (float(r.get("cons", 0.0)) + float(Game.building_cons.get(key, 0.0)))
			var meta: Array = RES_META.get(key, ["•", UITheme.TEXT_MAIN])
			var sign_s := "%+d" % int(roundf(net)) if absf(net) >= 0.5 else "0"
			lab.text = "%s %d (%s)" % [meta[0], stock, sign_s]
		_dirty_build = true
	if _dirty_pop:
		_dirty_pop = false
		var cap := int(Game.pop_capacity_base + float(Game.building_cap.get("housing", 0.0)))
		var hap := int(clampf(Game.pop_happiness, 0.0, 1.0) * 100.0)
		_pop_label.text = "👥 %d/%d · ♥%d%%" % [int(maxf(0.0, Game.pop_count)), cap, hap]
	if _dirty_build:
		_dirty_build = false
		_update_build_buttons_immediate()
	if _dirty_time:
		_dirty_time = false
		_time_label.text = TimeClock.time_of_day()
		var s := Game.season().capitalize()
		var w := "Clear"
		var weather := get_parent().get_node_or_null("Weather") if get_parent() != null else null
		if weather != null and "state" in weather:
			w = str(weather.get("state")).capitalize()
		_season_label.text = "%s · %s" % [s, w]

func _update_build_buttons_immediate() -> void:
	for id in _build_btns:
		var btn: Button = _build_btns[id]
		var affordable: bool = bool(_build_mgr.call("can_afford", id)) if _build_mgr != null and _build_mgr.has_method("can_afford") else true
		btn.disabled = not affordable
		if id == _selected_id:
			UITheme.restyle_button(btn, "tab_active")
		else:
			UITheme.restyle_button(btn, "default" if affordable else "ghost")

func _on_turned() -> void:
	_turn_label.text = "Y%d · M%d" % [Game.year, Game.month]
	_dirty_pop = true
	_dirty_resources = true
	_dirty_time = true
	_show_month_card()

func _on_resources_changed() -> void:
	_dirty_resources = true

func _on_pop_changed() -> void:
	_dirty_pop = true

func _on_hour(_h: float) -> void:
	_dirty_time = true

func _on_speed(s: int) -> void:
	for k in _speed_btns:
		UITheme.restyle_button(_speed_btns[k] as Button, "gold" if int(k) == s else "ghost")

func _on_event(ev: Dictionary) -> void:
	if str(ev.get("type", "")) == "game_over":
		return
	if _event_modal != null and not _event_modal.visible:
		_show_event_modal(ev)
	else:
		_show_toast("📜 %s" % str(ev.get("text", "")).substr(0, 56))

func _on_place_failed(reason: String) -> void:
	_show_toast("⚠ " + reason)

func _show_month_card() -> void:
	if _month_card == null:
		return
	_month_text.text = "Year %d · Month %d (%s)  ·  Pop %d  ·  Food %d" % [
		Game.year, Game.month, Game.season().capitalize(), int(Game.pop_count), int(Game.get_stock("food"))
	]
	_month_card.visible = true
	var t := get_tree().create_timer(2.4)
	t.timeout.connect(func() -> void:
		if is_instance_valid(_month_card):
			_month_card.visible = false
	)

func _show_toast(msg: String) -> void:
	if _toast_panel == null:
		return
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_label.text = msg
	_toast_panel.modulate.a = 1.0
	_toast_tween = create_tween()
	_toast_tween.tween_interval(2.1)
	_toast_tween.tween_property(_toast_panel, "modulate:a", 0.0, 0.45)

func _process(_delta: float) -> void:
	if _dirty_resources or _dirty_pop or _dirty_build or _dirty_time:
		_flush_dirty()

func _update_all() -> void:
	_on_turned()
	_on_resources_changed()
	_on_pop_changed()
	_on_hour(TimeClock.sim_hour)
	_on_speed(TimeClock.speed)
	_flush_dirty()
