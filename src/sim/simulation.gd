class_name Simulation
extends RefCounted
## Estado completo de la partida y los sistemas que lo hacen avanzar.
## Corre solo en el servidor (o en el anfitrión). No depende de la pantalla.

signal ticked(tick_count: int)

const DEFAULT_MAP_SIZE := Vector2i(100, 100)
const STARTING_PAWNS := 3

var world_seed: int
var tick_count: int = 0
var start_minute: int = TimeOfDaySystem.START_MINUTE
var state: Dictionary = {}
var systems: Array[SimSystem] = []
var map: WorldMap
var pathfinder := Pathfinder.new()
var pawns: Dictionary = {}  # id -> Pawn, en orden de creación
var movement := MovementSystem.new()
var jobs := JobSystem.new()
var needs := NeedsSystem.new()
var health := HealthSystem.new()
var animals := AnimalSystem.new()
var director := DirectorSystem.new()
var social := SocialSystem.new()
var chronicle := ChronicleSystem.new()
var layers: WorldLayers
var defs  # base de definiciones (Defs en el juego)
var speed: int = 1  # velocidad compartida (0 = pausa); la elige cualquier jugador
var players: Dictionary = {}  # peer -> {"name", "color"}: para mostrar quién encarna a quién

const PLAYER_COLORS := ["4fc3f7", "ffb74d", "81c784", "f06292", "ba68c8", "fff176"]

var _rngs: Dictionary = {}
var _next_pawn_id: int = 1
var _pending_commands: Array[Dictionary] = []


func _init(p_seed: int) -> void:
	world_seed = p_seed
	add_system(TimeOfDaySystem.new())
	add_system(health)
	add_system(needs)
	add_system(jobs)
	add_system(director)
	add_system(animals)
	add_system(social)
	add_system(movement)
	add_system(chronicle)  # último: anota lo que cambió en este minuto


func add_system(system: SimSystem) -> void:
	systems.append(system)
	system.setup(self)


func rng(stream_name: String) -> RandomNumberGenerator:
	if not _rngs.has(stream_name):
		_rngs[stream_name] = SimRng.derive(world_seed, stream_name)
	return _rngs[stream_name]


## Arma el mundo y los colonos iniciales. `defs` es la base de definiciones
## (el autoload Defs en el juego, una instancia propia en las pruebas).
const DOWNED_NOTICE_GAP := 360
var _downed_logged: Dictionary = {}


func new_game(p_defs, size: Vector2i = DEFAULT_MAP_SIZE) -> void:
	defs = p_defs
	map = WorldGen.generate(world_seed, size.x, size.y)
	pathfinder.build(map)
	layers = WorldLayers.new(map)
	_wire_events()
	state["speed"] = speed
	state["players"] = players.duplicate(true)
	var gen := ColonistGen.new(defs, rng("colonists"))
	for cell in find_spawn_cells(STARTING_PAWNS):
		spawn_pawn(gen.generate(), cell)


## Colono que llega a mitad de partida (evento): se avisa a los clientes.
func add_colonist(bio: Dictionary, cell: Vector2i) -> Pawn:
	var p := spawn_pawn(bio, cell)
	layers.log_new_pawn(p.to_dict())
	return p


func spawn_pawn(bio: Dictionary, cell: Vector2i) -> Pawn:
	var p := Pawn.new()
	p.id = _next_pawn_id
	_next_pawn_id += 1
	p.bio = bio
	p.name = String(bio.get("first_name", "Colono %d" % p.id))
	p.cell = cell
	p.priorities = JobSystem.default_priorities(defs, bio)
	pawns[p.id] = p
	return p


