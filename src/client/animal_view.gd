class_name AnimalView
extends Node2D
## Dibujo provisional de un animal, con barra de vida.

const SMOOTHING := 14.0

var animal_id: int
var target: Vector2
var hp: float = 1.0
var fleeing := false
var color := Color("5b4636")
var _facing := 1.0


func setup(id: int, def_id: String, world_pos: Vector2) -> void:
	animal_id = id
	position = world_pos
	target = world_pos
	color = Color(String(Defs.get_def("animals", def_id).get("color", "5b4636")))
	var l := Label.new()
	l.text = Defs.get_def("animals", def_id).get("name", def_id)
	l.position = Vector2(-40, -32)
	l.size = Vector2(80, 14)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 10)
	l.add_theme_color_override("font_color", Color("ff9a8a"))
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 3)
	add_child(l)


func _process(delta: float) -> void:
	var before := position
	position = position.lerp(target, 1.0 - exp(-SMOOTHING * delta))
	if absf(position.x - before.x) > 0.05:
		var f := signf(position.x - before.x)
		if f != _facing:
			_facing = f
			queue_redraw()


func set_state(p_hp: float, p_fleeing: bool) -> void:
	if p_hp != hp or p_fleeing != fleeing:
		hp = p_hp
		fleeing = p_fleeing
		queue_redraw()


func _draw() -> void:
	draw_set_transform(Vector2.ZERO, 0, Vector2(_facing, 1))
	draw_circle(Vector2(0, 6), 11, Color(0, 0, 0, 0.3))
	# Cuerpo, cabeza, orejas, patas y cola.
	draw_rect(Rect2(Vector2(-11, -5), Vector2(20, 10)), color)
	draw_circle(Vector2(11, -6), 6, color.lightened(0.1))
	draw_colored_polygon(PackedVector2Array([Vector2(9, -11), Vector2(12, -17), Vector2(14, -10)]), color.darkened(0.2))
	draw_circle(Vector2(14, -7), 1.5, Color("ffcc33"))
	for x in [-9, -4, 3, 7]:
		draw_line(Vector2(x, 5), Vector2(x, 11), color.darkened(0.35), 2.5)
	draw_line(Vector2(-11, -3), Vector2(-18, -9), color.darkened(0.2), 3)
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
	draw_rect(Rect2(Vector2(-12, -22), Vector2(24, 3)), Color(0, 0, 0, 0.6))
	draw_rect(Rect2(Vector2(-12, -22), Vector2(24 * hp, 3)), Color("e05a4f") if not fleeing else Color("e8c25a"))
