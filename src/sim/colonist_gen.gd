class_name ColonistGen
extends RefCounted
## Generador de colonos. Todo sale del generador que recibe, así misma semilla
## = mismos colonos. Los datos (pasados, rasgos, nombres) vienen de data/defs.

const PERSONALITY_AXES := ["sociable", "paciente", "disciplinado", "curioso", "empatico"]
const PERSONALITY_NAMES := {
	"sociable": ["Reservado", "Sociable"],
	"paciente": ["Impaciente", "Paciente"],
	"disciplinado": ["Desordenado", "Disciplinado"],
	"curioso": ["Conformista", "Curioso"],
	"empatico": ["Frío", "Empático"],
}
const TRAIT_COUNT_WEIGHTS := [0, 15, 40, 35, 10]  # índice = cantidad de rasgos
const MAX_SKILL := 20
const PASSION_NONE := 0
const PASSION_INTEREST := 1
const PASSION_BURNING := 2

var defs  # DefsDb (o el autoload Defs)
var rng: RandomNumberGenerator
var _used_names: Dictionary = {}
var _used_last_names: Dictionary = {}


func _init(p_defs, p_rng: RandomNumberGenerator) -> void:
	defs = p_defs
	rng = p_rng


func generate() -> Dictionary:
	var bio := {}
	bio["first_name"] = _unique_first_name()
	bio["last_name"] = _unique_last_name()
	bio["age"] = _age()
	bio["childhood"] = _pick_backstory("childhood")
	bio["adulthood"] = _pick_backstory("adulthood")
	bio["traits"] = _pick_traits()
	bio["personality"] = _personality()
	var disabled := _disabled_work(bio)
	bio["disabled"] = disabled
	bio["skills"] = _skills(bio, disabled)
	return bio


static func full_name(bio: Dictionary) -> String:
	return "%s %s" % [bio["first_name"], bio["last_name"]]


# --- Partes ---

func _name_list(list_id: String) -> Array:
	return defs.get_def("names", list_id).get("values", [])


func _pick(list: Array):
	return list[rng.randi_range(0, list.size() - 1)]


func _unique_first_name() -> String:
	var names := _name_list("first")
	for attempt in 50:
		var n: String = _pick(names)
		if not _used_names.has(n):
			_used_names[n] = true
			return n
	return "%s %d" % [_pick(names), _used_names.size()]


func _unique_last_name() -> String:
	# Sin parentescos todavía: evitamos apellidos repetidos mientras alcancen.
	var names := _name_list("last")
	for attempt in 50:
		var n: String = _pick(names)
		if not _used_last_names.has(n):
			_used_last_names[n] = true
			return n
	return _pick(names)


func _age() -> int:
	# Más adultos jóvenes que viejos: promedio de dos tiradas.
	return int(round((rng.randi_range(18, 65) + rng.randi_range(18, 50)) / 2.0))


func _pick_backstory(slot: String) -> String:
	var options: Array = []
	for id in _sorted_ids("backstories"):
		if defs.get_def("backstories", id).get("slot") == slot:
			options.append(id)
	return _pick(options)


func _sorted_ids(category: String) -> Array:
	# Ordenamos las claves para no depender del orden de carga de los archivos.
	var ids: Array = defs.all(category).keys()
	ids.sort()
	return ids


func _pick_traits() -> Array:
	var wanted := _weighted_index(TRAIT_COUNT_WEIGHTS)
	var pool := _sorted_ids("traits")
	var chosen: Array = []
	while chosen.size() < wanted and not pool.is_empty():
		var id: String = pool.pop_at(rng.randi_range(0, pool.size() - 1))
		var excludes: Array = defs.get_def("traits", id).get("excludes", [])
		var clash := false
		for c in chosen:
			if c in excludes:
				clash = true
		if not clash:
			chosen.append(id)
	return chosen


func _weighted_index(weights: Array) -> int:
	var total := 0
	for w in weights:
		total += w
	var roll := rng.randi_range(1, total)
	for i in weights.size():
		roll -= weights[i]
		if roll <= 0:
			return i
	return weights.size() - 1


func _personality() -> Dictionary:
	var out := {}
	for axis in PERSONALITY_AXES:
		out[axis] = snappedf(clampf(rng.randfn(0.0, 0.45), -1.0, 1.0), 0.01)
	return out


func _disabled_work(bio: Dictionary) -> Array:
	var out: Array = []
	for slot in ["childhood", "adulthood"]:
		for skill in defs.get_def("backstories", bio[slot]).get("disables", []):
			if not skill in out:
				out.append(skill)
	out.sort()
	return out


func _skills(bio: Dictionary, disabled: Array) -> Dictionary:
	var skills := {}
	var experience_years := maxi(bio["age"] - 18, 0)
	for id in _sorted_ids("skills"):
		var level := rng.randi_range(0, 3)
		for slot in ["childhood", "adulthood"]:
			level += int(defs.get_def("backstories", bio[slot]).get("skills", {}).get(id, 0))
		for t in bio["traits"]:
			level += int(defs.get_def("traits", t).get("skill_bonus", {}).get(id, 0))
		if level > 3:
			# La experiencia suma en lo que ya sabe hacer.
			level += rng.randi_range(0, mini(experience_years / 8, 4))
		skills[id] = {"level": clampi(level, 0, MAX_SKILL), "passion": PASSION_NONE}
	for id in disabled:
		if skills.has(id):
			skills[id]["level"] = 0
	_assign_passions(skills, disabled)
	return skills


func _assign_passions(skills: Dictionary, disabled: Array) -> void:
	# Las pasiones caen más seguido en lo que el colono sabe hacer, pero no siempre.
	var candidates: Array = []
	for id in skills:
		if id in disabled:
			continue
		var weight: int = 1 + skills[id]["level"]
		for i in weight:
			candidates.append(id)
	var count := rng.randi_range(1, 3)
	for i in count:
		if candidates.is_empty():
			break
		var id: String = _pick(candidates)
		candidates = candidates.filter(func(c): return c != id)
		skills[id]["passion"] = PASSION_BURNING if rng.randf() < 0.3 else PASSION_INTEREST


## Texto de la personalidad para mostrar ("muy sociable", "algo impaciente").
static func personality_label(axis: String, value: float) -> String:
	var names: Array = PERSONALITY_NAMES[axis]
	var word: String = names[1] if value >= 0 else names[0]
	var a := absf(value)
	if a < 0.15:
		return "Ni %s ni %s" % [names[0].to_lower(), names[1].to_lower()]
	elif a < 0.5:
		return "Algo " + word.to_lower()
	return "Muy " + word.to_lower()
