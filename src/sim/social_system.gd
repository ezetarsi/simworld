class_name SocialSystem
extends SimSystem
## Relaciones entre colonos, al estilo de una novela de convivencia: cada uno
## tiene una opinión de cada otro (-100 a 100) que sube y baja con lo que pasa
## entre ellos. La personalidad decide con quién congenia cada uno y qué tipo
## de charla arma: el sociable cuenta chistes, el empático consuela, el
## impaciente discute y el frío insulta. Lo que hacen el uno por el otro
## (curarse, pelear juntos) también cuenta, y mucho.
##
## Cada interacción queda anotada en la pareja con su signo (++, +, -, --) y en
## el registro de la colonia.

signal interaction(a: Pawn, b: Pawn, kind: String, da: int, db: int, text: String)

const EVERY := 15            # cada cuánto (ticks) cada colono mira si charla con alguien
const RANGE := 4.5           # distancia máxima en celdas para charlar
const PAIR_COOLDOWN := 240   # ticks mínimos entre dos interacciones de la misma pareja
const HISTORY := 10          # interacciones que se recuerdan por pareja
const DECAY_EVERY := 240     # cada cuánto la opinión se acerca un punto a su "base"
const MAX_OPINION := 100.0

## Umbrales de las etiquetas (de mayor a menor).
const LABELS := [[60, "Gran amistad"], [25, "Amistad"], [-25, "Conocidos"], [-60, "Rivales"], [-1000, "Enemistad"]]

## Qué se dice en cada tipo de interacción. {a} = quien la empieza, {b} = el otro.
const KINDS := {
	"charla": {"name": "Charla", "text": ["{a} y {b} charlaron un rato", "{a} le contó a {b} cómo le fue en el día",
		"{a} y {b} hablaron de la nave", "{a} y {b} comentaron el clima"]},
	"chiste": {"name": "Chiste", "text": ["{a} le hizo un chiste a {b}", "{a} hizo reír a {b} con una anécdota"]},
	"chiste_malo": {"name": "Chiste", "text": ["A {b} no le hizo gracia el chiste de {a}", "{a} hizo un chiste que a {b} le cayó pésimo"]},
	"halago": {"name": "Halago", "text": ["{a} felicitó a {b} por su trabajo", "{a} le dijo a {b} que admira cómo trabaja"]},
	"consuelo": {"name": "Consuelo", "text": ["{a} consoló a {b}, que estaba con el ánimo por el piso",
		"{a} se sentó con {b} a escucharle las penas"]},
	"confidencia": {"name": "Confidencia", "text": ["{a} le confió un secreto a {b}", "{a} y {b} hablaron de la familia que dejaron"]},
	"debate": {"name": "Debate", "text": ["{a} y {b} debatieron con ganas sobre el planeta", "{a} y {b} se entusiasmaron hablando de ideas"]},
	"debate_mal": {"name": "Debate", "text": ["{a} y {b} no se pusieron de acuerdo en nada", "La charla entre {a} y {b} terminó en silencio incómodo"]},
	"discusion": {"name": "Discusión", "text": ["{a} discutió con {b}", "{a} y {b} se gritaron por una pavada", "{a} le reprochó algo a {b}"]},
	"insulto": {"name": "Insulto", "text": ["{a} insultó a {b}", "{a} se burló de {b} delante de todos"]},
	# Acciones (no son charlas): las disparan otros sistemas.
	"curacion": {"name": "Le curó las heridas", "text": ["{a} le curó las heridas a {b}"]},
	"pelea_juntos": {"name": "Pelearon juntos", "text": ["{a} y {b} pelearon codo a codo"]},
	"conocerse": {"name": "Se conocieron", "text": ["{a} y {b} se conocieron"]},
}

## Pensamiento (ánimo) que le deja a quien la recibe cada tipo de interacción.
const THOUGHT_FOR := {"consuelo": "lo_consolaron", "insulto": "lo_insultaron", "discusion": "discutio",
	"confidencia": "buena_charla", "chiste": "buena_charla", "debate": "buena_charla", "curacion": "lo_curaron"}

var _last_pair: Dictionary = {}  # "a:b" (a<b) -> tick de la última interacción
var _known := -1  # cuántos colonos había la última vez que armamos las parejas


func _init() -> void:
	name = "social"


