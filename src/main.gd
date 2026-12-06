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
##   --possess-first         (anfitrión) arranca encarnando al primer colono
##   --select-wounded        antes de la captura elige al colono más herido y centra la cámara
##   --predator-at=N         (anfitrión o servidor) suelta un rastrero en el tick N

const LOG_EVERY_TICKS := 100  # 5 segundos a x1
const SYNC_EVERY_TICKS := 2   # 10 veces por segundo a x1
const FULL_SYNC_EVERY_TICKS := 20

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
	sim = Simulation.new(seed_value)
	if args.has("start-hour"):
		sim.start_minute = clampi(int(args["start-hour"]), 0, 23) * 60
	var t0 := Time.get_ticks_msec()
	sim.new_game(Defs)
	Log.info("sim", "Partida nueva con semilla %d: mapa %dx%d y %d colonos en %d ms" % [
		seed_value, sim.map.width, sim.map.height, sim.pawns.size(), Time.get_ticks_msec() - t0])
	sim.speed = clampi(int(args.get("speed", 1)), 0, 3)
	sim.state["speed"] = sim.speed
	clock.speed = maxi(sim.speed, 1)
	sim.movement.pawn_arrived.connect(func(p: Pawn):
		if p.forced:
			Log.info("sim", "%s llegó a %s" % [p.name, p.cell]))
	sim.jobs.job_done.connect(func(p: Pawn, job: Dictionary):
		var where: Vector2i = job.get("target", job.get("dest", p.cell))
		Log.info("trabajo", "%s terminó: %s en %s" % [p.name, JobSystem.label(job), where]))
	if args.has("demo"):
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
		if args.has("test-work"):
			_start_test_work()
		if args.has("show-work"):
			_work_panel.show()
		if args.has("possess-first"):
			Net.send_command(SimCommands.possess(sim.pawns.keys()[0]))
		if args.has("test-possess"):
			_start_test_possess()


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
	if args.has("predator-at") and t == int(args["predator-at"]):
		Log.info("main", "Suelto un rastrero (--predator-at)")
		sim.queue_command(SimCommands.spawn_animal("rastrero"), 1)
	if quit_after_ticks > 0 and t >= quit_after_ticks:
		Log.info("main", "Llegó a %d ticks, cerrando OK" % t)
		get_tree().quit(0)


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


# --- Interfaz mínima ---

func _build_ui() -> void:
	view = WorldView.new()
	add_child(view)
	view.setup(client)

	var layer := CanvasLayer.new()
	add_child(layer)
	var box := VBoxContainer.new()
	box.position = Vector2(16, 12)
	layer.add_child(box)
	_status_label = Label.new()
	_status_label.text = "Sin conexión"
	box.add_child(_status_label)
	_time_label = Label.new()
	box.add_child(_time_label)
	_hover_label = Label.new()
	box.add_child(_hover_label)
	var help := Label.new()
	help.text = "WASD: cámara (encarnado: caminar) · Rueda: zoom · Clic izq.: elegir · Clic der.: mandar / actuar · E: encarnar o soltar · Espacio: pausa · 1-3: velocidad"
	help.add_theme_font_size_override("font_size", 12)
	box.add_child(help)
	for l in [_status_label, _time_label, _hover_label, help]:
		l.add_theme_color_override("font_outline_color", Color.BLACK)
		l.add_theme_constant_override("outline_size", 4)
	_menu = VBoxContainer.new()
	box.add_child(_menu)
	_sheet = ColonistSheet.new()
	_sheet.anchor_left = 1.0
	_sheet.anchor_right = 1.0
	_sheet.offset_left = -ColonistSheet.WIDTH - 12
	_sheet.offset_top = 12
	layer.add_child(_sheet)
	_build_toolbar(layer)
	_work_panel = WorkPanel.new()
	_work_panel.setup(client)
	_work_panel.position = Vector2(16, 140)
	layer.add_child(_work_panel)
	view.selection_changed.connect(func(id: int):
		_sheet.show_colonist(client.pawns.get(id, {})))
	_build_alerts(layer)
	_build_modes(layer)
	var refresh := Timer.new()
	refresh.wait_time = 0.5
	refresh.autostart = true
	refresh.timeout.connect(func():
		_refresh_alerts()
		_refresh_players()
		if view.selected_id != -1 and _sheet.visible:
			_sheet.show_colonist(client.pawns.get(view.selected_id, {})))
	add_child(refresh)
	view.hovered_cell_changed.connect(func(c: Vector2i):
		_hover_label.text = "%s %s" % [c, client.map.describe(c)] if client.map else "")


