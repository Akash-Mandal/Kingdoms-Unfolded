extends RefCounted
## Save-file format. `.kingdom` is gzip-compressed JSON; anything else is plain
## JSON. Reading sniffs the content, so old plain-text saves keep working.

const EXT := ".kingdom"
const LEGACY_EXT := ".json"
const MAX_BYTES := 64 * 1024 * 1024

## Atomic write that keeps the previous good file as `<path>.bak`.
static func write(path: String, data: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var compressed: bool = path.ends_with(EXT)
	var bytes: PackedByteArray = JSON.stringify(data, "" if compressed else "\t").to_utf8_buffer()
	if compressed:
		bytes = bytes.compress(FileAccess.COMPRESSION_GZIP)
	var tmp: String = path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(bytes)
	f.close()
	# A damaged file must not replace a good backup.
	if not read(path).is_empty():
		DirAccess.copy_absolute(path, path + ".bak")
	return DirAccess.rename_absolute(tmp, path) == OK

## The saved dictionary, or {} if the file is missing or damaged.
static func read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() > 2 and bytes[0] == 0x1f and bytes[1] == 0x8b:
		bytes = bytes.decompress_dynamic(MAX_BYTES, FileAccess.COMPRESSION_GZIP)
	var json := JSON.new()
	if bytes.is_empty() or json.parse(bytes.get_string_from_utf8()) != OK:
		return {}
	return json.data if typeof(json.data) == TYPE_DICTIONARY else {}

static func read_with_backup(path: String) -> Dictionary:
	var data := read(path)
	return data if not data.is_empty() else read(path + ".bak")

## Where the save named `path` really is: a `.kingdom` that was never written
## may still exist as the previous release's `.json`.
static func resolve(path: String) -> String:
	if path.ends_with(EXT) and not FileAccess.file_exists(path) and not FileAccess.file_exists(path + ".bak"):
		var legacy: String = path.trim_suffix(EXT) + LEGACY_EXT
		if FileAccess.file_exists(legacy):
			return legacy
	return path

static func exists(path: String) -> bool:
	return FileAccess.file_exists(resolve(path))

## Deletes a save together with its legacy twin and working files.
static func remove(path: String) -> void:
	var names: Array[String] = [path]
	if path.ends_with(EXT):
		names.append(path.trim_suffix(EXT) + LEGACY_EXT)
	for name in names:
		for suffix in ["", ".bak", ".tmp"]:
			if FileAccess.file_exists(name + suffix):
				DirAccess.remove_absolute(name + suffix)
