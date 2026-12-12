extends Node
## Punto de entrada. Según los argumentos arranca como:
##   servidor dedicado:  godot --headless -- --server [--port=24680] [--seed=123] [--quit-after-ticks=N]
##   anfitrión:          godot -- --host [--seed=123]
##   cliente:            godot -- --connect=127.0.0.1 [--name=Eze]
## Sin argumentos y con pantalla, muestra un menú mínimo.
## Para pruebas automáticas:
##   --quit-after-seconds=N  cierra solo (con error si había una prueba pendiente)
##   --test-move             el cliente manda a un colono a una celda y verifica que llegue
##   --screenshot=ruta.png   guarda una captura (a los 3 s, o --screenshot-after=N)
##   --show-work             abre la grilla de prioridades al arrancar
##   --test-work             el cliente arma órdenes de talar, un almacén y una pared, y espera que se construya
##   --speed=1..3            velocidad inicial del servidor
##   --start-hour=H          hora del día al empezar (por defecto 6)
##   --demo                  (anfitrión o servidor) arma una colonia de ejemplo: recolectar, talar, almacén, fogata y camas
##   --test-predator         el cliente suelta un rastrero y espera a que muera o huya (informa heridas)
##   --test-possess          el cliente encarna a un colono, lo hace talar un árbol y lo suelta
##   --load=ruta.sav         (servidor o anfitrión) carga una partida guardada
##   --kit                   (servidor o anfitrión) arranca con comida y madera, como desde el menú
##   --no-events             apaga el narrador (sin sucesos al azar)
##   --possess-first         (anfitrión) arranca encarnando al primer colono
##   --select-wounded        antes de la captura elige al colono más herido y centra la cámara
##   --predator-at=N         (anfitrión o servidor) suelta un rastrero en el tick N
##   --zoom=N                zoom inicial de la cámara (0 = 0,5x ... 4 = 2x ... 6 = 4x)
##   --open-category=Nombre  abre una categoría de la barra de abajo (Órdenes, Zonas, Construir)
##   --test-ui               aprieta los botones de abajo una y otra vez y verifica que ningún panel se salga de la pantalla
##   --showcase              (anfitrión o servidor) arma al toque una base de muestra para capturas:
##                           cuarto de madera con puerta y camas, pared de piedra, fogata, mesa,
##                           almacén con objetos, órdenes y un plano a medio hacer

const LOG_EVERY_TICKS := 100  # 5 segundos a x1
const SYNC_EVERY_TICKS := 2   # 10 veces por segundo a x1
const FULL_SYNC_EVERY_TICKS := 20
const AUTOSAVE_EVERY := 1440  # una vez por día de juego
const SAVE_DIR := "user://saves"
const AUTOSAVE_PATH := "user://saves/autoguardado.sav"

var args: Dictionary = {}
var sim: Simulation
var clock := SimClock.new()
var client := ClientState.new()
var view: WorldView
var quit_after_ticks: int = -1

var _menu: VBoxContainer
var _status_label: Label
var _time_label: Label
var _hover_label: Label
var _sheet: ColonistSheet
var _work_panel: WorkPanel
var _tool_buttons: Dictionary = {}
var _test_target := Vector2i(-1, -1)
var _test_pawn: int = -1
var _test_predator_state := ""  # "" sin prueba, "esperando", "visto"
var _alerts_label: RichTextLabel
var _events_label: Label
var _mode_label: Label
var _possess_btn: Button
var _speed_buttons: Array = []
var _players_label: RichTextLabel
var _toast: Label
var _last_speed := 1
var _pause_accum := 0.0
var _test_possess_state := ""
var _test_tree := Vector2i(-1, -1)
var _research_panel: PanelContainer
var _research_box: VBoxContainer
var _pause_label: Label
var _goals_label: RichTextLabel
var _showcase_center := Vector2i(-1, -1)


func _ready() -> void:
	args = parse_args(OS.get_cmdline_user_args())
	Log.info("main", "Simworld arrancando. Godot %s, pantalla: %s" % [
		Engine.get_version_info().string, DisplayServer.get_name()])
	Log.info("main", "Definiciones cargadas: %s" % _defs_summary())
	if not Defs.errors.is_empty():
		Log.error("main", "Hay %d errores en las definiciones" % Defs.errors.size())

	Net.local_name = String(args.get("name", "Jugador"))
	Net.player_joined.connect(_on_player_joined)
	Net.status_changed.connect(_on_status_changed)
	Net.snapshot_received.connect(_on_snapshot_received)
	Net.tick_received.connect(_on_tick_received)
	Net.pawn_status_received.connect(client.apply_pawn_status)
	Net.world_changes_received.connect(func(ch: Array):
		client.apply_world_changes(ch)
		_check_test_work())
	Net.command_received.connect(_on_command_received)
	Net.player_left.connect(func(peer_id: int):
		if sim != null:
			sim.remove_player(peer_id))
	Net.command_rejected.connect(_show_toast)
	client.pawns_changed.connect(_check_test_move)

	if args.has("quit-after-seconds"):
		get_tree().create_timer(float(args["quit-after-seconds"])).timeout.connect(_on_quit_timer)

	if args.has("screenshot") and args.has("select-wounded"):
		get_tree().create_timer(maxf(0.1, float(args.get("screenshot-after", 3.0)) - 1.0)).timeout.connect(_select_most_wounded)
	if args.has("screenshot"):
		get_tree().create_timer(float(args.get("screenshot-after", 3.0))).timeout.connect(func():
			var path := String(args["screenshot"])
			var err := get_viewport().get_texture().get_image().save_png(path)
			Log.info("main", "Captura guardada en %s (código %d)" % [path, err]))

	var headless := DisplayServer.get_name() == "headless"
	if args.has("zoom") and not headless:
		client.map_loaded.connect(func(): view.camera.set_zoom_index(int(args["zoom"])))
	if args.has("host"):
		_build_ui()
		_start_server()
	elif args.has("server") or (headless and not args.has("connect")):
		_start_server()
	elif args.has("connect"):
		_build_ui()
		Net.join(String(args["connect"]), int(args.get("port", Net.DEFAULT_PORT)))
	else:
		_build_ui()
		_build_menu()


static func parse_args(raw: PackedStringArray) -> Dictionary:
	var out := {}
	for a in raw:
		if not a.begins_with("--"):
			continue
		var kv := a.substr(2).split("=", true, 1)
		out[kv[0]] = kv[1] if kv.size() > 1 else true
	return out


func _defs_summary() -> String:
	var parts: PackedStringArray = []
	for c in Defs.categories():
		parts.append("%s=%d" % [c, Defs.count(c)])
	return ", ".join(parts)


# --- Servidor ---

