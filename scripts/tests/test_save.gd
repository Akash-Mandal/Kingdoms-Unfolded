extends SceneTree
## Save v6: gzip .kingdom, legacy plain-JSON, migration, slots. Runs with the
## autoloads; tools/run_tests.sh gives it a private user:// directory.

const SECTIONS := 5
var _fails := 0
var _sections := 0
var _codec: GDScript
var _game: Node
var _slots: Node

func _initialize() -> void:
	_run.call_deferred()

func _expect(ok: bool, msg: String) -> void:
	if not ok:
		printerr("FAIL: " + msg)
		_fails += 1

func _run() -> void:
	await process_frame
	_codec = load("res://scripts/core/save_codec.gd")
	_game = root.get_node("Game")
	_slots = root.get_node("SaveSlots")
	_check_codec()
	_check_v6()
	_check_v5_migration()
	_check_slots()
	_check_exchange()
	_expect(_sections == SECTIONS, "every section ran to the end (%d of %d)" % [_sections, SECTIONS])
	if _fails > 0:
		printerr("FAILED: %d save checks" % _fails)
		quit(1)
		return
	print("OK: save v6 (codec, round-trip, v5 migration, slots, import/export)")
	quit(0)

func _gzipped(path: String) -> bool:
	var bytes := FileAccess.get_file_as_bytes(path)
	return bytes.size() > 2 and bytes[0] == 0x1f and bytes[1] == 0x8b

func _write_text(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()

## A save as the previous release wrote it.
func _v5_save(turns: int) -> Dictionary:
	return {
		"meta": {"version": 5, "turnCount": turns, "kingdomName": "Oldhold"},
		"gameState": {"buildings": [{"id": "house", "x": 4.0, "z": -8.0}], "population": {"count": 33.0, "happiness": 0.6}},
		"eventHistory": [], "settings": {"kingdom_name": "Oldhold"}, "ceState": {},
	}

func _check_codec() -> void:
	var path := "user://saves/codec.kingdom"
	var data := {"meta": {"version": 6}, "gameState": {"note": "é✓".repeat(500)}}
	_expect(_codec.write(path, data), "write")
	_expect(_gzipped(path), ".kingdom is gzip")
	_expect(FileAccess.get_file_as_bytes(path).size() < 400, "compressed")
	_expect(_codec.read(path) == data.merged({"meta": {"version": 6.0}}, true), "read back")
	_expect(_codec.write(path, {"meta": {}, "n": 1}), "overwrite")
	_expect((_codec.read(path + ".bak") as Dictionary).has("gameState"), "previous file kept as .bak")
	_write_text(path, "\u001f garbage")
	_expect((_codec.read_with_backup(path) as Dictionary).has("gameState"), "corrupt file falls back to .bak")
	var bad := FileAccess.open(path, FileAccess.WRITE)
	bad.store_buffer(PackedByteArray([0x1f, 0x8b, 8, 0, 0, 0]))
	bad.close()
	_expect(_codec.read(path).is_empty(), "truncated gzip is rejected")
	_expect(_codec.read("user://saves/nope.kingdom").is_empty(), "missing file")
	_codec.write("user://saves/plain.json", data)
	_expect(not _gzipped("user://saves/plain.json"), ".json stays readable text")
	_sections += 1

func _check_v6() -> void:
	_game.reset()
	_game.record_building("house", 8.0, 12.0)
	var placed: Dictionary = _game.placed_buildings[0]
	_expect(placed["modernization_progress"] == 0.0 and placed["visual_variant"] == 0, "era fields")
	_expect(placed["damage_ratio"] == 0.0 and placed["wear_condition"] == 0.0, "wear fields")
	var path := "user://saves/v6.kingdom"
	_expect(_game.save_to_file(path), "save")
	_expect(_gzipped(path), "gzipped")
	var data: Dictionary = _codec.read(path)
	_expect(int(data["meta"]["version"]) == 6 and int(data["meta"]["terrain_version"]) == 2, "v6 meta")
	var restored := [0]
	var count := func() -> void: restored[0] += 1
	_game.state_restored.connect(count)
	_game.placed_buildings.clear()
	_expect(_game.load_from_file(path), "load")
	_expect(_game.placed_buildings.size() == 1 and restored[0] == 1, "restored and announced")
	_game.state_restored.disconnect(count)
	var future := data.duplicate(true)
	future["meta"]["version"] = 99
	_codec.write("user://saves/future.kingdom", future)
	_expect(not _game.load_from_file("user://saves/future.kingdom"), "a newer save is refused")
	_expect(_game.placed_buildings.size() == 1, "refusal leaves the game alone")
	_sections += 1

func _check_v5_migration() -> void:
	_write_text("user://saves/old.json", JSON.stringify(_v5_save(14), "\t"))
	_game.reset()
	_expect(_game.load_from_file("user://saves/old.json"), "v5 plain JSON loads")
	_expect(_game.turn == 14 and _game.terrain_version == 1, "turn and legacy terrain")
	var b: Dictionary = _game.placed_buildings[0]
	_expect(b["id"] == "house" and b.has("modernization_progress") and b.has("wear_condition"), "fields added")
	# Asking for the new path finds the old file beside it.
	_game.reset()
	_expect(_game.load_from_file("user://saves/old.kingdom") and _game.turn == 14, "legacy fallback")
	_sections += 1

func _check_slots() -> void:
	_expect(_slots.slot_path(1).ends_with("slot_1.kingdom"), "slot extension")
	_write_text("user://saves/slot_1.json", JSON.stringify(_v5_save(7)))
	_expect(_slots.slot_exists(1), "old slot visible")
	var info: Dictionary = _slots.slot_info(1)
	_expect(info["exists"] and info["turn"] == 7 and info["display_name"] == "Oldhold", "old slot info")
	_expect(_slots.load_slot(1) and _game.turn == 7, "old slot loads")
	_expect(_slots.save_slot(1), "resave")
	_expect(FileAccess.file_exists("user://saves/slot_1.kingdom"), "written as .kingdom")
	_expect(FileAccess.file_exists("user://saves/slot_1.json"), "old file left in place")
	_expect(_slots.slot_info(1)["path"].ends_with(".kingdom"), "new file wins")
	_slots.delete_slot(1)
	_expect(not _slots.slot_exists(1), "delete removes both, so the old one cannot come back")
	_write_text("user://saves/autosave.json", JSON.stringify(_v5_save(21)))
	_expect(not _slots.slot_exists(0), "no slot 0 here")
	_expect(_slots.quick_load() and _game.turn == 21, "quick load reads it")
	_sections += 1

func _check_exchange() -> void:
	_game.reset()
	_game.record_building("house", 0.0, 0.0)
	_slots.save_slot(2)
	var out: String = _slots.export_kingdom(2, "user://exports/a.kingdom")
	_expect(out != "" and _gzipped(out), "export")
	_expect(_slots.import_kingdom(out, 3) and _slots.slot_exists(3), "import")
	_write_text("user://exports/legacy.kingdom", JSON.stringify(_v5_save(3)))
	_expect(_slots.import_kingdom("user://exports/legacy.kingdom", 4), "plain-JSON import")
	_expect(_gzipped(_slots.slot_path(4)) and _slots.slot_info(4)["turn"] == 3, "stored compressed")
	_write_text("user://exports/junk.kingdom", '{"hello": 1}')
	_expect(not _slots.import_kingdom("user://exports/junk.kingdom", 4), "not a kingdom")
	_expect(_slots.slot_info(4)["turn"] == 3, "bad import leaves the slot alone")
	_sections += 1
