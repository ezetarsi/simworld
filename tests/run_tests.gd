extends SceneTree
## Pruebas de la simulación, sin pantalla:
##   godot --headless --path . -s res://tests/run_tests.gd

const DefsDb := preload("res://src/data/defs_db.gd")

var _failures: int = 0
var _checks: int = 0


func _initialize() -> void:
	_test_defs()
	_test_rng_is_reproducible()
	_test_clock()
	_test_simulation_time()
	_test_parse_args()
	_test_worldgen()
	_test_pathfinding_and_movement()
	_test_commands()
	_test_snapshot_to_client()
	_test_colonists()
	_test_jobs()
	_test_jobs_replicate_and_determinism()
	_test_needs()
	_test_survive_five_days()
	_test_health()
	_test_predator()
	_test_defend_and_rescue()
	_test_possession()
	_test_research()
	_test_director()
	_test_save_load()
	_test_relations()
	_test_journal()
	_test_romance_and_fights()
	if _defs_cache:
		_defs_cache.free()
	print("Pruebas: %d chequeos, %d fallas" % [_checks, _failures])
	quit(1 if _failures > 0 else 0)


func check(cond: bool, what: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		printerr("FALLA: " + what)


func _test_defs() -> void:
	var db: Node = DefsDb.new()
	check(db.load_all(), "las definiciones cargan sin errores: %s" % ", ".join(db.errors))
	check(db.count("traits") >= 10, "hay al menos 10 rasgos")
	check(db.count("materials") >= 4, "hay al menos 4 materiales")
	for id in db.all("traits"):
		for ex in db.get_def("traits", id).get("excludes", []):
			check(db.all("traits").has(ex), "rasgo '%s' excluye '%s', que existe" % [id, ex])
			check(id in db.get_def("traits", ex).get("excludes", []), "exclusión simétrica %s/%s" % [id, ex])
	db.free()


func _test_rng_is_reproducible() -> void:
	var a := SimRng.derive(42, "colonos")
	var b := SimRng.derive(42, "colonos")
	var c := SimRng.derive(42, "clima")
	var same := true
	var differs := false
	for i in 50:
		var va := a.randi()
		same = same and va == b.randi()
		differs = differs or va != c.randi()
	check(same, "misma semilla y flujo dan la misma secuencia")
	check(differs, "flujos distintos dan secuencias distintas")


func _test_clock() -> void:
	var clock := SimClock.new()
	check(clock.advance(0.5) == 10, "0,5 s a x1 = 10 ticks")
	clock.speed = 2
	check(clock.advance(0.2) == 8, "0,2 s a x2 = 8 ticks")
	var total := 0
	clock.speed = 1
	for i in 60:
		total += clock.advance(1.0 / 60.0)
	check(total == SimClock.TICKS_PER_SECOND, "60 frames de 1/60 s a x1 = 20 ticks (dio %d)" % total)
	var capped := SimClock.new()
	capped.speed = 3
	check(capped.advance(10.0) == SimClock.MAX_TICKS_PER_FRAME, "un frame larguísimo queda topeado")
	clock.speed = 0
	check(clock.advance(5.0) == 0, "en pausa no avanza")


func _test_simulation_time() -> void:
	var sim := Simulation.new(7)
	for i in 60:
		sim.step()
	check(sim.tick_count == 60, "60 pasos = tick 60")
	check(TimeOfDaySystem.format_time(sim.state) == "Día 1, 07:00", "a los 60 ticks son las 7:00 (es %s)" % TimeOfDaySystem.format_time(sim.state))
	for i in 1440:
		sim.step()
	check(sim.state["day"] == 2, "después de 1500 ticks es el día 2")
	var snap := sim.snapshot()
	check(snap["seed"] == 7 and snap["tick"] == 1500, "la foto guarda semilla y tick")


func _test_parse_args() -> void:
	var MainScript := load("res://src/main.gd")
	var parsed: Dictionary = MainScript.parse_args(PackedStringArray(["--server", "--port=999", "suelto", "--name=Eze=1"]))
	check(parsed.get("server") == true, "flag sin valor queda en true")
	check(parsed.get("port") == "999", "flag con valor")
	check(parsed.get("name") == "Eze=1", "solo corta en el primer '='")
	check(not parsed.has("suelto"), "ignora argumentos sin --")


func _test_worldgen() -> void:
	var a := WorldGen.generate(123, 100, 100)
	var b := WorldGen.generate(123, 100, 100)
	var c := WorldGen.generate(124, 100, 100)
	check(a.terrain == b.terrain and a.features == b.features, "misma semilla, mismo mapa")
	check(a.terrain != c.terrain, "otra semilla, otro mapa")
	var counts := {}
	for f in a.features:
		counts[f] = counts.get(f, 0) + 1
	var walkable := 0
	for y in a.height:
		for x in a.width:
			if a.is_passable(Vector2i(x, y)):
				walkable += 1
	check(counts.get(WorldMap.Feature.TREE, 0) > 100, "hay árboles (%d)" % counts.get(WorldMap.Feature.TREE, 0))
	check(counts.get(WorldMap.Feature.BERRY_BUSH, 0) > 10, "hay arbustos de bayas")
	check(walkable > 5000, "más de la mitad del mapa es caminable (%d)" % walkable)
	var round_trip := WorldMap.deserialize(a.serialize())
	check(round_trip.terrain == a.terrain and round_trip.features == a.features, "el mapa se serializa y vuelve igual")


func _new_sim(seed_value: int = 99) -> Simulation:
	var sim := Simulation.new(seed_value)
	sim.new_game(_defs())
	sim.director.enabled = false  # cada prueba controla sus propios sucesos
	return sim


var _defs_cache: Node


func _defs() -> Node:
	if _defs_cache == null:
		_defs_cache = DefsDb.new()
		_defs_cache.load_all()
	return _defs_cache


func _test_pathfinding_and_movement() -> void:
	var sim := _new_sim()
	check(sim.pawns.size() == Simulation.STARTING_PAWNS, "arrancan %d colonos" % Simulation.STARTING_PAWNS)
	var cells := {}
	for p: Pawn in sim.pawns.values():
		check(sim.map.is_passable(p.cell), "%s aparece en una celda caminable" % p.name)
		cells[p.cell] = true
	check(cells.size() == sim.pawns.size(), "cada colono en una celda distinta")
	var pawn: Pawn = sim.pawns[1]
	var target := _far_walkable(sim, pawn.cell)
	check(target != Vector2i(-1, -1), "hay una celda alcanzable para probar")
	var reason := sim.queue_command(SimCommands.move_pawn(pawn.id, target), 1)
	check(reason == "", "la orden de mover se acepta (%s)" % reason)
	var arrived := []
	sim.movement.pawn_arrived.connect(func(p): arrived.append(p.id))
	for i in 2000:
		sim.step()
		if not arrived.is_empty():
			break
	check(pawn.cell == target, "el colono llegó al destino (%s, quería %s)" % [pawn.cell, target])
	check(arrived == [pawn.id], "se avisó que llegó")


func _far_walkable(sim: Simulation, from: Vector2i) -> Vector2i:
	for r in range(10, 40):
		for c in [from + Vector2i(r, 0), from + Vector2i(-r, 0), from + Vector2i(0, r), from + Vector2i(0, -r)]:
			if sim.pathfinder.find_path(from, c).size() > 1:
				return c
	return Vector2i(-1, -1)


func _test_commands() -> void:
	var sim := _new_sim()
	var water := Vector2i(-1, -1)
	for y in sim.map.height:
		for x in sim.map.width:
			if not sim.map.is_passable(Vector2i(x, y)):
				water = Vector2i(x, y)
				break
		if water != Vector2i(-1, -1):
			break
	check(sim.queue_command(SimCommands.move_pawn(1, water), 2) != "", "rechaza mover a una celda no caminable")
	check(sim.queue_command(SimCommands.move_pawn(999, Vector2i(1, 1)), 2) != "", "rechaza un colono que no existe")
	check(sim.queue_command({"type": "hackear"}, 2) != "", "rechaza órdenes desconocidas")
	check(sim.queue_command({"type": "move_pawn", "pawn": "1", "target": "x"}, 2) != "", "rechaza órdenes mal formadas")
	# Cambiar de destino a mitad de camino no deja al colono trabado.
	var pawn: Pawn = sim.pawns[1]
	var t1 := _far_walkable(sim, pawn.cell)
	sim.queue_command(SimCommands.move_pawn(1, t1), 2)
	for i in 7:
		sim.step()
	var t2 := _far_walkable(sim, pawn.next_cell())
	check(sim.queue_command(SimCommands.move_pawn(1, t2), 2) == "", "acepta un nuevo destino en movimiento")
	for i in 3000:
		sim.step()
		if not pawn.is_moving():
			break
	check(pawn.cell == t2, "llega al segundo destino (%s, quería %s)" % [pawn.cell, t2])


func _test_snapshot_to_client() -> void:
	var sim := _new_sim(5)
	for i in 10:
		sim.step()
	var client := ClientState.new()
	client.apply_snapshot(sim.snapshot())
	check(client.map != null and client.map.terrain == sim.map.terrain, "el cliente recibe el mapa igual")
	check(client.pawns.size() == sim.pawns.size(), "el cliente recibe todos los colonos")
	var pawn: Pawn = sim.pawns[2]
	sim.queue_command(SimCommands.move_pawn(2, _far_walkable(sim, pawn.cell)), 1)
	for i in 30:
		sim.step()
		client.apply_tick(sim.tick_count, sim.state, sim.collect_pawn_changes())
	check(client.pawns[2]["cell"] == pawn.cell and client.pawns[2]["next"] == pawn.next_cell(), "el cliente sigue la posición del colono")
	var full := sim.collect_pawn_changes(true)
	check(full.size() == sim.pawns.size(), "la sincronización completa incluye a todos")


func _test_colonists() -> void:
	var defs := _defs()
	check(defs.count("traits") >= 15, "hay al menos 15 rasgos")
	check(defs.count("skills") == 7, "hay 7 habilidades")
	for id in defs.all("backstories"):
		var b: Dictionary = defs.get_def("backstories", id)
		check(b.get("slot") in ["childhood", "adulthood"], "pasado '%s' tiene slot válido" % id)
		for sk in b.get("skills", {}):
			check(defs.all("skills").has(sk), "pasado '%s' usa habilidad existente '%s'" % [id, sk])
		for sk in b.get("disables", []):
			check(defs.all("skills").has(sk), "pasado '%s' bloquea habilidad existente '%s'" % [id, sk])

	var gen_a := ColonistGen.new(defs, SimRng.derive(1, "colonists"))
	var gen_b := ColonistGen.new(defs, SimRng.derive(1, "colonists"))
	var colonists: Array = []
	var same := true
	for i in 20:
		var a := gen_a.generate()
		same = same and a == gen_b.generate()
		colonists.append(a)
	check(same, "misma semilla genera los mismos 20 colonos")

	var names := {}
	var signatures := {}
	var trait_counts := {}
	var bad_traits := 0
	var bad_disabled := 0
	var no_passion := 0
	for c in colonists:
		names[c["first_name"]] = true
		signatures[str([c["childhood"], c["adulthood"], c["traits"]])] = true
		trait_counts[c["traits"].size()] = true
		check(c["age"] >= 18 and c["age"] <= 65, "edad razonable (%d)" % c["age"])
		for t in c["traits"]:
			for other in c["traits"]:
				if other in defs.get_def("traits", t).get("excludes", []):
					bad_traits += 1
		var passions := 0
		for sk in c["skills"]:
			var info: Dictionary = c["skills"][sk]
			check(info["level"] >= 0 and info["level"] <= ColonistGen.MAX_SKILL, "nivel de habilidad en rango")
			if sk in c["disabled"] and (info["level"] != 0 or info["passion"] != 0):
				bad_disabled += 1
			if info["passion"] > 0:
				passions += 1
		if passions == 0:
			no_passion += 1
		for axis in ColonistGen.PERSONALITY_AXES:
			check(absf(c["personality"][axis]) <= 1.0, "personalidad en rango")
	check(names.size() == 20, "20 colonos con 20 nombres distintos (%d)" % names.size())
	check(signatures.size() >= 18, "los colonos se leen distintos (%d combinaciones de 20)" % signatures.size())
	for i in 40:
		trait_counts[gen_a.generate()["traits"].size()] = true
	check(trait_counts.size() >= 3, "varía la cantidad de rasgos (%s)" % str(trait_counts.keys()))
	check(bad_traits == 0, "ningún colono tiene rasgos incompatibles")
	check(bad_disabled == 0, "los trabajos bloqueados quedan en 0 y sin pasión")
	check(no_passion == 0, "todos tienen al menos una pasión")

	var other := ColonistGen.new(defs, SimRng.derive(2, "colonists")).generate()
	check(other != colonists[0], "otra semilla, otro colono")
	check(ColonistGen.personality_label("sociable", 0.8) == "Muy sociable", "etiqueta de personalidad")
	check(ColonistGen.personality_label("paciente", -0.3) == "Algo impaciente", "etiqueta negativa")

	var sim := _new_sim(11)
	var p: Pawn = sim.pawns[1]
	check(p.bio.has("skills") and p.name == p.bio["first_name"], "los colonos de la partida tienen bio")
	var client := ClientState.new()
	client.apply_snapshot(sim.snapshot())
	check(client.pawns[1]["bio"] == p.bio, "el cliente recibe la bio completa")


func _cells_with_feature(sim: Simulation, f: int, near: Vector2i, n: int) -> Array:
	var out := []
	for r in range(1, 40):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var c := near + Vector2i(dx, dy)
				if sim.map.in_bounds(c) and sim.map.get_feature(c) == f and not sim.jobs._stand_next_to(sim, sim.pawns[1], c).is_empty():
					out.append(c)
					if out.size() >= n:
						return out
	return out


func _free_rect(sim: Simulation, near: Vector2i, size: Vector2i) -> Rect2i:
	for r in range(2, 30):
		for c in [near + Vector2i(r, 0), near + Vector2i(-r, 0), near + Vector2i(0, r), near + Vector2i(0, -r)]:
			var rect := Rect2i(c, size)
			var ok := true
			for y in range(rect.position.y, rect.end.y):
				for x in range(rect.position.x, rect.end.x):
					var cc := Vector2i(x, y)
					if not SimCommands.can_place_building(sim, cc) or sim.layers.items.has(cc):
						ok = false
			if ok and not sim.pathfinder.find_path(sim.pawns[1].cell, rect.position).is_empty():
				return rect
	return Rect2i()


func _run(sim: Simulation, ticks: int, until: Callable) -> int:
	for i in ticks:
		sim.step()
		if until.call():
			return i
	return -1


## Arma una colonia con órdenes de talar, recolectar, un almacén y una pared.
func _setup_work_scenario(sim: Simulation) -> Dictionary:
	var home: Vector2i = sim.pawns[1].cell
	var trees := _cells_with_feature(sim, WorldMap.Feature.TREE, home, 3)
	var bushes := _cells_with_feature(sim, WorldMap.Feature.BERRY_BUSH, home, 1)
	for t in trees:
		sim.queue_command(SimCommands.designate("cut", Rect2i(t, Vector2i.ONE)), 1)
	for b in bushes:
		sim.queue_command(SimCommands.designate("harvest", Rect2i(b, Vector2i.ONE)), 1)
	sim.step()
	var zone := _free_rect(sim, home, Vector2i(3, 3))
	sim.queue_command(SimCommands.stockpile(zone, true), 1)
	sim.step()
	var wall_rect := _free_rect(sim, home + Vector2i(0, 4), Vector2i(2, 1))
	var wall_cells := [wall_rect.position, wall_rect.position + Vector2i(1, 0)]
	sim.queue_command(SimCommands.place_building("pared", wall_cells), 1)
	return {"trees": trees, "bushes": bushes, "zone": zone, "walls": wall_cells}


func _test_jobs() -> void:
	var sim := _new_sim(77)
	sim.needs.enabled = false  # acá probamos solo el trabajo
	var defs := _defs()
	check(defs.count("work_types") == 8, "hay 8 tipos de trabajo")
	for p: Pawn in sim.pawns.values():
		for w in p.priorities:
			var skill: String = defs.get_def("work_types", w).get("skill", "")
			if skill in p.bio["disabled"]:
				check(p.priorities[w] == 0, "%s no hace %s porque su pasado lo bloquea" % [p.name, w])
	var sc := _setup_work_scenario(sim)
	check(sc["trees"].size() == 3, "hay 3 árboles para talar")
	check(sc["zone"].size != Vector2i.ZERO, "hay lugar para un almacén")
	sim.step()
	check(sim.layers.designations.size() == 4, "4 órdenes de trabajo marcadas (%d)" % sim.layers.designations.size())
	check(sim.layers.stockpile.size() == 9, "almacén de 3x3")
	check(sim.layers.buildings.size() == 2, "2 planos de pared")

	# A los pocos ticks, colonos distintos toman tareas distintas.
	_run(sim, 15, func(): return false)
	var targets := {}
	var busy := 0
	for p: Pawn in sim.pawns.values():
		if not p.job.is_empty():
			busy += 1
			var key = p.job.get("target", p.job.get("from"))
			check(not targets.has(key), "dos colonos no toman la misma tarea")
			targets[key] = true
	check(busy >= 2, "al menos 2 colonos trabajando (%d)" % busy)

	var walls: Array = sc["walls"]
	var done_at := _run(sim, 6000, func():
		return sim.layers.designations.is_empty() and walls.all(func(c): return sim.layers.buildings.has(c) and sim.layers.buildings[c]["built"]))
	check(done_at != -1, "se talan los árboles, se recolecta y se construyen las paredes (tick %d)" % sim.tick_count)
	for t in sc["trees"]:
		check(sim.map.get_feature(t) == WorldMap.Feature.NONE, "el árbol en %s ya no está" % t)
	for w in walls:
		check(not sim.pathfinder.is_walkable(w), "la pared en %s bloquea el paso" % w)
	var wood_total := sim.layers.count_items("madera") + _carried(sim, "madera")
	check(wood_total == 3 * 25 - 2 * 5, "la madera se conserva: 75 talada - 10 usada = %d" % wood_total)
	# Con tiempo, todo lo suelto termina en el almacén.
	_run(sim, 4000, func(): return sim.layers.count_items("madera", true) == wood_total and sim.layers.count_items("bayas", true) == 10)
	check(sim.layers.count_items("madera", true) == wood_total, "toda la madera llegó al almacén (%d de %d)" % [sim.layers.count_items("madera", true), wood_total])
	check(sim.layers.count_items("bayas", true) == 10, "las bayas llegaron al almacén")
	var idle := 0
	for p: Pawn in sim.pawns.values():
		idle += 1 if p.job.is_empty() and p.carry.is_empty() else 0
	check(idle == sim.pawns.size(), "sin tareas pendientes, todos quedan libres")
	check(sim.jobs.reserved_targets.is_empty() and sim.jobs.reserved_items.is_empty(), "no quedan reservas colgadas")

	# Prioridad 0: no lo hace. Orden directa: deja lo que estaba haciendo.
	var pawn: Pawn = sim.pawns[1]
	check(sim.queue_command(SimCommands.set_priority(1, "talar", 0), 1) == "", "se puede apagar un trabajo")
	sim.step()
	check(pawn.priorities["talar"] == 0, "prioridad aplicada")
	check(sim.queue_command(SimCommands.set_priority(1, "volar", 2), 1) != "", "rechaza trabajos desconocidos")

	# Cancelar un plano devuelve lo entregado.
	var bp_rect := _free_rect(sim, pawn.cell, Vector2i(1, 1))
	sim.queue_command(SimCommands.place_building("cama", [bp_rect.position]), 1)
	_run(sim, 1500, func(): return sim.layers.buildings.has(bp_rect.position) and sim.layers.buildings[bp_rect.position]["delivered"].get("madera", 0) > 0)
	var before := sim.layers.count_items("madera")
	var delivered: int = sim.layers.buildings[bp_rect.position]["delivered"].get("madera", 0)
	sim.queue_command(SimCommands.designate("cancel", bp_rect), 1)
	sim.step()
	check(not sim.layers.buildings.has(bp_rect.position), "el plano se cancela")
	check(sim.layers.count_items("madera") + _carried(sim, "madera") >= before + delivered, "cancelar devuelve la madera entregada")


func _carried(sim: Simulation, def_id: String) -> int:
	var n := 0
	for p: Pawn in sim.pawns.values():
		if p.carry.get("def", "") == def_id:
			n += int(p.carry["count"])
	return n


func _test_jobs_replicate_and_determinism() -> void:
	var a := _new_sim(31)
	var b := _new_sim(31)
	# Con necesidades activas: comer y dormir también tienen que ser deterministas.
	var client := ClientState.new()
	client.apply_snapshot(a.snapshot())
	a.collect_world_changes()
	_setup_work_scenario(a)
	_setup_work_scenario(b)
	for i in 1500:
		a.step()
		b.step()
		client.apply_world_changes(a.collect_world_changes())
		client.apply_tick(a.tick_count, a.state, a.collect_pawn_changes())
	check(a.layers.serialize() == b.layers.serialize(), "misma semilla y mismas órdenes: mismo mundo")
	var same_pawns := true
	for id in a.pawns:
		same_pawns = same_pawns and a.pawns[id].to_dict() == b.pawns[id].to_dict()
	check(same_pawns, "misma semilla y mismas órdenes: mismos colonos")
	check(client.layers.serialize() == a.layers.serialize(), "el cliente tiene el mismo mundo que el servidor")
	check(client.map.features == a.map.features and client.map.blocked == a.map.blocked, "el cliente ve los árboles talados y las paredes")
	client.apply_pawn_status(a.collect_pawn_status())
	check(client.pawns[1]["needs"]["food"] == snappedf(a.pawns[1].needs["food"], 0.01), "el cliente recibe las necesidades")
	var packet := var_to_bytes([a.tick_count, a.state, a.collect_pawn_changes(true)])
	check(packet.size() < 1200, "el paquete de cada tick entra en un MTU (%d bytes)" % packet.size())


func _test_needs() -> void:
	check(NeedsSystem.outdoor_temp(3 * 60) < NeedsSystem.outdoor_temp(15 * 60), "de noche hace más frío que de día")
	check(absf(NeedsSystem.outdoor_temp(15 * 60) - 22.0) < 0.01, "máxima de 22 °C a las 15:00")

	var sim := _new_sim(55)
	var pawn: Pawn = sim.pawns[1]
	var f0: float = pawn.needs["food"]
	var r0: float = pawn.needs["rest"]
	for i in 100:
		sim.step()
	check(pawn.needs["food"] < f0 and pawn.needs["rest"] < r0, "comida y descanso bajan con el tiempo")

	# Hambriento, con bayas a mano: va y come.
	JobSystem.place_item_near(sim, pawn.cell + Vector2i(2, 0), "bayas", 20)
	sim.collect_world_changes()
	pawn.needs["food"] = 0.2
	var ate := _run(sim, 300, func(): return pawn.needs["food"] > 0.8)
	check(ate != -1, "un colono con hambre come bayas (comida %.2f)" % pawn.needs["food"])
	check(pawn.memories.any(func(m): return m["id"] == "comio_crudo"), "recuerda que comió crudo")

	# Cansado y sin cama: duerme en el piso y se levanta descansado.
	for p: Pawn in sim.pawns.values():
		p.needs["food"] = 1.0
	pawn.needs["rest"] = 0.1
	var slept := _run(sim, 200, func(): return pawn.sleeping)
	check(slept != -1, "un colono cansado se duerme")
	var woke := _run(sim, 2000, func(): return not pawn.sleeping)
	check(woke != -1 and pawn.needs["rest"] > 0.85, "se despierta descansado (%.2f)" % pawn.needs["rest"])
	check(pawn.memories.any(func(m): return m["id"] == "durmio_en_piso"), "recuerda que durmió en el piso")

	# Con fogata y bayas: cocina comida; con cama: duerme en ella.
	var sim2 := _new_sim(56)
	var cook: Pawn = sim2.pawns[1]
	var spot := _free_rect(sim2, cook.cell, Vector2i(3, 1))
	sim2.layers.set_building(spot.position, {"def": "fogata", "built": true, "progress": 1.0, "delivered": {}})
	sim2.layers.set_building(spot.position + Vector2i(2, 0), {"def": "cama", "built": true, "progress": 1.0, "delivered": {}})
	JobSystem.place_item_near(sim2, cook.cell + Vector2i(0, 2), "bayas", 30)
	var meals := _run(sim2, 3000, func(): return sim2.jobs.count_meals(sim2) >= 3)
	check(meals != -1, "con 30 bayas y una fogata se cocinan 3 comidas (%d)" % sim2.jobs.count_meals(sim2))
	check(sim2.layers.count_items("bayas") + _carried(sim2, "bayas") == 0, "se usaron las bayas")
	for p: Pawn in sim2.pawns.values():
		p.needs["food"] = 0.25
	_run(sim2, 400, func(): return sim2.pawns.values().all(func(p): return p.needs["food"] > 0.5))
	var hot := 0
	for p: Pawn in sim2.pawns.values():
		if p.memories.any(func(m): return m["id"] == "comio_caliente"):
			hot += 1
	check(hot == 3, "los 3 comen comida caliente (%d)" % hot)
	var sleeper: Pawn = sim2.pawns[2]
	for p: Pawn in sim2.pawns.values():
		if p != sleeper:
			p.bed = Vector2i(-1, -1)  # que la cama quede libre para la prueba
			sim2.jobs.cancel(sim2, p)
			p.needs["rest"] = 1.0
	sleeper.needs["rest"] = 0.1
	_run(sim2, 400, func(): return sleeper.sleeping)
	check(sleeper.sleeping and sleeper.cell == spot.position + Vector2i(2, 0), "un colono cansado duerme en la cama libre")
	check(sleeper.bed == spot.position + Vector2i(2, 0), "la cama queda asignada")

	# Ánimo: el frío baja, el fuego ayuda, los rasgos pesan.
	var sim3 := _new_sim(57)
	var p3: Pawn = sim3.pawns[1]
	sim3.state["temp_outdoor"] = 2.0
	sim3.needs.update_mood(sim3, p3)
	var cold_mood := p3.mood
	var cold_thoughts := p3.thoughts.map(func(t): return t[0])
	check("frio" in cold_thoughts or "mucho_frio" in cold_thoughts or "curtido_al_frio" in p3.bio["traits"], "a 2 °C pasa frío")
	var fire_cell := _free_rect(sim3, p3.cell, Vector2i(1, 1)).position
	sim3.layers.set_building(fire_cell, {"def": "fogata", "built": true, "progress": 1.0, "delivered": {}})
	sim3.needs._fires = [fire_cell]
	p3.cell = fire_cell + Vector2i(1, 0)
	sim3.needs.update_mood(sim3, p3)
	check(p3.temp > 10.0, "al lado de la fogata hace más calor (%.1f °C)" % p3.temp)
	check(p3.mood > cold_mood, "junto al fuego está de mejor ánimo")
	p3.bio["traits"] = ["optimista"]
	sim3.needs.update_mood(sim3, p3)
	var m_opt := p3.mood
	p3.bio["traits"] = ["pesimista"]
	sim3.needs.update_mood(sim3, p3)
	check(m_opt - p3.mood > 0.09, "un optimista está de mejor ánimo que un pesimista")


## Criterio del hito 4: con comida a mano, la colonia sobrevive 5 días sola.
func _test_survive_five_days() -> void:
	var sim := _new_sim(42)
	var home: Vector2i = sim.pawns[1].cell
	for cmd in [SimCommands.designate("harvest", Rect2i(home - Vector2i(25, 25), Vector2i(50, 50))),
			SimCommands.stockpile(Rect2i(home + Vector2i(-6, 2), Vector2i(4, 4)), true),
			SimCommands.designate("cut", Rect2i(home - Vector2i(6, 6), Vector2i(12, 12))),
			SimCommands.place_building("fogata", [home + Vector2i(3, 3)]),
			SimCommands.place_building("cama", [home + Vector2i(5, 3), home + Vector2i(6, 3), home + Vector2i(7, 3)])]:
		sim.queue_command(cmd, 1)
	var starving_ticks := 0
	for i in 1440 * 5:
		sim.step()
		for p: Pawn in sim.pawns.values():
			if p.needs["food"] <= 0.0:
				starving_ticks += 1
	var fed := sim.pawns.values().all(func(p): return p.needs["food"] > 0.2)
	check(starving_ticks < 200, "casi nunca pasan hambre extrema en 5 días (%d ticks-colono)" % starving_ticks)
	check(fed, "a los 5 días todos están alimentados")
	check(sim.pawns.values().all(func(p): return p.mood > 0.3), "a los 5 días nadie está deprimido")
	check(sim.pawns.values().any(func(p): return p.bed != Vector2i(-1, -1)), "usan las camas")


func _no_doctors(sim: Simulation) -> void:
	for p: Pawn in sim.pawns.values():
		p.priorities["curar"] = 0
		if not "medicina" in p.bio["disabled"]:
			p.bio["disabled"].append("medicina")  # ni siquiera se curan solos


func _test_health() -> void:
	# Una herida grave sin tratar mata.
	var sim := _new_sim(61)
	_no_doctors(sim)
	var victim: Pawn = sim.pawns[1]
	sim.health.add_wound(sim, victim, "brazo_izq", "corte", 25.0)
	check(HealthSystem.is_bleeding(victim), "un corte sin tratar sangra")
	_run(sim, 2000, func(): return not HealthSystem.is_alive(victim))
	check(not HealthSystem.is_alive(victim), "una herida grave sin tratar mata (%s)" % victim.health["cause"])
	check(victim.health["cause"] == "se desangró", "murió desangrado")
	check(sim.pawns[2].memories.any(func(m): return m["id"] == "murio_companero"), "los demás lo lamentan")
	var before: Vector2i = victim.cell
	_run(sim, 50, func(): return false)
	check(victim.cell == before and victim.job.is_empty(), "un muerto no se mueve ni trabaja")

	# Un médico la atiende: deja de desangrarse y se cura.
	var sim2 := _new_sim(61)
	var patient: Pawn = sim2.pawns[1]
	sim2.health.add_wound(sim2, patient, "brazo_izq", "corte", 25.0)
	var tended_at := _run(sim2, 600, func(): return patient.health["wounds"].all(func(w): return w["tended"] >= 0.0))
	check(tended_at != -1, "un médico atiende la herida (tick %d)" % sim2.tick_count)
	var healed_at := _run(sim2, 8000, func(): return patient.health["wounds"].is_empty() or not HealthSystem.is_alive(patient))
	check(HealthSystem.is_alive(patient) and healed_at != -1, "con tratamiento sobrevive y la herida cierra")

	# La calidad del tratamiento decide la secuela.
	var sim3 := _new_sim(62)
	var hs := sim3.health
	var good := {"part": "pierna_der", "type": "fractura", "sev": 0.0, "max_sev": 12.0, "tended": 0.8}
	var bad := {"part": "pierna_der", "type": "fractura", "sev": 0.0, "max_sev": 12.0, "tended": 0.2}
	var untended_cut := {"part": "torso", "type": "corte", "sev": 0.0, "max_sev": 10.0, "tended": -1.0}
	check(hs._scar_for(sim3, good).is_empty(), "una fractura bien tratada no deja secuela")
	check(hs._scar_for(sim3, bad)["kind"] == "Hueso mal soldado", "una fractura mal tratada queda mal soldada")
	check(hs._scar_for(sim3, untended_cut)["kind"] == "Cicatriz", "un corte sin tratar deja cicatriz")
	var lame: Pawn = sim3.pawns[2]
	lame.health["scars"].append(hs._scar_for(sim3, bad))
	hs._update_capacities(sim3, lame)
	check(lame.health["move"] < 0.85, "con la pierna mal soldada camina más lento (%.2f)" % lame.health["move"])
	var doc: Pawn = sim3.pawns[1]
	doc.bio["skills"]["medicina"]["level"] = 18
	var q_good := HealthSystem.tend_quality(sim3, doc, lame)
	doc.bio["skills"]["medicina"]["level"] = 0
	var q_bad := HealthSystem.tend_quality(sim3, doc, lame)
	check(q_good > q_bad + 0.3, "un buen médico trata mejor (%.2f contra %.2f)" % [q_good, q_bad])

	# Dolor fuerte: queda caído y no puede moverse.
	var sim4 := _new_sim(63)
	_no_doctors(sim4)
	var hurt: Pawn = sim4.pawns[1]
	sim4.health.add_wound(sim4, hurt, "pierna_izq", "fractura", 22.0)
	sim4.health.add_wound(sim4, hurt, "brazo_der", "fractura", 20.0)
	check(hurt.health["downed"], "con dos fracturas graves queda caído (dolor %.2f)" % hurt.health["pain"])
	check(sim4.queue_command(SimCommands.move_pawn(1, hurt.cell + Vector2i(1, 0)), 1) != "", "a un caído no se lo puede mandar a caminar")
	sim4.health.add_wound(sim4, hurt, "cabeza", "contusion", 26.0)
	check(not HealthSystem.is_alive(hurt), "un golpe en la cabeza que supera su resistencia mata")

	# Infección: sin tratar mata; tratada todos los días se vence.
	var sim5 := _new_sim(64)
	_no_doctors(sim5)
	var inf: Pawn = sim5.pawns[1]
	var w := sim5.health.add_wound(sim5, inf, "pierna_izq", "corte", 3.0)
	w["infection"] = 0.0
	_run(sim5, 3000, func(): return not HealthSystem.is_alive(inf))
	check(not HealthSystem.is_alive(inf) and inf.health["cause"].begins_with("infección"), "una infección sin tratar mata")
	var sim6 := _new_sim(64)
	var inf2: Pawn = sim6.pawns[1]
	var w2 := sim6.health.add_wound(sim6, inf2, "pierna_izq", "corte", 3.0)
	w2["infection"] = 0.0
	_run(sim6, 3000, func(): return w2["infection"] < 0.0 or not HealthSystem.is_alive(inf2))
	check(HealthSystem.is_alive(inf2) and w2["infection"] < 0.0, "con tratamiento diario la infección se vence")


func _test_predator() -> void:
	var sim := _new_sim(71)
	check(sim.queue_command(SimCommands.spawn_animal("rastrero"), 1) == "", "se puede soltar un rastrero")
	check(sim.queue_command(SimCommands.spawn_animal("dragon"), 1) != "", "rechaza animales desconocidos")
	sim.step()
	check(sim.animals.animals.size() == 1, "aparece un rastrero")
	var a: Animal = sim.animals.animals.values()[0]
	var c := a.cell
	check(c.x == 0 or c.y == 0 or c.x == sim.map.width - 1 or c.y == sim.map.height - 1, "aparece en el borde (%s)" % c)
	var wounded := func(): return sim.pawns.values().any(func(p): return not p.health["wounds"].is_empty())
	var hit_at := _run(sim, 3000, wounded)
	check(hit_at != -1, "el rastrero llega y muerde a alguien (tick %d)" % sim.tick_count)
	var gone := _run(sim, 4000, func(): return sim.animals.animals.is_empty())
	check(gone != -1, "el rastrero termina muerto o huyendo")
	check(sim.layers.count_items("carne") > 0 or a.hp > 0, "si lo mataron deja carne")
	# Mismo resultado con la misma semilla (combate determinista).
	var b := _new_sim(71)
	b.queue_command(SimCommands.spawn_animal("rastrero"), 1)
	for i in sim.tick_count:
		b.step()
	var same := true
	for id in sim.pawns:
		same = same and sim.pawns[id].health == b.pawns[id].health
	check(same, "el combate da lo mismo con la misma semilla")


func _test_defend_and_rescue() -> void:
	# Los que pueden pelear salen a defender cuando un depredador caza cerca.
	var sim := _new_sim(71)
	sim.queue_command(SimCommands.spawn_animal("rastrero"), 1)
	var defending := func(): return sim.pawns.values().any(func(p): return p.job.get("type", "") == "defend")
	check(_run(sim, 3000, defending) != -1, "un colono sale a defender del rastrero")
	_run(sim, 4000, func(): return sim.animals.animals.is_empty())
	_run(sim, 30, func(): return false)
	check(not defending.call(), "al irse el rastrero dejan de defender")
	# Un compañero caído y desangrándose es urgente: alguien deja lo que hace para curarlo.
	var b := _new_sim(5)
	_setup_work_scenario(b)
	_run(b, 200, func(): return false)
	var victim: Pawn = b.pawns.values()[0]
	for part in ["brazo_izq", "pierna_der", "brazo_der"]:
		b.health.add_wound(b, victim, part, "corte", 12.0)
	victim.health["blood"] = 0.5
	var rescued := func(): return b.jobs.reserved_patients.has(victim.id)
	check(_run(b, 60, rescued) != -1, "alguien sale a atender a %s enseguida" % victim.name)
	_run(b, 600, func(): return not HealthSystem.is_bleeding(victim))
	check(HealthSystem.is_alive(victim), "%s sobrevive gracias a la atención" % victim.name)



func _test_possession() -> void:
	var sim := _new_sim(11)
	sim.add_player(1, "Eze")
	sim.add_player(7, "Juan")
	var a: Pawn = sim.pawns.values()[0]
	var b: Pawn = sim.pawns.values()[1]
	check(sim.queue_command(SimCommands.possess(a.id), 1) == "", "Eze puede encarnar a %s" % a.name)
	sim.step()
	check(a.controller == 1 and sim.pawn_of(1) == a, "%s queda encarnado por Eze" % a.name)
	check(sim.queue_command(SimCommands.possess(a.id), 7) != "", "Juan no puede encarnar a un colono tomado")
	check(sim.queue_command(SimCommands.move_pawn(a.id, a.cell + Vector2i(1, 0)), 7) != "", "Juan no puede mover al colono de Eze")
	check(sim.queue_command(SimCommands.pawn_act(a.id, a.cell), 7) != "", "Juan no puede darle órdenes directas")
	check(sim.queue_command(SimCommands.pawn_act(b.id, b.cell), 1) != "", "órdenes directas sólo al propio")
	# El encarnado no toma trabajo solo aunque haya órdenes.
	var home := a.cell
	sim.queue_command(SimCommands.designate("harvest", Rect2i(home - Vector2i(15, 15), Vector2i(30, 30))), 1)
	_run(sim, 200, func(): return false)
	check(a.job.is_empty() or a.job.get("type", "") in ["eat", "sleep"], "el encarnado no se pone a trabajar solo")
	# Orden directa sobre un árbol: lo tala.
	var tree := Vector2i(-1, -1)
	for r in range(1, 40):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := a.cell + Vector2i(dx, dy)
				if tree == Vector2i(-1, -1) and sim.map.in_bounds(c) and sim.map.get_feature(c) == WorldMap.Feature.TREE:
					tree = c
	check(sim.queue_command(SimCommands.pawn_act(a.id, tree), 1) == "", "se acepta talar %s" % tree)
	var cut := _run(sim, 1500, func(): return sim.map.get_feature(tree) == WorldMap.Feature.NONE)
	check(cut != -1, "el encarnado tala el árbol que le marcaron")
	# Juan encarna a otro; Eze cambia de colono y suelta el anterior.
	sim.queue_command(SimCommands.possess(b.id), 7)
	sim.step()
	check(b.controller == 7, "Juan encarna a %s" % b.name)
	var c3: Pawn = sim.pawns.values()[2]
	sim.queue_command(SimCommands.possess(c3.id), 1)
	sim.step()
	check(c3.controller == 1 and a.controller == 0, "al encarnar a otro se suelta el anterior")
	# Velocidad compartida y salida de un jugador.
	check(sim.queue_command(SimCommands.set_speed(5), 7) != "", "velocidad fuera de rango rechazada")
	sim.queue_command(SimCommands.set_speed(0), 7)
	sim.apply_pending()
	check(sim.speed == 0 and sim.state["speed"] == 0, "Juan pausa para todos")
	sim.queue_command(SimCommands.set_speed(2), 1)
	sim.apply_pending()
	check(sim.speed == 2, "Eze pone x2 aunque esté en pausa")
	sim.remove_player(7)
	check(b.controller == 0 and not sim.players.has(7), "si Juan se va, %s vuelve a manejarse solo" % b.name)


func _test_research() -> void:
	var sim := _new_sim(21)
	var home: Vector2i = sim.pawns[1].cell
	check(sim.queue_command(SimCommands.place_building("pared_piedra", [home + Vector2i(3, 0)]), 1) != "",
		"la pared de piedra necesita Albañilería")
	check(sim.queue_command(SimCommands.set_research("magia"), 1) != "", "rechaza proyectos desconocidos")
	var spot := _free_rect(sim, home, Vector2i(1, 1))
	sim.layers.set_building(spot.position, {"def": "mesa_investigacion", "built": true, "progress": 1.0, "delivered": {}})
	for p: Pawn in sim.pawns.values():
		for w in p.priorities:
			p.priorities[w] = 0
		if not "intelecto" in p.bio.get("disabled", []):
			p.priorities["investigar"] = 1
	sim.queue_command(SimCommands.set_research("herramientas_piedra"), 1)
	var researching := func(): return sim.pawns.values().any(func(p): return p.job.get("kind", "") == "research")
	check(_run(sim, 300, researching) != -1, "alguien se sienta a investigar")
	var done := _run(sim, 8000, func(): return Research.is_done(sim, "herramientas_piedra"))
	check(done != -1, "se termina de investigar Herramientas de piedra (tick %d)" % sim.tick_count)
	check(sim.layers.events.any(func(e): return e.begins_with("Investigación terminada")), "se avisa que terminó")
	check(Research.work_bonus(sim, "cut") > 1.0, "talar es más rápido con herramientas de piedra")
	check(not researching.call() or Research.can_research(sim), "sin proyecto no se investiga")
	check(sim.queue_command(SimCommands.set_research("herramientas_piedra"), 1) != "", "no se repite lo investigado")
	sim.state["research"]["done"].append("albanileria")
	check(sim.queue_command(SimCommands.place_building("pared_piedra", [home + Vector2i(3, 0)]), 1) == "",
		"con Albañilería se puede planear una pared de piedra")


func _test_director() -> void:
	var sim := _new_sim(31)
	var before := sim.pawns.size()
	check(sim.director.fire(sim, "errante"), "llega un errante")
	check(sim.pawns.size() == before + 1, "hay un colono más")
	var ch := sim.collect_world_changes()
	check(ch.any(func(c): return c[0] == "pawn"), "el colono nuevo viaja a los clientes")
	var client := ClientState.new()
	client.apply_snapshot(sim.snapshot())
	check(client.pawns.size() == before + 1, "un cliente que entra después lo ve")
	check(sim.director.fire(sim, "capsula"), "cae una cápsula")
	check(sim.director.fire(sim, "ola_frio"), "empieza una ola de frío")
	var cold: float = sim.state["temp_offset"]
	check(cold < 0, "baja la temperatura")
	_run(sim, DirectorSystem.DAY * 2 + 10, func(): return false)
	check(float(sim.state.get("temp_offset", 0.0)) == 0.0, "la ola de frío termina")
	check(sim.director.fire(sim, "rastrero"), "aparece un rastrero")
	check(sim.director.fire(sim, "plaga"), "plaga de hongos")
	# Después de dos amenazas seguidas viene algo bueno.
	var rng := SimRng.derive(5, "x")
	var all_good := true
	for i in 50:
		all_good = all_good and not DirectorSystem.EVENTS[sim.director.pick(sim, rng)]["threat"]
	check(all_good, "tras dos amenazas el narrador da un respiro")
	# Con el narrador prendido, en 6 días pasan cosas y la misma semilla da la misma historia.
	var a := _new_sim(41)
	var b := _new_sim(41)
	a.director.enabled = true
	b.director.enabled = true
	for i in DirectorSystem.DAY * 6:
		a.step()
		b.step()
	check(a.director.history.size() >= 3, "en 6 días hubo %d sucesos" % a.director.history.size())
	check(a.director.history == b.director.history, "misma semilla, misma historia")


func _test_save_load() -> void:
	var sim := _new_sim(61)
	_setup_work_scenario(sim)
	sim.director.enabled = true
	sim.state["research"] = {"current": "medicina_herbal", "progress": {"medicina_herbal": 120.0}, "done": []}
	_run(sim, 900, func(): return false)
	sim.health.add_wound(sim, sim.pawns[1], "brazo_izq", "corte", 6.0)
	var path := "user://test_saves/prueba.sav"
	check(sim.save_to_file(path) == OK, "se guarda la partida")
	var loaded := Simulation.load_from_file(path, _defs())
	check(loaded != null, "se carga la partida")
	if loaded == null:
		return
	check(loaded.tick_count == sim.tick_count, "mismo tick")
	check(loaded.pawns.size() == sim.pawns.size(), "mismos colonos")
	check(loaded.pawns[1].health["wounds"].size() == sim.pawns[1].health["wounds"].size(), "las heridas se guardan")
	check(loaded.layers.buildings.size() == sim.layers.buildings.size(), "mismas construcciones")
	check(loaded.state["research"]["progress"]["medicina_herbal"] == 120.0, "el progreso de investigación se guarda")
	check(loaded.director.next_tick == sim.director.next_tick, "el narrador sigue donde estaba")
	var wood_before := sim.layers.count_items("madera") + _carried(sim, "madera")
	check(loaded.layers.count_items("madera") == wood_before, "la madera que se llevaba queda en el piso al cargar")
	var busy := false
	for i in 600:
		loaded.step()
		busy = busy or loaded.pawns.values().any(func(p): return not p.job.is_empty())
	check(busy, "después de cargar siguen con su vida")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _test_relations() -> void:
	var sim := _new_sim(81)
	sim.step()
	var a: Pawn = sim.pawns[1]
	var b: Pawn = sim.pawns[2]
	check(a.relations.has(b.id) and b.relations.has(a.id), "todos se conocen desde el arranque")
	var calm := {"personality": {"sociable": 0.6, "paciente": 0.6, "disciplinado": 0.2, "curioso": 0.5, "empatico": 0.7}}
	var hot := {"personality": {"sociable": -0.8, "paciente": -0.9, "disciplinado": -0.6, "curioso": -0.7, "empatico": -0.8}}
	check(SocialSystem.compatibility(calm, calm) > 0.4, "personalidades parecidas congenian")
	check(SocialSystem.compatibility(calm, hot) < -0.3, "personalidades opuestas chocan")
	check(SocialSystem.symbol(8) == "++" and SocialSystem.symbol(2) == "+" and SocialSystem.symbol(-2) == "-" 		and SocialSystem.symbol(-9) == "--", "símbolos ++ + - --")
	var before := sim.social.opinion(b, a)
	sim.social.apply_interaction(sim, a, b, "insulto", -1, -10)
	check(sim.social.opinion(b, a) < before - 5, "un insulto baja mucho la opinión de quien lo recibe")
	check(b.memories.any(func(m): return m["id"] == "lo_insultaron"), "el insulto le pesa en el ánimo")
	var h: Array = b.relations[a.id]["h"]
	check(not h.is_empty() and h[-1][1] == "insulto" and h[-1][2] < 0, "la interacción queda en el historial")
	var mid := sim.social.opinion(b, a)
	sim.social.apply_interaction(sim, a, b, "consuelo", 3, 8)
	check(sim.social.opinion(b, a) > mid, "un consuelo la sube")
	# Con el tiempo, charlan solos.
	var talks := [0]
	sim.social.interaction.connect(func(_a, _b, _k, _da, _db, _t): talks[0] += 1)
	for p: Pawn in sim.pawns.values():
		p.cell = sim.pawns[1].cell
	for i in 600:
		sim.step()
	check(talks[0] > 0, "los colonos charlan entre ellos (%d interacciones)" % talks[0])
	# Mismo mundo, mismas charlas.
	var x := _new_sim(82)
	var y := _new_sim(82)
	for i in 1500:
		x.step()
		y.step()
	check(x.pawns[1].relations == y.pawns[1].relations, "las relaciones son deterministas")
	# Se guardan y llegan al cliente.
	var loaded := Simulation.from_save(x.save_data(), _defs())
	check(loaded.pawns[2].relations == x.pawns[2].relations, "las relaciones se guardan")
	var client := ClientState.new()
	client.apply_snapshot(x.snapshot())
	client.apply_pawn_status(x.collect_pawn_status())
	check(client.pawns[1]["rel"].size() == x.pawns.size() - 1, "el cliente recibe las relaciones")


func _test_journal() -> void:
	var sim := _new_sim(83)
	_setup_work_scenario(sim)
	sim.layers.take_changes()
	var client := ClientState.new()
	client.apply_snapshot(sim.snapshot())
	for i in 400:
		sim.step()
		client.apply_world_changes(sim.collect_world_changes())
	var j: Array = sim.layers.journal
	check(j.size() > 10, "el registro anota lo que pasa (%d entradas)" % j.size())
	check(j.any(func(e): return e["k"] == "work" or e["k"] == "need"), "anota trabajos y necesidades")
	check(client.layers.journal.size() == j.size(), "el registro llega al cliente")
	var pawn_ids := sim.pawns.keys()
	check(j.all(func(e): return e["who"].all(func(id): return id in pawn_ids)), "cada entrada nombra colonos que existen")
	sim.health.add_wound(sim, sim.pawns[1], "brazo_izq", "corte", 5.0)
	sim.step()
	check(String(j[-1]["txt"]).contains(sim.pawns[1].name) or j.any(func(e): return e["k"] == "health"), "las heridas quedan anotadas")
	var loaded := Simulation.from_save(sim.save_data(), _defs())
	check(loaded.layers.journal.size() == mini(j.size(), WorldLayers.JOURNAL_SAVED), "el registro se guarda")


func _test_romance_and_fights() -> void:
	var sim := _new_sim(84)
	sim.step()
	var a: Pawn = sim.pawns[1]
	var b: Pawn = sim.pawns[2]
	a.bio["age"] = 30
	b.bio["age"] = 32
	a.relations[b.id]["o"] = 80.0
	b.relations[a.id]["o"] = 80.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in 30:
		if SocialSystem.partner_of(a) != -1:
			break
		sim.social._flirt(sim, a, b, 80.0, rng)
	check(SocialSystem.partner_of(a) == b.id and SocialSystem.partner_of(b) == a.id, "dos que se quieren terminan de novios")
	check(a.memories.any(func(m): return m["id"] == "de_novios"), "ponerse de novios alegra")
	sim.needs.update_mood(sim, a)
	check(a.thoughts.any(func(t): return t[0] == "en_pareja"), "estar en pareja suma al ánimo")
	check(SocialSystem.relation_label(a.relations[b.id]) == "En pareja", "la relación dice En pareja")
	# Si se empiezan a llevar mal, cortan.
	a.relations[b.id]["o"] = -20.0
	sim.social._decay(sim)
	check(SocialSystem.partner_of(a) == -1 and SocialSystem.status(a.relations[b.id]) == "ex", "una pareja que se lleva mal corta")
	# Rechazo: a quien no le cae bien, le dice que no.
	var c: Pawn = sim.pawns[3]
	c.relations[a.id]["o"] = -10.0
	sim.social._flirt(sim, a, c, -10.0, rng)
	check(a.relations[c.id]["h"][-1][1] == "coqueteo_rechazado", "un coqueteo puede salir mal")
	# Pelea: los que se odian se van a las manos.
	var wounds_before: int = b.health["wounds"].size() + c.health["wounds"].size()
	sim.social.fight(sim, b, c)
	check(b.health["wounds"].size() + c.health["wounds"].size() > wounds_before, "una pelea deja golpes")
	check(HealthSystem.is_alive(b) and HealthSystem.is_alive(c), "una pelea no mata a nadie")
	check(c.memories.any(func(m): return m["id"] == "se_pelearon"), "pelearse amarga")
	check(b.relations[c.id]["h"][-1][1] == "pelea", "la pelea queda en el historial")
	# Con dos que se odian cerca, tarde o temprano pasa solo.
	var x := _new_sim(85)
	x.step()
	var p1: Pawn = x.pawns[1]
	var p2: Pawn = x.pawns[2]
	var fights := [0]
	x.social.interaction.connect(func(_a, _b, k, _da, _db, _t):
		if k == "pelea":
			fights[0] += 1)
	for i in 2000:
		p1.relations[p2.id]["o"] = -90.0
		p2.relations[p1.id]["o"] = -90.0
		p2.cell = p1.cell
		x.step()
	check(fights[0] > 0, "dos que se odian terminan peleándose solos (%d peleas)" % fights[0])