## Celdas caminables cerca del centro, buscando en espiral.
func find_spawn_cells(count: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var center := Vector2i(map.width / 2, map.height / 2)
	var max_r := maxi(map.width, map.height)
	for r in max_r:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var c := center + Vector2i(dx, dy)
				if pathfinder.is_walkable(c) and not out.has(c):
					out.append(c)
					if out.size() >= count:
						return out
	return out


## Valida y encola una orden. Devuelve "" si se aceptó, o el motivo del rechazo.
func queue_command(cmd: Dictionary, peer_id: int) -> String:
	var reason := SimCommands.validate(self, cmd, peer_id)
	if reason == "":
		cmd["peer"] = peer_id
		_pending_commands.append(cmd)
	return reason


func _wire_events() -> void:
	layers.record = true
	animals.animal_event.connect(layers.log_event)
	health.pawn_died.connect(func(p: Pawn, cause: String): layers.log_event("Murió %s: %s" % [p.name, cause]))
	health.pawn_downed.connect(func(p: Pawn):
		# Avisamos una vez por episodio: si se levanta y vuelve a caer enseguida no repetimos.
		if tick_count - int(_downed_logged.get(p.id, -100000)) > DOWNED_NOTICE_GAP:
			layers.log_event("%s cayó y no puede levantarse" % p.name)
		_downed_logged[p.id] = tick_count)


# --- Guardar y cargar ---

const SAVE_VERSION := 1


## Todo lo necesario para seguir la partida igual: la foto más los contadores
## internos y el estado de cada generador al azar.
func save_data() -> Dictionary:
	var d := snapshot()
	d["save_version"] = SAVE_VERSION
	d["next_pawn_id"] = _next_pawn_id
	d["next_wound_id"] = health._next_wound_id
	d["next_animal_id"] = animals._next_id
	d["director"] = director.save()
	var rngs := {}
	for k in _rngs:
		rngs[k] = [_rngs[k].seed, _rngs[k].state]
	d["rngs"] = rngs
	return d


static func from_save(d: Dictionary, p_defs) -> Simulation:
	var sim := Simulation.new(int(d["seed"]))
	sim.defs = p_defs
	sim.tick_count = int(d["tick"])
	sim.start_minute = int(d.get("start_minute", TimeOfDaySystem.START_MINUTE))
	sim.state = d.get("state", {}).duplicate(true)
	sim.speed = int(d.get("speed", 1))
	sim.state["speed"] = sim.speed
	sim.players = {}
	sim.state["players"] = {}
	sim.map = WorldMap.deserialize(d["map"])
	sim.pathfinder.build(sim.map)
	sim.layers = WorldLayers.new(sim.map)
	sim.layers.load_from(d.get("layers", {}))
	sim._wire_events()
	for pd in d.get("pawns", []):
		var p := Pawn.from_dict(pd)
		# Las reservas de trabajo no se guardan: cada uno vuelve a decidir qué hacer.
		if not p.carry.is_empty():
			JobSystem.place_item_near(sim, p.cell, p.carry["def"], int(p.carry["count"]))
			p.carry = {}
		p.job = {}
		p.path.clear()
		p.progress = 0.0
		p.forced = false
		p.sleeping = false
		p.controller = 0
		sim.pawns[p.id] = p
	for ad in d.get("animals", []):
		var a := Animal.from_dict(ad)
		sim.animals.animals[a.id] = a
	sim._next_pawn_id = int(d.get("next_pawn_id", sim.pawns.size() + 1))
	sim.health._next_wound_id = int(d.get("next_wound_id", 1))
	sim.animals._next_id = int(d.get("next_animal_id", 1))
	sim.director.load_state(d.get("director", {}))
	for k in d.get("rngs", {}):
		var r := RandomNumberGenerator.new()
		r.seed = d["rngs"][k][0]
		r.state = d["rngs"][k][1]
		sim._rngs[k] = r
	sim.layers.take_changes()  # lo que se movió al cargar ya está en la foto
	return sim


func save_to_file(path: String) -> Error:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return FileAccess.get_open_error()
	f.store_var(save_data())
	f.close()
	return OK


static func load_from_file(path: String, p_defs) -> Simulation:
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return null
	var d = f.get_var()
	f.close()
	if typeof(d) != TYPE_DICTIONARY or int(d.get("save_version", 0)) != SAVE_VERSION:
		return null
	return from_save(d, p_defs)


func add_player(peer_id: int, player_name: String) -> void:
	var used := players.values().map(func(p): return p["color"])
	var color: String = PLAYER_COLORS[players.size() % PLAYER_COLORS.size()]
	for c in PLAYER_COLORS:
		if not c in used:
			color = c
			break
	players[peer_id] = {"name": player_name, "color": color}
	state["players"] = players.duplicate(true)


func remove_player(peer_id: int) -> void:
	release_peer(peer_id)
	players.erase(peer_id)
	state["players"] = players.duplicate(true)


func player_name(peer_id: int) -> String:
	return String(players.get(peer_id, {}).get("name", "Jugador %d" % peer_id))


## Devuelve el colono que encarna ese jugador, o null.
func pawn_of(peer_id: int) -> Pawn:
	for p: Pawn in pawns.values():
		if p.controller == peer_id:
			return p
	return null


func release_peer(peer_id: int) -> void:
	var p := pawn_of(peer_id)
	if p != null:
		p.controller = 0
		p.dirty = true
		layers.log_event("%s vuelve a manejarse solo" % p.name)


## En pausa no corre el tiempo, pero las órdenes se aplican igual (así se
## puede despausar, encarnar o marcar trabajo con el juego quieto).
func apply_pending() -> void:
	var cmds := _pending_commands.duplicate()
	_pending_commands.clear()
	for cmd in cmds:
		SimCommands.apply(self, cmd)


func step() -> void:
	tick_count += 1
	apply_pending()
	for system in systems:
		system.tick(self)
	ticked.emit(tick_count)


## Cambios de los colonos desde la última llamada (para mandar a los clientes).
## Con everything=true manda todos: los cambios viajan por un canal no
## confiable, así que cada tanto mandamos el estado completo para corregir
## cualquier paquete perdido.
func collect_pawn_changes(everything: bool = false) -> Array:
	var out := []
	for pawn: Pawn in pawns.values():
		if pawn.dirty or everything:
			out.append(pawn.to_sync())
			pawn.dirty = false
	return out


## Cambios del mundo (objetos, órdenes, construcciones) desde la última llamada.
func collect_world_changes() -> Array:
	return layers.take_changes() if layers else []


func collect_pawn_status() -> Array:
	var out := []
	for pawn: Pawn in pawns.values():
		out.append(pawn.to_status())
	return out


func snapshot() -> Dictionary:
	## Foto completa para guardado y para jugadores que entran a mitad de partida.
	var pawn_list := []
	for pawn: Pawn in pawns.values():
		pawn_list.append(pawn.to_dict())
	return {
		"version": 7,
		"speed": speed,
		"seed": world_seed,
		"tick": tick_count,
		"start_minute": start_minute,
		"state": state.duplicate(true),
		"map": map.serialize() if map else {},
		"layers": layers.serialize() if layers else {},
		"pawns": pawn_list,
		"animals": animals.animals.values().map(func(a): return a.to_dict()),
	}
