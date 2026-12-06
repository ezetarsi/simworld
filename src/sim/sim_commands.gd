class_name SimCommands
extends RefCounted
## Órdenes que los jugadores mandan al servidor. Se validan al recibirlas
## y se aplican al principio del tick siguiente, en orden de llegada.

const MOVE_PAWN := "move_pawn"
const DESIGNATE := "designate"        # kind: cut | mine | harvest | cancel
const PLACE_BUILDING := "place_building"
const STOCKPILE := "stockpile"        # on: true agrega, false quita
const SET_PRIORITY := "set_priority"
const SPAWN_ANIMAL := "spawn_animal"   # herramienta de prueba: suelta un depredador en el borde
const POSSESS := "possess"            # el jugador encarna a un colono (modo Encarnado)
const RELEASE := "release"            # lo suelta: vuelve a manejarse solo
const SET_SPEED := "set_speed"        # 0 = pausa, 1..3; es compartida por todos
const SET_RESEARCH := "set_research"  # proyecto de investigación actual ("" = ninguno)
const PAWN_ACT := "pawn_act"          # el colono encarnado hace lo que corresponda en una celda

const MAX_AREA := 2500  # celdas por orden

const FEATURE_FOR_KIND := {
	"cut": WorldMap.Feature.TREE,
	"mine": WorldMap.Feature.ROCK,
	"harvest": WorldMap.Feature.BERRY_BUSH,
}


static func move_pawn(pawn_id: int, target: Vector2i) -> Dictionary:
	return {"type": MOVE_PAWN, "pawn": pawn_id, "target": target}


static func designate(kind: String, rect: Rect2i) -> Dictionary:
	return {"type": DESIGNATE, "kind": kind, "rect": rect}


static func place_building(def_id: String, cells: Array) -> Dictionary:
	return {"type": PLACE_BUILDING, "def": def_id, "cells": cells}


static func stockpile(rect: Rect2i, on: bool) -> Dictionary:
	return {"type": STOCKPILE, "rect": rect, "on": on}


static func spawn_animal(def_id: String) -> Dictionary:
	return {"type": SPAWN_ANIMAL, "def": def_id}


static func possess(pawn_id: int) -> Dictionary:
	return {"type": POSSESS, "pawn": pawn_id}


static func release() -> Dictionary:
	return {"type": RELEASE}


static func set_speed(value: int) -> Dictionary:
	return {"type": SET_SPEED, "speed": value}


static func set_research(id: String) -> Dictionary:
	return {"type": SET_RESEARCH, "project": id}


static func pawn_act(pawn_id: int, cell: Vector2i) -> Dictionary:
	return {"type": PAWN_ACT, "pawn": pawn_id, "cell": cell}


## Un colono encarnado por otro jugador no acepta órdenes de los demás.
static func _locked(sim: Simulation, pawn: Pawn, peer_id: int) -> String:
	if pawn.controller != 0 and pawn.controller != peer_id:
		return "%s está encarnado por %s" % [pawn.name, sim.player_name(pawn.controller)]
	return ""


static func set_priority(pawn_id: int, work: String, value: int) -> Dictionary:
	return {"type": SET_PRIORITY, "pawn": pawn_id, "work": work, "value": value}