func _start_server() -> void:
	var seed_value := int(args.get("seed", Time.get_unix_time_from_system()))
	quit_after_ticks = int(args.get("quit-after-ticks", -1))
	var t0 := Time.get_ticks_msec()
	if args.has("load"):
		sim = Simulation.load_from_file(String(args["load"]), Defs)
		if sim == null:
			Log.error("main", "No se pudo cargar %s" % args["load"])
			_show_toast("No se pudo cargar la partida")
			if DisplayServer.get_name() == "headless":
				get_tree().quit(1)
			return
		Log.info("sim", "Partida cargada de %s: día %d, %d colonos, en %d ms" % [
			args["load"], sim.tick_count / 1440 + 1, sim.pawns.size(), Time.get_ticks_msec() - t0])
	else:
		sim = Simulation.new(seed_value)
		if args.has("start-hour"):
			sim.start_minute = clampi(int(args["start-hour"]), 0, 23) * 60
		sim.new_game(Defs)
		Log.info("sim", "Partida nueva con semilla %d: mapa %dx%d y %d colonos en %d ms" % [
			seed_value, sim.map.width, sim.map.height, sim.pawns.size(), Time.get_ticks_msec() - t0])
	sim.director.enabled = not args.has("no-events")
	if args.has("kit") and not args.has("load"):
		# Partida desde el menú: arranca con algo de comida y madera al lado del grupo.
		var home: Vector2i = sim.pawns.values()[0].cell
		JobSystem.place_item_near(sim, home + Vector2i(0, 2), "comida", 8)
		JobSystem.place_item_near(sim, home + Vector2i(1, 2), "madera", 40)
		sim.layers.log_event("Aterrizaron. Hay comida para unos días y algo de madera: armen un refugio antes de la noche")
	sim.director.director_event.connect(func(id: String, text: String):
		Log.info("narrador", "%s: %s" % [id, text]))
	sim.speed = clampi(int(args.get("speed", sim.speed)), 0, 3)
	sim.state["speed"] = sim.speed
	clock.speed = maxi(sim.speed, 1)
	sim.movement.pawn_arrived.connect(func(p: Pawn):
		if p.forced:
			Log.info("sim", "%s llegó a %s" % [p.name, p.cell]))
	sim.jobs.job_done.connect(func(p: Pawn, job: Dictionary):
		var where: Vector2i = job.get("target", job.get("dest", p.cell))
		Log.info("trabajo", "%s terminó: %s en %s" % [p.name, JobSystem.label(job), where]))
	if args.has("showcase") and not args.has("load"):
		_build_showcase()
	if args.has("demo") and not args.has("load"):
		var home: Vector2i = sim.pawns[1].cell
		for cmd in [SimCommands.designate("harvest", Rect2i(home - Vector2i(20, 20), Vector2i(40, 40))),
				SimCommands.stockpile(Rect2i(home + Vector2i(-6, 2), Vector2i(4, 4)), true),
				SimCommands.designate("cut", Rect2i(home - Vector2i(5, 5), Vector2i(10, 10))),
				SimCommands.place_building("fogata", [home + Vector2i(3, 3)]),
				SimCommands.place_building("cama", [home + Vector2i(5, 3), home + Vector2i(6, 3), home + Vector2i(7, 3)])]:
			sim.queue_command(cmd, 1)
		Log.info("main", "Colonia de ejemplo armada")
	var err := Net.host(int(args.get("port", Net.DEFAULT_PORT)))
	if err != OK and DisplayServer.get_name() == "headless":
		get_tree().quit(1)
		return
	if view != null or _status_label != null:
		# Anfitrión con pantalla: se ve a sí mismo como un cliente más.
		sim.add_player(1, Net.local_name)
		client.apply_snapshot(sim.snapshot())
		sim.collect_world_changes()
		if _showcase_center != Vector2i(-1, -1) and view != null:
			view.camera.position = WorldView.cell_to_world(Vector2(_showcase_center))
		if args.has("test-work"):
			_start_test_work()
		if args.has("show-work"):
			_work_panel.show()
		if args.has("possess-first"):
			Net.send_command(SimCommands.possess(sim.pawns.keys()[0]))
		if args.has("test-possess"):
			_start_test_possess()


## Base de muestra (sólo para probar el arte): todo ya construido al lado del grupo.
func _build_showcase() -> void:
	var home: Vector2i = sim.pawns.values()[0].cell
	var origin := home + Vector2i(-6, -9)
	# Buscamos un rectángulo de 14x9 sin agua cerca del grupo.
	for r in range(0, 30):
		var found := false
		for c in [home + Vector2i(-6 + r, -9), home + Vector2i(-6 - r, -9), home + Vector2i(-6, -9 + r), home + Vector2i(-6, -9 - r)]:
			var ok := true
			for y in 9:
				for x in 14:
					var cc: Vector2i = c + Vector2i(x, y)
					if not sim.map.in_bounds(cc) or sim.map.get_terrain(cc) == WorldMap.Terrain.WATER:
						ok = false
			if ok:
				origin = c
				found = true
				break
		if found:
			break
	var L := sim.layers
	for y in 9:
		for x in 14:
			var cc := origin + Vector2i(x, y)
			if sim.map.get_feature(cc) != WorldMap.Feature.NONE:
				L.set_feature(cc, WorldMap.Feature.NONE)
	var built := func(c: Vector2i, def_id: String) -> void:
		L.set_building(c, {"def": def_id, "built": true, "progress": 1.0, "delivered": {}})
		if def_id in ["pared", "pared_piedra"]:
			L.set_blocked(c, true)
	# Cuarto de madera de 6x5 con puerta abajo y dos camas.
	for y in 5:
		for x in 6:
			if x == 0 or y == 0 or x == 5 or y == 4:
				built.call(origin + Vector2i(x, y), "puerta" if (x == 2 and y == 4) else "pared")
	built.call(origin + Vector2i(1, 1), "cama")
	built.call(origin + Vector2i(2, 1), "cama")
	built.call(origin + Vector2i(4, 2), "mesa_investigacion")
	# Pared de piedra en L y fogata al lado.
	for x in 4:
		built.call(origin + Vector2i(8 + x, 0), "pared_piedra")
	built.call(origin + Vector2i(11, 1), "pared_piedra")
	built.call(origin + Vector2i(11, 2), "pared_piedra")
	built.call(origin + Vector2i(8, 3), "fogata")
	# Almacén con un poco de todo.
	var defs := ["madera", "piedra", "bayas", "comida", "carne"]
	for i in 6:
		var c := origin + Vector2i(i % 3, 6 + i / 3)
		L.set_stockpile(c, true)
		if i < defs.size():
			L.set_item(c, {"def": defs[i], "count": [40, 12, 20, 6, 9][i]})
	L.set_stockpile(origin + Vector2i(3, 6), true)
	L.set_stockpile(origin + Vector2i(3, 7), true)
	# Un plano a medio hacer y órdenes alrededor.
	L.set_building(origin + Vector2i(6, 6), {"def": "pared", "built": false, "progress": 0.45, "delivered": {}})
	L.set_building(origin + Vector2i(7, 6), {"def": "pared", "built": false, "progress": 0.0, "delivered": {}})
	var marked := 0
	for y in range(-8, 16):
		for x in range(-8, 22):
			var cc := origin + Vector2i(x, y)
			if marked >= 6 or not sim.map.in_bounds(cc):
				continue
			match sim.map.get_feature(cc):
				WorldMap.Feature.TREE:
					if marked < 3:
						L.set_designation(cc, "cut")
						marked += 1
				WorldMap.Feature.ROCK:
					L.set_designation(cc, "mine")
					marked += 1
				WorldMap.Feature.BERRY_BUSH:
					L.set_designation(cc, "harvest")
					marked += 1
	_showcase_center = origin + Vector2i(6, 4)
	Log.info("main", "Base de muestra armada en %s" % origin)


func _process(delta: float) -> void:
	if sim == null:
		return
	if sim.speed == 0:
		# Pausa compartida: no avanza el tiempo pero se atienden órdenes y se sincroniza.
		_pause_accum += delta
		if _pause_accum >= 0.1:
			_pause_accum = 0.0
			sim.apply_pending()
			_sync(false)
		return
	clock.speed = sim.speed
	for i in clock.advance(delta):
		sim.step()
		_after_tick()


func _after_tick() -> void:
	var t := sim.tick_count
	if t % LOG_EVERY_TICKS == 0:
		Log.info("sim", "tick %d | %s | jugadores %d" % [
			t, TimeOfDaySystem.format_time(sim.state), Net.players.size()])
	if t % SYNC_EVERY_TICKS == 0:
		_sync(t % FULL_SYNC_EVERY_TICKS == 0)
	if t % AUTOSAVE_EVERY == 0:
		_save_game(AUTOSAVE_PATH)
	if args.has("predator-at") and t == int(args["predator-at"]):
		Log.info("main", "Suelto un rastrero (--predator-at)")
		sim.queue_command(SimCommands.spawn_animal("rastrero"), 1)
	if quit_after_ticks > 0 and t >= quit_after_ticks:
		Log.info("main", "Llegó a %d ticks, cerrando OK" % t)
		get_tree().quit(0)


func _save_game(path: String) -> void:
	if sim == null:
		return
	var err := sim.save_to_file(path)
	if err == OK:
		Log.info("main", "Partida guardada en %s" % ProjectSettings.globalize_path(path))
		_show_toast("Partida guardada", Color("a5d6a7"))
	else:
		Log.error("main", "No se pudo guardar en %s (error %d)" % [path, err])
		_show_toast("No se pudo guardar la partida")


func _sync(full: bool) -> void:
	var t := sim.tick_count
	var world := sim.collect_world_changes()
	if not world.is_empty():
		Net.broadcast_world_changes(world)
		client.apply_world_changes(world)
		_check_test_work()
	if full:
		var status := sim.collect_pawn_status()
		Net.broadcast_pawn_status(status)
		client.apply_pawn_status(status)
	var changes := sim.collect_pawn_changes(full)
	var animals := sim.animals.collect_sync()
	Net.broadcast_tick(t, sim.state, changes, animals)
	client.apply_tick(t, sim.state, changes, animals)
	# El anfitrión no recibe sus propios ticks por red: las pruebas se chequean acá.
	_check_test_predator()
	_check_test_possess()
	_show_time(sim.state)


