class_name WorldCamera
extends Camera2D
## Cámara: WASD o flechas para mover, rueda para zoom, botón del medio para arrastrar.

const PAN_SPEED := 700.0
const ZOOM_MIN := 0.3
const ZOOM_MAX := 3.0
const ZOOM_STEP := 1.15

var _dragging := false
var follow: Node2D = null  # en modo Encarnado sigue al colono y WASD mueve al colono


func _process(delta: float) -> void:
	if follow != null and is_instance_valid(follow):
		position = position.lerp(follow.position, minf(1.0, delta * 6.0))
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


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_at(ZOOM_STEP)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_at(1.0 / ZOOM_STEP)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging = mb.pressed
	elif event is InputEventMouseMotion and _dragging:
		position -= (event as InputEventMouseMotion).relative / zoom.x


func _zoom_at(factor: float) -> void:
	var before := get_global_mouse_position()
	var z := clampf(zoom.x * factor, ZOOM_MIN, ZOOM_MAX)
	zoom = Vector2(z, z)
	position += before - get_global_mouse_position()