## Devuelve "" si la orden es válida, o el motivo del rechazo.
static func validate(sim: Simulation, cmd: Dictionary, peer_id: int) -> String:
	match cmd.get("type", ""):
		POSSESS:
			if typeof(cmd.get("pawn")) != TYPE_INT or not sim.pawns.has(cmd["pawn"]):
				return "no existe el colono"
			var pawn: Pawn = sim.pawns[cmd["pawn"]]
			if not HealthSystem.is_alive(pawn):
				return "%s está muerto" % pawn.name
			return _locked(sim, pawn, peer_id)
		RELEASE:
			return ""
		SET_RESEARCH:
			if typeof(cmd.get("project")) != TYPE_STRING:
				return "orden mal formada"
			if cmd["project"] != "" and sim.defs.get_def("research", cmd["project"]).is_empty():
				return "proyecto desconocido"
			if Research.is_done(sim, cmd["project"]):
				return "ya está investigado"
			return ""
		SET_SPEED:
			if typeof(cmd.get("speed")) != TYPE_INT or cmd["speed"] < 0 or cmd["speed"] > 3:
				return "velocidad fuera de rango"
			return ""
		PAWN_ACT:
			if typeof(cmd.get("pawn")) != TYPE_INT or typeof(cmd.get("cell")) != TYPE_VECTOR2I \
					or not sim.pawns.has(cmd["pawn"]):
				return "orden mal formada"
			var pawn: Pawn = sim.pawns[cmd["pawn"]]
			if pawn.controller != peer_id:
				return "sólo el que encarna a %s puede darle órdenes directas" % pawn.name
			if not HealthSystem.can_act(pawn):
				return "%s no puede moverse" % pawn.name
			if not sim.map.in_bounds(cmd["cell"]):
				return "fuera del mapa"
			return ""
		MOVE_PAWN:
			if typeof(cmd.get("pawn")) != TYPE_INT or typeof(cmd.get("target")) != TYPE_VECTOR2I:
				return "orden mal formada"
			if not sim.pawns.has(cmd["pawn"]):
				return "no existe el colono %s" % cmd["pawn"]
			if not sim.pathfinder.is_walkable(cmd["target"]):
				return "no se puede caminar a %s" % cmd["target"]
			if not HealthSystem.can_act(sim.pawns[cmd["pawn"]]):
				return "%s no puede moverse" % sim.pawns[cmd["pawn"]].name
			return _locked(sim, sim.pawns[cmd["pawn"]], peer_id)
		SPAWN_ANIMAL:
			if typeof(cmd.get("def")) != TYPE_STRING or sim.defs.get_def("animals", cmd["def"]).is_empty():
				return "animal desconocido"
			return ""
		DESIGNATE:
			if not cmd.get("kind") in ["cut", "mine", "harvest", "cancel"]:
				return "tipo de designación desconocido"
			return _check_rect(cmd)
		STOCKPILE:
			if typeof(cmd.get("on")) != TYPE_BOOL:
				return "orden mal formada"
			return _check_rect(cmd)
		PLACE_BUILDING:
			if typeof(cmd.get("def")) != TYPE_STRING or sim.defs.get_def("buildings", cmd["def"]).is_empty():
				return "construcción desconocida"
			var req: String = sim.defs.get_def("buildings", cmd["def"]).get("requires", "")
			if req != "" and not Research.is_done(sim, req):
				return "hace falta investigar %s" % sim.defs.get_def("research", req).get("name", req)
			if typeof(cmd.get("cells")) != TYPE_ARRAY or cmd["cells"].size() > MAX_AREA:
				return "orden mal formada"
			for c in cmd["cells"]:
				if typeof(c) != TYPE_VECTOR2I:
					return "orden mal formada"
			return ""
		SET_PRIORITY:
			if typeof(cmd.get("pawn")) != TYPE_INT or not sim.pawns.has(cmd["pawn"]):
				return "no existe el colono"
			if typeof(cmd.get("value")) != TYPE_INT or cmd["value"] < 0 or cmd["value"] > 4:
				return "prioridad fuera de rango"
			if sim.defs.get_def("work_types", String(cmd.get("work", ""))).is_empty():
				return "trabajo desconocido"
			var skill: String = sim.defs.get_def("work_types", cmd["work"]).get("skill", "")
			var pawn: Pawn = sim.pawns[cmd["pawn"]]
			if cmd["value"] > 0 and skill in pawn.bio.get("disabled", []):
				return "%s no puede hacer ese trabajo" % pawn.name
			return _locked(sim, pawn, peer_id)
		_:
			return "tipo de orden desconocido: %s" % cmd.get("type", "")


static func _check_rect(cmd: Dictionary) -> String:
	if typeof(cmd.get("rect")) != TYPE_RECT2I:
		return "orden mal formada"
	var r: Rect2i = cmd["rect"]
	if r.size.x <= 0 or r.size.y <= 0 or r.get_area() > MAX_AREA:
		return "área inválida"
	return ""