func setup(sim: Simulation) -> void:
	sim.health.pawn_died.connect(func(p: Pawn, _cause: String): _on_death(sim, p))
	sim.jobs.job_done.connect(func(p: Pawn, job: Dictionary): _on_job_done(sim, p, job))
	sim.animals.animal_killed.connect(func(a: Animal):
		var fighters := sim.pawns.values().filter(func(p: Pawn):
			return p.job.get("type", "") == "defend" and int(p.job.get("animal", -1)) == a.id and HealthSystem.can_act(p))
		fought_together(sim, fighters))


# --- Consultas (las usa también la interfaz con los datos que le llegan) ---

static func label(opinion: float) -> String:
	for l in LABELS:
		if opinion >= l[0]:
			return l[1]
	return LABELS[-1][1]


static func symbol(delta: int) -> String:
	if delta >= 6:
		return "++"
	if delta > 0:
		return "+"
	if delta <= -6:
		return "--"
	if delta < 0:
		return "-"
	return "="


## Afinidad natural entre dos personalidades, de -1 (chocan) a 1 (se entienden).
static func compatibility(a_bio: Dictionary, b_bio: Dictionary) -> float:
	var pa: Dictionary = a_bio.get("personality", {})
	var pb: Dictionary = b_bio.get("personality", {})
	if pa.is_empty() or pb.is_empty():
		return 0.0
	var diff := 0.0
	for axis in ColonistGen.PERSONALITY_AXES:
		diff += absf(float(pa.get(axis, 0.0)) - float(pb.get(axis, 0.0)))
	diff /= ColonistGen.PERSONALITY_AXES.size()  # 0 = iguales, 2 = opuestos
	var c := 0.55 - diff * 0.9
	# Dos impacientes chocan; dos empáticos se cuidan; un frío lastima a cualquiera.
	if float(pa.get("paciente", 0)) < -0.3 and float(pb.get("paciente", 0)) < -0.3:
		c -= 0.25
	if float(pa.get("empatico", 0)) > 0.3 and float(pb.get("empatico", 0)) > 0.3:
		c += 0.2
	if float(pa.get("empatico", 0)) < -0.5 or float(pb.get("empatico", 0)) < -0.5:
		c -= 0.1
	return clampf(c, -1.0, 1.0)


## Qué los acerca o los aleja, en palabras (para la ventana de relaciones).
static func compatibility_reasons(a_bio: Dictionary, b_bio: Dictionary) -> Array:
	var pa: Dictionary = a_bio.get("personality", {})
	var pb: Dictionary = b_bio.get("personality", {})
	var out := []
	for axis in ColonistGen.PERSONALITY_AXES:
		var va := float(pa.get(axis, 0.0))
		var vb := float(pb.get(axis, 0.0))
		var names: Array = ColonistGen.PERSONALITY_NAMES[axis]
		if absf(va - vb) < 0.35 and absf(va) > 0.3:
			out.append(["+", "Los dos son %s" % (names[1] if va > 0 else names[0]).to_lower()])
		elif absf(va - vb) > 1.0:
			out.append(["-", "%s vs. %s" % [(names[1] if va > 0 else names[0]), (names[1] if vb > 0 else names[0]).to_lower()]])
	return out


func opinion(a: Pawn, b: Pawn) -> float:
	return float(a.relations.get(b.id, {}).get("o", 0.0))


func _rel(sim: Simulation, a: Pawn, b: Pawn) -> Dictionary:
	if not a.relations.has(b.id):
		# Primera impresión: viajaron juntos, así que arranca según cuánto congenian.
		var first := compatibility(a.bio, b.bio) * 12.0 + sim.rng("social").randf_range(-4.0, 4.0)
		a.relations[b.id] = {"o": snappedf(first, 0.1), "h": []}
	return a.relations[b.id]


# --- Simulación ---

## Todos conocen a todos: viajaron juntos o el recién llegado se presenta.
func _meet_everyone(sim: Simulation) -> void:
	_known = sim.pawns.size()
	for a: Pawn in sim.pawns.values():
		for b: Pawn in sim.pawns.values():
			if a != b and not a.relations.has(b.id):
				_rel(sim, a, b)
				a.dirty = true

func tick(sim: Simulation) -> void:
	if sim.layers == null:
		return
	if sim.pawns.size() != _known:
		_meet_everyone(sim)
	if sim.tick_count % DECAY_EVERY == 0:
		_decay(sim)
	if sim.tick_count % EVERY != 0:
		return
	var rng := sim.rng("social")
	var list: Array = sim.pawns.values()
	for a: Pawn in list:
		if not _can_talk(a):
			continue
		var p: Dictionary = a.bio.get("personality", {})
		# El sociable busca charla seguido; el reservado, de vez en cuando.
		var chance := 0.10 + 0.08 * float(p.get("sociable", 0.0))
		if rng.randf() > chance:
			continue
		var best: Pawn = null
		var best_d := RANGE + 1.0
		for b: Pawn in list:
			if b == a or not _can_talk(b):
				continue
			var d := Vector2(a.cell - b.cell).length()
			if d <= RANGE and d < best_d and sim.tick_count - int(_last_pair.get(_pair_key(a, b), -100000)) >= PAIR_COOLDOWN:
				best = b
				best_d = d
		if best != null:
			_interact(sim, a, best, rng)


