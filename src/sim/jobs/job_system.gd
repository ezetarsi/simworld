class_name JobSystem
extends SimSystem
## Trabajo automático. Cada colono libre busca, cada tanto, la tarea más
## urgente según sus prioridades (1 primero, 0 = no la hace) y la más cercana.
## Las tareas se reservan para que dos colonos no hagan la misma.
##
## Un trabajo es un diccionario:
##   {"type": "work", "work": "talar", "kind": "cut", "target": c, "stand": c, "left": ticks, "stage": "goto"|"work"}
##   {"type": "haul", "work": "acarrear"|"construir", "from": c, "def": id, "amount": n,
##    "dest": c, "dest_kind": "stockpile"|"blueprint", "stand": c, "stage": "to_item"|"to_dest"}

signal job_done(pawn: Pawn, job: Dictionary)

const THINK_EVERY := 10  # ticks entre búsquedas de trabajo de un colono libre
const CANDIDATES := 8    # cuántos objetivos cercanos probamos antes de rendirnos
const PROGRESS_SYNC_EVERY := 20

const KIND_BY_WORK := {"talar": "cut", "minar": "mine", "recolectar": "harvest"}
const WORK_TICKS := {"cut": 120, "mine": 200, "harvest": 60}
const YIELDS := {"cut": ["madera", 25], "mine": ["piedra", 12], "harvest": ["bayas", 10]}
const SKILL_BY_KIND := {"cut": "cultivo", "mine": "mineria", "harvest": "cultivo", "build": "construccion"}
const LABELS := {"cut": "Talando", "mine": "Minando", "harvest": "Recolectando", "build": "Construyendo"}
const NEIGHBORS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]

var reserved_targets: Dictionary = {}  # celda -> id de colono (designaciones, planos, destinos)
var reserved_items: Dictionary = {}    # celda -> id de colono


func _init() -> void:
	name = "jobs"


static func label(job: Dictionary, forced: bool = false) -> String:
	if forced:
		return "Yendo por orden"
	if job.is_empty():
		return "Libre"
	if job["type"] == "haul":
		return "Llevando materiales" if job["dest_kind"] == "blueprint" else "Acarreando"
	return LABELS.get(job["kind"], "Trabajando")


static func default_priorities(defs, bio: Dictionary) -> Dictionary:
	var out := {}
	for w in defs.all("work_types"):
		var skill: String = defs.get_def("work_types", w).get("skill", "")
		out[w] = 0 if skill != "" and skill in bio.get("disabled", []) else 3
	return out


func tick(sim: Simulation) -> void:
	for pawn: Pawn in sim.pawns.values():
		if pawn.forced:
			if not pawn.is_moving():
				pawn.forced = false
				pawn.dirty = true
			continue
		if pawn.job.is_empty():
			if (sim.tick_count + pawn.id) % THINK_EVERY == 0:
				_find_job(sim, pawn)
			continue
		_run_job(sim, pawn)


# --- Buscar trabajo ---

func _work_order(sim: Simulation, pawn: Pawn) -> Array:
	var works: Array = []
	for w in sim.defs.all("work_types"):
		var prio := int(pawn.priorities.get(w, 0))
		if prio > 0:
			works.append([prio, int(sim.defs.get_def("work_types", w).get("order", 9)), w])
	works.sort()
	return works.map(func(x): return x[2])


func _find_job(sim: Simulation, pawn: Pawn) -> void:
	for work in _work_order(sim, pawn):
		var job := {}
		match work:
			"talar", "minar", "recolectar":
				job = _find_designation_job(sim, pawn, work)
			"construir":
				job = _find_build_job(sim, pawn)
			"acarrear":
				job = _find_stockpile_haul(sim, pawn)
		if not job.is_empty():
			_assign(sim, pawn, job)
			return


func _nearest(cells: Array, from: Vector2i) -> Array:
	var scored := []
	for c in cells:
		var d: Vector2i = (c - from).abs()
		scored.append([maxi(d.x, d.y) * 10 + mini(d.x, d.y) * 4, c.y, c.x, c])
	scored.sort()
	return scored.slice(0, CANDIDATES).map(func(x): return x[3])


