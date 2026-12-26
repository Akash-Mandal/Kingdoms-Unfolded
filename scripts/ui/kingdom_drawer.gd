extends CanvasLayer
## KingdomDrawer — unified royal tabbed management overlay giving full interactive
## access to Build (40), Research (60), Military (18), Diplomacy, Quests, Court,
## Chronicle/Events, Scenarios, Save/Load (5 slots), and Settings.

signal building_selected(id: String)
signal battle_requested
signal open_overlay(name: String)

const Roads := preload("res://scripts/world/roads.gd")
const TABS: Array[Dictionary] = [
	{"id": "build", "label": "🏗 Build"},
	{"id": "research", "label": "🔬 Research"},
	{"id": "military", "label": "⚔ Military"},
	{"id": "diplomacy", "label": "🤝 Diplomacy"},
	{"id": "quests", "label": "🎯 Quests"},
	{"id": "court", "label": "👑 Court"},
	{"id": "chronicle", "label": "📜 Chronicle"},
	{"id": "scenarios", "label": "🌍 Scenarios"},
	{"id": "saves", "label": "💾 Saves"},
]

const ECON_IDS := ["house","farm","mill","bakery","granary","market","sawmill","fishery","apiary","windmill","guild_hall","trading_post","quarry","iron_mine","saltworks"]
const MIL_IDS := ["barracks","archery_range","stable","siege_workshop","walls","watchtower","garrison","drydock","armory","war_college"]
const CIVIC_IDS := ["school","library","town_hall","courthouse","hospital","tavern","bathhouse","festival_ground","park"]
const REL_IDS := ["chapel","temple","monastery","shrine","cathedral","pilgrim_rest"]

var _panel: PanelContainer
var _title_lbl: Label
var _tab_btns: Dictionary = {}
var _body_scroll: ScrollContainer
var _body: VBoxContainer
var _active_tab := "build"
var _build_cat := "all"
var _tech_branch := "agriculture"
var _build_mgr: Node3D
var _status_lbl: Label

func _ready() -> void:
	layer = 40
	visible = false
	_build_ui()
	_connect_signals()

func setup(build_mgr: Node3D) -> void:
	_build_mgr = build_mgr

func open_tab(tab_id: String) -> void:
	_active_tab = tab_id
	visible = true
	_refresh()

func close() -> void:
	visible = false

func toggle_tab(tab_id: String) -> void:
	if visible and _active_tab == tab_id:
		visible = false
	else:
		open_tab(tab_id)

func _connect_signals() -> void:
	if Game != null:
		if not Game.turned.is_connected(_on_data_changed):
			Game.turned.connect(_on_data_changed)
		if not Game.resources_changed.is_connected(_on_data_changed):
			Game.resources_changed.connect(_on_data_changed)
		if not Game.military_changed.is_connected(_on_data_changed):
			Game.military_changed.connect(_on_data_changed)
	var dip := get_node_or_null("/root/Diplomacy")
	if dip != null and dip.has_signal("diplomacy_changed") and not dip.diplomacy_changed.is_connected(_on_data_changed):
		dip.diplomacy_changed.connect(_on_data_changed)
	var tech := get_node_or_null("/root/Tech")
	if tech != null and tech.has_signal("tech_unlocked") and not tech.tech_unlocked.is_connected(_on_str_changed):
		tech.tech_unlocked.connect(_on_str_changed)

func _on_data_changed() -> void:
	if visible:
		_refresh()

func _on_str_changed(_s: String) -> void:
	if visible:
		_refresh()