static func _can_talk(p: Pawn) -> bool:
	return HealthSystem.can_act(p) and not p.sleeping


static func _pair_key(a: Pawn, b: Pawn) -> String:
	return "%d:%d" % [mini(a.id, b.id), maxi(a.id, b.id)]


func _interact(sim: Simulation, a: Pawn, b: Pawn, rng: RandomNumberGenerator) -> void:
	_last_pair[_pair_key(a, b)] = sim.tick_count
	var pa: Dictionary = a.bio.get("personality", {})
	var pb: Dictionary = b.bio.get("personality", {})
	var ab := _rel(sim, a, b)["o"] as float
	var ba := _rel(sim, b, a)["o"] as float
	var compat := compatibility(a.bio, b.bio)
	var soc := float(pa.get("sociable", 0))
	var emp := float(pa.get("empatico", 0))
	var cur := float(pa.get("curioso", 0))
	var pac := float(pa.get("paciente", 0))
	var weights := {
		"charla": 10.0,
		"chiste": 3.0 + 6.0 * maxf(0, soc) + 2.0 * maxf(0, cur),
		"halago": 2.0 + 5.0 * maxf(0, emp) + (4.0 if ab > 25 else 0.0),
		"consuelo": (2.0 + 9.0 * maxf(0, emp)) if b.mood < 0.35 else 0.0,
		"confidencia": 6.0 if ab > 40 and ba > 30 else 0.0,
		"debate": 2.0 + 7.0 * maxf(0, cur) * (0.5 + maxf(0, float(pb.get("curioso", 0)))),
		"discusion": 1.0 + 6.0 * maxf(0, -pac) + (6.0 if a.mood < 0.3 else 0.0) + (5.0 if ab < -15 else 0.0),
		"insulto": (3.0 + 6.0 * maxf(0, -emp)) if ab < -20 else (2.0 if a.mood < 0.2 else 0.0),
	}
	# Con quien se lleva bien, las charlas lindas son más probables (y al revés).
	for k in ["chiste", "halago", "confidencia"]:
		weights[k] *= clampf(1.0 + ab / 60.0, 0.2, 2.0)
	for k in ["discusion", "insulto"]:
		weights[k] *= clampf(1.0 - ab / 50.0, 0.2, 3.0)
	var kind := _pick(weights, rng)
	var da := 0
	var db := 0
	match kind:
		"charla":
			da = 1 + roundi(compat * 2.0)
			db = 1 + roundi(compat * 2.0)
		"chiste":
			# Al reservado e impaciente un chiste le puede caer pésimo.
			var bad := 0.12 + 0.25 * maxf(0, -float(pb.get("sociable", 0))) + 0.2 * maxf(0, -float(pb.get("paciente", 0)))
			if rng.randf() < bad:
				kind = "chiste_malo"
				da = -1
				db = -4
			else:
				da = 2
				db = 4
		"halago":
			da = 1
			db = 5
		"consuelo":
			da = 3
			db = 8
		"confidencia":
			da = 6
			db = 6
		"debate":
			if compat + rng.randf_range(-0.4, 0.4) > 0.0:
				da = 4
				db = 4
			else:
				kind = "debate_mal"
				da = -3
				db = -3
		"discusion":
			da = -3
			db = -6
		"insulto":
			da = -1
			db = -10
	apply_interaction(sim, a, b, kind, da, db, rng)


func _pick(weights: Dictionary, rng: RandomNumberGenerator) -> String:
	var total := 0.0
	for k in weights:
		total += maxf(0.0, weights[k])
	var r := rng.randf() * total
	for k in weights:
		r -= maxf(0.0, weights[k])
		if r <= 0.0:
			return k
	return "charla"


