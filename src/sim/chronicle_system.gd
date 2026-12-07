class_name ChronicleSystem
extends SimSystem
## El registro de la colonia: anota con lujo de detalle qué hace cada colono
## (trabajos, comidas, sueño, charlas, heridas, ánimo) y lo que pasa en el
## mundo, pero sólo lo que algún colono llega a ver.
##
## Corre último en cada minuto: compara cómo estaba cada colono con cómo
## quedó y escribe lo que cambió. Lo demás llega por señales de los sistemas.

const SIGHT := 12.0          # celdas que alcanza a ver un colono
const RESIGHT_GAP := 360     # para no anotar diez veces el mismo bicho que entra y sale
const DAWN := 6 * 60
const DUSK := 20 * 60

## Cómo contar que alguien empieza a hacer algo (según la etiqueta del trabajo).
const START_TEXT := {
	"Talando": "{n} se puso a talar un árbol",
	"Minando": "{n} se puso a picar roca",
	"Recolectando": "{n} se puso a juntar bayas",
	"Construyendo": "{n} se puso a construir",
	"Investigando": "{n} se sentó a investigar",
	"Comiendo": "{n} se sentó a comer",
	"Yendo a comer": "{n} fue a buscar algo para comer",
	"Durmiendo": "{n} se acostó a dormir",
	"Yendo a dormir": "{n} se fue a dormir",
	"Cocinando": "{n} se puso a cocinar",
	"Juntando para cocinar": "{n} fue a buscar ingredientes para cocinar",
	"Curando": "{n} empezó a curar heridas",
	"Yendo a curar": "{n} fue a atender a un herido",
	"Esperando atención": "{n} espera que alguien le cure las heridas",
	"Defendiendo": "{n} salió a defender la colonia",
	"Llevando materiales": "{n} fue a buscar materiales para una obra",
	"Acarreando": "{n} se puso a acarrear cosas al depósito",
	"Yendo por orden": "{n} va a donde le ordenaron",
}
const KIND_OF_LABEL := {
	"Comiendo": "need", "Yendo a comer": "need", "Durmiendo": "need", "Yendo a dormir": "need",
	"Curando": "health", "Yendo a curar": "health", "Esperando atención": "health",
	"Defendiendo": "combat", "Llevando materiales": "haul", "Acarreando": "haul",
}

var _prev: Dictionary = {}       # id de colono -> cómo estaba el minuto anterior
var _seen_animals: Dictionary = {}  # id de animal -> último tick en que lo vio alguien


func _init() -> void:
	name = "chronicle"


func setup(sim: Simulation) -> void:
	sim.social.interaction.connect(func(a: Pawn, b: Pawn, kind: String, da: int, db: int, text: String):
		_add(sim, [a.id, b.id], "social", text, {"i": kind, "d": [da, db]}))
	sim.jobs.job_done.connect(func(p: Pawn, job: Dictionary): _on_job_done(sim, p, job))
	sim.health.pawn_downed.connect(func(p: Pawn):
		_add(sim, [p.id], "health", "%s cayó al suelo y no puede levantarse" % p.name))
	sim.health.pawn_died.connect(func(p: Pawn, cause: String):
		_add(sim, [p.id], "health", "%s murió: %s" % [p.name, cause]))
	sim.health.wound_healed.connect(func(p: Pawn, w: Dictionary, scar: Dictionary):
		var txt := "%s se recuperó de: %s en %s" % [p.name, _def_name(sim, "wounds", w["type"]).to_lower(),
			_def_name(sim, "body_parts", w["part"]).to_lower()]
		if not scar.is_empty():
			txt += " (le quedó una cicatriz)"
		_add(sim, [p.id], "health", txt))
	sim.animals.animal_event.connect(func(text: String):
		# Que apareció en el borde del mapa no lo ve nadie: eso lo anota el avistamiento.
		if not text.begins_with("Apareció"):
			_add(sim, _near_colonists(sim, Vector2i(-1, -1)), "combat", text))
	sim.director.director_event.connect(func(_id: String, text: String):
		_add(sim, [], "world", text))


func _add(sim: Simulation, who: Array, kind: String, text: String, extra: Dictionary = {}) -> void:
	if sim.layers == null:
		return
	var e := {"t": sim.tick_count, "who": who, "k": kind, "txt": text}
	e.merge(extra)
	sim.layers.log_journal(e)


static func _def_name(sim: Simulation, cat: String, id: String) -> String:
	return String(sim.defs.get_def(cat, id).get("name", id))


func tick(sim: Simulation) -> void:
	if sim.layers == null:
		return
	var minute := int(sim.state.get("minute_of_day", -1))
	if minute == DAWN:
		_add(sim, [], "world", "Amanece el día %d" % int(sim.state.get("day", 1)))
	elif minute == DUSK:
		_add(sim, [], "world", "Cae la noche")
	for p: Pawn in sim.pawns.values():
		_diff_pawn(sim, p)
	if sim.tick_count % 5 == 0:
		_look_around(sim)


func _snapshot(sim: Simulation, p: Pawn) -> Dictionary:
	var wounds := []
	for w in p.health["wounds"]:
		wounds.append(int(w["id"]))
	return {"job": JobSystem.label(p.job, p.forced), "sleeping": p.sleeping, "ctrl": p.controller,
		"wounds": wounds, "memories": p.memories.map(func(m): return m["id"]),
		"hungry": p.needs["food"] < 0.25, "tired": p.needs["rest"] < 0.2, "low": p.mood < 0.25,
		"alive": HealthSystem.is_alive(p)}