func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.025, 0.045, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(ev: InputEvent) -> void:
		if UITheme.is_backdrop_tap(ev):
			close()
	)
	root.add_child(dim)

	var m_outer := UITheme.margins(26, 20, 26, 20)
	m_outer.set_anchors_preset(Control.PRESET_FULL_RECT)
	m_outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(m_outer)

	_panel = PanelContainer.new()
	_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_panel.add_theme_stylebox_override("panel", UITheme.panel_style(UITheme.BG_PANEL, 16, UITheme.GOLD_DIM, 2))
	m_outer.add_child(_panel)

	var m_in := UITheme.margins(16, 12, 16, 12)
	_panel.add_child(m_in)

	var v := UITheme.vbox(10)
	m_in.add_child(v)

	# Header
	var hdr := UITheme.hbox(10)
	v.add_child(hdr)
	_title_lbl = UITheme.make_title("Kingdom Hall", 22)
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(_title_lbl)

	_status_lbl = UITheme.make_label("", 13, UITheme.GOLD)
	hdr.add_child(_status_lbl)

	var close_btn := UITheme.make_button("✕ Close", "danger", Vector2(96, 40), 14)
	close_btn.pressed.connect(close)
	hdr.add_child(close_btn)

	# Tab Bar (scrollable for small screens)
	var tab_sc := ScrollContainer.new()
	tab_sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tab_sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	tab_sc.custom_minimum_size = Vector2(0, 48)
	v.add_child(tab_sc)

	var tab_row := UITheme.hbox(6)
	tab_sc.add_child(tab_row)
	for t in TABS:
		var tid: String = str(t["id"])
		var tb := UITheme.make_button(str(t["label"]), "ghost", Vector2(104, 42), 14)
		tb.pressed.connect(func() -> void:
			_active_tab = tid
			_refresh()
		)
		tab_row.add_child(tb)
		_tab_btns[tid] = tb

	v.add_child(HSeparator.new())

	# Main scrollable body
	_body_scroll = ScrollContainer.new()
	_body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(_body_scroll)

	_body = UITheme.vbox(10)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_scroll.add_child(_body)

func _flash_status(msg: String) -> void:
	if _status_lbl != null:
		_status_lbl.text = msg

func _refresh() -> void:
	for tid in _tab_btns.keys():
		UITheme.restyle_button(_tab_btns[tid] as Button, "tab_active" if tid == _active_tab else "ghost")
	for c in _body.get_children():
		c.queue_free()
	match _active_tab:
		"build":
			_title_lbl.text = "🏗 Royal Construction — 40 Buildings"
			_render_build()
		"research":
			_title_lbl.text = "🔬 Royal Academy — 60 Technologies"
			_render_research()
		"military":
			_title_lbl.text = "⚔ War Room — 18 Unit Types"
			_render_military()
		"diplomacy":
			_title_lbl.text = "🤝 Diplomacy & Treaties"
			_render_diplomacy()
		"quests":
			_title_lbl.text = "🎯 Main Quest & Missions"
			_render_quests()
		"court":
			_title_lbl.text = "👑 Royal Court & Succession"
			_render_court()
		"chronicle":
			_title_lbl.text = "📜 Events & Kingdom Chronicle"
			_render_chronicle()
		"scenarios":
			_title_lbl.text = "🌍 Scenarios & Challenges"
			_render_scenarios()
		"saves":
			_title_lbl.text = "💾 Save & Load Reign"
			_render_saves()

func _building_category(id: String) -> String:
	if ECON_IDS.has(id): return "economy"
	if MIL_IDS.has(id): return "military"
	if CIVIC_IDS.has(id): return "civic"
	if REL_IDS.has(id): return "religious"
	return "special"

