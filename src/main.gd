extends Node
## Punto de entrada. Según los argumentos arranca como:
##   servidor dedicado:  godot --headless -- --server [--port=24680] [--seed=123] [--quit-after-ticks=N]
##   anfitrión:          godot -- --host [--seed=123]
##   cliente:            godot -- --connect=127.0.0.1 [--name=Eze]
## Sin argumentos y con pantalla, muestra un menú mínimo.
## Para pruebas automáticas:
##   --quit-after-seconds=N  cierra solo (con error si había una prueba pendiente)
##   --test-move             el cliente manda a un colono a una celda y verifica que llegue
##   --screenshot=ruta.png   guarda una captura de pantalla a los 3 segundos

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
var _test_target := Vector2i(-1, -1)
var _test_pawn: int = -1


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
	Net.command_received.connect(_on_command_received)
	client.pawns_changed.connect(_check_test_move)

	if args.has("quit-after-seconds"):
		get_tree().create_timer(float(args["quit-after-seconds"])).timeout.connect(_on_quit_timer)

	if args.has("screenshot"):
		get_tree().create_timer(3.0).timeout.connect(func():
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
	var t0 := Time.get_ticks_msec()
	sim.new_game(Defs)
	Log.info("sim", "Partida nueva con semilla %d: mapa %dx%d y %d colonos en %d ms" % [
		seed_value, sim.map.width, sim.map.height, sim.pawns.size(), Time.get_ticks_msec() - t0])
	sim.movement.pawn_arrived.connect(func(p: Pawn):
		Log.info("sim", "%s llegó a %s" % [p.name, p.cell]))
	var err := Net.host(int(args.get("port", Net.DEFAULT_PORT)))
	if err != OK and DisplayServer.get_name() == "headless":
		get_tree().quit(1)
		return
	if view != null or _status_label != null:
		# Anfitrión con pantalla: se ve a sí mismo como un cliente más.
		client.apply_snapshot(sim.snapshot())


func _process(delta: float) -> void:
	if sim == null:
		return
	for i in clock.advance(delta):
		sim.step()
		_after_tick()


func _after_tick() -> void:
	var t := sim.tick_count
	if t % LOG_EVERY_TICKS == 0:
		Log.info("sim", "tick %d | %s | jugadores %d" % [
			t, TimeOfDaySystem.format_time(sim.state), Net.players.size()])
	if t % SYNC_EVERY_TICKS == 0:
		var changes := sim.collect_pawn_changes(t % FULL_SYNC_EVERY_TICKS == 0)
		Net.broadcast_tick(t, sim.state, changes)
		client.apply_tick(t, sim.state, changes)
		_show_time(sim.state)
	if quit_after_ticks > 0 and t >= quit_after_ticks:
		Log.info("main", "Llegó a %d ticks, cerrando OK" % t)
		get_tree().quit(0)


func _on_player_joined(peer_id: int, _player_name: String) -> void:
	if sim != null:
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
	client.apply_snapshot(snap)
	Log.info("cliente", "Mapa %dx%d y %d colonos recibidos" % [
		client.map.width if client.map else 0, client.map.height if client.map else 0, client.pawns.size()])
	if args.has("test-move"):
		_start_test_move()


func _on_tick_received(tick_count: int, state: Dictionary, pawn_changes: Array) -> void:
	client.apply_tick(tick_count, state, pawn_changes)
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


func _on_quit_timer() -> void:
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
	help.text = "WASD: mover cámara · Rueda: zoom · Clic izq.: elegir colono · Clic der.: mandarlo"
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
	view.selection_changed.connect(func(id: int):
		_sheet.show_colonist(client.pawns.get(id, {}).get("bio", {})))
	view.hovered_cell_changed.connect(func(c: Vector2i):
		_hover_label.text = "%s %s" % [c, client.map.describe(c)] if client.map else "")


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
		_time_label.text = TimeOfDaySystem.format_time(state)
