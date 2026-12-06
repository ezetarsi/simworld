class_name DirectorSystem
extends SimSystem
## Narrador: cada tanto tira un suceso al azar. La amenaza crece con los días
## y se compensa con sucesos buenos. Todo con el RNG de la partida, así la
## misma semilla da la misma historia.
##
## Sucesos:
##   rastrero   uno o más depredadores (más con los días)
##   errante    llega alguien que pide quedarse (si hay lugar)
##   ola_frio   la temperatura baja 12 °C durante uno o dos días
##   capsula    cae una cápsula de suministros cerca de la colonia
##   plaga      un hongo seca parte de los arbustos de bayas

signal director_event(id: String, text: String)

const DAY := 1440
const FIRST_EVENT := DAY            # el primer día es tranquilo
const GAP_MIN := int(DAY * 0.6)
const GAP_MAX := int(DAY * 1.6)
const MAX_COLONISTS := 8
const EVENTS := {
	"rastrero": {"weight": 3.0, "threat": true},
	"errante": {"weight": 1.5, "threat": false},
	"ola_frio": {"weight": 1.0, "threat": true},
	"capsula": {"weight": 1.5, "threat": false},
	"plaga": {"weight": 1.0, "threat": true},
}

var enabled: bool = true
var next_tick: int = FIRST_EVENT
var cold_until: int = -1
var history: Array = []  # [tick, id]


func _init() -> void:
	name = "director"


func tick(sim: Simulation) -> void:
	if sim.layers == null:
		return
	if cold_until != -1 and sim.tick_count >= cold_until:
		cold_until = -1
		sim.state["temp_offset"] = 0.0
		sim.layers.log_event("Terminó la ola de frío")
	if not enabled or sim.tick_count < next_tick:
		return
	var rng := sim.rng("director")
	next_tick = sim.tick_count + rng.randi_range(GAP_MIN, GAP_MAX)
	var id := pick(sim, rng)
	if id != "":
		fire(sim, id)


## Elige un suceso. Después de dos amenazas seguidas, la próxima es buena.
func pick(sim: Simulation, rng: RandomNumberGenerator) -> String:
	var threats_in_row := 0
	for i in range(history.size() - 1, -1, -1):
		if EVENTS[history[i][1]]["threat"]:
			threats_in_row += 1
		else:
			break
	var options := []
	var total := 0.0
	for id in EVENTS:
		if threats_in_row >= 2 and EVENTS[id]["threat"]:
			continue
		if id == "errante" and sim.pawns.size() >= MAX_COLONISTS:
			continue
		if id == "ola_frio" and cold_until != -1:
			continue
		options.append(id)
		total += _weight(sim, id)
	var roll := rng.randf() * total
	for id in options:
		roll -= _weight(sim, id)
		if roll <= 0.0:
			return id
	return options[-1] if not options.is_empty() else ""


## Con la colonia ya grande llegan menos errantes.
func _weight(sim: Simulation, id: String) -> float:
	var w: float = EVENTS[id]["weight"]
	if id == "errante" and sim.pawns.size() >= 5:
		w *= 0.35
	return w


func fire(sim: Simulation, id: String) -> bool:
	var rng := sim.rng("director")
	var ok := false
	match id:
		"rastrero":
			var day := sim.tick_count / DAY
			var count := 1 + day / 5
			for i in count:
				var c := AnimalSystem.edge_cell(sim)
				if c != Vector2i(-1, -1):
					sim.animals.spawn(sim, "rastrero", c)
					ok = true
		"errante":
			var gen := ColonistGen.new(sim.defs, sim.rng("colonists"))
			var c := AnimalSystem.edge_cell(sim)
			if c != Vector2i(-1, -1):
				var p := sim.add_colonist(gen.generate(), c)
				var bs: Dictionary = sim.defs.get_def("backstories", p.bio.get("adulthood", ""))
				sim.layers.log_event("Llegó %s y pide quedarse%s" % [p.name,
					(". Antes: %s" % String(bs.get("title", "")).to_lower()) if not bs.is_empty() else ""])
				ok = true
		"ola_frio":
			cold_until = sim.tick_count + rng.randi_range(DAY, DAY * 2)
			sim.state["temp_offset"] = -12.0
			sim.layers.log_event("Ola de frío: va a hacer 12 °C menos por uno o dos días. Abríguense cerca del fuego")
			ok = true
		"capsula":
			var home := _colony_center(sim)
			var c := home + Vector2i(rng.randi_range(-6, 6), rng.randi_range(-6, 6))
			c = c.clamp(Vector2i.ZERO, Vector2i(sim.map.width - 1, sim.map.height - 1))
			var loot: Array = [["comida", rng.randi_range(5, 10)], ["madera", rng.randi_range(20, 40)],
				["piedra", rng.randi_range(15, 30)]]
			var what: Array = loot[rng.randi_range(0, loot.size() - 1)]
			JobSystem.place_item_near(sim, c, what[0], what[1])
			var name: String = sim.defs.get_def("items", what[0]).get("name", what[0])
			sim.layers.log_event("Cayó una cápsula de suministros cerca de la colonia: %d de %s" % [what[1], name.to_lower()])
			ok = true
		"plaga":
			var bushes := []
			for y in sim.map.height:
				for x in sim.map.width:
					if sim.map.get_feature(Vector2i(x, y)) == WorldMap.Feature.BERRY_BUSH:
						bushes.append(Vector2i(x, y))
			var killed := 0
			for c in bushes:
				if rng.randf() < 0.35:
					if sim.layers.designations.has(c):
						sim.layers.set_designation(c, "")
					sim.layers.set_feature(c, WorldMap.Feature.NONE)
					sim.pathfinder.update_cell(sim.map, c)
					killed += 1
			sim.layers.log_event("Plaga de hongos: se secaron %d arbustos de bayas" % killed)
			ok = killed > 0
	if ok:
		history.append([sim.tick_count, id])
		director_event.emit(id, sim.layers.events[-1] if not sim.layers.events.is_empty() else id)
	return ok


static func _colony_center(sim: Simulation) -> Vector2i:
	var sum := Vector2.ZERO
	var n := 0
	for p: Pawn in sim.pawns.values():
		if HealthSystem.is_alive(p):
			sum += Vector2(p.cell)
			n += 1
	return Vector2i(sum / n) if n > 0 else Vector2i(sim.map.width / 2, sim.map.height / 2)


func save() -> Dictionary:
	return {"next_tick": next_tick, "cold_until": cold_until, "history": history.duplicate(true), "enabled": enabled}


func load_state(d: Dictionary) -> void:
	next_tick = int(d.get("next_tick", FIRST_EVENT))
	cold_until = int(d.get("cold_until", -1))
	history = d.get("history", []).duplicate(true)
	enabled = bool(d.get("enabled", true))
