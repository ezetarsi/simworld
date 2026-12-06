class_name WorldMap
extends RefCounted
## Mapa de tiles: terreno y un "objeto" opcional por celda (árbol, roca, arbusto).
## Se guarda en arreglos de bytes para que la foto de la partida sea chica.

enum Terrain { GRASS, SOIL, SAND, WATER, ROCK_FLOOR }
enum Feature { NONE, TREE, ROCK, BERRY_BUSH }

const TERRAIN_NAMES := ["Pasto", "Tierra fértil", "Arena", "Agua", "Suelo rocoso"]
const FEATURE_NAMES := ["", "Árbol", "Roca", "Arbusto de bayas"]

var width: int = 0
var height: int = 0
var terrain := PackedByteArray()
var features := PackedByteArray()
var blocked: Dictionary = {}  # celdas tapadas por construcciones (paredes)


func _init(w: int = 0, h: int = 0) -> void:
	width = w
	height = h
	terrain.resize(w * h)
	features.resize(w * h)


func idx(c: Vector2i) -> int:
	return c.y * width + c.x


func in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < width and c.y < height


func get_terrain(c: Vector2i) -> int:
	return terrain[idx(c)]


func set_terrain(c: Vector2i, t: int) -> void:
	terrain[idx(c)] = t


func get_feature(c: Vector2i) -> int:
	return features[idx(c)]


func set_feature(c: Vector2i, f: int) -> void:
	features[idx(c)] = f


func is_passable(c: Vector2i) -> bool:
	if not in_bounds(c):
		return false
	var f := get_feature(c)
	return get_terrain(c) != Terrain.WATER and f != Feature.TREE and f != Feature.ROCK \
		and not blocked.has(c)


func move_cost(c: Vector2i) -> float:
	var cost := 1.0
	if get_terrain(c) == Terrain.SAND:
		cost = 1.3
	if get_feature(c) == Feature.BERRY_BUSH:
		cost += 0.5
	return cost


func describe(c: Vector2i) -> String:
	if not in_bounds(c):
		return ""
	var s: String = TERRAIN_NAMES[get_terrain(c)]
	var f := get_feature(c)
	if f != Feature.NONE:
		s += " · " + FEATURE_NAMES[f]
	return s


func serialize() -> Dictionary:
	return {
		"w": width,
		"h": height,
		"terrain": terrain.compress(FileAccess.COMPRESSION_DEFLATE),
		"features": features.compress(FileAccess.COMPRESSION_DEFLATE),
		"blocked": blocked.keys(),
	}


static func deserialize(d: Dictionary) -> WorldMap:
	var m := WorldMap.new(int(d["w"]), int(d["h"]))
	var size := m.width * m.height
	m.terrain = (d["terrain"] as PackedByteArray).decompress(size, FileAccess.COMPRESSION_DEFLATE)
	m.features = (d["features"] as PackedByteArray).decompress(size, FileAccess.COMPRESSION_DEFLATE)
	for c in d.get("blocked", []):
		m.blocked[c] = true
	return m
