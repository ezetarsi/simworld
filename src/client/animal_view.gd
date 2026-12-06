class_name AnimalView
extends Node2D
## Un animal en pantalla: sprite animado de costado, barra de vida y destello al recibir daño.

const SMOOTHING := 14.0

var animal_id: int
var target: Vector2
var hp: float = 1.0
var fleeing := false
var fx_parent: Node
var _sprite: Sprite2D
var _walk_t := 0.0
var _flash := 0.0


func setup(id: int, def_id: String, world_pos: Vector2) -> void:
	animal_id = id
	position = world_pos
	target = world_pos
	_sprite = Sprite2D.new()
	_sprite.texture = Art.RASTRERO
	_sprite.region_enabled = true
	_sprite.region_rect = Rect2(0, 0, 40, 32)
	_sprite.position = Vector2(0, -2)
	add_child(_sprite)
	var l := Label.new()
	l.text = Defs.get_def("animals", def_id).get("name", def_id)
	l.position = Vector2(-40, -34)
	l.size = Vector2(80, 14)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 10)
	l.add_theme_color_override("font_color", Color("ff9a8a"))
	l.add_theme_color_override("font_outline_color", Art.INK)
	l.add_theme_constant_override("outline_size", 4)
	add_child(l)


func _process(delta: float) -> void:
	var before := position
	position = position.lerp(target, 1.0 - exp(-SMOOTHING * delta))
	var vel := (position - before) / maxf(delta, 0.0001)
	if absf(vel.x) > 2.0:
		_sprite.flip_h = vel.x < 0
	if vel.length() > 8.0:
		_walk_t += delta * 10.0
	_sprite.region_rect = Rect2((int(_walk_t) % 4) * 40, 0, 40, 32)
	if _flash > 0:
		_flash -= delta
		_sprite.modulate = Color(3, 2, 2) if fmod(_flash, 0.1) > 0.05 else Color.WHITE
	elif _sprite.modulate != Color.WHITE:
		_sprite.modulate = Color.WHITE


func set_state(p_hp: float, p_fleeing: bool) -> void:
	if p_hp < hp - 0.001:
		_flash = 0.35
		if fx_parent:
			Fx.burst(fx_parent, "blood", position, Vector2.UP)
			Sfx.play("hit", position, 0.6, 0.15, fx_parent)
	if p_hp != hp or p_fleeing != fleeing:
		hp = p_hp
		fleeing = p_fleeing
		queue_redraw()


func _draw() -> void:
	var pts := PackedVector2Array()
	for i in 16:
		var a := TAU * i / 16.0
		pts.append(Vector2(cos(a) * 14, 12 + sin(a) * 3.5))
	draw_colored_polygon(pts, Color(0.08, 0.05, 0.06, 0.35))
	var r := Rect2(Vector2(-13, -24), Vector2(26, 4))
	draw_rect(r, Art.INK)
	draw_rect(Rect2(r.position + Vector2.ONE, Vector2((r.size.x - 2) * hp, 2)), Art.BLOOD if not fleeing else Art.GOLD)
