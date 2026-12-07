class_name AnimalSystem
extends SimSystem
## Depredadores: aparecen en el borde, cazan al colono más cercano que esté en
## pie, muerden (cortes o contusiones) y huyen cuando están muy lastimados.
## Los colonos que pueden pelear se defienden cuerpo a cuerpo.

signal animal_event(text: String)
signal animal_killed(animal: Animal)

const REPATH_EVERY := 15
const PAWN_ATTACK_EVERY := 30
const FLEE_AT := 0.25

var animals: Dictionary = {}  # id -> Animal
var _next_id: int = 1


func _init() -> void:
	name = "animals"


func spawn(sim: Simulation, def_id: String, cell: Vector2i) -> Animal:
	var d: Dictionary = sim.defs.get_def("animals", def_id)
	var a := Animal.new()
	a.id = _next_id
	_next_id += 1
	a.def = def_id
	a.cell = cell
	a.max_hp = float(d.get("hp", 40))
	a.hp = a.max_hp
	animals[a.id] = a
	animal_event.emit("Apareció un %s hambriento en el borde del mapa" % String(d.get("name", def_id)).to_lower())
	return a


## Celda caminable en un borde del mapa, elegida al azar.
static func edge_cell(sim: Simulation) -> Vector2i:
	var rng := sim.rng("animal_spawn")
	for attempt in 200:
		var side := rng.randi_range(0, 3)
		var t := rng.randi_range(0, (sim.map.width if side < 2 else sim.map.height) - 1)
		var c: Vector2i
		match side:
			0: c = Vector2i(t, 0)
			1: c = Vector2i(t, sim.map.height - 1)
			2: c = Vector2i(0, t)
			_: c = Vector2i(sim.map.width - 1, t)
		if sim.pathfinder.is_walkable(c):
			return c
	return Vector2i(-1, -1)


func tick(sim: Simulation) -> void:
	for a: Animal in animals.values().duplicate():
		if a.hp <= 0.0:
			_kill(sim, a)
			continue
		var d: Dictionary = sim.defs.get_def("animals", a.def)
		if a.cooldown > 0:
			a.cooldown -= 1
		if a.state == "hunt" and a.hp / a.max_hp < FLEE_AT:
			a.state = "flee"
			a.path.clear()
			animal_event.emit("El %s huye malherido" % String(d.get("name", a.def)).to_lower())
		if a.state == "flee":
			_flee(sim, a, d)
		else:
			_hunt(sim, a, d)
		_move(sim, a, float(d.get("speed", 0.2)))
	_pawns_fight_back(sim)


func _hunt(sim: Simulation, a: Animal, d: Dictionary) -> void:
	var prey := _nearest_prey(sim, a)
	if prey == null:
		a.state = "flee"  # no queda nadie en pie: se va
		return
	a.target = prey.id
	var dist: Vector2i = (prey.cell - a.cell).abs()
	if maxi(dist.x, dist.y) <= 1 and a.progress == 0.0:
		a.path.clear()
		if a.cooldown == 0:
			_bite(sim, a, d, prey)
		return
	if a.path.is_empty() or (sim.tick_count + a.id) % REPATH_EVERY == 0:
		var best := []
		for n in JobSystem.NEIGHBORS:
			var c: Vector2i = prey.cell + n
			if not sim.pathfinder.is_walkable(c):
				continue
			var p := sim.pathfinder.find_path(a.next_cell(), c)
			if not p.is_empty() and (best.is_empty() or p.size() < best.size()):
				best = p
		if not best.is_empty():
			if a.progress > 0.0:
				a.path.assign(best)
			else:
				a.path.assign(best.slice(1))


func _nearest_prey(sim: Simulation, a: Animal) -> Pawn:
	var best: Pawn = null
	var best_d := INF
	for p: Pawn in sim.pawns.values():
		if not HealthSystem.can_act(p):
			continue
		var dd := Vector2(p.cell - a.cell).length_squared()
		if dd < best_d:
			best_d = dd
			best = p
	return best


func _bite(sim: Simulation, a: Animal, d: Dictionary, prey: Pawn) -> void:
	var rng := sim.rng("combat")
	a.cooldown = int(d.get("attack_every", 35))
	if rng.randf() > float(d.get("hit_chance", 0.6)):
		return
	var dmg: Array = d.get("damage", [5, 10])
	var sev := float(rng.randi_range(int(dmg[0]), int(dmg[1])))
	var type := "corte" if rng.randf() < 0.7 else "contusion"
	var part := HealthSystem.random_part(sim, rng)
	if type == "contusion" and sev >= 10 and rng.randf() < 0.35 and part != "torso" and part != "cabeza":
		type = "fractura"
	sim.health.add_wound(sim, prey, part, type, sev)


func _pawns_fight_back(sim: Simulation) -> void:
	if animals.is_empty():
		return
	var rng := sim.rng("combat")
	for p: Pawn in sim.pawns.values():
		if not HealthSystem.can_act(p) or p.sleeping or not JobSystem.can_fight(p):
			continue
		if p.attack_cd > 0:
			p.attack_cd -= 1
			continue
		for a: Animal in animals.values():
			var dist: Vector2i = (a.cell - p.cell).abs()
			if maxi(dist.x, dist.y) > 1 or a.hp <= 0.0:
				continue
			p.attack_cd = PAWN_ATTACK_EVERY
			var level := int(p.bio.get("skills", {}).get("combate", {}).get("level", 0))
			if rng.randf() < 0.45 + 0.03 * level:
				a.hp -= (rng.randi_range(5, 10) + level / 3.0) * p.health["work"]
			break


func _flee(sim: Simulation, a: Animal, _d: Dictionary) -> void:
	if a.cell.x == 0 or a.cell.y == 0 or a.cell.x == sim.map.width - 1 or a.cell.y == sim.map.height - 1:
		animals.erase(a.id)  # se fue del mapa
		return
	if a.path.is_empty():
		var exits := [Vector2i(0, a.cell.y), Vector2i(sim.map.width - 1, a.cell.y),
			Vector2i(a.cell.x, 0), Vector2i(a.cell.x, sim.map.height - 1)]
		exits.sort_custom(func(x, y): return Vector2(x - a.cell).length_squared() < Vector2(y - a.cell).length_squared())
		for e in exits:
			if not sim.pathfinder.is_walkable(e):
				continue
			var p := sim.pathfinder.find_path(a.next_cell(), e)
			if not p.is_empty():
				a.path.assign(p if a.progress > 0.0 else p.slice(1))
				return
		animals.erase(a.id)  # encerrado y sin salida: lo damos por ido


func _move(sim: Simulation, a: Animal, speed: float) -> void:
	if a.path.is_empty():
		a.progress = 0.0
		return
	var next := a.path[0]
	if not sim.pathfinder.is_walkable(next):
		a.path.clear()
		a.progress = 0.0
		return
	a.progress += speed * (0.4 + 0.6 * a.hp / a.max_hp)
	if a.progress >= 1.0:
		a.cell = a.path.pop_front()
		a.progress = a.progress - 1.0 if not a.path.is_empty() else 0.0


func _kill(sim: Simulation, a: Animal) -> void:
	var d: Dictionary = sim.defs.get_def("animals", a.def)
	animals.erase(a.id)
	JobSystem.place_item_near(sim, a.cell, "carne", int(d.get("meat", 10)))
	animal_killed.emit(a)
	animal_event.emit("Los colonos mataron al %s" % String(d.get("name", a.def)).to_lower())


func collect_sync() -> Array:
	var out := []
	for a: Animal in animals.values():
		out.append(a.to_sync())
	return out
