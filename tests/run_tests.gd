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
	sim.new_game()
	return sim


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