## Celda vecina caminable desde donde trabajar sobre `target`, con su camino.
func _stand_next_to(sim: Simulation, pawn: Pawn, target: Vector2i) -> Array:
	var best := []
	for n in NEIGHBORS:
		var c: Vector2i = target + n
		if not sim.pathfinder.is_walkable(c):
			continue
		var path := sim.pathfinder.find_path(pawn.cell, c)
		if path.is_empty():
			continue
		if best.is_empty() or path.size() < best[1].size():
			best = [c, path]
	return best


func _path_to(sim: Simulation, pawn: Pawn, c: Vector2i) -> Array:
	var path := sim.pathfinder.find_path(pawn.cell, c)
	return [] if path.is_empty() else [c, path]


func _find_designation_job(sim: Simulation, pawn: Pawn, work: String) -> Dictionary:
	var kind: String = KIND_BY_WORK[work]
	var cells := []
	for c in sim.layers.designations:
		if sim.layers.designations[c] == kind and not reserved_targets.has(c):
			cells.append(c)
	for c in _nearest(cells, pawn.cell):
		var stand := _stand_next_to(sim, pawn, c)
		if not stand.is_empty():
			return {"type": "work", "work": work, "kind": kind, "target": c, "stand": stand[0],
				"path": stand[1], "left": float(WORK_TICKS[kind])}
	return {}


func _find_build_job(sim: Simulation, pawn: Pawn) -> Dictionary:
	var cells := []
	for c in sim.layers.buildings:
		if not sim.layers.buildings[c]["built"] and not reserved_targets.has(c):
			cells.append(c)
	for c in _nearest(cells, pawn.cell):
		var b: Dictionary = sim.layers.buildings[c]
		var bdef: Dictionary = sim.defs.get_def("buildings", b["def"])
		var missing := WorldLayers.missing_materials(b, bdef)
		if missing.is_empty():
			var stand := _stand_next_to(sim, pawn, c)
			if not stand.is_empty():
				return {"type": "work", "work": "construir", "kind": "build", "target": c,
					"stand": stand[0], "path": stand[1], "left": float(bdef.get("work", 100))}
			continue
		for mat in missing:
			var item_cell := _find_item(sim, pawn, mat, false)
			if item_cell == Vector2i(-1, -1):
				continue
			var to_item := _path_to(sim, pawn, item_cell)
			if to_item.is_empty():
				continue
			return {"type": "haul", "work": "construir", "from": item_cell, "def": mat,
				"amount": int(missing[mat]), "dest": c, "dest_kind": "blueprint",
				"stand": item_cell, "path": to_item[1]}
	return {}


func _find_item(sim: Simulation, pawn: Pawn, def_id: String, outside_stockpile_only: bool) -> Vector2i:
	var cells := []
	for c in sim.layers.items:
		if reserved_items.has(c) or sim.layers.items[c]["def"] != def_id:
			continue
		if outside_stockpile_only and sim.layers.stockpile.has(c):
			continue
		cells.append(c)
	for c in _nearest(cells, pawn.cell):
		return c
	return Vector2i(-1, -1)


func _find_stockpile_haul(sim: Simulation, pawn: Pawn) -> Dictionary:
	if sim.layers.stockpile.is_empty():
		return {}
	var cells := []
	for c in sim.layers.items:
		if not sim.layers.stockpile.has(c) and not reserved_items.has(c):
			cells.append(c)
	for c in _nearest(cells, pawn.cell):
		var item: Dictionary = sim.layers.items[c]
		var dest := _stockpile_cell_for(sim, item["def"], c)
		if dest == Vector2i(-1, -1):
			continue
		var to_item := _path_to(sim, pawn, c)
		if to_item.is_empty():
			continue
		return {"type": "haul", "work": "acarrear", "from": c, "def": item["def"],
			"amount": int(item["count"]), "dest": dest, "dest_kind": "stockpile",
			"stand": c, "path": to_item[1]}
	return {}