func _render_build() -> void:
	var filter_row := UITheme.hbox(6)
	_body.add_child(filter_row)
	for cat in [["all", "All (%d)" % Catalog.building_ids().size()], ["economy", "Economy"], ["military", "Military"], ["civic", "Civic"], ["religious", "Religious"], ["special", "Special"]]:
		var cid: String = cat[0]
		var fb := UITheme.make_button(cat[1], "gold" if _build_cat == cid else "ghost", Vector2(96, 38), 13)
		fb.pressed.connect(func() -> void:
			_build_cat = cid
			_refresh()
		)
		filter_row.add_child(fb)

	var tools := UITheme.hbox(6)
	_body.add_child(tools)
	for kind: String in Roads.KINDS:
		var info: Dictionary = Roads.KINDS[kind]
		var tb := UITheme.make_button("%s %s" % [info["icon"], info["name"]], "default", Vector2(0, 48), 13)
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.tooltip_text = "Drag on the ground to draw"
		tb.pressed.connect(func() -> void:
			building_selected.emit("road:" + kind)
			close())
		tools.add_child(tb)

	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	_body.add_child(grid)

	var ids: Array = Catalog.building_ids() if Catalog != null else []
	for raw_id in ids:
		var id := str(raw_id)
		if _build_cat != "all" and _building_category(id) != _build_cat:
			continue
		var def: Dictionary = Catalog.get_building(id)
		var afford: bool = _build_mgr.can_afford(id) if _build_mgr != null and _build_mgr.has_method("can_afford") else true
		var card := UITheme.make_card(Vector2(0, 128), UITheme.BG_CARD if afford else Color(0.08, 0.08, 0.11, 0.8))
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var m := UITheme.margins(10, 8, 10, 8)
		card.add_child(m)
		var cv := UITheme.vbox(4)
		m.add_child(cv)
		var head := UITheme.make_label("%s  %s" % [str(def.get("icon", "🏠")), str(def.get("name", id))], 15, UITheme.GOLD_BRIGHT if afford else UITheme.TEXT_FAINT)
		cv.add_child(head)
		cv.add_child(UITheme.make_label("Cost: %s" % _fmt_dict(def.get("cost", {})), 12, UITheme.TEXT_MAIN if afford else UITheme.RED))
		var eff_parts: PackedStringArray = []
		var prod_s := _fmt_dict(def.get("prod", {}), "+")
		if prod_s != "Free":
			eff_parts.append(prod_s)
		var cap_s := _fmt_dict(def.get("capacity", {}), "+cap ")
		if cap_s != "Free":
			eff_parts.append(cap_s)
		if not eff_parts.is_empty():
			cv.add_child(UITheme.make_label(", ".join(eff_parts), 12, UITheme.GREEN))
		var sp := Control.new()
		sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
		cv.add_child(sp)
		var bid := id
		var btn := UITheme.make_button("Place" if afford else "Need Resources", "primary" if afford else "ghost", Vector2(0, 38), 13)
		btn.disabled = not afford
		btn.pressed.connect(func() -> void:
			building_selected.emit(bid)
			close()
		)
		cv.add_child(btn)
		grid.add_child(card)

