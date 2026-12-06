class_name HealthSystem
extends SimSystem
## Salud por partes del cuerpo. Cada herida tiene tipo, gravedad (puntos de
## daño), sangrado, dolor e infección posible. Las heridas tratadas sangran
## menos, duelen menos y se curan más rápido; la calidad del tratamiento
## decide si quedan secuelas.
##
## pawn.health = {
##   "wounds": [{"id", "part", "type", "sev", "max_sev", "tended" (-1 o 0..1), "tend_tick",
##               "age", "infection" (-1 o 0..1), "immunity"}],
##   "blood": pérdida de sangre 0..1, "pain": 0..1, "downed", "dead", "cause",
##   "scars": [{"part", "kind", "pain", "move", "work"}],
##   "move": capacidad de moverse 0..1, "work": capacidad de trabajar 0..1 }

signal pawn_downed(pawn: Pawn)
signal pawn_died(pawn: Pawn, cause: String)
signal wound_healed(pawn: Pawn, wound: Dictionary, scar: Dictionary)

const BLOOD_REGEN := 1.0 / 2880.0
const HEAL_PER_TICK := 1.0 / 90.0      # puntos de gravedad por tick, herida tratada
const UNTENDED_HEAL := 0.3
const INFECTION_CHECK_AGE := 300
const INFECTION_GROWTH := 1.0 / 1300.0
const IMMUNITY_GROWTH := 1.0 / 1600.0
const RETEND_AFTER := 720              # una infección se vuelve a tratar cada 12 horas
const TREATMENT_LASTS := 1100          # el efecto del tratamiento dura un poco más (cubre la noche)
const DOWNED_BLOOD := 0.6
const DOWNED_PAIN := 0.85
const CAPACITY_EVERY := 10

var _next_wound_id: int = 1


func _init() -> void:
	name = "health"


static func new_health() -> Dictionary:
	return {"wounds": [], "blood": 0.0, "pain": 0.0, "downed": false, "dead": false, "cause": "",
		"scars": [], "move": 1.0, "work": 1.0}


static func is_alive(pawn: Pawn) -> bool:
	return not pawn.health.get("dead", false)


static func can_act(pawn: Pawn) -> bool:
	return not pawn.health.get("dead", false) and not pawn.health.get("downed", false)


static func is_bleeding(pawn: Pawn) -> bool:
	for w in pawn.health["wounds"]:
		if w["type"] == "corte" and w["tended"] < 0:
			return true
	return false


## ¿Tiene algo que un médico debería atender ahora?
static func needs_tending(pawn: Pawn, tick: int) -> bool:
	if not is_alive(pawn):
		return false
	for w in pawn.health["wounds"]:
		if w["tended"] < 0:
			return true
		if w["infection"] >= 0.0 and tick - int(w["tend_tick"]) > RETEND_AFTER:
			return true
	return false


func add_wound(sim: Simulation, pawn: Pawn, part: String, type: String, sev: float) -> Dictionary:
	if not is_alive(pawn):
		return {}
	var w := {"id": _next_wound_id, "part": part, "type": type, "sev": sev, "max_sev": sev,
		"tended": -1.0, "tend_tick": -1, "age": 0, "infection": -1.0, "immunity": 0.0}
	_next_wound_id += 1
	pawn.health["wounds"].append(w)
	_check_vital(sim, pawn)
	_update_capacities(sim, pawn)
	pawn.dirty = true
	return w


## Elige una parte del cuerpo al azar según qué tan expuesta está.
static func random_part(sim: Simulation, rng: RandomNumberGenerator) -> String:
	var ids: Array = sim.defs.all("body_parts").keys()
	ids.sort()
	var total := 0
	for id in ids:
		total += int(sim.defs.get_def("body_parts", id).get("hit_weight", 1))
	var roll := rng.randi_range(1, total)
	for id in ids:
		roll -= int(sim.defs.get_def("body_parts", id).get("hit_weight", 1))
		if roll <= 0:
			return id
	return ids[0]