const TOOLBAR := [
	["select", "Seleccionar"], ["cut", "Talar"], ["mine", "Minar"], ["harvest", "Recolectar"],
	["cancel", "Cancelar"], ["stockpile", "Almacén"], ["unstockpile", "Quitar almacén"],
	["pared", "Pared"], ["puerta", "Puerta"], ["cama", "Cama"], ["fogata", "Fogata"],
]


func _build_toolbar(layer: CanvasLayer) -> void:
	var bar := HBoxContainer.new()
	bar.anchor_top = 1.0
	bar.anchor_bottom = 1.0
	bar.offset_top = -44
	bar.offset_left = 12
	bar.add_theme_constant_override("separation", 4)
	layer.add_child(bar)
	var group := ButtonGroup.new()
	for t in TOOLBAR:
		var b := Button.new()
		b.text = t[1]
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = t[0] == "select"
		b.focus_mode = Control.FOCUS_NONE
		var tool_id: String = t[0]
		b.pressed.connect(func(): view.set_tool(tool_id))
		bar.add_child(b)
		_tool_buttons[tool_id] = b
	view.tool_changed.connect(func(t: String):
		if _tool_buttons.has(t):
			_tool_buttons[t].button_pressed = true)
	var work_btn := Button.new()
	work_btn.text = "Trabajos"
	work_btn.toggle_mode = true
	work_btn.focus_mode = Control.FOCUS_NONE
	work_btn.toggled.connect(func(on: bool): _work_panel.visible = on)
	bar.add_child(work_btn)
	var pred_btn := Button.new()
	pred_btn.text = "Rastrero (prueba)"
	pred_btn.focus_mode = Control.FOCUS_NONE
	pred_btn.pressed.connect(func(): Net.send_command(SimCommands.spawn_animal("rastrero")))
	bar.add_child(pred_btn)


## Alertas fijas (sangrando, caído, muerto) y últimos sucesos, abajo a la izquierda sobre la barra.
func _build_alerts(layer: CanvasLayer) -> void:
	var box := VBoxContainer.new()
	box.anchor_top = 1.0
	box.anchor_bottom = 1.0
	box.offset_left = 12
	box.offset_top = -240
	box.offset_bottom = -52
	box.custom_minimum_size = Vector2(420, 0)
	box.alignment = BoxContainer.ALIGNMENT_END
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(box)
	_events_label = Label.new()
	_events_label.add_theme_font_size_override("font_size", 13)
	_events_label.add_theme_color_override("font_color", Color(0.9, 0.88, 0.8))
	_events_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_events_label.add_theme_constant_override("outline_size", 4)
	box.add_child(_events_label)
	_alerts_label = RichTextLabel.new()
	_alerts_label.bbcode_enabled = true
	_alerts_label.fit_content = true
	_alerts_label.scroll_active = false
	_alerts_label.custom_minimum_size = Vector2(420, 0)
	_alerts_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_alerts_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_alerts_label.add_theme_constant_override("outline_size", 4)
	box.add_child(_alerts_label)
	client.layers.event_logged.connect(func(_t: String): _refresh_alerts())


## Modo (Supervisor / Encarnado), velocidad compartida y lista de jugadores, arriba al centro.
func _build_modes(layer: CanvasLayer) -> void:
	var top := VBoxContainer.new()
	top.anchor_left = 0.5
	top.anchor_right = 0.5
	top.offset_left = -230
	top.offset_right = 230
	top.offset_top = 8
	top.alignment = BoxContainer.ALIGNMENT_BEGIN
	layer.add_child(top)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 4)
	top.add_child(row)
	_mode_label = Label.new()
	_mode_label.text = "Supervisor"
	_mode_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_mode_label.add_theme_constant_override("outline_size", 4)
	row.add_child(_mode_label)
	_possess_btn = Button.new()
	_possess_btn.text = "Encarnar (E)"
	_possess_btn.focus_mode = Control.FOCUS_NONE
	_possess_btn.pressed.connect(_toggle_possess)
	row.add_child(_possess_btn)
	var sep := VSeparator.new()
	row.add_child(sep)
	for i in 4:
		var b := Button.new()
		b.text = ["II", "x1", "x2", "x3"][i]
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = "Pausa (Espacio)" if i == 0 else "Velocidad %d (tecla %d)" % [i, i]
		var v := i
		b.pressed.connect(func(): Net.send_command(SimCommands.set_speed(v)))
		row.add_child(b)
		_speed_buttons.append(b)
	_players_label = RichTextLabel.new()
	_players_label.bbcode_enabled = true
	_players_label.fit_content = true
	_players_label.scroll_active = false
	_players_label.custom_minimum_size = Vector2(460, 0)
	_players_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_players_label.add_theme_font_size_override("normal_font_size", 13)
	_players_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_players_label.add_theme_constant_override("outline_size", 4)
	top.add_child(_players_label)
	_toast = Label.new()
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.add_theme_color_override("font_color", Color("ff8a80"))
	_toast.add_theme_color_override("font_outline_color", Color.BLACK)
	_toast.add_theme_constant_override("outline_size", 4)
	top.add_child(_toast)
	view.possessed_changed.connect(func(id: int):
		if id == -1:
			_mode_label.text = "Supervisor"
			_possess_btn.text = "Encarnar (E)"
		else:
			_mode_label.text = "Encarnado: %s" % client.pawns[id]["name"]
			_possess_btn.text = "Soltar (E)"
		_refresh_players())