func _diff_pawn(sim: Simulation, p: Pawn) -> void:
	var now := _snapshot(sim, p)
	if not _prev.has(p.id):
		_prev[p.id] = now
		return
	var was: Dictionary = _prev[p.id]
	_prev[p.id] = now
	if not was["alive"]:
		return
	var n := p.name
	# Heridas nuevas (las de la pelea, una caída, etc.).
	for w in p.health["wounds"]:
		if not int(w["id"]) in was["wounds"]:
			_add(sim, [p.id], "health", "%s sufrió: %s en %s" % [n, _def_name(sim, "wounds", w["type"]).to_lower(),
				_def_name(sim, "body_parts", w["part"]).to_lower()])
	if not now["alive"]:
		return
	if was["sleeping"] and not now["sleeping"]:
		_add(sim, [p.id], "need", "%s se despertó" % n)
	if now["job"] != was["job"] and START_TEXT.has(now["job"]):
		var txt: String = START_TEXT[now["job"]].format({"n": n})
		if now["job"] in ["Yendo a curar", "Curando"] and p.job.has("patient") and sim.pawns.has(p.job["patient"]):
			var who: Pawn = sim.pawns[p.job["patient"]]
			txt = "%s fue a curar a %s" % [n, who.name] if who != p else "%s se puso a curarse sus propias heridas" % n
		elif now["job"] == "Defendiendo":
			txt = "%s salió a enfrentar al depredador" % n
		_add(sim, [p.id], KIND_OF_LABEL.get(now["job"], "work"), txt)
	if now["ctrl"] != was["ctrl"]:
		if now["ctrl"] != 0:
			_add(sim, [p.id], "world", "%s ahora encarna a %s" % [sim.player_name(now["ctrl"]), n])
		else:
			_add(sim, [p.id], "world", "%s vuelve a manejarse solo" % n)
	for id in now["memories"]:
		if not id in was["memories"]:
			var d: Dictionary = sim.defs.get_def("thoughts", id)
			var v := int(d.get("value", 0))
			_add(sim, [p.id], "mood", "%s: «%s» (%s%d de ánimo)" % [n, String(d.get("label", id)), "+" if v >= 0 else "", v])
	if now["hungry"] and not was["hungry"]:
		_add(sim, [p.id], "need", "%s tiene hambre" % n)
	if now["tired"] and not was["tired"]:
		_add(sim, [p.id], "need", "A %s le gana el cansancio" % n)
	if now["low"] and not was["low"]:
		_add(sim, [p.id], "mood", "%s está con el ánimo por el piso" % n)
	elif was["low"] and not now["low"]:
		_add(sim, [p.id], "mood", "%s levantó el ánimo" % n)


func _on_job_done(sim: Simulation, p: Pawn, job: Dictionary) -> void:
	var n := p.name
	var txt := ""
	var kind := "work"
	match job.get("type", ""):
		"work":
			match job.get("kind", ""):
				"cut": txt = "%s taló un árbol" % n
				"mine": txt = "%s terminó de picar la roca" % n
				"harvest": txt = "%s juntó bayas" % n
				"research": txt = "%s terminó una tanda de investigación" % n
				"build":
					var b: Dictionary = sim.layers.buildings.get(job.get("target", Vector2i(-1, -1)), {})
					txt = "%s terminó de construir: %s" % [n, _def_name(sim, "buildings", b["def"]).to_lower()] \
						if not b.is_empty() and b.get("built", false) else "%s avanzó con una obra" % n
		"haul":
			kind = "haul"
			var item := _def_name(sim, "items", String(job.get("def", ""))).to_lower()
			txt = "%s llevó %s a la obra" % [n, item] if job.get("work", "") == "construir" \
				else "%s guardó %s en el depósito" % [n, item]
		"cook":
			txt = "%s cocinó una comida" % n
		"eat":
			kind = "need"
			txt = "%s terminó de comer %s" % [n, _def_name(sim, "items", String(job.get("def", ""))).to_lower()]
	if txt != "":
		_add(sim, [p.id], kind, txt)


## Animales que entran en el campo de visión de algún colono.
func _look_around(sim: Simulation) -> void:
	for a: Animal in sim.animals.animals.values():
		var near := _near_colonists(sim, a.cell)
		if near.is_empty():
			continue
		var last := int(_seen_animals.get(a.id, -100000))
		_seen_animals[a.id] = sim.tick_count
		if sim.tick_count - last > RESIGHT_GAP:
			var animal_name := _def_name(sim, "animals", a.def).to_lower()
			var p: Pawn = sim.pawns[near[0]]
			_add(sim, near, "combat", "%s divisó un %s a %d metros" % [p.name, animal_name,
				roundi(Vector2(p.cell - a.cell).length())])


## Colonos vivos que ven esa celda (con celda inválida: todos los que están en pie).
func _near_colonists(sim: Simulation, c: Vector2i) -> Array:
	var out := []
	for p: Pawn in sim.pawns.values():
		if not HealthSystem.is_alive(p):
			continue
		if c.x < 0 or Vector2(p.cell - c).length() <= SIGHT:
			out.append(p.id)
	return out
