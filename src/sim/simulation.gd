class_name Simulation
extends RefCounted
## Estado completo de la partida y los sistemas que lo hacen avanzar.
## Corre solo en el servidor (o en el anfitrión). No depende de la pantalla.

signal ticked(tick_count: int)

var world_seed: int
var tick_count: int = 0
var state: Dictionary = {}
var systems: Array[SimSystem] = []
var _rngs: Dictionary = {}


func _init(p_seed: int) -> void:
	world_seed = p_seed
	add_system(TimeOfDaySystem.new())


func add_system(system: SimSystem) -> void:
	systems.append(system)
	system.setup(self)


func rng(stream_name: String) -> RandomNumberGenerator:
	if not _rngs.has(stream_name):
		_rngs[stream_name] = SimRng.derive(world_seed, stream_name)
	return _rngs[stream_name]


func step() -> void:
	tick_count += 1
	for system in systems:
		system.tick(self)
	ticked.emit(tick_count)


func snapshot() -> Dictionary:
	## Foto completa para guardado y para jugadores que entran a mitad de partida.
	return {
		"version": 1,
		"seed": world_seed,
		"tick": tick_count,
		"state": state.duplicate(true),
	}
