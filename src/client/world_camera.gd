class_name WorldCamera
extends Camera2D
## Cámara: WASD o flechas para mover, rueda para zoom, botón del medio para arrastrar.

const PAN_SPEED := 700.0
## Zooms posibles: enteros y medios, así el pixel art no se deforma.
const ZOOMS := [0.5, 0.75, 1.0, 1.5, 2.0, 3.0, 4.0]
const DEFAULT_ZOOM := 4  # índice en ZOOMS (x2)

var _dragging := false
var _zoom_i := DEFAULT_ZOOM
var bounds := Rect2()  # área del mapa en píxeles; la cámara no sale de acá
var follow: Node2D = null  # en modo Encarnado sigue al colono y WASD mueve al colono


func _ready() -> void:
	zoom = Vector2.ONE * ZOOMS[_zoom_i]


func _process(delta: float) -> void:
	if follow != null and is_instance_valid(follow):
		position = position.lerp(follow.position, minf(1.0, delta * 6.0))
		_clamp()
		return
	var dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		dir.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		dir.x += 1
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		dir.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		dir.y += 1
	if dir != Vector2.ZERO:
		position += dir.normalized() * PAN_SPEED * delta / zoom.x
		_clamp()


func set_zoom_index(i: int) -> void:
	_zoom_i = clampi(i, 0, ZOOMS.size() - 1)
	zoom = Vector2.ONE * ZOOMS[_zoom_i]


func _clamp() -> void:
	if bounds.size != Vector2.ZERO:
		position = position.clamp(bounds.position, bounds.end)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_at(1)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_at(-1)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging = mb.pressed
	elif event is InputEventMouseMotion and _dragging:
		position -= (event as InputEventMouseMotion).relative / zoom.x
		_clamp()


func _zoom_at(step: int) -> void:
	var before := get_global_mouse_position()
	_zoom_i = clampi(_zoom_i + step, 0, ZOOMS.size() - 1)
	zoom = Vector2.ONE * ZOOMS[_zoom_i]
	position += before - get_global_mouse_position()
	_clamp()
