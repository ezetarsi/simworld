class_name PawnView
extends Node2D
## Un colono en pantalla: muñeco por capas (piel, ropa, pelo, sombrero, mochila),
## animación de caminar en cuatro direcciones, herramienta según el trabajo,
## partículas y sonidos al trabajar. Se desliza suave hacia lo que manda el servidor.

const SMOOTHING := 14.0
const WORK_TOOLS := {"Talando": "hacha", "Minando": "pico", "Construyendo": "martillo", "Cocinando": "cuchillo",
	"Investigando": "libro", "Recolectando": "bolsa", "Defendiendo": "cuchillo", "Curando": "bolsa"}
## trabajo -> [partículas, sonido, golpes por segundo]
const WORK_FX := {"Talando": ["chips", "chop", 1.2], "Minando": ["pebbles", "mine", 1.1],
	"Construyendo": ["dust", "hammer", 1.6], "Recolectando": ["leaves", "harvest", 0.8],
	"Defendiendo": ["blood", "hit", 1.4], "Cocinando": ["", "", 2.0], "Curando": ["", "", 1.0]}
const HAND := Vector2(6, 6)  # mano derecha respecto del centro del muñeco (de frente)

static var anim_speed := 1.0  # velocidad del juego (x1..x3)

var pawn_id: int
var target: Vector2
var fx_parent: Node  # donde se sueltan partículas y sonidos
var work_dir := Vector2.ZERO  # hacia dónde trabaja (celda vecina)
var selected: bool = false:
	set(v):
		selected = v
		if _status:
			_status.visible = v
		queue_redraw()

var look: Dictionary
var _rig: Node2D
var _sprites: Array = []
var _tool: Sprite2D
var _carry: Sprite2D
var _label: Label
var _status: Label
var _dir := 0
var _left := false
var _frame := 0
var _walk_t := 0.0
var _work_t := 0.0
var _job := ""
var _moving := false
var _sleeping := false
var _downed := false
var _dead := false
var _bleeding := false
var _drip_t := 0.0
var _owner_color := Color(0, 0, 0, 0)
var _base_name := ""
var _name_hud: Node2D  # nombre arriba de la cabeza, siempre del mismo tamaño en pantalla
var _status_hud: Node2D  # tarea debajo de los pies (sólo el elegido)


func setup(id: int, pawn_name: String, world_pos: Vector2, age := 30) -> void:
	pawn_id = id
	position = world_pos
	target = world_pos
	look = PawnLook.make(pawn_name, age)
	_base_name = pawn_name.get_slice(" ", 0)
	_rig = Node2D.new()
	add_child(_rig)
	_tool = Sprite2D.new()
	_tool.offset = Vector2(4, -4)
	_tool.visible = false
	_carry = Sprite2D.new()
	_carry.visible = false
	_carry.position = Vector2(0, 2)
	_build_layers()
	_name_hud = Node2D.new()
	_name_hud.position = Vector2(0, -19)
	_name_hud.z_index = 20
	add_child(_name_hud)
	_status_hud = Node2D.new()
	_status_hud.position = Vector2(0, 17)
	_status_hud.z_index = 20
	add_child(_status_hud)
	_label = Label.new()
	_label.text = _base_name
	_label.position = Vector2(-70, -18)
	_label.size = Vector2(140, 16)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 11)
	_label.add_theme_color_override("font_color", Art.CREAM)
	_label.add_theme_color_override("font_outline_color", Art.INK)
	_label.add_theme_constant_override("outline_size", 4)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name_hud.add_child(_label)
	_status = Label.new()
	_status.position = Vector2(-70, 0)
	_status.size = Vector2(140, 14)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.add_theme_font_size_override("font_size", 10)
	_status.add_theme_color_override("font_color", Art.GOLD)
	_status.add_theme_color_override("font_outline_color", Art.INK)
	_status.add_theme_constant_override("outline_size", 4)
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_hud.add_child(_status)
	_status.visible = selected
	queue_redraw()


