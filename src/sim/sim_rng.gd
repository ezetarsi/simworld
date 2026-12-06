class_name SimRng
extends RefCounted
## Generadores reproducibles: cada sistema recibe su propio generador derivado
## de la semilla de la partida, así agregar un sorteo en un sistema no cambia
## los resultados de los demás. Solo el servidor sortea.


static func derive(world_seed: int, stream_name: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([world_seed, stream_name])
	return rng
