class_name TerrainView
extends Node2D
## Dibuja todo el terreno con un shader (texturas por celda y bordes mezclados).

const SHADER := preload("res://src/client/terrain.gdshader")

var _size := Vector2.ZERO
var _ids_tex: ImageTexture


func build(map: WorldMap) -> void:
	var img := Image.create(map.width, map.height, false, Image.FORMAT_R8)
	for y in map.height:
		for x in map.width:
			img.set_pixel(x, y, Color8(map.get_terrain(Vector2i(x, y)), 0, 0))
	_ids_tex = ImageTexture.create_from_image(img)
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("ids", _ids_tex)
	mat.set_shader_parameter("atlas", Art.TERRAIN)
	mat.set_shader_parameter("map_size", Vector2(map.width, map.height))
	material = mat
	_size = Vector2(map.width, map.height) * Art.TILE
	queue_redraw()


func _draw() -> void:
	if _size != Vector2.ZERO:
		draw_rect(Rect2(Vector2.ZERO, _size), Color.WHITE)