func _render_research() -> void:
	var tn := get_node_or_null("/root/Tech")
	var rid := str(tn.get("researching")) if tn != null else ""
	var prog := float(tn.get("progress")) if tn != null else 0.0
	var top_card := UITheme.make_card()
	var tm := UITheme.margins(12, 10, 12, 10)
	top_card.add_child(tm)
	var tv := UITheme.vbox(6)
	tm.add_child(tv)
	if rid != "" and tn != null:
		var ent: Dictionary = Catalog.get_tech(rid)
		var total := maxf(1.0, float((ent.get("cost", {}) as Dictionary).get("knowledge", 1.0)))
		tv.add_child(UITheme.make_label("Active: %s  (%d / %d Knowledge)" % [str(ent.get("name", rid)), int(prog), int(total)], 15, UITheme.GOLD_BRIGHT))
		tv.add_child(UITheme.make_progress(prog, total, UITheme.GOLD, 12.0))
	else:
		var unlocked_cnt: int = (tn.get("unlocked") as Array).size() if tn != null else 0
		tv.add_child(UITheme.make_label("No active research — %d / 60 unlocked. Choose a technology below." % unlocked_cnt, 14, UITheme.TEXT_DIM))
	_body.add_child(top_card)

	var branch_row := UITheme.hbox(6)
	_body.add_child(branch_row)
	for br in [["agriculture", "🌾 Agri"], ["military", "⚔ Mil"], ["commerce", "💰 Trade"], ["architecture", "🏛 Arch"], ["arcane", "✨ Arcane"], ["governance", "⚖ Gov"]]:
		var bid: String = br[0]
		var fb := UITheme.make_button(br[1], "gold" if _tech_branch == bid else "ghost", Vector2(100, 38), 13)
		fb.pressed.connect(func() -> void:
			_tech_branch = bid
			_refresh()
		)
		branch_row.add_child(fb)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	_body.add_child(grid)

	var entries: Array[Dictionary] = Catalog.tech_by_branch(_tech_branch) if Catalog != null and Catalog.has_method("tech_by_branch") else []
	for e in entries:
		var tid := str(e.get("id", ""))
		var unlocked := bool(tn.call("is_unlocked", tid)) if tn != null else false
		var is_res := bool(tn.call("is_researching", tid)) if tn != null else false
		var can := bool(tn.call("can_unlock", tid)) if tn != null else false
		var card_bg := Color(0.11, 0.22, 0.15, 0.94) if unlocked else (Color(0.24, 0.20, 0.10, 0.94) if is_res else UITheme.BG_CARD)
		var card := UITheme.make_card(Vector2(0, 118), card_bg)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var m := UITheme.margins(10, 8, 10, 8)
		card.add_child(m)
		var cv := UITheme.vbox(4)
		m.add_child(cv)
		cv.add_child(UITheme.make_label("%s  %s" % [str(e.get("icon", "•")), str(e.get("name", tid))], 15, UITheme.GOLD_BRIGHT if unlocked or is_res else UITheme.TEXT_MAIN))
		cv.add_child(UITheme.make_label("Cost: %s" % _fmt_dict(e.get("cost", {})), 12, UITheme.TEXT_DIM))
		var vis := str(e.get("visible_upgrade", ""))
		if vis != "":
			var vl := UITheme.make_label(vis, 12, UITheme.GREEN)
			vl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			cv.add_child(vl)
		var prereqs: Array = e.get("prereqs", [])
		if not prereqs.is_empty() and not unlocked:
			var pl := UITheme.make_label("Requires: %s" % ", ".join(prereqs), 11, UITheme.TEXT_FAINT)
			pl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			cv.add_child(pl)
		var btxt := "✓ Unlocked" if unlocked else ("⏳ Researching" if is_res else ("Research" if can else "Locked"))
		var bkind := "ghost" if not can else "primary"
		var btn := UITheme.make_button(btxt, bkind, Vector2(0, 38), 13)
		btn.disabled = unlocked or is_res or not can
		var captured := tid
		btn.pressed.connect(func() -> void:
			if tn != null and tn.call("start_research", captured):
				_flash_status("Started researching %s" % str(e.get("name", captured)))
				_refresh()
		)
		cv.add_child(btn)
		grid.add_child(card)

