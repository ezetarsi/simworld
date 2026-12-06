class_name WorldGen
extends RefCounted
## Generación del mapa a partir de la semilla. Corre solo en el servidor:
## los clientes reciben el mapa ya hecho, así no dependemos de que el ruido
## dé exactamente lo mismo en todas las máquinas.

const WATER_LEVEL := -0.42
const SAND_LEVEL := -0.34
const ROCK_FLOOR_LEVEL := 0.40
const MOUNTAIN_LEVEL := 0.48


static func generate(world_seed: int, w: int, h: int) -> WorldMap:
	var map := WorldMap.new(w, h)
	var rng := SimRng.derive(world_seed, "worldgen")

	var elevation := FastNoiseLite.new()
	elevation.seed = world_seed
	elevation.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	elevation.frequency = 0.035
	elevation.fractal_octaves = 4

	var moisture := FastNoiseLite.new()
	moisture.seed = world_seed + 7919
	moisture.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	moisture.frequency = 0.025
	moisture.fractal_octaves = 2

	for y in h:
		for x in w:
			var c := Vector2i(x, y)
			var e := elevation.get_noise_2d(x, y)
			var m := moisture.get_noise_2d(x, y)
			var roll := rng.randf()  # siempre una tirada por celda: el orden no cambia
			if e < WATER_LEVEL:
				map.set_terrain(c, WorldMap.Terrain.WATER)
			elif e < SAND_LEVEL:
				map.set_terrain(c, WorldMap.Terrain.SAND)
			elif e > MOUNTAIN_LEVEL:
				map.set_terrain(c, WorldMap.Terrain.ROCK_FLOOR)
				map.set_feature(c, WorldMap.Feature.ROCK)
			elif e > ROCK_FLOOR_LEVEL:
				map.set_terrain(c, WorldMap.Terrain.ROCK_FLOOR)
				if roll < 0.15:
					map.set_feature(c, WorldMap.Feature.ROCK)
			else:
				var forest := m > 0.05  # bioma bosque: más húmedo y con más árboles
				map.set_terrain(c, WorldMap.Terrain.SOIL if forest else WorldMap.Terrain.GRASS)
				var tree_chance := 0.22 if forest else 0.03
				if roll < tree_chance:
					map.set_feature(c, WorldMap.Feature.TREE)
				elif roll < tree_chance + 0.025:
					map.set_feature(c, WorldMap.Feature.BERRY_BUSH)
				elif roll < tree_chance + 0.03:
					map.set_feature(c, WorldMap.Feature.ROCK)
	return map
