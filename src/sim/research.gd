class_name Research
extends RefCounted
## Tecnología compartida por la colonia. El estado vive en sim.state["research"]
## (así viaja a los clientes con el resto del estado):
##   {"current": id o "", "progress": {id: puntos}, "done": [ids]}

const SESSION_TICKS := 240  # cuánto se queda un colono en la mesa antes de volver a decidir


static func ensure(sim: Simulation) -> Dictionary:
	if not sim.state.has("research"):
		sim.state["research"] = {"current": "", "progress": {}, "done": []}
	return sim.state["research"]


static func is_done(sim: Simulation, id: String) -> bool:
	return id in ensure(sim)["done"]


static func can_research(sim: Simulation) -> bool:
	var r := ensure(sim)
	return r["current"] != "" and not r["current"] in r["done"]


## Suma puntos al proyecto actual. Devuelve true si se terminó con este aporte.
static func add_points(sim: Simulation, points: float) -> bool:
	var r := ensure(sim)
	var id: String = r["current"]
	if id == "" or id in r["done"]:
		return false
	var cost := float(sim.defs.get_def("research", id).get("cost", 1000))
	var p: float = float(r["progress"].get(id, 0.0)) + points
	r["progress"][id] = snappedf(minf(p, cost), 0.1)
	if p >= cost:
		r["done"].append(id)
		r["current"] = ""
		sim.layers.log_event("Investigación terminada: %s" % sim.defs.get_def("research", id).get("name", id))
		return true
	return false


static func set_current(sim: Simulation, id: String) -> void:
	ensure(sim)["current"] = id


## Multiplicadores de las tecnologías ya investigadas.
static func work_bonus(sim: Simulation, kind: String) -> float:
	if kind in ["cut", "mine"] and is_done(sim, "herramientas_piedra"):
		return 1.25
	return 1.0


static func tend_bonus(sim: Simulation) -> float:
	return 0.15 if is_done(sim, "medicina_herbal") else 0.0