func _on_player_joined(peer_id: int, player_name: String) -> void:
	if sim != null:
		sim.add_player(peer_id, player_name)
		Net.send_snapshot(peer_id, sim.snapshot())


func _on_command_received(peer_id: int, cmd: Dictionary) -> void:
	if sim == null:
		return
	var reason := sim.queue_command(cmd, peer_id)
	if reason != "":
		Log.warn("sim", "Orden rechazada de peer %d: %s" % [peer_id, reason])
		Net.reject_command(peer_id, reason)
	else:
		Log.info("sim", "Orden de peer %d: %s" % [peer_id, cmd])


# --- Cliente ---

func _on_snapshot_received(snap: Dictionary) -> void:
	if view != null:
		view.my_peer = multiplayer.get_unique_id()
	client.apply_snapshot(snap)
	Log.info("cliente", "Mapa %dx%d y %d colonos recibidos" % [
		client.map.width if client.map else 0, client.map.height if client.map else 0, client.pawns.size()])
	if args.has("test-move"):
		_start_test_move()
	if args.has("test-work"):
		_start_test_work()
	if args.has("test-possess"):
		_start_test_possess()
	if args.has("test-predator"):
		_test_predator_state = "esperando"
		Log.info("prueba", "Suelto un rastrero")
		Net.send_command(SimCommands.spawn_animal("rastrero"))


func _on_tick_received(tick_count: int, state: Dictionary, pawn_changes: Array, animals: Array) -> void:
	client.apply_tick(tick_count, state, pawn_changes, animals)
	_check_test_predator()
	_check_test_possess()
	_show_time(state)
	if tick_count % LOG_EVERY_TICKS == 0:
		Log.info("cliente", "tick %d recibido | %s" % [tick_count, TimeOfDaySystem.format_time(state)])


func _start_test_move() -> void:
	if client.pawns.is_empty() or client.map == null:
		Log.error("prueba", "No hay colonos o mapa para probar")
		return
	_test_pawn = client.pawns.keys()[0]
	var from: Vector2i = client.pawns[_test_pawn]["cell"]
	# Buscamos una celda caminable a unas 8 celdas de distancia.
	for r in range(8, 30):
		for c in [from + Vector2i(r, 0), from + Vector2i(-r, 0), from + Vector2i(0, r), from + Vector2i(0, -r)]:
			if client.map.is_passable(c):
				_test_target = c
				break
		if _test_target != Vector2i(-1, -1):
			break
	Log.info("prueba", "Mando a %s de %s a %s" % [client.pawns[_test_pawn]["name"], from, _test_target])
	Net.send_command(SimCommands.move_pawn(_test_pawn, _test_target))


func _check_test_move() -> void:
	if _test_pawn == -1 or not client.pawns.has(_test_pawn):
		return
	var p: Dictionary = client.pawns[_test_pawn]
	if p["cell"] == _test_target and p["progress"] == 0.0:
		Log.info("prueba", "OK: %s llegó a %s (tick %d)" % [p["name"], _test_target, client.tick])
		_test_pawn = -1
		get_tree().quit(0)


var _test_walls: Array = []


func _start_test_work() -> void:
	var home: Vector2i = client.pawns[client.pawns.keys()[0]]["cell"]
	var trees := []
	for r in range(1, 30):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := home + Vector2i(dx, dy)
				if maxi(absi(dx), absi(dy)) == r and client.map.in_bounds(c) \
						and client.map.get_feature(c) == WorldMap.Feature.TREE and trees.size() < 3:
					trees.append(c)
	for t in trees:
		Net.send_command(SimCommands.designate("cut", Rect2i(t, Vector2i.ONE)))
	var zone := _free_client_rect(home, Vector2i(3, 3))
	Net.send_command(SimCommands.stockpile(zone, true))
	var wall := _free_client_rect(home + Vector2i(0, 4), Vector2i(2, 1))
	_test_walls = [wall.position, wall.position + Vector2i(1, 0)]
	Net.send_command(SimCommands.place_building("pared", _test_walls))
	Log.info("prueba", "Órdenes: talar %s, almacén %s, paredes %s" % [trees, zone, _test_walls])


func _free_client_rect(near: Vector2i, size: Vector2i) -> Rect2i:
	for r in range(2, 30):
		for c in [near + Vector2i(r, 0), near + Vector2i(-r, 0), near + Vector2i(0, r), near + Vector2i(0, -r)]:
			var ok := true
			for y in size.y:
				for x in size.x:
					var cc: Vector2i = c + Vector2i(x, y)
					if not client.map.is_passable(cc) or client.map.get_feature(cc) != WorldMap.Feature.NONE \
							or client.layers.buildings.has(cc) or client.layers.stockpile.has(cc):
						ok = false
			if ok:
				return Rect2i(c, size)
	return Rect2i(near, size)


func _check_test_work() -> void:
	if _test_walls.is_empty():
		return
	for c in _test_walls:
		if not (client.layers.buildings.has(c) and client.layers.buildings[c]["built"]):
			return
	Log.info("prueba", "OK: paredes construidas en %s (tick %d). Madera en almacén: %d" % [
		_test_walls, client.tick, client.layers.count_items("madera", true)])
	_test_walls = []
	get_tree().quit(0)


func _start_test_possess() -> void:
	var id: int = client.pawns.keys()[0]
	var home: Vector2i = client.pawns[id]["cell"]
	for r in range(1, 40):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := home + Vector2i(dx, dy)
				if _test_tree == Vector2i(-1, -1) and maxi(absi(dx), absi(dy)) == r and client.map.in_bounds(c) \
						and client.map.get_feature(c) == WorldMap.Feature.TREE:
					_test_tree = c
	Log.info("prueba", "Encarno a %s y le hago talar %s" % [client.pawns[id]["name"], _test_tree])
	Net.send_command(SimCommands.possess(id))
	_test_possess_state = "encarnando"


## Prueba de interfaz: abre y cierra categorías, trabajos, investigación y fichas
## muchas veces; ningún panel visible puede quedar fuera de la pantalla.
var _ui_steps := 0  # (los lambdas copian las variables locales: el contador va afuera)


func _start_test_ui() -> void:
	var t := Timer.new()
	t.wait_time = 0.15
	t.autostart = true
	add_child(t)
	t.timeout.connect(func():
		if client.pawns.is_empty():
			return
		# Se revisa lo que dejó el clic anterior: los contenedores se acomodan al frame siguiente.
		var screen := get_viewport().get_visible_rect()
		for c: Control in [_sheet, _tool_row] + _big_panels():
			if c.is_visible_in_tree() and not screen.grow(1).encloses(c.get_global_rect()):
				Log.error("prueba", "FALLA: %s quedó fuera de la pantalla: %s (paso %d)" % [c.get_class(), c.get_global_rect(), _ui_steps])
				get_tree().quit(2)
				return
		_ui_steps += 1
		match _ui_steps % 9:
			0: _open_category(["Órdenes", "Zonas", "Construir", ""][(_ui_steps / 9) % 4])
			1: _work_btn.button_pressed = not _work_btn.button_pressed
			2: _res_btn.button_pressed = not _res_btn.button_pressed
			3: view.select(client.pawns.keys()[_ui_steps % client.pawns.size()])
			4: _refresh_research()
			5: _work_panel.refresh()
			6: _rel_btn.button_pressed = not _rel_btn.button_pressed
			7: _log_btn.button_pressed = not _log_btn.button_pressed
			8: _escape()
		if _ui_steps >= 120:
			Log.info("prueba", "OK: 120 clics en la barra de abajo y todos los paneles siguen en pantalla")
			get_tree().quit(0))


func _check_test_possess() -> void:
	match _test_possess_state:
		"encarnando":
			var mine := client.pawn_of(multiplayer.get_unique_id())
			if mine != -1:
				Log.info("prueba", "Encarnado: %s" % client.pawns[mine]["name"])
				Net.send_command(SimCommands.pawn_act(mine, _test_tree))
				_test_possess_state = "talando"
		"talando":
			if client.map.get_feature(_test_tree) == WorldMap.Feature.NONE:
				Log.info("prueba", "Árbol talado por el colono encarnado (tick %d)" % client.tick)
				Net.send_command(SimCommands.release())
				_test_possess_state = "soltando"
		"soltando":
			if client.pawn_of(multiplayer.get_unique_id()) == -1:
				Log.info("prueba", "OK: encarnar, talar y soltar funcionan (tick %d)" % client.tick)
				_test_possess_state = ""
				get_tree().quit(0)


