class_name ClientState
extends RefCounted
## Copia del estado que ve un jugador. Se alimenta de la foto inicial y de los
## cambios que manda el servidor; nunca decide nada de la simulación.

signal map_loaded
signal pawns_changed

var map: WorldMap
var tick: int = 0
var state: Dictionary = {}
var pawns: Dictionary = {}  # id -> {name, cell, next, progress}


func apply_snapshot(snap: Dictionary) -> void:
	tick = int(snap.get("tick", 0))
	state = snap.get("state", {})
	pawns.clear()
	for d in snap.get("pawns", []):
		var path: Array = d.get("path", [])
		pawns[int(d["id"])] = {
			"name": d["name"],
			"bio": d.get("bio", {}),
			"cell": d["cell"],
			"next": path[0] if not path.is_empty() else d["cell"],
			"progress": float(d.get("progress", 0.0)),
		}
	if snap.has("map") and not (snap["map"] as Dictionary).is_empty():
		map = WorldMap.deserialize(snap["map"])
		map_loaded.emit()
	pawns_changed.emit()


func apply_tick(p_tick: int, p_state: Dictionary, pawn_changes: Array) -> void:
	tick = p_tick
	state = p_state
	for ch in pawn_changes:
		var p: Dictionary = pawns.get(int(ch["id"]), {})
		if p.is_empty():
			continue
		p["cell"] = ch["cell"]
		p["next"] = ch["next"]
		p["progress"] = ch["progress"]
	if not pawn_changes.is_empty():
		pawns_changed.emit()


## Posición en tiles (con decimales) para dibujar.
func pawn_position(id: int) -> Vector2:
	var p: Dictionary = pawns[id]
	return Vector2(p["cell"]).lerp(Vector2(p["next"]), p["progress"])