func _stockpile_cell_for(sim: Simulation, def_id: String, near: Vector2i) -> Vector2i:
	var stack := int(sim.defs.get_def("items", def_id).get("stack", 50))
	var cells := []
	for c in sim.layers.stockpile:
		if reserved_targets.has(c) or not sim.pathfinder.is_walkable(c):
			continue
		var it := sim.layers.item_at(c)
		if it.is_empty() or (it["def"] == def_id and it["count"] < stack):
			cells.append(c)
	for c in _nearest(cells, near):
		return c
	return Vector2i(-1, -1)


func _assign(sim: Simulation, pawn: Pawn, job: Dictionary) -> void:
	var path: Array = job["path"]
	job.erase("path")
	job["stage"] = "goto" if job["type"] == "work" else "to_item"
	if job["type"] == "work":
		reserved_targets[job["target"]] = pawn.id
	else:
		reserved_items[job["from"]] = pawn.id
		reserved_targets[job["dest"]] = pawn.id
	pawn.job = job
	pawn.progress = 0.0
	pawn.path.assign(path.slice(1))
	pawn.dirty = true


# --- Hacer el trabajo ---

func _run_job(sim: Simulation, pawn: Pawn) -> void:
	if pawn.is_moving():
		return
	var job := pawn.job
	if pawn.cell != job["stand"]:
		_abort(sim, pawn)  # no pudo llegar (le taparon el camino)
		return
	if job["type"] == "work":
		_do_work(sim, pawn, job)
	else:
		_do_haul(sim, pawn, job)


func _target_still_valid(sim: Simulation, job: Dictionary) -> bool:
	var c: Vector2i = job["target"]
	if job["kind"] == "build":
		if not sim.layers.is_blueprint(c):
			return false
		var b: Dictionary = sim.layers.buildings[c]
		return WorldLayers.missing_materials(b, sim.defs.get_def("buildings", b["def"])).is_empty()
	return sim.layers.designations.get(c, "") == job["kind"]


func work_speed(sim: Simulation, pawn: Pawn, kind: String) -> float:
	var skill: String = SKILL_BY_KIND.get(kind, "")
	var level := int(pawn.bio.get("skills", {}).get(skill, {}).get("level", 5))
	var speed := 0.4 + 0.06 * level
	for t in pawn.bio.get("traits", []):
		speed *= float(sim.defs.get_def("traits", t).get("work_speed", 1.0))
	return speed


func _do_work(sim: Simulation, pawn: Pawn, job: Dictionary) -> void:
	if not _target_still_valid(sim, job):
		_abort(sim, pawn)
		return
	job["stage"] = "work"
	job["left"] -= work_speed(sim, pawn, job["kind"])
	var c: Vector2i = job["target"]
	if job["kind"] == "build":
		var b: Dictionary = sim.layers.buildings[c]
		var total := float(sim.defs.get_def("buildings", b["def"]).get("work", 100))
		b["progress"] = clampf(1.0 - job["left"] / total, 0.0, 1.0)
		if sim.tick_count % PROGRESS_SYNC_EVERY == 0:
			sim.layers.set_building(c, b)
	if job["left"] > 0:
		return
	match job["kind"]:
		"cut", "mine", "harvest":
			sim.layers.set_designation(c, "")
			sim.layers.set_feature(c, WorldMap.Feature.NONE)
			sim.pathfinder.update_cell(sim.map, c)
			var y: Array = YIELDS[job["kind"]]
			place_item_near(sim, c, y[0], y[1])
		"build":
			var b: Dictionary = sim.layers.buildings[c]
			b["built"] = true
			b["progress"] = 1.0
			sim.layers.set_building(c, b)
			if sim.defs.get_def("buildings", b["def"]).get("blocks", false):
				sim.layers.set_blocked(c, true)
				sim.pathfinder.update_cell(sim.map, c)
				_push_out_pawns(sim, c)
	_finish(sim, pawn)


