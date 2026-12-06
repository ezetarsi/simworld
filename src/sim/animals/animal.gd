class_name Animal
extends RefCounted
## Un animal del mapa. Por ahora solo depredadores que cazan colonos.

var id: int
var def: String
var cell: Vector2i
var path: Array[Vector2i] = []
var progress: float = 0.0
var hp: float = 40.0
var max_hp: float = 40.0
var state: String = "hunt"  # hunt | flee
var target: int = -1
var cooldown: int = 0


func _init() -> void:
	path = []


func next_cell() -> Vector2i:
	return path[0] if not path.is_empty() else cell


func to_dict() -> Dictionary:
	return {"id": id, "def": def, "cell": cell, "path": Array(path), "progress": progress, "hp": hp,
		"max_hp": max_hp, "state": state, "target": target, "cooldown": cooldown}


static func from_dict(d: Dictionary) -> Animal:
	var a := Animal.new()
	for k in ["id", "def", "cell", "progress", "hp", "max_hp", "state", "target", "cooldown"]:
		a.set(k, d[k])
	for c in d.get("path", []):
		a.path.append(c)
	return a


func to_sync() -> Dictionary:
	return {"id": id, "def": def, "cell": cell, "next": next_cell(), "progress": progress,
		"hp": snappedf(hp / max_hp, 0.01), "state": state}
