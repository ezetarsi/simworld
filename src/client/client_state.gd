class_name ClientState
extends RefCounted
## Copia del estado que ve un jugador. Se alimenta de la foto inicial y de los
## cambios que manda el servidor; nunca decide nada de la simulación.

signal map_loaded
signal pawns_changed
signal animals_changed

var map: WorldMap
var layers := WorldLayers.new()
var tick: int = 0
var state: Dictionary = {}
var pawns: Dictionary = {}  # id -> {name, cell, next, progress}
var animals: Dictionary = {}  # id -> {def, cell, next, progress, hp, state}


func _init() -> void:
	layers.pawn_added.connect(func(d: Dictionary):
		_add_pawn(d)
		pawns_changed.emit())


func apply_snapshot(snap: Dictionary) -> void:
	tick = int(snap.get("tick", 0))
	state = snap.get("state", {})
	pawns.clear()
	for d in snap.get("pawns", []):
		_add_pawn(d)
	_load_rest(snap)


func _add_pawn(d: Dictionary) -> void:
	var path: Array = d.get("path", [])
	pawns[int(d["id"])] = {
		"name": d["name"],
		"bio": d.get("bio", {}),
		"job": JobSystem.label(d.get("job", {}), d.get("forced", false)),
		"carry": d.get("carry", {}),
		"priorities": d.get("priorities", {}),
		"needs": d.get("needs", {}),
		"mood": d.get("mood", 0.5),
		"thoughts": d.get("thoughts", []),
		"sleeping": d.get("sleeping", false),
		"temp": d.get("temp", 14.0),
		"health": d.get("health", {}),
		"downed": d.get("health", {}).get("downed", false),
		"dead": d.get("health", {}).get("dead", false),
		"bleeding": false,
		"ctrl": int(d.get("controller", 0)),
		"rel": d.get("relations", {}),
		"cell": d["cell"],
		"next": path[0] if not path.is_empty() else d["cell"],
		"progress": float(d.get("progress", 0.0)),
	}


func _load_rest(snap: Dictionary) -> void:
	animals.clear()
	for a in snap.get("animals", []):
		animals[int(a["id"])] = {"def": a["def"], "cell": a["cell"], "next": a["path"][0] if not a["path"].is_empty() else a["cell"],
			"progress": a["progress"], "hp": a["hp"] / a["max_hp"], "state": a["state"]}
	if snap.has("map") and not (snap["map"] as Dictionary).is_empty():
		map = WorldMap.deserialize(snap["map"])
		layers.map = map
		layers.load_from(snap.get("layers", {}))
		map_loaded.emit()
	pawns_changed.emit()


func apply_tick(p_tick: int, p_state: Dictionary, pawn_changes: Array, animal_list: Array = []) -> void:
	var had := not animals.is_empty()
	animals.clear()
	for a in animal_list:
		animals[int(a["id"])] = a
	if had or not animals.is_empty():
		animals_changed.emit()
	tick = p_tick
	state = p_state
	for ch in pawn_changes:
		var p: Dictionary = pawns.get(int(ch["id"]), {})
		if p.is_empty():
			continue
		p["cell"] = ch["cell"]
		p["next"] = ch["next"]
		p["progress"] = ch["progress"]
		for k in ["job", "carry", "sleeping", "downed", "dead", "bleeding", "ctrl"]:
			if ch.has(k):
				p[k] = ch[k]
	if not pawn_changes.is_empty():
		pawns_changed.emit()


func apply_pawn_status(list: Array) -> void:
	for st in list:
		var p: Dictionary = pawns.get(int(st["id"]), {})
		for k in st:
			if k != "id" and not p.is_empty():
				p[k] = st[k]
	if not list.is_empty():
		pawns_changed.emit()


func apply_world_changes(changes: Array) -> void:
	if map != null:
		layers.apply_changes(changes)


## Id del colono que encarna ese jugador, o -1.
func pawn_of(peer_id: int) -> int:
	for id in pawns:
		if int(pawns[id].get("ctrl", 0)) == peer_id:
			return id
	return -1


func player_info(peer_id: int) -> Dictionary:
	return state.get("players", {}).get(peer_id, {})


func animal_position(id: int) -> Vector2:
	var a: Dictionary = animals[id]
	return Vector2(a["cell"]).lerp(Vector2(a["next"]), a["progress"])


## Posición en tiles (con decimales) para dibujar.
func pawn_position(id: int) -> Vector2:
	var p: Dictionary = pawns[id]
	return Vector2(p["cell"]).lerp(Vector2(p["next"]), p["progress"])
