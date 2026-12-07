class_name NeedsSystem
extends SimSystem
## Hambre, descanso, temperatura y ánimo.
## Un día de juego son 1440 ticks (72 s a x1). Sin comer, la barra de comida
## se vacía en un día y medio; despierto, el descanso dura unas 18 horas.

const FOOD_PER_TICK := 1.0 / 2160.0
const REST_PER_TICK := 1.0 / 1100.0
const REST_GAIN_BED := 1.0 / 380.0
const REST_GAIN_GROUND := 1.0 / 520.0
const MOOD_EVERY := 20

const OUTDOOR_MEAN := 14.0   # °C
const OUTDOOR_SWING := 8.0   # más frío a las 3:00, más calor a las 15:00
const COMFORT_MIN := 10.0
const COMFORT_MAX := 30.0
const FIRE_HEAT := 14.0
const FIRE_RADIUS := 5

var enabled: bool = true
var _fires: Array[Vector2i] = []


func _init() -> void:
	name = "needs"


static func outdoor_temp(minute_of_day: int) -> float:
	return OUTDOOR_MEAN + OUTDOOR_SWING * sin(TAU * (minute_of_day - 540) / 1440.0)


func ambient_temp(sim: Simulation, c: Vector2i) -> float:
	var t: float = sim.state.get("temp_outdoor", OUTDOOR_MEAN)
	for f in _fires:
		var d := Vector2(c - f).length()
		if d <= FIRE_RADIUS:
			t += FIRE_HEAT * (1.0 - d / (FIRE_RADIUS + 1))
	return t


func comfort_range(sim: Simulation, pawn: Pawn) -> Vector2:
	var lo := COMFORT_MIN
	for t in pawn.bio.get("traits", []):
		lo -= float(sim.defs.get_def("traits", t).get("cold_tolerance", 0))
	return Vector2(lo, COMFORT_MAX)


func _trait_factor(sim: Simulation, pawn: Pawn, key: String) -> float:
	var f := 1.0
	for t in pawn.bio.get("traits", []):
		f *= float(sim.defs.get_def("traits", t).get(key, 1.0))
	return f


func tick(sim: Simulation) -> void:
	sim.state["temp_outdoor"] = snappedf(outdoor_temp(sim.state.get("minute_of_day", 0))
		+ float(sim.state.get("temp_offset", 0.0)), 0.1)
	if not enabled or sim.layers == null:
		return
	if sim.tick_count % MOOD_EVERY == 1:
		_fires.clear()
		for c in sim.layers.buildings:
			var b: Dictionary = sim.layers.buildings[c]
			if b["def"] == "fogata" and b["built"]:
				_fires.append(c)
	for pawn: Pawn in sim.pawns.values():
		if not HealthSystem.is_alive(pawn):
			continue
		var food_rate := FOOD_PER_TICK * _trait_factor(sim, pawn, "hunger_rate")
		if pawn.sleeping:
			food_rate *= 0.5
			var in_bed := pawn.bed != Vector2i(-1, -1) and pawn.cell == pawn.bed
			pawn.needs["rest"] = minf(1.0, pawn.needs["rest"] + (REST_GAIN_BED if in_bed else REST_GAIN_GROUND))
		else:
			pawn.needs["rest"] = maxf(0.0, pawn.needs["rest"] - REST_PER_TICK * _trait_factor(sim, pawn, "rest_rate"))
		pawn.needs["food"] = maxf(0.0, pawn.needs["food"] - food_rate)
		if (sim.tick_count + pawn.id) % MOOD_EVERY == 0:
			update_mood(sim, pawn)


func add_memory(sim: Simulation, pawn: Pawn, thought_id: String) -> void:
	var d: Dictionary = sim.defs.get_def("thoughts", thought_id)
	pawn.memories = pawn.memories.filter(func(m): return m["id"] != thought_id)
	pawn.memories.append({"id": thought_id, "until": sim.tick_count + int(d.get("duration", 720))})


func update_mood(sim: Simulation, pawn: Pawn) -> void:
	var active: Array = []
	var food: float = pawn.needs["food"]
	var rest: float = pawn.needs["rest"]
	if food <= 0.0:
		active.append("famelico")
	elif food < 0.25:
		active.append("hambre")
	if rest <= 0.02:
		active.append("agotado")
	elif rest < 0.2:
		active.append("cansado")
	var pain: float = pawn.health.get("pain", 0.0)
	if pain >= 0.5:
		active.append("mucho_dolor")
	elif pain >= 0.15:
		active.append("dolor")
	var temp := ambient_temp(sim, pawn.cell)
	pawn.temp = snappedf(temp, 0.1)
	var comfort := comfort_range(sim, pawn)
	if temp < comfort.x - 8:
		active.append("mucho_frio")
	elif temp < comfort.x:
		active.append("frio")
	elif temp > comfort.y:
		active.append("calor")
	if temp - sim.state.get("temp_outdoor", OUTDOOR_MEAN) > 4.0:
		active.append("fogata_cerca")
	for t in pawn.bio.get("traits", []):
		if not sim.defs.get_def("thoughts", t).is_empty():
			active.append(t)
	if sim.social != null:
		active.append_array(sim.social.standing_thoughts(sim, pawn))
	pawn.memories = pawn.memories.filter(func(m): return m["until"] > sim.tick_count)
	for m in pawn.memories:
		active.append(m["id"])
	var total := 0
	var listed: Array = []
	for id in active:
		var v := int(sim.defs.get_def("thoughts", id).get("value", 0))
		total += v
		listed.append([id, v])
	pawn.thoughts = listed
	pawn.mood = clampf(0.5 + total / 100.0, 0.0, 1.0)
	pawn.dirty = true