func _check_test_predator() -> void:
	if _test_predator_state == "":
		return
	if _test_predator_state == "esperando":
		if not client.animals.is_empty():
			_test_predator_state = "visto"
			Log.info("prueba", "Rastrero a la vista (tick %d)" % client.tick)
		return
	if not client.animals.is_empty():
		return
	var heridos := []
	for p: Dictionary in client.pawns.values():
		var h: Dictionary = p.get("health", {})
		var n: int = h.get("wounds", []).size()
		if n > 0 or p.get("dead", false):
			heridos.append("%s: %d heridas%s" % [p["name"], n, " (muerto)" if p.get("dead", false) else ""])
	Log.info("prueba", "OK: el rastrero ya no está (tick %d). Heridos: %s. Sucesos: %s" % [
		client.tick, heridos, client.layers.events])
	_test_predator_state = ""
	get_tree().quit(0)


func _select_most_wounded() -> void:
	var best := -1
	var most := -1
	for id in client.pawns:
		var n: int = client.pawns[id].get("health", {}).get("wounds", []).size()
		if n > most:
			most = n
			best = id
	if best != -1 and view != null:
		view._select(best)
		view.camera.position = view.cell_to_world(Vector2(client.pawns[best]["cell"]))


func _on_quit_timer() -> void:
	if _test_possess_state != "":
		Log.error("prueba", "FALLA: la prueba de encarnar quedó en '%s'" % _test_possess_state)
		get_tree().quit(2)
		return
	if _test_predator_state != "":
		Log.error("prueba", "FALLA: el rastrero sigue (estado %s)" % _test_predator_state)
		get_tree().quit(2)
		return
	if not _test_walls.is_empty():
		Log.error("prueba", "FALLA: las paredes no se terminaron a tiempo")
		get_tree().quit(2)
		return
	if _test_pawn != -1:
		Log.error("prueba", "FALLA: el colono no llegó a %s a tiempo" % _test_target)
		get_tree().quit(2)
	else:
		Log.info("main", "Tiempo cumplido, cerrando OK")
		get_tree().quit(0)


# --- Interfaz ---

var _colonist_bar: ColonistBar
var _day_icon: TextureRect
var _event_box: VBoxContainer
var _alert_box: VBoxContainer
var _seen_events := 0


func _hud_label(size := 14, variation := "HudLabel") -> Label:
	var l := Label.new()
	l.theme_type_variation = variation
	l.add_theme_font_size_override("font_size", size)
	return l


func _build_ui() -> void:
	UITheme.install(get_tree().root)
	view = WorldView.new()
	add_child(view)
	view.setup(client)

	var layer := CanvasLayer.new()
	add_child(layer)
	_menu = VBoxContainer.new()  # lo esconde el menú principal al cerrarse
	_build_top_bar(layer)
	_build_alerts(layer)
	_build_bottom_bar(layer)
	_build_research(layer)
	_work_panel = WorkPanel.new()
	_work_panel.setup(client)
	_work_panel.visibility_changed.connect(func(): _side_panel_toggled(_work_panel))
	_rel_panel = RelationsPanel.new()
	_rel_panel.setup(client)
	_rel_panel.visibility_changed.connect(func(): _side_panel_toggled(_rel_panel))
	_rel_panel.close_requested.connect(_rel_panel.hide)
	_journal_panel = JournalPanel.new()
	_journal_panel.setup(client)
	_journal_panel.visibility_changed.connect(func(): _side_panel_toggled(_journal_panel))
	_journal_panel.close_requested.connect(_journal_panel.hide)
	_work_panel.close_requested.connect(_work_panel.hide)
	_sheet = ColonistSheet.new()
	_sheet.client = client
	_sheet.close_requested.connect(func(): view.select(-1))
	_sheet.relations_requested.connect(func(id: int):
		_rel_panel.show()
		_rel_panel.focus(id))
	# Todo lo que se abre abajo vive en contenedores: así cada panel se acomoda
	# solo, se achica cuando cambia su contenido y nunca se va de la pantalla.
	var dock := MarginContainer.new()
	dock.set_anchors_preset(Control.PRESET_FULL_RECT)
	dock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dock.add_theme_constant_override("margin_left", 8)
	dock.add_theme_constant_override("margin_right", 8)
	dock.add_theme_constant_override("margin_top", 48)
	dock.add_theme_constant_override("margin_bottom", BOTTOM_BAR_H + 4)
	layer.add_child(dock)
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_END
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 4)
	dock.add_child(col)
	var panels := HBoxContainer.new()
	panels.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(panels)
	for c: Control in [_sheet] + _big_panels():
		c.size_flags_vertical = Control.SIZE_SHRINK_END
	panels.add_child(_sheet)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panels.add_child(gap)
	for c: Control in _big_panels():
		panels.add_child(c)
	var tools := HBoxContainer.new()
	tools.alignment = BoxContainer.ALIGNMENT_CENTER
	tools.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(tools)
	tools.add_child(_tool_row)
	# Los paneles quedan detrás de las barras (las barras se agregaron antes): las subimos.
	layer.move_child(dock, 0)
	view.selection_changed.connect(func(id: int):
		# Elegir un colono trae su ficha al frente: se cierran trabajos e investigación.
		if id != -1:
			for c: Control in _big_panels():
				c.hide()
		_sheet.show_colonist(client.pawns.get(id, {}))
		if _colonist_bar:
			_colonist_bar.selected_id = id
			_colonist_bar.refresh())
	if args.has("show-research"):
		_research_panel.show()
		_refresh_research()
	if args.has("test-ui"):
		_start_test_ui()
	if args.has("open-panel"):
		var which: Control = {"relaciones": _rel_panel, "registro": _journal_panel, "trabajos": _work_panel,
			"investigar": _research_panel}.get(String(args["open-panel"]), null)
		if which:
			which.show.call_deferred()
	if args.has("open-category"):
		_open_category.call_deferred(String(args["open-category"]))
	var refresh := Timer.new()
	refresh.wait_time = 0.5
	refresh.autostart = true
	refresh.timeout.connect(func():
		_refresh_alerts()
		_refresh_players()
		_refresh_goals()
		_refresh_resources()
		_colonist_bar.refresh()
		if _research_panel.visible:
			_refresh_research()
		if view.selected_id != -1 and _sheet.visible and not _big_panel_open():
			_sheet.show_colonist(client.pawns.get(view.selected_id, {})))
	add_child(refresh)
	view.hovered_cell_changed.connect(func(c: Vector2i):
		_hover_label.text = "%s  %s" % [client.map.describe(c), c] if client.map and client.map.in_bounds(c) else "")


const BOTTOM_BAR_H := 84
const RESOURCES := [["madera", "Madera"], ["piedra", "Piedra"], ["bayas", "Bayas"], ["comida", "Comidas"], ["carne", "Carne"]]

var _res_labels: Dictionary = {}
var _goals_btn: Button
var _goals_panel: PanelContainer
var _day_bar: DayCycleBar
var _tool_row: PanelContainer
var _tool_rows: Dictionary = {}  # categoría -> HBoxContainer con sus herramientas
var _cat_buttons: Dictionary = {}
var _open_cat := ""
var _work_btn: Button
var _res_btn: Button
var _rel_btn: Button
var _log_btn: Button
var _rel_panel: RelationsPanel
var _letter: EventLetter
var _journal_panel: JournalPanel
## Atajos de las categorías de la barra de abajo (W, A, S, D mueven la cámara).
const CAT_KEYS := {"Órdenes": "O", "Zonas": "Z", "Construir": "B"}


func _vsep() -> VSeparator:
	var s := VSeparator.new()
	s.add_theme_constant_override("separation", 6)
	return s


func _small_icon(name: String, size := 32) -> TextureRect:
	var ic := TextureRect.new()
	ic.texture = Art.ui_icon(name)
	ic.custom_minimum_size = Vector2(size, size)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return ic