func _do_haul(sim: Simulation, pawn: Pawn, job: Dictionary) -> void:
	if job["stage"] == "to_item":
		var from: Vector2i = job["from"]
		var item := sim.layers.item_at(from)
		reserved_items.erase(from)
		if item.is_empty() or item["def"] != job["def"]:
			_abort(sim, pawn)
			return
		var take := mini(int(job["amount"]), int(item["count"]))
		pawn.carry = {"def": item["def"], "count": take}
		sim.layers.set_item(from, {"def": item["def"], "count": item["count"] - take})
		var dest: Vector2i = job["dest"]
		var go: Array
		if job["dest_kind"] == "blueprint":
			go = _stand_next_to(sim, pawn, dest)
		else:
			go = _path_to(sim, pawn, dest)
		if go.is_empty():
			_abort(sim, pawn)
			return
		job["stand"] = go[0]
		job["stage"] = "to_dest"
		pawn.path.assign(go[1].slice(1))
		pawn.dirty = true
		return
	# Llegó al destino con la carga.
	var dest: Vector2i = job["dest"]
	if job["dest_kind"] == "blueprint":
		if sim.layers.is_blueprint(dest):
			var b: Dictionary = sim.layers.buildings[dest]
			var missing := WorldLayers.missing_materials(b, sim.defs.get_def("buildings", b["def"]))
			var give := mini(int(missing.get(pawn.carry["def"], 0)), int(pawn.carry["count"]))
			if give > 0:
				b["delivered"][pawn.carry["def"]] = int(b["delivered"].get(pawn.carry["def"], 0)) + give
				sim.layers.set_building(dest, b)
				pawn.carry["count"] -= give
	else:
		var stack := int(sim.defs.get_def("items", pawn.carry["def"]).get("stack", 50))
		var here := sim.layers.item_at(dest)
		if here.is_empty() or here["def"] == pawn.carry["def"]:
			var have := 0 if here.is_empty() else int(here["count"])
			var put := mini(stack - have, int(pawn.carry["count"]))
			if put > 0:
				sim.layers.set_item(dest, {"def": pawn.carry["def"], "count": have + put})
				pawn.carry["count"] -= put
	_finish(sim, pawn)


func _release(pawn: Pawn) -> void:
	for dict in [reserved_targets, reserved_items]:
		for c in dict.keys():
			if dict[c] == pawn.id:
				dict.erase(c)


func _drop_carry(sim: Simulation, pawn: Pawn) -> void:
	if not pawn.carry.is_empty() and int(pawn.carry["count"]) > 0:
		place_item_near(sim, pawn.cell, pawn.carry["def"], int(pawn.carry["count"]))
	pawn.carry = {}


func _finish(sim: Simulation, pawn: Pawn) -> void:
	var job := pawn.job
	_release(pawn)
	_drop_carry(sim, pawn)
	pawn.job = {}
	pawn.dirty = true
	job_done.emit(pawn, job)


## Deja el trabajo (por una orden directa, o porque ya no se puede hacer).
func _abort(sim: Simulation, pawn: Pawn) -> void:
	_release(pawn)
	_drop_carry(sim, pawn)
	pawn.job = {}
	pawn.dirty = true


func cancel(sim: Simulation, pawn: Pawn) -> void:
	if not pawn.job.is_empty() or not pawn.carry.is_empty():
		_abort(sim, pawn)


## Deja objetos en el suelo, apilando con lo que ya haya o en celdas libres cercanas.
static func place_item_near(sim: Simulation, origin: Vector2i, def_id: String, count: int) -> void:
	var stack := int(sim.defs.get_def("items", def_id).get("stack", 50))
	for r in 8:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if count <= 0:
					return
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var c := origin + Vector2i(dx, dy)
				if not sim.pathfinder.is_walkable(c) or sim.layers.buildings.has(c):
					continue
				var here := sim.layers.item_at(c)
				if not here.is_empty() and here["def"] != def_id:
					continue
				var have := 0 if here.is_empty() else int(here["count"])
				var put := mini(stack - have, count)
				if put > 0:
					sim.layers.set_item(c, {"def": def_id, "count": have + put})
					count -= put
	if count > 0:
		push_warning("No hubo lugar para %d de %s cerca de %s" % [count, def_id, origin])


func _push_out_pawns(sim: Simulation, c: Vector2i) -> void:
	for pawn: Pawn in sim.pawns.values():
		if pawn.cell == c or pawn.next_cell() == c:
			for n in NEIGHBORS:
				if sim.pathfinder.is_walkable(c + n):
					pawn.cell = c + n
					pawn.path.clear()
					pawn.progress = 0.0
					pawn.dirty = true
					break