func _render_military() -> void:
	var mil := get_node_or_null("/root/Military")
	var power := Game.military_power("plains")
	var banner := UITheme.make_card(Vector2.ZERO, Color(0.18, 0.10, 0.12, 0.94))
	var bm := UITheme.margins(14, 10, 14, 10)
	banner.add_child(bm)
	var bh := UITheme.hbox(12)
	bm.add_child(bh)
	var pl := UITheme.make_label("⚔ Total Army Power: %.0f" % power, 18, UITheme.GOLD_BRIGHT)
	pl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bh.add_child(pl)
	var battle_btn := UITheme.make_button("⚔ Launch 3D Battle", "danger", Vector2(180, 44), 14)
	battle_btn.pressed.connect(func() -> void:
		battle_requested.emit()
		close()
	)
	bh.add_child(battle_btn)
	_body.add_child(banner)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	_body.add_child(grid)

	var ids: Array = Catalog.unit_ids() if Catalog != null else []
	for raw_id in ids:
		var id := str(raw_id)
		var def: Dictionary = Catalog.get_unit(id)
		var ustate: Dictionary = (mil.units.get(id, {}) as Dictionary) if mil != null and id in mil.units else {}
		var cnt := int(ustate.get("count", 0))
		var morale := float(ustate.get("morale", 0.7))
		var card := UITheme.make_card()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var m := UITheme.margins(10, 8, 10, 8)
		card.add_child(m)
		var cv := UITheme.vbox(4)
		m.add_child(cv)
		var row := UITheme.hbox(8)
		cv.add_child(row)
		var nl := UITheme.make_label("%s %s (T%d)" % [str(def.get("icon", "⚔")), str(def.get("name", id)), int(def.get("tier", 1))], 15, UITheme.GOLD_BRIGHT)
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nl)
		row.add_child(UITheme.make_label("Owned: %d" % cnt, 13, UITheme.GREEN if cnt > 0 else UITheme.TEXT_FAINT))
		cv.add_child(UITheme.make_label("STR %s · SPD %s · Morale %d%%" % [str(def.get("strength", 5)), str(def.get("speed", 1)), int(morale * 100.0)], 12, UITheme.TEXT_DIM))
		cv.add_child(UITheme.make_label("Cost: %s" % _fmt_dict(def.get("cost", {})), 12, UITheme.TEXT_MAIN))
		var btns := UITheme.hbox(6)
		cv.add_child(btns)
		var uid := id
		for amt in [1, 5]:
			var tb := UITheme.make_button("Train +%d" % amt, "primary", Vector2(92, 36), 12)
			tb.pressed.connect(func() -> void:
				if Game.military_train(uid, amt):
					_flash_status("Trained %d %s" % [amt, str(def.get("name", uid))])
					_refresh()
				else:
					_flash_status("Not enough resources")
			)
			btns.add_child(tb)
		var db := UITheme.make_button("Disband 1", "ghost", Vector2(92, 36), 12)
		db.disabled = cnt <= 0
		db.pressed.connect(func() -> void:
			if mil != null and mil.has_method("disband"):
				mil.call("disband", uid, 1)
				_refresh()
		)
		btns.add_child(db)
		grid.add_child(card)

func _render_diplomacy() -> void:
	var dip := get_node_or_null("/root/Diplomacy")
	if dip == null:
		_body.add_child(UITheme.make_label("Diplomacy module unavailable.", 15, UITheme.RED))
		return
	var kids: Array = dip.kingdom_ids() if dip.has_method("kingdom_ids") else []
	if kids.is_empty():
		_body.add_child(UITheme.make_label("No rival realms encountered yet. Begin a new kingdom to generate neighbors.", 15, UITheme.TEXT_DIM))
		return
	for raw_kid in kids:
		var kid := str(raw_kid)
		var k: Dictionary = dip.get_kingdom(kid)
		var r: Dictionary = dip.get_relation(kid)
		var score := int(r.get("score", 0))
		var trust := float(r.get("trust", 0.0))
		var treaty := str(r.get("treaty", "none"))
		var card := UITheme.make_card()
		var m := UITheme.margins(12, 10, 12, 10)
		card.add_child(m)
		var cv := UITheme.vbox(6)
		m.add_child(cv)
		var top := UITheme.hbox(10)
		cv.add_child(top)
		var nl := UITheme.make_label("🏰 %s" % str(k.get("name", kid)), 17, UITheme.GOLD_BRIGHT)
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(nl)
		top.add_child(UITheme.make_label("%s · Power %.0f · Treaty: %s" % [str(k.get("culture", "?")).capitalize(), float(k.get("power", 0.0)), treaty.replace("_", " ").capitalize()], 13, UITheme.TEXT_DIM))
		var bar_col := UITheme.GREEN if score >= 20 else (UITheme.RED if score <= -20 else UITheme.GOLD)
		cv.add_child(UITheme.make_progress(float(score + 100), 200.0, bar_col, 10.0))
		cv.add_child(UITheme.make_label("Relation %+d  ·  Trust %d%%" % [score, int((trust + 1.0) * 50.0)], 12, UITheme.TEXT_MAIN))
		var row := UITheme.hbox(8)
		cv.add_child(row)
		var gbtn := UITheme.make_button("🎁 Gift 15g", "gold", Vector2(118, 38), 13)
		gbtn.pressed.connect(func() -> void:
			if dip.gift_to(kid, 15):
				_flash_status("Sent 15 gold to %s" % str(k.get("name", kid)))
			else:
				_flash_status("Need 15 gold")
			_refresh()
		)
		row.add_child(gbtn)
		for tid in ["non_aggression_pact", "trade_agreement", "alliance"]:
			var tb := UITheme.make_button(tid.replace("_", " ").capitalize(), "primary" if treaty == tid else "default", Vector2(140, 38), 12)
			tb.disabled = treaty == tid
			tb.pressed.connect(func() -> void:
				if dip.has_method("propose_treaty"):
					var ok := bool(dip.call("propose_treaty", kid, tid))
					_flash_status("Treaty signed!" if ok else "Relation/trust too low")
					_refresh()
			)
			row.add_child(tb)
		if treaty != "none":
			var bbtn := UITheme.make_button("Break Pact", "danger", Vector2(110, 38), 12)
			bbtn.pressed.connect(func() -> void:
				if dip.has_method("break_treaty"):
					dip.call("break_treaty", kid)
					_refresh()
			)
			row.add_child(bbtn)
		_body.add_child(card)