static func _cells(sim: Simulation, r: Rect2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var clipped := r.intersection(Rect2i(0, 0, sim.map.width, sim.map.height))
	for y in range(clipped.position.y, clipped.end.y):
		for x in range(clipped.position.x, clipped.end.x):
			out.append(Vector2i(x, y))
	return out


static func can_place_building(sim: Simulation, c: Vector2i) -> bool:
	return sim.map.in_bounds(c) and sim.map.is_passable(c) \
		and sim.map.get_feature(c) == WorldMap.Feature.NONE \
		and not sim.layers.buildings.has(c) and not sim.layers.stockpile.has(c)


static func apply(sim: Simulation, cmd: Dictionary) -> bool:
	var peer: int = cmd.get("peer", 1)
	match cmd["type"]:
		POSSESS:
			var pawn: Pawn = sim.pawns[cmd["pawn"]]
			if pawn.controller != 0 and pawn.controller != peer:
				return false  # alguien lo tomó en el mismo tick
			if pawn.controller == peer:
				return true
			var prev := sim.pawn_of(peer)
			if prev != null:
				prev.controller = 0
				prev.dirty = true
			pawn.controller = peer
			sim.jobs.cancel(sim, pawn)
			pawn.forced = false
			pawn.dirty = true
			sim.layers.log_event("%s encarna a %s" % [sim.player_name(peer), pawn.name])
			return true
		RELEASE:
			sim.release_peer(peer)
			return true
		SET_RESEARCH:
			Research.set_current(sim, cmd["project"])
			if cmd["project"] != "":
				sim.layers.log_event("%s eligió investigar %s" % [sim.player_name(peer),
					sim.defs.get_def("research", cmd["project"]).get("name", cmd["project"])])
			return true
		SET_SPEED:
			if sim.speed != cmd["speed"]:
				sim.speed = cmd["speed"]
				sim.state["speed"] = sim.speed
				sim.layers.log_event("%s %s" % [sim.player_name(peer),
					"pausó el juego" if sim.speed == 0 else "puso velocidad x%d" % sim.speed])
			return true
		PAWN_ACT:
			var pawn: Pawn = sim.pawns[cmd["pawn"]]
			if pawn.controller != peer or not HealthSystem.can_act(pawn):
				return false
			var c: Vector2i = cmd["cell"]
			if sim.jobs.act_at(sim, pawn, c):
				return true
			if sim.pathfinder.is_walkable(c):
				return _apply_move(sim, {"pawn": pawn.id, "target": c})
			return false
		MOVE_PAWN:
			return _apply_move(sim, cmd)
		DESIGNATE:
			var kind: String = cmd["kind"]
			for c in _cells(sim, cmd["rect"]):
				if kind == "cancel":
					if sim.layers.designations.has(c):
						sim.layers.set_designation(c, "")
					if sim.layers.is_blueprint(c):
						_refund_blueprint(sim, c)
				elif sim.map.get_feature(c) == FEATURE_FOR_KIND[kind] and sim.layers.designations.get(c, "") != kind:
					sim.layers.set_designation(c, kind)
			return true
		STOCKPILE:
			for c in _cells(sim, cmd["rect"]):
				var ok: bool = sim.map.is_passable(c) and not sim.layers.buildings.has(c)
				if cmd["on"] and ok and not sim.layers.stockpile.has(c):
					sim.layers.set_stockpile(c, true)
				elif not cmd["on"] and sim.layers.stockpile.has(c):
					sim.layers.set_stockpile(c, false)
			return true
		PLACE_BUILDING:
			for c in cmd["cells"]:
				if can_place_building(sim, c):
					sim.layers.set_building(c, {"def": cmd["def"], "built": false, "progress": 0.0, "delivered": {}})
			return true
		SPAWN_ANIMAL:
			var c := AnimalSystem.edge_cell(sim)
			if c == Vector2i(-1, -1):
				return false
			sim.animals.spawn(sim, cmd["def"], c)
			return true
		SET_PRIORITY:
			var pawn: Pawn = sim.pawns[cmd["pawn"]]
			pawn.priorities[cmd["work"]] = cmd["value"]
			pawn.dirty = true
			return true
	return false


static func _refund_blueprint(sim: Simulation, c: Vector2i) -> void:
	var b: Dictionary = sim.layers.buildings[c]
	sim.layers.set_building(c, {})
	for m in b["delivered"]:
		JobSystem.place_item_near(sim, c, m, int(b["delivered"][m]))


static func _apply_move(sim: Simulation, cmd: Dictionary) -> bool:
	var pawn: Pawn = sim.pawns.get(cmd["pawn"])
	if pawn == null:
		return false
	sim.jobs.cancel(sim, pawn)
	var target: Vector2i = cmd["target"]
	if pawn.is_moving() and pawn.progress > 0.0:
		# Termina el paso que está dando y sigue desde ahí.
		var p := sim.pathfinder.find_path(pawn.next_cell(), target)
		if p.is_empty():
			return false
		pawn.path = p
	else:
		pawn.progress = 0.0
		var p := sim.pathfinder.find_path(pawn.cell, target)
		if p.is_empty():
			return false
		pawn.path = p.slice(1)
	pawn.forced = true
	pawn.dirty = true
	return true