## Aplica una interacción: `da` cambia lo que A piensa de B y `db` lo que B piensa de A.
func apply_interaction(sim: Simulation, a: Pawn, b: Pawn, kind: String, da: int, db: int,
		rng: RandomNumberGenerator = null) -> void:
	if rng == null:
		rng = sim.rng("social")
	var compat := compatibility(a.bio, b.bio)
	da = _scaled(sim, a, da, compat)
	db = _scaled(sim, b, db, compat)
	var ra := _rel(sim, a, b)
	var rb := _rel(sim, b, a)
	ra["o"] = snappedf(clampf(float(ra["o"]) + da, -MAX_OPINION, MAX_OPINION), 0.1)
	rb["o"] = snappedf(clampf(float(rb["o"]) + db, -MAX_OPINION, MAX_OPINION), 0.1)
	_remember(ra, [sim.tick_count, kind, da, true])
	_remember(rb, [sim.tick_count, kind, db, false])
	if THOUGHT_FOR.has(kind):
		var good: bool = THOUGHT_FOR[kind] in ["lo_consolaron", "buena_charla", "lo_curaron"]
		if (good and db > 0) or (not good and db < 0):
			sim.needs.add_memory(sim, b, THOUGHT_FOR[kind])
	if kind == "discusion":
		sim.needs.add_memory(sim, a, "discutio")
	a.dirty = true
	b.dirty = true
	var lines: Array = KINDS.get(kind, KINDS["charla"])["text"]
	var text := String(lines[rng.randi() % lines.size()]).format({"a": a.name, "b": b.name})
	interaction.emit(a, b, kind, da, db, text)


func _scaled(sim: Simulation, p: Pawn, delta: int, compat: float) -> int:
	if delta > 0:
		return maxi(1, roundi(delta * (1.0 + 0.4 * compat)))
	if delta < 0:
		var f := 1.0 - 0.4 * compat
		for t in p.bio.get("traits", []):
			if t == "rencoroso":
				f *= 1.4
			elif t == "optimista":
				f *= 0.8
			elif t == "pesimista":
				f *= 1.2
		return mini(-1, roundi(delta * f))
	return 0


static func _remember(rel: Dictionary, entry: Array) -> void:
	var h: Array = rel["h"]
	h.append(entry)
	while h.size() > HISTORY:
		h.pop_front()


## Con el tiempo las cosas se olvidan: la opinión vuelve despacio hacia lo que
## dicta la afinidad. El rencoroso tarda el doble en olvidar lo malo.
func _decay(sim: Simulation) -> void:
	for a: Pawn in sim.pawns.values():
		for bid in a.relations:
			if not sim.pawns.has(bid):
				continue
			var rel: Dictionary = a.relations[bid]
			var base := compatibility(a.bio, sim.pawns[bid].bio) * 15.0
			var o := float(rel["o"])
			var step := 1.0
			if o < base:
				for t in a.bio.get("traits", []):
					step *= float(sim.defs.get_def("traits", t).get("opinion_decay", 1.0))
			if absf(o - base) <= step:
				rel["o"] = snappedf(base, 0.1)
			else:
				rel["o"] = snappedf(o + signf(base - o) * step, 0.1)


# --- Acciones que pesan en la relación ---

func _on_job_done(sim: Simulation, p: Pawn, job: Dictionary) -> void:
	if job.get("type", "") == "tend" and sim.pawns.has(job.get("patient", -1)) and job["patient"] != p.id:
		apply_interaction(sim, p, sim.pawns[job["patient"]], "curacion", 2, 9)


## Los que pelearon contra el mismo bicho quedan unidos.
func fought_together(sim: Simulation, fighters: Array) -> void:
	for i in fighters.size():
		for j in range(i + 1, fighters.size()):
			apply_interaction(sim, fighters[i], fighters[j], "pelea_juntos", 4, 4)


func _on_death(sim: Simulation, dead: Pawn) -> void:
	for p: Pawn in sim.pawns.values():
		if p == dead or not HealthSystem.is_alive(p):
			continue
		var o := opinion(p, dead)
		if o >= 25:
			sim.needs.add_memory(sim, p, "murio_amigo")
		elif o <= -40:
			sim.needs.add_memory(sim, p, "murio_rival")


## Pensamientos que dan las relaciones mismas (los usa NeedsSystem al calcular el ánimo).
func standing_thoughts(sim: Simulation, p: Pawn) -> Array:
	var out := []
	var best := -1000.0
	var worst := 1000.0
	for bid in p.relations:
		if not sim.pawns.has(bid) or not HealthSystem.is_alive(sim.pawns[bid]):
			continue
		var o := float(p.relations[bid]["o"])
		best = maxf(best, o)
		worst = minf(worst, o)
	if best >= 60:
		out.append("gran_amigo")
	if worst <= -60:
		out.append("convive_enemigo")
	return out
