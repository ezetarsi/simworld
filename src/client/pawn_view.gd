class_name PawnView
extends Node2D
## Dibujo provisional de un colono, con su nombre. Se desliza suave hacia la
## posición que manda el servidor.

const SMOOTHING := 14.0
const COLORS := [Color("e0a458"), Color("7fb7be"), Color("d16d6d"), Color("a28bd4"), Color("c9d16d")]

var pawn_id: int
var target: Vector2
var selected: bool = false:
	set(v):
		selected = v
		queue_redraw()

var _label: Label


func setup(id: int, pawn_name: String, world_pos: Vector2) -> void:
	pawn_id = id
	position = world_pos
	target = world_pos
	_label = Label.new()
	_label.text = pawn_name
	_label.position = Vector2(-40, -34)
	_label.size = Vector2(80, 16)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 11)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 4)
	add_child(_label)
	queue_redraw()


func _process(delta: float) -> void:
	position = position.lerp(target, 1.0 - exp(-SMOOTHING * delta))


func _draw() -> void:
	var color: Color = COLORS[pawn_id % COLORS.size()]
	if selected:
		draw_arc(Vector2.ZERO, 14, 0, TAU, 32, Color.WHITE, 2.0)
	draw_circle(Vector2(0, 3), 10, Color(0, 0, 0, 0.3))
	draw_circle(Vector2.ZERO, 10, color)
	draw_circle(Vector2(0, -4), 5, color.lightened(0.35))
