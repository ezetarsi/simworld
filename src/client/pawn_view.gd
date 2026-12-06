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
var _downed := false
var _dead := false
var _bleeding := false
var _owner_color := Color(0, 0, 0, 0)  # color del jugador que lo encarna
var _base_name := ""


func setup(id: int, pawn_name: String, world_pos: Vector2) -> void:
	pawn_id = id
	position = world_pos
	target = world_pos
	_label = Label.new()
	_label.text = pawn_name
	_base_name = pawn_name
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


func set_health(downed: bool, dead: bool, bleeding: bool) -> void:
	if downed != _downed or dead != _dead or bleeding != _bleeding:
		_downed = downed
		_dead = dead
		_bleeding = bleeding
		_label.modulate = Color(0.6, 0.6, 0.6) if dead else Color.WHITE
		queue_redraw()


## Muestra quién lo encarna: anillo y nombre del jugador en su color.
func set_controller(player_name: String, color: Color) -> void:
	var c := color if player_name != "" else Color(0, 0, 0, 0)
	if c == _owner_color and (player_name == "" or _label.text.ends_with("(%s)" % player_name)):
		return
	_owner_color = c
	_label.text = _base_name if player_name == "" else "%s (%s)" % [_base_name, player_name]
	_label.position = Vector2(-60, -34)
	_label.size = Vector2(120, 16)
	_label.add_theme_color_override("font_color", color if player_name != "" else Color.WHITE)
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
	if _owner_color.a > 0:
		draw_arc(Vector2.ZERO, 17, 0, TAU, 32, _owner_color, 3.0)
	if selected:
		draw_arc(Vector2.ZERO, 14, 0, TAU, 32, Color.WHITE, 2.0)
	if _dead or _downed:
		# Tirado en el piso: cuerpo acostado; si murió, gris y con una cruz.
		var c := Color(0.45, 0.45, 0.45) if _dead else color
		draw_set_transform(Vector2(0, 4), PI / 2, Vector2(0.6, 1.2))
		draw_circle(Vector2.ZERO, 10, c)
		draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
		draw_circle(Vector2(-10, 4), 5, c.lightened(0.3))
		if _dead:
			draw_line(Vector2(-6, -4), Vector2(6, 8), Color("2b2b2b"), 2.0)
			draw_line(Vector2(6, -4), Vector2(-6, 8), Color("2b2b2b"), 2.0)
		if _bleeding:
			draw_circle(Vector2(8, 10), 4, Color(0.6, 0.05, 0.05, 0.7))
		return
	draw_circle(Vector2(0, 3), 10, Color(0, 0, 0, 0.3))
	draw_circle(Vector2.ZERO, 10, color)
	draw_circle(Vector2(0, -4), 5, color.lightened(0.35))
	if _bleeding:
		draw_circle(Vector2(-11, 8), 3, Color("c0202a"))
		draw_colored_polygon(PackedVector2Array([Vector2(-13.5, 7), Vector2(-11, 2), Vector2(-8.5, 7)]), Color("c0202a"))
	if _sleeping:
		draw_circle(Vector2.ZERO, 10, Color(0, 0, 0.1, 0.45))
		var font := ThemeDB.fallback_font
		draw_string_outline(font, Vector2(8, -10), "z", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 3, Color.BLACK)
		draw_string(font, Vector2(8, -10), "z", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("cfe3ff"))
		draw_string(font, Vector2(14, -17), "z", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("cfe3ff"))
	if _carry_color.a > 0:
		draw_rect(Rect2(Vector2(4, 0), Vector2(9, 9)), _carry_color)
		draw_rect(Rect2(Vector2(4, 0), Vector2(9, 9)), Color.BLACK, false, 1.0)
