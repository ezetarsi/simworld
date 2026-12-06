extends Node
## Base de definiciones de datos. Carga todos los JSON de res://data/defs.
## Cada archivo es una categoría (traits.json -> "traits") con una lista de
## entradas que tienen un "id" único.

const DEFS_DIR := "res://data/defs"

var _db: Dictionary = {}  # categoria -> { id -> Dictionary }
var errors: PackedStringArray = []


func _ready() -> void:
	load_all()


func load_all(dir_path: String = DEFS_DIR) -> bool:
	_db.clear()
	errors.clear()
	var dir := DirAccess.open(dir_path)
	if dir == null:
		errors.append("No se pudo abrir %s" % dir_path)
		return false
	for file_name in dir.get_files():
		if file_name.get_extension() != "json":
			continue
		_load_file(dir_path.path_join(file_name), file_name.get_basename())
	for e in errors:
		push_error("Defs: " + e)
	return errors.is_empty()


func _load_file(path: String, category: String) -> void:
	var text := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_ARRAY:
		errors.append("%s: se esperaba una lista de definiciones" % path)
		return
	var entries: Dictionary = {}
	for entry in parsed:
		if typeof(entry) != TYPE_DICTIONARY or not entry.has("id"):
			errors.append("%s: entrada sin 'id'" % path)
			continue
		var id := String(entry["id"])
		if entries.has(id):
			errors.append("%s: id duplicado '%s'" % [path, id])
			continue
		entries[id] = entry
	_db[category] = entries


func categories() -> Array:
	return _db.keys()


func all(category: String) -> Dictionary:
	return _db.get(category, {})


func get_def(category: String, id: String) -> Dictionary:
	return all(category).get(id, {})


func count(category: String) -> int:
	return all(category).size()
