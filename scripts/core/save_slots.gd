extends Node
const MAX_SLOTS := 5
const AUTOSAVE_INTERVAL := 5
const SAVE_DIR := "user://saves"
const EXPORT_DIR := "user://exports"
const SaveCodec := preload("res://scripts/core/save_codec.gd")
signal slot_saved(idx: int, path: String)
signal slot_loaded(idx: int, path: String)
signal autosaved(path: String)
signal exported(path: String)

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	DirAccess.make_dir_recursive_absolute(EXPORT_DIR)
	var g: Node = get_node_or_null("/root/Game")
	if g != null and g.has_signal("turned"):
		if not g.turned.is_connected(_on_turned):
			g.turned.connect(_on_turned)

func slot_path(idx: int) -> String:
	return "%s/slot_%d.kingdom" % [SAVE_DIR, clampi(idx, 0, MAX_SLOTS - 1)]

func autosave_path() -> String:
	return "%s/autosave.kingdom" % SAVE_DIR

func slot_name_path(idx: int) -> String:
	return "%s/slot_%d.name" % [SAVE_DIR, clampi(idx, 0, MAX_SLOTS - 1)]

func save_slot(idx: int, custom_name: String = "") -> bool:
	var i := clampi(idx, 0, MAX_SLOTS - 1)
	var path := slot_path(i)
	if custom_name != "":
		var nf := FileAccess.open(slot_name_path(i), FileAccess.WRITE)
		if nf != null:
			nf.store_string(custom_name)
			nf.close()
	var ok: bool = Game.save_to_file(path)
	if ok:
		slot_saved.emit(i, path)
	return ok

func load_slot(idx: int) -> bool:
	var i := clampi(idx, 0, MAX_SLOTS - 1)
	var path := slot_path(i)
	if not SaveCodec.exists(path):
		return false
	var ok: bool = Game.load_from_file(path)
	if ok:
		slot_loaded.emit(i, path)
	return ok

func slot_exists(idx: int) -> bool:
	return SaveCodec.exists(slot_path(clampi(idx, 0, MAX_SLOTS - 1)))

func slot_info(idx: int) -> Dictionary:
	var i := clampi(idx, 0, MAX_SLOTS - 1)
	var path := SaveCodec.resolve(slot_path(i))
	if not FileAccess.file_exists(path):
		return {"exists": false, "idx": i}
	var d: Dictionary = SaveCodec.read_with_backup(path)
	if d.is_empty():
		return {"exists": false, "idx": i, "corrupt": true}
	var meta: Dictionary = d.get("meta", {})
	var settings: Dictionary = d.get("settings", {})
	var name := ""
	if FileAccess.file_exists(slot_name_path(i)):
		var nf := FileAccess.open(slot_name_path(i), FileAccess.READ)
		if nf != null:
			name = nf.get_as_text().strip_edges()
			nf.close()
	if name == "":
		name = str(meta.get("kingdomName", settings.get("kingdom_name", "Slot %d" % (i + 1))))
	return {"exists": true, "idx": i, "path": path, "meta": meta, "settings": settings, "display_name": name, "turn": int(meta.get("turnCount", 0)), "date": str(meta.get("saveDate", ""))}

func all_slots_info() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in MAX_SLOTS:
		out.append(slot_info(i))
	return out

func delete_slot(idx: int) -> void:
	var i := clampi(idx, 0, MAX_SLOTS - 1)
	SaveCodec.remove(slot_path(i))
	var n := slot_name_path(i)
	if FileAccess.file_exists(n):
		DirAccess.remove_absolute(n)

func autosave_check() -> void:
	if Game.turn <= 0:
		return
	if Game.turn % AUTOSAVE_INTERVAL == 0:
		_autosave()

func _on_turned() -> void:
	autosave_check()

func _autosave() -> void:
	var ok: bool = Game.save_to_file(autosave_path())
	if ok:
		autosaved.emit(autosave_path())

func export_kingdom(idx: int, out_path: String = "") -> String:
	var i := clampi(idx, 0, MAX_SLOTS - 1)
	var src := SaveCodec.resolve(slot_path(i))
	if not FileAccess.file_exists(src):
		src = SaveCodec.resolve(autosave_path())
	var data: Dictionary = SaveCodec.read_with_backup(src)
	if data.is_empty():
		return ""
	var dest := out_path
	if dest == "":
		var info: Dictionary = slot_info(i)
		var safe: String = str(info.get("display_name", "kingdom")).to_lower().replace(" ", "_")
		dest = "%s/%s_turn%d.kingdom" % [EXPORT_DIR, safe, Game.turn]
	if not SaveCodec.write(dest, data):
		return ""
	exported.emit(dest)
	return dest

## Accepts compressed `.kingdom` files and the older plain-JSON ones.
func import_kingdom(kingdom_path: String, target_idx: int) -> bool:
	var data: Dictionary = SaveCodec.read(kingdom_path)
	if typeof(data.get("meta")) != TYPE_DICTIONARY or typeof(data.get("gameState")) != TYPE_DICTIONARY:
		return false
	return SaveCodec.write(slot_path(clampi(target_idx, 0, MAX_SLOTS - 1)), data)

func quick_save() -> bool:
	return save_slot(0, "")

func quick_load() -> bool:
	# Whichever of slot 0 and the autosave is newer.
	var s0 := SaveCodec.resolve(slot_path(0))
	var auto := SaveCodec.resolve(autosave_path())
	var s0t: int = int(FileAccess.get_modified_time(s0)) if FileAccess.file_exists(s0) else -1
	var autot: int = int(FileAccess.get_modified_time(auto)) if FileAccess.file_exists(auto) else -1
	if s0t < 0 and autot < 0:
		return false
	if autot > s0t:
		return Game.load_from_file(auto)
	return load_slot(0)