## Calidad de un tratamiento según la habilidad del médico (0..1).
static func tend_quality(sim: Simulation, doctor: Pawn, patient: Pawn) -> float:
	var level := int(doctor.bio.get("skills", {}).get("medicina", {}).get("level", 0))
	var q := 0.2 + 0.035 * level + sim.rng("tend").randf_range(-0.15, 0.15)
	if patient.bed != Vector2i(-1, -1) and patient.cell == patient.bed:
		q += 0.1
	q += Research.tend_bonus(sim)
	if doctor == patient:
		q *= 0.7
	for t in doctor.bio.get("traits", []):
		if t == "mano_firme":
			q += 0.05
	return clampf(q, 0.05, 1.0)


## Atiende la herida más urgente. Devuelve la herida atendida (o vacío).
func tend_one(sim: Simulation, doctor: Pawn, patient: Pawn) -> Dictionary:
	var best := {}
	var best_score := -1.0
	for w in patient.health["wounds"]:
		var score := -1.0
		if w["tended"] < 0:
			score = 100.0 + (50.0 if w["type"] == "corte" else 0.0) + w["sev"]
		elif w["infection"] >= 0.0 and sim.tick_count - int(w["tend_tick"]) > RETEND_AFTER:
			score = 50.0 + w["infection"] * 10.0
		if score > best_score:
			best_score = score
			best = w
	if best.is_empty():
		return {}
	best["tended"] = tend_quality(sim, doctor, patient)
	best["tend_tick"] = sim.tick_count
	patient.dirty = true
	_update_capacities(sim, patient)
	return best


func tick(sim: Simulation) -> void:
	for pawn: Pawn in sim.pawns.values():
		if not is_alive(pawn):
			continue
		var h := pawn.health
		if h["wounds"].is_empty() and h["blood"] <= 0.0:
			continue
		var bleeding := 0.0
		var heal_mult := 1.0
		if pawn.bed != Vector2i(-1, -1) and pawn.cell == pawn.bed:
			heal_mult *= 1.3
		if pawn.needs["food"] < 0.1:
			heal_mult *= 0.5
		var healed: Array = []
		for w in h["wounds"]:
			var wd: Dictionary = sim.defs.get_def("wounds", w["type"])
			w["age"] += 1
			var tended: bool = w["tended"] >= 0.0
			var b: float = float(wd.get("bleed", 0.0)) * w["sev"]
			if tended:
				b *= 1.0 - (0.6 + 0.4 * w["tended"])
			bleeding += b
			# Infección: las heridas abiertas sin tratar (o mal tratadas) se pueden infectar.
			if w["age"] == INFECTION_CHECK_AGE and wd.get("open", false) and w["infection"] < 0:
				var chance: float = 0.6 if not tended else 0.45 * (1.0 - w["tended"])
				if sim.rng("infection").randf() < chance:
					w["infection"] = 0.0
					pawn.dirty = true
			if w["infection"] >= 0.0:
				w["infection"] += INFECTION_GROWTH
				var treated := tended and sim.tick_count - int(w["tend_tick"]) <= TREATMENT_LASTS
				w["immunity"] += IMMUNITY_GROWTH * ((1.4 + w["tended"]) if treated else 1.0)
				if w["immunity"] >= 1.0:
					w["infection"] = -1.0  # la venció
				elif w["infection"] >= 1.0:
					_die(sim, pawn, "infección en %s" % _part_name(sim, w["part"]))
					return
			# Curación (más lenta mientras hay infección activa).
			var rate: float = HEAL_PER_TICK * float(wd.get("heal", 1.0)) * heal_mult
			if not tended:
				rate *= UNTENDED_HEAL
			if w["infection"] >= 0.0:
				rate *= 0.3
			w["sev"] -= rate
			if w["infection"] >= 0.0:
				w["sev"] = maxf(w["sev"], 0.5)  # no cierra mientras siga infectada
			if w["sev"] <= 0.0:
				healed.append(w)
		for w in healed:
			h["wounds"].erase(w)
			var scar := _scar_for(sim, w)
			if not scar.is_empty():
				h["scars"].append(scar)
			wound_healed.emit(pawn, w, scar)
			pawn.dirty = true
		h["blood"] = clampf(h["blood"] + bleeding - (BLOOD_REGEN if bleeding < BLOOD_REGEN else 0.0), 0.0, 1.0)
		if h["blood"] >= 1.0:
			_die(sim, pawn, "se desangró")
			continue
		if (sim.tick_count + pawn.id) % CAPACITY_EVERY == 0 or not healed.is_empty():
			_update_capacities(sim, pawn)