func _toggle_possess() -> void:
	if view.possessed_id != -1:
		Net.send_command(SimCommands.release())
	elif view.selected_id != -1:
		Net.send_command(SimCommands.possess(view.selected_id))
	else:
		_show_toast("Elegí un colono con clic izquierdo para encarnarlo")


func _show_toast(text: String) -> void:
	if _toast == null:
		return
	_toast.text = text
	var shown := text
	get_tree().create_timer(3.0).timeout.connect(func():
		if _toast.text == shown:
			_toast.text = "")


func _refresh_players() -> void:
	if _players_label == null:
		return
	var speed := int(client.state.get("speed", 1))
	for i in _speed_buttons.size():
		_speed_buttons[i].set_pressed_no_signal(i == speed)
	if speed > 0:
		_last_speed = speed
	var parts := []
	var players: Dictionary = client.state.get("players", {})
	for peer in players:
		var info: Dictionary = players[peer]
		var id := client.pawn_of(int(peer))
		var who := " (%s)" % client.pawns[id]["name"] if id != -1 else " (supervisa)"
		parts.append("[color=#%s]%s[/color]%s" % [info["color"], info["name"], who])
	_players_label.text = "[center]%s[/center]" % " · ".join(parts)


func _unhandled_key_input(event: InputEvent) -> void:
	if view == null or not event.pressed or (event as InputEventKey).echo:
		return
	match (event as InputEventKey).keycode:
		KEY_E:
			_toggle_possess()
		KEY_SPACE:
			var speed := int(client.state.get("speed", 1))
			Net.send_command(SimCommands.set_speed(0 if speed > 0 else _last_speed))
		KEY_1, KEY_2, KEY_3:
			Net.send_command(SimCommands.set_speed((event as InputEventKey).keycode - KEY_0))


func _refresh_alerts() -> void:
	if _alerts_label == null:
		return
	var recent: Array = client.layers.events.slice(maxi(0, client.layers.events.size() - 4))
	_events_label.text = "\n".join(recent)
	var lines := []
	for p: Dictionary in client.pawns.values():
		if p.get("dead", false):
			lines.append("[color=#9a9a9a]✝ %s murió[/color]" % p["name"])
		elif p.get("downed", false):
			lines.append("[color=#ff9040]▼ %s está caído y necesita ayuda[/color]" % p["name"])
		elif p.get("bleeding", false):
			lines.append("[color=#ff4a4a]● %s se está desangrando[/color]" % p["name"])
	_alerts_label.text = "\n".join(lines)


func _build_menu() -> void:
	var host_btn := Button.new()
	host_btn.text = "Crear partida"
	host_btn.pressed.connect(func():
		_menu.hide()
		_start_server())
	_menu.add_child(host_btn)
	var addr := LineEdit.new()
	addr.text = "127.0.0.1"
	_menu.add_child(addr)
	var join_btn := Button.new()
	join_btn.text = "Unirse"
	join_btn.pressed.connect(func():
		_menu.hide()
		Net.join(addr.text))
	_menu.add_child(join_btn)


func _on_status_changed(text: String) -> void:
	if _status_label:
		_status_label.text = text


func _show_time(state: Dictionary) -> void:
	if _time_label:
		_time_label.text = "%s · Afuera %.0f °C" % [TimeOfDaySystem.format_time(state), state.get("temp_outdoor", 0.0)]