func _render_quests() -> void:
	var mn := get_node_or_null("/root/Missions")
	if mn == null:
		_body.add_child(UITheme.make_label("Missions unavailable.", 15, UITheme.RED))
		return
	var act: Dictionary = mn.call("get_current_act") if mn.has_method("get_current_act") else {}
	var act_card := UITheme.make_card(Vector2.ZERO, Color(0.16, 0.14, 0.08, 0.95))
	var am := UITheme.margins(14, 12, 14, 12)
	act_card.add_child(am)
	var av := UITheme.vbox(6)
	am.add_child(av)
	av.add_child(UITheme.make_label("MAIN QUEST — %s" % str(act.get("title", act.get("name", "Foundations"))).to_upper(), 16, UITheme.GOLD_BRIGHT))
	var desc := UITheme.make_label(str(act.get("description", act.get("summary", "Build your kingdom and endure."))), 14, UITheme.TEXT_MAIN)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	av.add_child(desc)
	_body.add_child(act_card)

	var active: Array = mn.get("active") if "active" in mn else []
	_body.add_child(UITheme.make_label("Active Side Missions (%d)" % active.size(), 15, UITheme.GOLD))
	if active.is_empty():
		_body.add_child(UITheme.make_label("New missions are offered as turns advance.", 13, UITheme.TEXT_DIM))
	for mobj in active:
		if not (mobj is Dictionary):
			continue
		var md := mobj as Dictionary
		var card := UITheme.make_card()
		var mm := UITheme.margins(12, 10, 12, 10)
		card.add_child(mm)
		var mv := UITheme.vbox(4)
		mm.add_child(mv)
		mv.add_child(UITheme.make_label("%s  [%s]" % [str(md.get("name", md.get("id", "Mission"))), str(md.get("category", "misc")).capitalize()], 15, UITheme.GOLD_BRIGHT))
		var d2 := UITheme.make_label(str(md.get("description", "")), 13, UITheme.TEXT_DIM)
		d2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		mv.add_child(d2)
		_body.add_child(card)