func _part_name(sim: Simulation, part: String) -> String:
	return String(sim.defs.get_def("body_parts", part).get("name", part)).to_lower()


func _scar_for(sim: Simulation, w: Dictionary) -> Dictionary:
	var limb: String = sim.defs.get_def("body_parts", w["part"]).get("limb", "")
	var q: float = w["tended"]
	if w["type"] == "fractura" and q < 0.35:
		return {"part": w["part"], "kind": "Hueso mal soldado", "pain": 0.06,
			"move": -0.2 if limb == "leg" else 0.0, "work": -0.15 if limb == "arm" else 0.0}
	if w["max_sev"] >= 8.0 and q < 0.45:
		return {"part": w["part"], "kind": "Cicatriz", "pain": 0.03, "move": 0.0, "work": 0.0}
	return {}


func _check_vital(sim: Simulation, pawn: Pawn) -> void:
	var dmg := {}
	for w in pawn.health["wounds"]:
		dmg[w["part"]] = dmg.get(w["part"], 0.0) + w["sev"]
	for part in dmg:
		var pd: Dictionary = sim.defs.get_def("body_parts", part)
		if pd.get("vital", false) and dmg[part] >= float(pd.get("hp", 30)):
			_die(sim, pawn, "herida mortal en %s" % _part_name(sim, part))
			return


func _update_capacities(sim: Simulation, pawn: Pawn) -> void:
	var h := pawn.health
	var pain := 0.0
	var legs := 0.0
	var arms := 0.0
	var pain_factor := 1.0
	for t in pawn.bio.get("traits", []):
		pain_factor *= float(sim.defs.get_def("traits", t).get("pain_factor", 1.0))
	for w in h["wounds"]:
		var wd: Dictionary = sim.defs.get_def("wounds", w["type"])
		var p: float = float(wd.get("pain", 1.0)) * w["sev"] / 60.0
		if w["tended"] >= 0.0:
			p *= 0.7
		pain += p
		var limb: String = sim.defs.get_def("body_parts", w["part"]).get("limb", "")
		var share: float = w["sev"] / float(sim.defs.get_def("body_parts", w["part"]).get("hp", 30))
		if w["type"] == "fractura":
			share *= 2.0
		if limb == "leg":
			legs += share
		elif limb == "arm":
			arms += share
	var move := 1.0
	var work := 1.0
	for s in h["scars"]:
		pain += float(s["pain"])
		move += float(s["move"])
		work += float(s["work"])
	h["pain"] = clampf(pain * pain_factor, 0.0, 1.0)
	h["move"] = clampf(move - h["pain"] * 0.4 - legs * 0.5 - h["blood"] * 0.4, 0.1, 1.0)
	h["work"] = clampf(work - h["pain"] * 0.4 - arms * 0.5 - h["blood"] * 0.4, 0.1, 1.0)
	var downed: bool = h["blood"] >= DOWNED_BLOOD or h["pain"] >= DOWNED_PAIN
	if downed and not h["downed"]:
		h["downed"] = true
		pawn_downed.emit(pawn)
	elif not downed and h["downed"]:
		h["downed"] = false
	pawn.dirty = true


func _die(sim: Simulation, pawn: Pawn, cause: String) -> void:
	if pawn.health["dead"]:
		return
	pawn.health["dead"] = true
	pawn.health["downed"] = false
	pawn.health["cause"] = cause
	pawn.path.clear()
	pawn.sleeping = false
	pawn.dirty = true
	sim.jobs.cancel(sim, pawn)
	for other: Pawn in sim.pawns.values():
		if other != pawn and is_alive(other):
			sim.needs.add_memory(sim, other, "murio_companero")
	pawn_died.emit(pawn, cause)