func _build_layers() -> void:
	for s in _sprites:
		s.queue_free()
	_sprites.clear()
	if _tool.get_parent():
		_tool.get_parent().remove_child(_tool)
	if _carry.get_parent():
		_carry.get_parent().remove_child(_carry)
	# De espaldas la herramienta queda detrás del cuerpo.
	if _dir == 1:
		_rig.add_child(_tool)
	for l in PawnLook.layers(look, _dir):
		var s := Sprite2D.new()
		s.texture = Art.char_layer(l[0])
		s.region_enabled = true
		s.region_rect = Rect2(0, _dir * 32, 32, 32)
		if l[1] != null:
			s.modulate = l[1]
		_rig.add_child(s)
		_sprites.append(s)
	if _dir != 1:
		_rig.add_child(_tool)
	_rig.add_child(_carry)
	_apply_frame()


func _apply_frame() -> void:
	for s in _sprites:
		s.region_rect = Rect2(_frame * 32, _dir * 32, 32, 32)


func set_health(downed: bool, dead: bool, bleeding: bool) -> void:
	if downed != _downed or dead != _dead or bleeding != _bleeding:
		_downed = downed
		_dead = dead
		_bleeding = bleeding
		_label.modulate = Color(0.6, 0.6, 0.6) if dead else Color.WHITE
		_rig.modulate = Color(0.55, 0.52, 0.5) if dead else Color.WHITE
		queue_redraw()


## Muestra quién lo encarna: anillo y nombre del jugador en su color.
func set_controller(player_name: String, color: Color) -> void:
	var c := color if player_name != "" else Color(0, 0, 0, 0)
	if c == _owner_color and (player_name == "" or _label.text.ends_with("(%s)" % player_name)):
		return
	_owner_color = c
	_label.text = _base_name if player_name == "" else "%s (%s)" % [_base_name, player_name]
	_label.add_theme_color_override("font_color", color if player_name != "" else Art.CREAM)
	queue_redraw()


func set_sleeping(v: bool) -> void:
	if v != _sleeping:
		_sleeping = v
		queue_redraw()


func set_status(job_text: String, carry: Dictionary) -> void:
	_status.text = "" if job_text == "Libre" else job_text
	_job = job_text
	var def_id: String = carry.get("def", "") if not carry.is_empty() else ""
	_carry.visible = def_id != ""
	if def_id != "":
		_carry.texture = Art.item_icon(def_id)
	var tool_name: String = WORK_TOOLS.get(job_text, "")
	_tool.visible = tool_name != "" and def_id == ""
	if tool_name != "":
		_tool.texture = Art.tool_tex(tool_name)


func is_working() -> bool:
	return WORK_FX.has(_job) and not _moving and not _sleeping and not _downed and not _dead


func _process(delta: float) -> void:
	# Los textos no crecen con el zoom: se escalan al revés que la cámara.
	var z := get_viewport().get_canvas_transform().get_scale().x
	if z > 0.0:
		var inv := Vector2.ONE / z
		_name_hud.scale = inv
		_status_hud.scale = inv
		_name_hud.visible = z >= 0.74
	var before := position
	position = position.lerp(target, 1.0 - exp(-SMOOTHING * delta))
	var vel := (position - before) / maxf(delta, 0.0001)
	_moving = vel.length() > 10.0 and not _downed and not _dead
	var dir := _dir
	var left := _left
	if _moving:
		if absf(vel.x) > absf(vel.y) * 1.1:
			dir = 2
			left = vel.x < 0
		else:
			dir = 0 if vel.y > 0 else 1
		_walk_t += delta * clampf(vel.length() / 9.0, 5.0, 14.0)
	elif is_working() and work_dir != Vector2.ZERO:
		if absf(work_dir.x) >= absf(work_dir.y):
			dir = 2
			left = work_dir.x < 0
		else:
			dir = 0 if work_dir.y > 0 else 1
	if _sleeping or _downed or _dead:
		dir = 0
	if dir != _dir:
		_dir = dir
		_build_layers()
	_left = left
	_rig.scale.x = -1.0 if (_dir == 2 and _left) else 1.0
	var frame := (int(_walk_t) % 4) if _moving else 0
	if frame != _frame:
		_frame = frame
		_apply_frame()
	_animate_body(delta)


