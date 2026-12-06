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
		if _status:
			_status.visible = v  # el cartel de tarea solo en el elegido: así no se pisan
		queue_redraw()

var _label: Label
var _status: Label
var _carry_color := Color(0, 0, 0, 0)
var _sleeping := false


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
	_status = Label.new()
	_status.position = Vector2(-50, 12)
	_status.size = Vector2(100, 14)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.add_theme_font_size_override("font_size", 9)
	_status.add_theme_color_override("font_color", Color("d6dde4"))
	_status.add_theme_color_override("font_outline_color", Color.BLACK)
	_status.add_theme_constant_override("outline_size", 3)
	add_child(_status)
	_status.visible = selected
	queue_redraw()


func set_sleeping(v: bool) -> void:
	if v != _sleeping:
		_sleeping = v
		queue_redraw()


func set_status(job_text: String, carry: Dictionary) -> void:
	_status.text = "" if job_text == "Libre" else job_text
	var c := Color(0, 0, 0, 0)
	if not carry.is_empty():
		c = Color(String(Defs.get_def("items", carry["def"]).get("color", "ffffff")))
	if c != _carry_color:
		_carry_color = c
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
	if _sleeping:
		draw_circle(Vector2.ZERO, 10, Color(0, 0, 0.1, 0.45))
		var font := ThemeDB.fallback_font
		draw_string_outline(font, Vector2(8, -10), "z", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 3, Color.BLACK)
		draw_string(font, Vector2(8, -10), "z", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("cfe3ff"))
		draw_string(font, Vector2(14, -17), "z", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("cfe3ff"))
	if _carry_color.a > 0:
		draw_rect(Rect2(Vector2(4, 0), Vector2(9, 9)), _carry_color)
		draw_rect(Rect2(Vector2(4, 0), Vector2(9, 9)), Color.BLACK, false, 1.0)