## Barra fina de arriba: día y ciclo, recursos, objetivo, jugadores, modo,
## velocidad y opciones (guardar).
func _build_top_bar(layer: CanvasLayer) -> void:
	var bar := PanelContainer.new()
	bar.theme_type_variation = "TopBar"
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	layer.add_child(bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	bar.add_child(row)
	# Día, hora, ciclo y temperatura.
	_day_icon = _small_icon("sun", 28)
	row.add_child(_day_icon)
	_time_label = _hud_label(15, "Label")
	_time_label.add_theme_font_override("font", UITheme.font_bold)
	_time_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_time_label)
	_day_bar = DayCycleBar.new()
	_day_bar.custom_minimum_size = Vector2(96, 14)
	_day_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_day_bar.tooltip_text = "Ciclo del día"
	row.add_child(_day_bar)
	row.add_child(_vsep())
	# Recursos guardados en la colonia.
	for r in RESOURCES:
		var ic := _small_icon("item_" + r[0], 28)
		ic.tooltip_text = r[1]
		ic.mouse_filter = Control.MOUSE_FILTER_STOP
		row.add_child(ic)
		var l := _hud_label(14, "Label")
		l.add_theme_font_override("font", UITheme.font_bold)
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		l.custom_minimum_size = Vector2(24, 0)
		l.text = "0"
		l.tooltip_text = r[1]
		l.mouse_filter = Control.MOUSE_FILTER_STOP
		row.add_child(l)
		_res_labels[r[0]] = l
	row.add_child(_vsep())
	# Objetivo siguiente (clic: la lista completa).
	_goals_btn = Button.new()
	_goals_btn.theme_type_variation = "FlatBarButton"
	_goals_btn.icon = Art.ui_icon("star")
	_goals_btn.focus_mode = Control.FOCUS_NONE
	_goals_btn.toggle_mode = true
	_goals_btn.clip_text = true
	_goals_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_goals_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_goals_btn.custom_minimum_size = Vector2(90, 0)
	_goals_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_goals_btn.tooltip_text = "Objetivos de la colonia"
	_goals_btn.toggled.connect(func(on: bool):
		Sfx.ui_click()
		_goals_panel.visible = on)
	row.add_child(_goals_btn)
	_players_label = RichTextLabel.new()
	_players_label.bbcode_enabled = true
	_players_label.fit_content = true
	_players_label.scroll_active = false
	_players_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_players_label.custom_minimum_size = Vector2(0, 0)
	_players_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_players_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_players_label.add_theme_font_size_override("normal_font_size", 12)
	row.add_child(_players_label)
	row.add_child(_vsep())
	# Modo y velocidad compartida.
	_mode_label = Label.new()
	_mode_label.text = "Supervisor"
	_mode_label.hide()  # sólo se muestra encarnado
	_mode_label.add_theme_font_override("font", UITheme.font_bold)
	_mode_label.add_theme_color_override("font_color", UITheme.TITLE)
	_mode_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_mode_label)
	_possess_btn = Button.new()
	_possess_btn.text = "Encarnar (E)"
	_possess_btn.icon = Art.ui_icon("possess")
	_possess_btn.focus_mode = Control.FOCUS_NONE
	_possess_btn.add_theme_constant_override("icon_max_width", 22)
	_possess_btn.pressed.connect(func():
		Sfx.ui_click()
		_toggle_possess())
	row.add_child(_possess_btn)
	for i in 4:
		var b := Button.new()
		b.theme_type_variation = "IconButton"
		b.icon = Art.ui_icon(["pause", "play1", "play2", "play3"][i])
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(34, 30)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.add_theme_constant_override("icon_max_width", 24)
		b.tooltip_text = "Pausa (Espacio)" if i == 0 else "Velocidad %d (tecla %d)" % [i, i]
		var v := i
		b.pressed.connect(func():
			Sfx.ui_click()
			Net.send_command(SimCommands.set_speed(v)))
		row.add_child(b)
		_speed_buttons.append(b)
	row.add_child(_vsep())
	# Opciones.
	if sim != null or args.has("host") or not args.has("connect"):
		var save_btn := _bar_icon_button("save", "Guardar la partida (F5 guarda rápido). Sólo el anfitrión.")
		save_btn.pressed.connect(func():
			if sim != null:
				_save_game("%s/partida_%s.sav" % [SAVE_DIR, Time.get_datetime_string_from_system().replace(":", "-")])
			else:
				_show_toast("Sólo el anfitrión puede guardar"))
		row.add_child(save_btn)
	var pred_btn := _bar_icon_button("predator", "Prueba: suelta un rastrero en el borde del mapa")
	pred_btn.pressed.connect(func(): Net.send_command(SimCommands.spawn_animal("rastrero")))
	row.add_child(pred_btn)
	# Debajo de la barra: lista de objetivos (se abre con el botón), aviso y pausa.
	_goals_panel = PanelContainer.new()
	_goals_panel.theme_type_variation = "HudPanel"
	_goals_panel.position = Vector2(0, 48)
	_goals_panel.hide()
	layer.add_child(_goals_panel)
	_goals_label = RichTextLabel.new()
	_goals_label.bbcode_enabled = true
	_goals_label.fit_content = true
	_goals_label.scroll_active = false
	_goals_label.custom_minimum_size = Vector2(290, 0)
	_goals_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_goals_label.add_theme_font_size_override("normal_font_size", 13)
	_goals_label.add_theme_font_size_override("bold_font_size", 13)
	_goals_panel.add_child(_goals_label)
	_goals_btn.resized.connect(func(): _goals_panel.position.x = _goals_btn.global_position.x)
	var center := VBoxContainer.new()
	center.anchor_left = 0.5
	center.anchor_right = 0.5
	center.offset_left = -300
	center.offset_right = 300
	center.offset_top = 52
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(center)
	_toast = Label.new()
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.theme_type_variation = "HudLabel"
	_toast.add_theme_font_override("font", UITheme.font_bold)
	_toast.add_theme_font_size_override("font_size", 16)
	center.add_child(_toast)
	_pause_label = Label.new()
	_pause_label.text = "— PAUSA —"
	_pause_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_label.theme_type_variation = "HudLabel"
	_pause_label.add_theme_font_override("font", UITheme.font_bold)
	_pause_label.add_theme_font_size_override("font_size", 26)
	_pause_label.add_theme_color_override("font_color", UITheme.TITLE)
	_pause_label.add_theme_constant_override("outline_size", 6)
	_pause_label.hide()
	center.add_child(_pause_label)
	view.possessed_changed.connect(func(id: int):
		_mode_label.visible = id != -1
		if id == -1:
			_mode_label.text = "Supervisor"
			_possess_btn.text = "Encarnar (E)"
		else:
			_mode_label.text = "Encarnado: %s" % String(client.pawns[id]["name"]).get_slice(" ", 0)
			_possess_btn.text = "Soltar (E)"
		_refresh_players())


func _bar_icon_button(icon: String, tip: String) -> Button:
	var b := Button.new()
	b.theme_type_variation = "IconButton"
	b.icon = Art.ui_icon(icon)
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(34, 30)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_theme_constant_override("icon_max_width", 24)
	b.pressed.connect(Sfx.ui_click)
	return b


func _refresh_resources() -> void:
	for def in _res_labels:
		var n: int = client.layers.count_items(def)
		var l: Label = _res_labels[def]
		if l.text != str(n):
			l.text = str(n)
			l.add_theme_color_override("font_color", UITheme.TEXT if n > 0 else UITheme.TEXT_MUTED)
	if _day_bar:
		_day_bar.minute = int(client.state.get("minute_of_day", 720))
		_day_bar.queue_redraw()