func _render_court() -> void:
	var suc := get_node_or_null("/root/Succession")
	var court := get_parent().get_node_or_null("Court") if get_parent() != null else null
	var ruler_card := UITheme.make_card(Vector2.ZERO, Color(0.15, 0.12, 0.20, 0.94))
	var rm := UITheme.margins(14, 12, 14, 12)
	ruler_card.add_child(rm)
	var rv := UITheme.vbox(6)
	rm.add_child(rv)
	var rname := str(Game.settings.get("ruler_name", "Aurelia"))
	var rage := int(Game.settings.get("ruler_age", 28))
	var heir_txt := "No designated heir"
	if suc != null:
		if suc.has_method("get_ruler"):
			var r: Dictionary = suc.call("get_ruler")
			if not r.is_empty():
				rname = str(r.get("name", rname))
				rage = int(r.get("age", rage))
		if suc.has_method("get_heir"):
			var h: Dictionary = suc.call("get_heir")
			if not h.is_empty():
				heir_txt = "Heir: %s (age %d)" % [str(h.get("name", "?")), int(h.get("age", 0))]
	rv.add_child(UITheme.make_label("👑 Ruler: %s (Age %d)" % [rname, rage], 18, UITheme.GOLD_BRIGHT))
	rv.add_child(UITheme.make_label("%s  ·  %s  ·  %s" % [heir_txt, str(Game.settings.get("gov", "feudal")).capitalize(), str(Game.settings.get("religion", "old_gods")).replace("_", " ").capitalize()], 14, UITheme.TEXT_DIM))
	_body.add_child(ruler_card)

	if court != null:
		_body.add_child(UITheme.make_label("Royal Council", 15, UITheme.GOLD))
		var advs: Array = court.get("advisors") if "advisors" in court else []
		var grid := GridContainer.new()
		grid.columns = 2
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_theme_constant_override("h_separation", 10)
		grid.add_theme_constant_override("v_separation", 10)
		_body.add_child(grid)
		for a in advs:
			if not (a is Dictionary): continue
			var ad := a as Dictionary
			var c := UITheme.make_card()
			c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var cm := UITheme.margins(10, 8, 10, 8)
			c.add_child(cm)
			var cv := UITheme.vbox(4)
			cm.add_child(cv)
			cv.add_child(UITheme.make_label("%s" % str(ad.get("name", "Advisor")), 15, UITheme.TEXT_MAIN))
			cv.add_child(UITheme.make_label("%s · %s" % [str(ad.get("role", "")).capitalize(), str(ad.get("trait", ""))], 12, UITheme.TEXT_DIM))
			var loy := float(ad.get("loyalty", 0.6))
			cv.add_child(UITheme.make_progress(loy, 1.0, UITheme.GREEN if loy > 0.6 else UITheme.GOLD, 8.0))
			grid.add_child(c)

func _render_chronicle() -> void:
	var chron := get_node_or_null("/root/Chronicle")
	var entries: Array = []
	if chron != null and "entries" in chron:
		entries = chron.get("entries") as Array
	_body.add_child(UITheme.make_label("Recent Events (%d)" % Game.events.size(), 15, UITheme.GOLD))
	if Game.events.is_empty():
		_body.add_child(UITheme.make_label("Your chronicle begins as turns unfold.", 14, UITheme.TEXT_DIM))
	var shown := 0
	for ev in Game.events:
		if shown >= 25:
			break
		shown += 1
		var c := UITheme.make_card()
		var cm := UITheme.margins(12, 8, 12, 8)
		c.add_child(cm)
		var cv := UITheme.vbox(4)
		cm.add_child(cv)
		var cat := str(ev.get("category", ev.get("type", "event"))).capitalize()
		cv.add_child(UITheme.make_label("Turn %d · %s" % [int(ev.get("turn", 0)), cat], 12, UITheme.GOLD))
		var tl := UITheme.make_label(str(ev.get("text", "")), 14, UITheme.TEXT_MAIN)
		tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cv.add_child(tl)
		_body.add_child(c)
	if not entries.is_empty():
		_body.add_child(UITheme.make_label("Narrated Chronicle", 15, UITheme.GOLD))
		for e in entries.slice(0, 12):
			if not (e is Dictionary): continue
			var l := UITheme.make_label("• " + str((e as Dictionary).get("text", "")), 13, UITheme.TEXT_DIM)
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_body.add_child(l)

