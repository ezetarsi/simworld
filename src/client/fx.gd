class_name Fx
extends RefCounted
## Partículas de un solo disparo (astillas, polvo, hojas, sangre...) y efectos fijos.

const PRESETS := {
	# tipo: [textura, cantidad, velocidad mín, máx, gravedad, vida, dispersión (grados), escala]
	"chips": ["chip", 6, 30.0, 70.0, 160.0, 0.6, 70.0, 1.0],
	"pebbles": ["pebble", 6, 25.0, 60.0, 180.0, 0.55, 70.0, 1.0],
	"leaves": ["leaf", 5, 15.0, 40.0, 40.0, 1.1, 90.0, 1.0],
	"leaves_big": ["leaf", 22, 20.0, 70.0, 30.0, 1.6, 180.0, 1.0],
	"dust": ["dust", 7, 10.0, 30.0, -10.0, 0.7, 180.0, 1.2],
	"blood": ["blood", 8, 25.0, 60.0, 200.0, 0.5, 60.0, 1.0],
	"sparks": ["spark", 10, 30.0, 80.0, -20.0, 0.8, 180.0, 1.0],
	"drip": ["blood", 1, 2.0, 6.0, 60.0, 0.6, 20.0, 1.0],
}


## Lanza una ráfaga en `pos` (coordenadas del mundo) como hija de `parent`.
static func burst(parent: Node, kind: String, pos: Vector2, dir := Vector2.UP) -> void:
	var p: Array = PRESETS.get(kind, PRESETS["dust"])
	var e := CPUParticles2D.new()
	e.texture = Art.particle(p[0])
	e.one_shot = true
	e.explosiveness = 0.95
	e.amount = p[1]
	e.lifetime = p[5]
	e.direction = dir
	e.spread = p[6]
	e.initial_velocity_min = p[2]
	e.initial_velocity_max = p[3]
	e.gravity = Vector2(0, p[4])
	e.angular_velocity_min = -360
	e.angular_velocity_max = 360
	e.scale_amount_min = p[7] * 0.8
	e.scale_amount_max = p[7] * 1.2
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 1))
	fade.set_color(1, Color(1, 1, 1, 0))
	fade.add_point(0.7, Color(1, 1, 1, 0.9))
	e.color_ramp = fade
	e.position = pos
	e.z_index = 5
	e.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	parent.add_child(e)
	e.emitting = true
	e.finished.connect(e.queue_free)


## Fuego animado de la fogata: llama, chispas y humo.
static func campfire() -> Node2D:
	var root := Node2D.new()
	var flame := AnimatedSprite2D.new()
	var frames := SpriteFrames.new()
	frames.set_animation_speed("default", 9.0)
	for i in 4:
		frames.add_frame("default", Art.region(Art.FIRE, Rect2(i * 16, 0, 16, 24)))
	flame.sprite_frames = frames
	flame.position = Vector2(0, -7)
	flame.play()
	root.add_child(flame)
	var sparks := CPUParticles2D.new()
	sparks.texture = Art.particle("spark")
	sparks.amount = 6
	sparks.lifetime = 1.4
	sparks.position = Vector2(0, -12)
	sparks.direction = Vector2.UP
	sparks.spread = 25
	sparks.initial_velocity_min = 12
	sparks.initial_velocity_max = 28
	sparks.gravity = Vector2(4, -6)
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 1))
	fade.set_color(1, Color(1, 0.5, 0.2, 0))
	sparks.color_ramp = fade
	root.add_child(sparks)
	var smoke := CPUParticles2D.new()
	smoke.texture = Art.particle("smoke")
	smoke.amount = 8
	smoke.lifetime = 3.0
	smoke.position = Vector2(0, -18)
	smoke.direction = Vector2.UP
	smoke.spread = 12
	smoke.initial_velocity_min = 6
	smoke.initial_velocity_max = 12
	smoke.gravity = Vector2(5, -2)
	smoke.scale_amount_min = 0.8
	smoke.scale_amount_max = 1.6
	var sfade := Gradient.new()
	sfade.set_color(0, Color(0.5, 0.45, 0.42, 0.0))
	sfade.set_color(1, Color(0.4, 0.4, 0.4, 0))
	sfade.add_point(0.15, Color(0.45, 0.42, 0.4, 0.35))
	smoke.color_ramp = sfade
	root.add_child(smoke)
	return root
