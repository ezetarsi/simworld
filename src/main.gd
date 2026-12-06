extends Node
## Punto de entrada. Según los argumentos arranca como:
##   servidor dedicado:  godot --headless -- --server [--port=24680] [--seed=123] [--quit-after-ticks=N]
##   anfitrión:          godot -- --host
##   cliente:            godot -- --connect=127.0.0.1 [--name=Eze]
## Para pruebas automáticas: --quit-after-seconds=N cierra solo.
## Sin argumentos y con pantalla, muestra un menú mínimo.

const LOG_EVERY_TICKS := 100  # 5 segundos a x1
const SYNC_EVERY_TICKS := 4   # 5 veces por segundo a x1

var args: Dictionary = {}
var sim: Simulation
var clock := SimClock.new()
var quit_after_ticks: int = -1

var _status_label: Label
var _time_label: Label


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
	Net.tick_received.connect(_on_tick_received)

	if args.has("quit-after-seconds"):
		get_tree().create_timer(float(args["quit-after-seconds"])).timeout.connect(
			func():
				Log.info("main", "Tiempo cumplido, cerrando OK")
				get_tree().quit(0))

	var headless := DisplayServer.get_name() == "headless"
	if args.has("server") or (headless and not args.has("connect")):
		_start_server()
	elif args.has("host"):
		_build_ui()
		_start_server()
	elif args.has("connect"):
		_build_ui()
		Net.join(String(args["connect"]), int(args.get("port", Net.DEFAULT_PORT)))
	else:
		_build_ui()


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


func _start_server() -> void:
	var seed_value := int(args.get("seed", Time.get_unix_time_from_system()))
	quit_after_ticks = int(args.get("quit-after-ticks", -1))
	sim = Simulation.new(seed_value)
	Log.info("sim", "Partida nueva con semilla %d" % seed_value)
	var err := Net.host(int(args.get("port", Net.DEFAULT_PORT)))
	if err != OK and DisplayServer.get_name() == "headless":
		get_tree().quit(1)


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
		Net.broadcast_tick(t, sim.state)
		_show_time(sim.state)
	if quit_after_ticks > 0 and t >= quit_after_ticks:
		Log.info("main", "Llegó a %d ticks, cerrando OK" % t)
		get_tree().quit(0)


func _on_player_joined(peer_id: int, _player_name: String) -> void:
	if sim != null:
		Net.send_snapshot(peer_id, sim.snapshot())


func _on_tick_received(tick_count: int, state: Dictionary) -> void:
	_show_time(state)
	if tick_count % LOG_EVERY_TICKS == 0:
		Log.info("cliente", "tick %d recibido | %s" % [tick_count, TimeOfDaySystem.format_time(state)])


# --- Interfaz mínima (solo con pantalla) ---

func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var box := VBoxContainer.new()
	box.position = Vector2(24, 24)
	layer.add_child(box)

	var title := Label.new()
	title.text = "Simworld (prototipo)"
	box.add_child(title)
	_status_label = Label.new()
	_status_label.text = "Sin conexión"
	box.add_child(_status_label)
	_time_label = Label.new()
	box.add_child(_time_label)

	if not (args.has("host") or args.has("connect")):
		var host_btn := Button.new()
		host_btn.text = "Crear partida"
		host_btn.pressed.connect(func(): _start_server())
		box.add_child(host_btn)
		var addr := LineEdit.new()
		addr.text = "127.0.0.1"
		box.add_child(addr)
		var join_btn := Button.new()
		join_btn.text = "Unirse"
		join_btn.pressed.connect(func(): Net.join(addr.text))
		box.add_child(join_btn)


func _on_status_changed(text: String) -> void:
	if _status_label:
		_status_label.text = text


func _show_time(state: Dictionary) -> void:
	if _time_label:
		_time_label.text = TimeOfDaySystem.format_time(state)