## Franja de abajo: retratos de los colonos, categorías de órdenes y
## construcción, trabajos e investigación, y la info de la celda bajo el mouse.
func _build_bottom_bar(layer: CanvasLayer) -> void:
	var bar := PanelContainer.new()
	bar.theme_type_variation = "BottomBar"
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bar.custom_minimum_size = Vector2(0, BOTTOM_BAR_H)
	layer.add_child(bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	bar.add_child(row)
	_colonist_bar = ColonistBar.new()
	_colonist_bar.setup(client)
	_colonist_bar.alignment = BoxContainer.ALIGNMENT_BEGIN
	_colonist_bar.picked.connect(func(id: int):
		view.select(id)
		view.focus_pawn(id))
	row.add_child(_colonist_bar)
	row.add_child(_vsep())
	var left_fill := Control.new()
	left_fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(left_fill)
	# Categorías: cada una abre su fila de herramientas arriba de la barra.
	var tool_group := ButtonGroup.new()
	_tool_row = PanelContainer.new()  # va adentro del dock de abajo (ver _build_ui)
	_tool_row.theme_type_variation = "HudPanel"
	_tool_row.hide()
	var rows := HBoxContainer.new()
	_tool_row.add_child(rows)
	for g in TOOLBAR:
		var cat: String = g[0]
		var cb := _tool_button(g[1], cat, "%s  [%s]" % [g[2], CAT_KEYS.get(cat, "")])
		cb.toggle_mode = true
		cb.pressed.connect(func(): _open_category(cat if _open_cat != cat else ""))
		row.add_child(cb)
		_cat_buttons[cat] = cb
		var trow := HBoxContainer.new()
		trow.add_theme_constant_override("separation", 3)
		trow.hide()
		rows.add_child(trow)
		_tool_rows[cat] = trow
		for t in g[3]:
			var b := _tool_button(t[0], t[1], t[2])
			b.toggle_mode = true
			b.button_group = tool_group
			b.button_pressed = t[0] == "select"
			var tool_id: String = t[0]
			b.pressed.connect(func(): view.set_tool(tool_id))
			trow.add_child(b)
			_tool_buttons[tool_id] = b
	view.tool_changed.connect(func(t: String):
		if _tool_buttons.has(t):
			_tool_buttons[t].button_pressed = true)
	row.add_child(_vsep())
	_work_btn = _tool_button("work", "Trabajos", "Prioridades de trabajo de cada colono  [T]")
	_work_btn.toggle_mode = true
	_work_btn.toggled.connect(func(on: bool):
		_work_panel.visible = on)
	row.add_child(_work_btn)
	_res_btn = _tool_button("mesa_investigacion", "Investigar", "Proyectos de investigación  [I]")
	_res_btn.toggle_mode = true
	_res_btn.toggled.connect(func(on: bool):
		_research_panel.visible = on
		if on:
			_refresh_research())
	row.add_child(_res_btn)
	_rel_btn = _tool_button("relations", "Relaciones", "Cómo se lleva cada colono con los demás  [R]")
	_rel_btn.toggle_mode = true
	_rel_btn.toggled.connect(func(on: bool):
		_rel_panel.visible = on)
	row.add_child(_rel_btn)
	_log_btn = _tool_button("journal", "Registro", "Todo lo que hacen los colonos y lo que ven  [L]")
	_log_btn.toggle_mode = true
	_log_btn.toggled.connect(func(on: bool):
		_journal_panel.visible = on)
	row.add_child(_log_btn)
	var right_fill := Control.new()
	right_fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(right_fill)
	row.add_child(_vsep())
	var info := VBoxContainer.new()
	info.custom_minimum_size = Vector2(170, 0)
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(info)
	_hover_label = _hud_label(12, "Label")
	_hover_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hover_label.custom_minimum_size = Vector2(170, 0)
	info.add_child(_hover_label)
	_status_label = _hud_label(11, "MutedLabel")
	_status_label.text = "Sin conexión"
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.custom_minimum_size = Vector2(170, 0)
	info.add_child(_status_label)


func _open_category(cat: String) -> void:
	_open_cat = cat
	for c in _cat_buttons:
		_cat_buttons[c].set_pressed_no_signal(c == cat)
		_tool_rows[c].visible = c == cat
	_tool_row.visible = cat != ""
	if cat != "":
		Sfx.play("ui_open", null, 0.4)
		# Si la herramienta activa no es de esta categoría, se vuelve a Elegir.
		var ids := []
		for b in _tool_rows[cat].get_children():
			ids.append(_tool_buttons.find_key(b))
		if not view.tool in ids and view.tool != "select":
			view.set_tool("select")
	else:
		view.set_tool("select")


## Ventanas grandes de abajo: ocupan el mismo lugar, así que se abre una por vez.
func _big_panels() -> Array:
	return [_work_panel, _research_panel, _rel_panel, _journal_panel].filter(func(c): return c != null)


func _big_button(p: Control) -> Button:
	if p == _work_panel:
		return _work_btn
	if p == _research_panel:
		return _res_btn
	if p == _rel_panel:
		return _rel_btn
	if p == _journal_panel:
		return _log_btn
	return null


func _big_panel_open() -> bool:
	return _big_panels().any(func(c): return c.visible)


## Abrir una ventana grande cierra las otras; mientras alguna está abierta la
## ficha del colono se guarda y vuelve al cerrarla.
func _side_panel_toggled(p: Control) -> void:
	if _sheet:
		if _big_panel_open():
			_sheet.hide()
		elif view.selected_id != -1:
			_sheet.show_colonist(client.pawns.get(view.selected_id, {}))
	var btn := _big_button(p)
	if not p.visible:
		if btn:
			btn.set_pressed_no_signal(false)
		return
	Sfx.play("ui_open", null, 0.5)
	for other: Control in _big_panels():
		if other != p and other.visible:
			other.hide()
	if btn:
		btn.set_pressed_no_signal(true)


func _toggle_big(p: Control) -> void:
	p.visible = not p.visible
	if p == _research_panel and p.visible:
		_refresh_research()


## Esc cierra lo último que se abrió: primero la herramienta, después la fila de
## herramientas, la ventana grande y por último la ficha del colono.
func _escape() -> bool:
	if _letter and _letter.visible:
		_letter.close()
	elif view.tool != "select":
		view.set_tool("select")
	elif _open_cat != "":
		_open_category("")
	elif _big_panel_open():
		for c: Control in _big_panels():
			c.hide()
	elif view.selected_id != -1:
		view.select(-1)
	else:
		return false
	return true


## Categorías de la barra de abajo: [nombre, ícono, ayuda, herramientas].
const TOOLBAR := [
	["Órdenes", "cut", "Talar, minar, juntar y cancelar órdenes", [["select", "Elegir", "Elegir y mandar colonos (Esc)"],
		["cut", "Talar", "Marcar árboles para talar"], ["mine", "Minar", "Marcar rocas para picar"],
		["harvest", "Juntar", "Marcar arbustos para recolectar bayas"], ["cancel", "Cancelar", "Quitar órdenes del área"]]],
	["Zonas", "stockpile", "Zonas de almacén", [["stockpile", "Almacén", "Zona donde se guardan las cosas"],
		["unstockpile", "Quitar", "Borrar zona de almacén"]]],
	["Construir", "pared", "Paredes, puertas, muebles y fogata", [["pared", "Pared", "Pared de madera (marcá el borde del cuarto)"],
		["pared_piedra", "Piedra", "Pared de piedra (requiere Albañilería)"], ["puerta", "Puerta", "Puerta de madera"],
		["cama", "Cama", "Cama: se duerme y se cura mejor"], ["fogata", "Fogata", "Calor, luz y cocina"],
		["mesa_investigacion", "Mesa", "Mesa de investigación"]]],
]


func _tool_button(icon: String, text: String, tip: String) -> Button:
	var b := Button.new()
	b.theme_type_variation = "IconButton"
	b.icon = Art.ui_icon(icon)
	b.text = text
	b.tooltip_text = tip
	b.expand_icon = false
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.custom_minimum_size = Vector2(62, 60)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_constant_override("icon_max_width", 32)
	b.pressed.connect(Sfx.ui_click)
	return b


## Sucesos (tarjetas que aparecen y se apagan) y alertas fijas, arriba a la derecha.
func _build_alerts(layer: CanvasLayer) -> void:
	var box := VBoxContainer.new()
	box.anchor_left = 1.0
	box.anchor_right = 1.0
	box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	box.offset_right = -8
	box.offset_top = 50
	box.custom_minimum_size = Vector2(300, 0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 4)
	layer.add_child(box)
	_alert_box = VBoxContainer.new()
	_alert_box.add_theme_constant_override("separation", 3)
	_alert_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_alert_box)
	_event_box = VBoxContainer.new()
	_event_box.add_theme_constant_override("separation", 3)
	_event_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_event_box)
	# Compatibilidad: estas etiquetas existen pero ya no se muestran.
	_events_label = Label.new()
	_alerts_label = RichTextLabel.new()
	client.layers.event_logged.connect(func(t: String):
		_add_event_card(t)
		_refresh_alerts()
		var id := EventLetter.letter_for_event(t)
		if id != "":
			_letter.push(id, t))
	client.layers.journal_added.connect(func(e: Dictionary):
		if e.get("k", "") == "social" and e.get("i", "") in ["noviazgo", "pelea"]:
			_letter.push(String(e["i"]), String(e["txt"])))
	# Cartas ilustradas de los sucesos grandes, arriba al centro.
	var top := CenterContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_top = 52
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var letter_layer := CanvasLayer.new()
	letter_layer.layer = 5  # encima de los paneles de abajo
	add_child(letter_layer)
	letter_layer.add_child(top)
	_letter = EventLetter.new()
	top.add_child(_letter)
	if args.has("letter"):
		var lid := String(args["letter"])
		(func(): _letter.push(lid, "Así se ve la carta de este suceso.")).call_deferred()


