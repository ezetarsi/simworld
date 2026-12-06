class_name TileArt
extends RefCounted
## Arte provisional generado por código: un atlas de 32x32 por tile.
## Columnas 0..4 = terreno, 5..7 = objetos (árbol, roca, arbusto).

const TILE := 32
const TERRAIN_COLORS := [
	Color("6f9a4a"),  # pasto
	Color("5d4a33"),  # tierra fértil
	Color("d8c58f"),  # arena
	Color("3f6f9e"),  # agua
	Color("7d7a75"),  # suelo rocoso
]
const FEATURE_COLUMN := 4  # columna = FEATURE_COLUMN + Feature


static func build_tileset() -> TileSet:
	var img := Image.create(TILE * 8, TILE, false, Image.FORMAT_RGBA8)
	for t in TERRAIN_COLORS.size():
		_paint_ground(img, t, TERRAIN_COLORS[t])
	_paint_tree(img, FEATURE_COLUMN + WorldMap.Feature.TREE)
	_paint_rock(img, FEATURE_COLUMN + WorldMap.Feature.ROCK)
	_paint_bush(img, FEATURE_COLUMN + WorldMap.Feature.BERRY_BUSH)

	var source := TileSetAtlasSource.new()
	source.texture = ImageTexture.create_from_image(img)
	source.texture_region_size = Vector2i(TILE, TILE)
	for col in 8:
		source.create_tile(Vector2i(col, 0))
	var ts := TileSet.new()
	ts.tile_size = Vector2i(TILE, TILE)
	ts.add_source(source, 0)
	return ts


static func _noise(x: int, y: int, salt: int) -> float:
	return float(hash(Vector3i(x, y, salt)) % 1000) / 1000.0


static func _paint_ground(img: Image, col: int, base: Color) -> void:
	for y in TILE:
		for x in TILE:
			var n := _noise(x, y, col) * 0.12 - 0.06
			img.set_pixel(col * TILE + x, y, base.lightened(n) if n > 0 else base.darkened(-n))


static func _disc(img: Image, col: int, center: Vector2, radius: float, color: Color) -> void:
	for y in TILE:
		for x in TILE:
			if Vector2(x + 0.5, y + 0.5).distance_to(center) <= radius:
				img.set_pixel(col * TILE + x, y, color)


static func _paint_tree(img: Image, col: int) -> void:
	_disc(img, col, Vector2(16, 18), 13, Color(0, 0, 0, 0.25))
	_disc(img, col, Vector2(16, 15), 12, Color("2f5d2b"))
	_disc(img, col, Vector2(13, 12), 6, Color("3f7a36"))


static func _paint_rock(img: Image, col: int) -> void:
	_disc(img, col, Vector2(16, 18), 13, Color("55524e"))
	_disc(img, col, Vector2(14, 15), 10, Color("8a8681"))
	_disc(img, col, Vector2(11, 12), 4, Color("a7a39d"))


static func _paint_bush(img: Image, col: int) -> void:
	_disc(img, col, Vector2(16, 17), 9, Color("3d6b30"))
	for p in [Vector2(12, 14), Vector2(19, 15), Vector2(15, 20), Vector2(20, 20)]:
		_disc(img, col, p, 1.8, Color("b3263a"))
