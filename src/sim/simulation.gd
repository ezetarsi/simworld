class_name Simulation
extends RefCounted
## Estado completo de la partida y los sistemas que lo hacen avanzar.
## Corre solo en el servidor (o en el anfitrión). No depende de la pantalla.

signal ticked(tick_count: int)

const DEFAULT_MAP_SIZE := Vector2i(100, 100)
const STARTING_PAWNS := 3
const PLACEHOLDER_NAMES := ["Mara", "Tobías", "Lin", "Ezra", "Noa", "Iván", "Sol", "Bruno"]

var world_seed: int
var tick_count: int = 0
var state: Dictionary = {}
var systems: Array[SimSystem] = []
var map: WorldMap
var pathfinder := Pathfinder.new()
var pawns: Dictionary = {}  # id -> Pawn, en orden de creación
var movement := MovementSystem.new()

var _rngs: Dictionary = {}
var _next_pawn_id: int = 1
var _pending_commands: Array[Dictionary] = []


func _init(p_seed: int) -> void:
	world_seed = p_seed
	add_system(TimeOfDaySystem.new())
	add_system(movement)


func add_system(system: SimSystem) -> void:
	systems.append(system)
	system.setup(self)


func rng(stream_name: String) -> RandomNumberGenerator:
	if not _rngs.has(stream_name):
		_rngs[stream_name] = SimRng.derive(world_seed, stream_name)
	return _rngs[stream_name]


## Arma el mundo y los colonos iniciales.
func new_game(size: Vector2i = DEFAULT_MAP_SIZE) -> void:
	map = WorldGen.generate(world_seed, size.x, size.y)
	pathfinder.build(map)
	var names := PLACEHOLDER_NAMES.duplicate()
	var r := rng("pawn_names")
	for cell in find_spawn_cells(STARTING_PAWNS):
		var n: String = names.pop_at(r.randi_range(0, names.size() - 1))
		spawn_pawn(n, cell)


func spawn_pawn(pawn_name: String, cell: Vector2i) -> Pawn:
	var p := Pawn.new()
	p.id = _next_pawn_id
	_next_pawn_id += 1
	p.name = pawn_name
	p.cell = cell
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
		_pending_commands.append(cmd)
	return reason


func step() -> void:
	tick_count += 1
	for cmd in _pending_commands:
		SimCommands.apply(self, cmd)
	_pending_commands.clear()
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


func snapshot() -> Dictionary:
	## Foto completa para guardado y para jugadores que entran a mitad de partida.
	var pawn_list := []
	for pawn: Pawn in pawns.values():
		pawn_list.append(pawn.to_dict())
	return {
		"version": 2,
		"seed": world_seed,
		"tick": tick_count,
		"state": state.duplicate(true),
		"map": map.serialize() if map else {},
		"pawns": pawn_list,
	}