func _event_icon(text: String) -> String:
	var t := text.to_lower()
	if "rastrero" in t or "depredador" in t or "ataca" in t:
		return "predator"
	if "murió" in t or "muerto" in t:
		return "skull"
	if "frío" in t or "helada" in t:
		return "temp"
	if "cápsula" in t or "suministro" in t:
		return "stockpile"
	if "hongo" in t or "plaga" in t:
		return "harvest"
	if "errante" in t or "quedarse" in t or "llegó" in t:
		return "colonist"
	if "investig" in t:
		return "mesa_investigacion"
	if "guard" in t:
		return "save"
	return "star"


func _card(icon: String, text: String, tint: Color) -> PanelContainer:
	var card := PanelContainer.new()
	card.theme_type_variation = "HudPanel"
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(row)
	var ic := TextureRect.new()
	ic.texture = Art.ui_icon(icon)
	ic.custom_minimum_size = Vector2(32, 32)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	row.add_child(ic)
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(240, 0)
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", tint)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	return card


func _add_event_card(text: String) -> void:
	if _event_box == null:
		return
	var icon := _event_icon(text)
	var threat := icon in ["predator", "skull"]
	var card := _card(icon, text, UITheme.BAD if threat else UITheme.TEXT)
	card.modulate.a = 0.0
	_event_box.add_child(card)
	while _event_box.get_child_count() > 4:
		_event_box.get_child(0).queue_free()
		_event_box.remove_child(_event_box.get_child(0))
	var tw := card.create_tween()
	tw.tween_property(card, "modulate:a", 1.0, 0.35)
	tw.tween_interval(14.0)
	tw.tween_property(card, "modulate:a", 0.0, 1.5)
	tw.tween_callback(card.queue_free)
	if view and view.client.map:
		Sfx.play("alert" if threat else "event", null, 0.7, 0.0)


## Panel de investigación: proyectos, avance y cuál se está investigando.
func _build_research(layer: CanvasLayer) -> void:
	_research_panel = PanelContainer.new()  # va adentro del dock de abajo (ver _build_ui)
	_research_panel.visibility_changed.connect(func(): _side_panel_toggled(_research_panel))
	_research_box = VBoxContainer.new()
	_research_box.add_theme_constant_override("separation", 8)
	_research_panel.add_child(_research_box)
	_research_panel.hide()


func _refresh_research() -> void:
	for c in _research_box.get_children():
		_research_box.remove_child(c)
		c.queue_free()
	var r: Dictionary = client.state.get("research", {"current": "", "progress": {}, "done": []})
	_research_box.add_child(UIWindow.header("Investigación", "mesa_investigacion", "I", _research_panel.hide))
	var hint := Label.new()
	hint.text = "Hace falta una mesa de investigación y alguien con el trabajo Investigar."
	hint.theme_type_variation = "MutedLabel"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD
	hint.custom_minimum_size = Vector2(420, 0)
	_research_box.add_child(hint)
	var ids: Array = Defs.all("research").keys()
	ids.sort_custom(func(a, b): return Defs.get_def("research", a)["cost"] < Defs.get_def("research", b)["cost"])
	for id in ids:
		var d: Dictionary = Defs.get_def("research", id)
		var row := VBoxContainer.new()
		row.add_theme_constant_override("separation", 2)
		var head := HBoxContainer.new()
		var name := Label.new()
		var done: bool = id in r.get("done", [])
		var current: bool = r.get("current", "") == id
		name.text = "%s%s" % [d["name"], "  ✓" if done else ("  · en curso" if current else "")]
		name.add_theme_font_override("font", UITheme.font_bold)
		name.add_theme_color_override("font_color", UITheme.GOOD if done else (UITheme.TITLE if current else UITheme.TEXT))
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(name)
		if not done:
			var b := Button.new()
			b.text = "Pausar" if current else "Investigar"
			b.focus_mode = Control.FOCUS_NONE
			var target: String = "" if current else id
			b.pressed.connect(func():
				Sfx.ui_click()
				Net.send_command(SimCommands.set_research(target)))
			head.add_child(b)
		row.add_child(head)
		var desc := Label.new()
		desc.text = d.get("desc", "")
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD
		desc.custom_minimum_size = Vector2(420, 0)
		desc.theme_type_variation = "MutedLabel"
		row.add_child(desc)
		var bar := ProgressBar.new()
		bar.max_value = float(d["cost"])
		bar.value = float(d["cost"]) if done else float(r.get("progress", {}).get(id, 0.0))
		bar.custom_minimum_size = Vector2(420, 10)
		bar.show_percentage = false
		if done:
			bar.self_modulate = Color(0.75, 1.0, 0.7)
		row.add_child(bar)
		_research_box.add_child(row)


## Objetivos de la colonia: una guía de qué hacer, calculada con lo que ve el cliente.
func _refresh_goals() -> void:
	if _goals_label == null or client.map == null:
		return
	var alive := client.pawns.values().filter(func(p): return not p.get("dead", false)).size()
	var built := func(def_id: String) -> int:
		var n := 0
		for c in client.layers.buildings:
			var b: Dictionary = client.layers.buildings[c]
			if b["def"] == def_id and b["built"]:
				n += 1
		return n
	var r: Dictionary = client.state.get("research", {})
	var goals := [
		["Construir una fogata", built.call("fogata") > 0],
		["Una cama para cada colono", alive > 0 and built.call("cama") >= alive],
		["Juntar 10 comidas cocinadas", client.layers.count_items("comida") >= 10],
		["Construir una mesa de investigación", built.call("mesa_investigacion") > 0],
		["Investigar la primera tecnología", not r.get("done", []).is_empty()],
		["Levantar una pared de piedra", built.call("pared_piedra") > 0],
		["Sobrevivir 7 días", client.tick >= 7 * 1440],
	]
	var done := goals.filter(func(g): return g[1]).size()
	var lines := ["[color=#f0c05a][b]OBJETIVOS[/b][/color]  [color=#a39a8e]%d de %d[/color]" % [done, goals.size()]]
	var next := ""
	for g in goals:
		if g[1]:
			lines.append("[color=#9cc05a]✓ %s[/color]" % g[0])
		else:
			lines.append("[color=#efe3c8]○ %s[/color]" % g[0])
			if next == "":
				next = g[0]
	var btn_text := "%s  (%d/%d)" % [next, done, goals.size()] if next != "" else "¡Objetivos cumplidos! (%d/%d)" % [done, goals.size()]
	if _goals_btn and _goals_btn.text != btn_text:
		_goals_btn.text = btn_text
		_goals_btn.tooltip_text = "Próximo objetivo: %s
Clic: ver todos" % next if next != "" else "Objetivos"
	var text := "\n".join(lines)
	if text != _goals_label.text:
		_goals_label.text = text


func _toggle_possess() -> void:
	if view.possessed_id != -1:
		Net.send_command(SimCommands.release())
	elif view.selected_id != -1:
		Net.send_command(SimCommands.possess(view.selected_id))
	else:
		_show_toast("Elegí un colono con clic izquierdo para encarnarlo")


func _show_toast(text: String, color := Color("ff8a6a")) -> void:
	if _toast == null:
		return
	_toast.add_theme_color_override("font_color", color)
	_toast.text = text
	_toast.modulate.a = 1.0
	_toast.scale = Vector2.ONE
	var shown := text
	var tw := _toast.create_tween()
	tw.tween_interval(2.5)
	tw.tween_property(_toast, "modulate:a", 0.0, 0.6)
	tw.tween_callback(func():
		if _toast.text == shown:
			_toast.text = "")


func _refresh_players() -> void:
	if _players_label == null:
		return
	var speed := int(client.state.get("speed", 1))
	_pause_label.visible = speed == 0
	for i in _speed_buttons.size():
		_speed_buttons[i].set_pressed_no_signal(i == speed)
	if speed > 0:
		_last_speed = speed
	var parts := []
	var players: Dictionary = client.state.get("players", {})
	for peer in players:
		var info: Dictionary = players[peer]
		var id := client.pawn_of(int(peer))
		var who := " (%s)" % String(client.pawns[id]["name"]).get_slice(" ", 0) if id != -1 else ""
		parts.append("[color=#%s]%s[/color][color=#a39a8e]%s[/color]" % [info["color"], info["name"], who])
	# Solo, no hace falta decir quién está: se muestra cuando hay más de un jugador.
	var text := " · ".join(parts) if parts.size() > 1 else ""
	if text != _players_label.text:
		_players_label.text = text


