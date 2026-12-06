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
	add_system(animals)
	add_system(movement)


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
	layers.record = true
	animals.animal_event.connect(layers.log_event)
	health.pawn_died.connect(func(p: Pawn, cause: String): layers.log_event("Murió %s: %s" % [p.name, cause]))
	health.pawn_downed.connect(func(p: Pawn):
		# Avisamos una vez por episodio: si se levanta y vuelve a caer enseguida no repetimos.
		if tick_count - int(_downed_logged.get(p.id, -100000)) > DOWNED_NOTICE_GAP:
			layers.log_event("%s cayó y no puede levantarse" % p.name)
		_downed_logged[p.id] = tick_count)
	state["speed"] = speed
	state["players"] = players.duplicate(true)
	var gen := ColonistGen.new(defs, rng("colonists"))
	for cell in find_spawn_cells(STARTING_PAWNS):
		spawn_pawn(gen.generate(), cell)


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