func _animate_body(delta: float) -> void:
	_rig.rotation = 0.0
	_rig.position = Vector2.ZERO
	_carry.position = Vector2(0, 3) if _dir != 2 else Vector2(5, 3)
	_carry.z_index = 0 if _dir == 1 else 1
	if _downed or _dead:
		_rig.rotation = PI / 2
		_rig.position = Vector2(-2, 8)
		_tool.visible = false
	elif _sleeping:
		_rig.position = Vector2(0, -2)
	var hand := HAND if _dir != 2 else Vector2(2, 6)
	if _dir == 1:
		hand = Vector2(-6, 5)
	_tool.position = hand
	_tool.rotation = 0.0
	if is_working():
		var fx: Array = WORK_FX[_job]
		var prev := fmod(_work_t, 1.0)
		_work_t += delta * float(fx[2]) * anim_speed
		var ph := fmod(_work_t, 1.0)
		# Levanta la herramienta despacio y la baja de golpe.
		var a := 0.0
		if ph < 0.7:
			a = -1.4 * ease(ph / 0.7, 0.6)
		else:
			a = lerpf(-1.4, 0.5, (ph - 0.7) / 0.3)
		if _job == "Investigando":
			a = sin(_work_t * TAU) * 0.08
		_tool.rotation = a
		_rig.position.y = -absf(sin(_work_t * PI)) * 1.0
		if prev < 0.97 and ph >= 0.97 or (prev > ph and prev < 0.97):
			_on_hit(fx)
	if _bleeding and not _dead:
		_drip_t -= delta
		if _drip_t <= 0 and fx_parent:
			_drip_t = 0.7
			Fx.burst(fx_parent, "drip", position + Vector2(randf_range(-5, 5), 6), Vector2.DOWN)


func _on_hit(fx: Array) -> void:
	if fx_parent == null:
		return
	var at := position + work_dir * 14.0 + Vector2(0, 4)
	if fx[0] != "":
		Fx.burst(fx_parent, fx[0], at, (-work_dir + Vector2.UP).normalized())
	if fx[1] != "":
		Sfx.play(fx[1], at, 0.55, 0.12, fx_parent)


func _draw() -> void:
	# Sombra en el piso.
	_draw_ellipse(Vector2(0, 14), Vector2(9, 3), Color(0.08, 0.05, 0.06, 0.35))
	if _bleeding or _dead:
		_draw_ellipse(Vector2(4, 13), Vector2(8, 3), Color(0.45, 0.06, 0.08, 0.65))
	if _owner_color.a > 0:
		_draw_ring(Vector2(0, 14), Vector2(13, 5), _owner_color, 2.0)
	if selected:
		_draw_ring(Vector2(0, 14), Vector2(11, 4), Art.GOLD, 2.0)
	if _sleeping:
		var font := ThemeDB.fallback_font
		for i in 2:
			var p := Vector2(8 + i * 6, -14 - i * 7)
			draw_string_outline(font, p, "z", HORIZONTAL_ALIGNMENT_LEFT, -1, 12 - i * 2, 3, Art.INK)
			draw_string(font, p, "z", HORIZONTAL_ALIGNMENT_LEFT, -1, 12 - i * 2, Art.SKY)


func _draw_ellipse(c: Vector2, r: Vector2, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 16:
		var a := TAU * i / 16.0
		pts.append(c + Vector2(cos(a) * r.x, sin(a) * r.y))
	draw_colored_polygon(pts, col)


func _draw_ring(c: Vector2, r: Vector2, col: Color, w: float) -> void:
	var pts := PackedVector2Array()
	for i in 21:
		var a := TAU * i / 20.0
		pts.append(c + Vector2(cos(a) * r.x, sin(a) * r.y))
	draw_polyline(pts, Art.INK, w + 2.0)
	draw_polyline(pts, col, w)