func _unhandled_key_input(event: InputEvent) -> void:
	if view == null or not event.pressed or (event as InputEventKey).echo:
		return
	match (event as InputEventKey).keycode:
		KEY_ESCAPE:
			if _escape():
				get_viewport().set_input_as_handled()
		KEY_O:
			_open_category("Órdenes" if _open_cat != "Órdenes" else "")
		KEY_Z:
			_open_category("Zonas" if _open_cat != "Zonas" else "")
		KEY_B:
			_open_category("Construir" if _open_cat != "Construir" else "")
		KEY_T:
			_toggle_big(_work_panel)
		KEY_I:
			_toggle_big(_research_panel)
		KEY_R:
			_toggle_big(_rel_panel)
		KEY_L:
			_toggle_big(_journal_panel)
		KEY_E:
			_toggle_possess()
		KEY_F5:
			if sim != null:
				_save_game("%s/rapido.sav" % SAVE_DIR)
		KEY_SPACE:
			var speed := int(client.state.get("speed", 1))
			Net.send_command(SimCommands.set_speed(0 if speed > 0 else _last_speed))
		KEY_1, KEY_2, KEY_3:
			Net.send_command(SimCommands.set_speed((event as InputEventKey).keycode - KEY_0))


var _alert_keys := ""


func _refresh_alerts() -> void:
	if _alert_box == null:
		return
	var items := []
	for p: Dictionary in client.pawns.values():
		if p.get("dead", false):
			items.append(["skull", "%s murió" % p["name"], UITheme.TEXT_MUTED])
		elif p.get("downed", false):
			items.append(["downed", "%s está caído y necesita ayuda" % p["name"], UITheme.WARN])
		elif p.get("bleeding", false):
			items.append(["blood", "%s se está desangrando" % p["name"], UITheme.BAD])
	var keys := str(items)
	if keys == _alert_keys:
		return
	_alert_keys = keys
	for c in _alert_box.get_children():
		_alert_box.remove_child(c)
		c.queue_free()
	for it in items:
		_alert_box.add_child(_card(it[0], it[1], it[2]))


## Menú principal: arte de fondo, nombre, partida nueva, cargar, unirse y salir.
func _build_menu() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	var bg := ColorRect.new()
	bg.color = Color("120e0c")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(bg)
	if ResourceLoader.exists("res://assets/art/menu_bg.png"):
		var art := TextureRect.new()
		art.texture = load("res://assets/art/menu_bg.png")
		art.set_anchors_preset(Control.PRESET_FULL_RECT)
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		layer.add_child(art)
		var tw := art.create_tween().set_loops()
		art.resized.connect(func(): art.pivot_offset = art.size / 2.0)
		tw.tween_property(art, "scale", Vector2(1.06, 1.06), 18.0).set_trans(Tween.TRANS_SINE)
		tw.tween_property(art, "scale", Vector2.ONE, 18.0).set_trans(Tween.TRANS_SINE)
	var shade := TextureRect.new()
	var grad := GradientTexture2D.new()
	var g := Gradient.new()
	g.set_color(0, Color(0.07, 0.05, 0.04, 0.92))
	g.set_color(1, Color(0.07, 0.05, 0.04, 0.0))
	grad.gradient = g
	grad.fill_from = Vector2(0, 0)
	grad.fill_to = Vector2(0.75, 0)
	shade.texture = grad
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	layer.add_child(shade)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	margin.add_theme_constant_override("margin_left", 70)
	margin.add_theme_constant_override("margin_top", 60)
	layer.add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	margin.add_child(col)
	var title := Label.new()
	title.text = "SIMWORLD"
	title.add_theme_font_override("font", UITheme.make_font(800, 100))
	title.add_theme_font_size_override("font_size", 64)
	title.add_theme_color_override("font_color", UITheme.TITLE)
	title.add_theme_color_override("font_outline_color", Color("241c1c"))
	title.add_theme_constant_override("outline_size", 10)
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	title.add_theme_constant_override("shadow_offset_y", 5)
	col.add_child(title)
	var sub := Label.new()
	sub.text = "Una colonia, un planeta que no perdona"
	sub.add_theme_font_size_override("font_size", 17)
	sub.add_theme_color_override("font_color", UITheme.TEXT)
	sub.add_theme_color_override("font_outline_color", Color("120e0c"))
	sub.add_theme_constant_override("outline_size", 5)
	col.add_child(sub)
	var panel := PanelContainer.new()
	col.add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(360, 0)
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	var name_edit := LineEdit.new()
	name_edit.placeholder_text = "Tu nombre"
	name_edit.text = Net.local_name if Net.local_name != "Jugador" else ""
	box.add_child(name_edit)
	var close_menu := func():
		Sfx.ui_click()
		Net.local_name = name_edit.text.strip_edges() if name_edit.text.strip_edges() != "" else "Jugador"
		var tw := layer.create_tween()
		for c in layer.get_children():
			if c is CanvasItem:
				tw.parallel().tween_property(c, "modulate:a", 0.0, 0.5)
		tw.tween_callback(layer.queue_free)
		_menu.hide()
	var new_btn := Button.new()
	new_btn.text = "Partida nueva"
	new_btn.icon = Art.ui_icon("fogata")
	new_btn.custom_minimum_size = Vector2(0, 40)
	new_btn.add_theme_font_override("font", UITheme.font_bold)
	new_btn.add_theme_font_size_override("font_size", 17)
	new_btn.pressed.connect(func():
		args["kit"] = true
		close_menu.call()
		_start_server())
	box.add_child(new_btn)
	var saves := _list_saves()
	if not saves.is_empty():
		box.add_child(UITheme.section("Cargar partida"))
		for path in saves.slice(0, 5):
			var b := Button.new()
			b.text = String(path).get_file().get_basename().replace("_", " ")
			b.icon = Art.ui_icon("save")
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.pressed.connect(func():
				args["load"] = path
				close_menu.call()
				_start_server())
			box.add_child(b)
	box.add_child(UITheme.section("Jugar con amigos"))
	var join_row := HBoxContainer.new()
	var addr := LineEdit.new()
	addr.text = "127.0.0.1"
	addr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_row.add_child(addr)
	var join_btn := Button.new()
	join_btn.text = "Unirse"
	join_btn.pressed.connect(func():
		close_menu.call()
		var parts := addr.text.strip_edges().split(":")
		Net.join(parts[0], int(parts[1]) if parts.size() > 1 else Net.DEFAULT_PORT))
	join_row.add_child(join_btn)
	box.add_child(join_row)
	var hint := Label.new()
	hint.text = "Uno crea la partida y los demás se unen con su IP (puerto %d)." % Net.DEFAULT_PORT
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD
	hint.custom_minimum_size = Vector2(360, 0)
	hint.theme_type_variation = "MutedLabel"
	box.add_child(hint)
	box.add_child(HSeparator.new())
	var quit_btn := Button.new()
	quit_btn.text = "Salir"
	quit_btn.pressed.connect(func(): get_tree().quit(0))
	box.add_child(quit_btn)
	Sfx.set_music("day")
	# Entrada suave.
	# (Se desliza el margen y no la columna: el contenedor pisa la posición de sus hijos.)
	col.modulate.a = 0.0
	var tw2 := col.create_tween().set_parallel(true)
	tw2.tween_property(col, "modulate:a", 1.0, 0.8)
	tw2.tween_method(func(v: int): margin.add_theme_constant_override("margin_left", v), 40, 70, 0.8) 		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## Partidas guardadas, la más nueva primero.
func _list_saves() -> Array:
	var out := []
	var dir := DirAccess.open(SAVE_DIR)
	if dir == null:
		return out
	for f in dir.get_files():
		if f.get_extension() == "sav":
			out.append("%s/%s" % [SAVE_DIR, f])
	out.sort_custom(func(a, b): return FileAccess.get_modified_time(a) > FileAccess.get_modified_time(b))
	return out


func _on_status_changed(text: String) -> void:
	if _status_label:
		_status_label.text = text


func _show_time(state: Dictionary) -> void:
	if _time_label:
		_time_label.text = "%s   ·   %.0f °C" % [TimeOfDaySystem.format_time(state), state.get("temp_outdoor", 0.0)]
		var h := int(state.get("minute_of_day", 720)) / 60
		_day_icon.texture = Art.ui_icon("sun" if h >= 6 and h < 19 else "moon")