func _render_scenarios() -> void:
	var scn := get_node_or_null("/root/Scenarios")
	var ids: Array = scn.scenario_ids() if scn != null and scn.has_method("scenario_ids") else []
	var active := str(scn.get("active_id")) if scn != null and "active_id" in scn else ""
	for raw_id in ids:
		var sid := str(raw_id)
		var ent: Dictionary = scn.call("get_scenario", sid) if scn != null else {}
		var is_act := sid == active
		var card := UITheme.make_card(Vector2.ZERO, Color(0.16, 0.22, 0.14, 0.94) if is_act else UITheme.BG_CARD)
		var cm := UITheme.margins(12, 10, 12, 10)
		card.add_child(cm)
		var ch := UITheme.hbox(10)
		cm.add_child(ch)
		var cv := UITheme.vbox(4)
		cv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ch.add_child(cv)
		cv.add_child(UITheme.make_label("%s  %s" % [str(ent.get("icon", "🌍")), str(ent.get("name", sid))], 16, UITheme.GOLD_BRIGHT))
		var dl := UITheme.make_label(str(ent.get("description", ent.get("timeline_label", ""))), 13, UITheme.TEXT_DIM)
		dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cv.add_child(dl)
		var btn := UITheme.make_button("Active" if is_act else "Apply", "ghost" if is_act else "primary", Vector2(100, 42), 13)
		btn.disabled = is_act
		btn.pressed.connect(func() -> void:
			if scn != null and scn.has_method("apply_scenario"):
				scn.call("apply_scenario", sid)
				_flash_status("Applied scenario: %s" % str(ent.get("name", sid)))
				_refresh()
		)
		ch.add_child(btn)
		_body.add_child(card)

func _render_saves() -> void:
	var ss := get_node_or_null("/root/SaveSlots")
	if ss == null:
		_body.add_child(UITheme.make_label("Save system unavailable.", 15, UITheme.RED))
		return
	for i in 5:
		var info: Dictionary = ss.call("slot_info", i)
		var exists := bool(info.get("exists", false))
		var card := UITheme.make_card()
		var cm := UITheme.margins(12, 10, 12, 10)
		card.add_child(cm)
		var ch := UITheme.hbox(10)
		cm.add_child(ch)
		var cv := UITheme.vbox(2)
		cv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ch.add_child(cv)
		var title := "Slot %d — %s" % [i + 1, str(info.get("display_name", "Empty")) if exists else "Empty Slot"]
		cv.add_child(UITheme.make_label(title, 16, UITheme.GOLD_BRIGHT if exists else UITheme.TEXT_FAINT))
		if exists:
			cv.add_child(UITheme.make_label("Turn %d  ·  %s" % [int(info.get("turn", 0)), str(info.get("date", ""))], 12, UITheme.TEXT_DIM))
		var idx := i
		var sb := UITheme.make_button("Save", "primary", Vector2(88, 40), 13)
		sb.pressed.connect(func() -> void:
			ss.call("save_slot", idx, str(Game.settings.get("kingdom_name", "Kingdom")))
			_flash_status("Saved to Slot %d" % (idx + 1))
			_refresh()
		)
		ch.add_child(sb)
		var lb := UITheme.make_button("Load", "default", Vector2(88, 40), 13)
		lb.disabled = not exists
		lb.pressed.connect(func() -> void:
			if ss.call("load_slot", idx):
				_flash_status("Loaded Slot %d" % (idx + 1))
				close()
		)
		ch.add_child(lb)
		var db := UITheme.make_button("Delete", "danger", Vector2(88, 40), 13)
		db.disabled = not exists
		db.pressed.connect(func() -> void:
			ss.call("delete_slot", idx)
			_refresh()
		)
		ch.add_child(db)
		_body.add_child(card)

func _fmt_dict(d: Variant, prefix: String = "") -> String:
	if typeof(d) != TYPE_DICTIONARY or (d as Dictionary).is_empty():
		return "Free"
	var parts: PackedStringArray = []
	for k in (d as Dictionary).keys():
		var fv := float(d[k])
		var num_s := str(int(roundf(fv))) if is_equal_approx(fv, roundf(fv)) else ("%.1f" % fv)
		parts.append("%s%s %s" % [prefix, num_s, str(k).replace("_", " ").capitalize()])
	return ", ".join(parts)
