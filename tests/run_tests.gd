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
