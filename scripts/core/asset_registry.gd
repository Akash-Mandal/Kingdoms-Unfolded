extends RefCounted
## Logical asset IDs -> meshes, textures and era-progression data
## (data/catalog/assets.json). Entries override the shared defaults.

const PATH := "res://data/catalog/assets.json"

var _defaults: Dictionary = {}
var _assets: Dictionary = {}

func load_registry(path: String = PATH) -> bool:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	_defaults = (parsed as Dictionary).get("defaults", {})
	_assets = (parsed as Dictionary).get("assets", {})
	return not _assets.is_empty()

func ids() -> PackedStringArray:
	return PackedStringArray(_assets.keys())

func has_asset(id: String) -> bool:
	return _assets.has(id)

## A private copy of the entry with defaults filled in; {} for unknown ids.
func asset(id: String) -> Dictionary:
	if not _assets.has(id):
		return {}
	var out: Dictionary = _defaults.duplicate(true)
	out.merge((_assets[id] as Dictionary).duplicate(true), true)
	return out

## The mesh for a level of detail, falling back to a more detailed one.
## "" means the asset is built procedurally.
func mesh_path(id: String, lod: int) -> String:
	var lods: Array = asset(id).get("lod", [])
	if lods.is_empty():
		return ""
	return str(lods[clampi(lod, 0, lods.size() - 1)])

## Problems in the registry, one line each.
func validate() -> PackedStringArray:
	var problems: PackedStringArray = []
	for id: String in _assets:
		var entry := asset(id)
		for key: String in _assets[id]:
			if not _defaults.has(key):
				problems.append("%s: unknown field %s" % [id, key])
		if (entry.get("lod", []) as Array).size() > 3:
			problems.append("%s: more than 3 LODs" % id)
		var paths: Array = (entry.get("lod", []) as Array) + (entry.get("textures", {}) as Dictionary).values()
		for p: String in paths:
			if not ResourceLoader.exists(p):
				problems.append("%s: missing %s" % [id, p])
	return problems
