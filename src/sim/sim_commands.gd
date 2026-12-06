class_name SimCommands
extends RefCounted
## Órdenes que los jugadores mandan al servidor. Se validan al recibirlas
## y se aplican al principio del tick siguiente, en orden de llegada.

const MOVE_PAWN := "move_pawn"


static func move_pawn(pawn_id: int, target: Vector2i) -> Dictionary:
	return {"type": MOVE_PAWN, "pawn": pawn_id, "target": target}


## Devuelve "" si la orden es válida, o el motivo del rechazo.
static func validate(sim: Simulation, cmd: Dictionary, _peer_id: int) -> String:
	match cmd.get("type", ""):
		MOVE_PAWN:
			if typeof(cmd.get("pawn")) != TYPE_INT or typeof(cmd.get("target")) != TYPE_VECTOR2I:
				return "orden mal formada"
			if not sim.pawns.has(cmd["pawn"]):
				return "no existe el colono %s" % cmd["pawn"]
			if not sim.pathfinder.is_walkable(cmd["target"]):
				return "no se puede caminar a %s" % cmd["target"]
			return ""
		_:
			return "tipo de orden desconocido: %s" % cmd.get("type", "")


static func apply(sim: Simulation, cmd: Dictionary) -> bool:
	match cmd["type"]:
		MOVE_PAWN:
			var pawn: Pawn = sim.pawns.get(cmd["pawn"])
			if pawn == null:
				return false
			var target: Vector2i = cmd["target"]
			if pawn.is_moving() and pawn.progress > 0.0:
				# Termina el paso que está dando y sigue desde ahí.
				var from := pawn.next_cell()
				var p := sim.pathfinder.find_path(from, target)
				if p.is_empty():
					return false
				pawn.path = p
			else:
				pawn.progress = 0.0
				var p := sim.pathfinder.find_path(pawn.cell, target)
				if p.is_empty():
					return false
				pawn.path = p.slice(1)
			pawn.dirty = true
			return true
	return false
