class_name WorldOverlay
extends Node2D
## Dibuja lo que está sobre el mapa: almacenes, órdenes, planos, construcciones
## y objetos en el suelo. Arte provisional dibujado por código.

const TILE := TileArt.TILE
const DESIGNATION_STYLE := {
	"cut": [Color("f2c14e"), "T"],
	"mine": [Color("c9d1d9"), "M"],
	"harvest": [Color("ef6f6c"), "R"],
}

var client: ClientState
var drag_rect := Rect2i()  # vista previa del área que se está marcando
var drag_color := Color.WHITE


func setup(p_client: ClientState) -> void:
	client = p_client
	client.layers.changed.connect(queue_redraw)
	client.map_loaded.connect(queue_redraw)


func _draw() -> void:
	if client == null or client.map == null:
		return
	var layers := client.layers
	var font := ThemeDB.fallback_font
	for c in layers.stockpile:
		draw_rect(Rect2(Vector2(c) * TILE, Vector2(TILE, TILE)), Color(0.95, 0.85, 0.3, 0.18))
		draw_rect(Rect2(Vector2(c) * TILE, Vector2(TILE, TILE)), Color(0.95, 0.85, 0.3, 0.35), false, 1.0)
	for c in layers.buildings:
		_draw_building(c, layers.buildings[c])
	for c in layers.items:
		var it: Dictionary = layers.items[c]
		var col := Color(String(Defs.get_def("items", it["def"]).get("color", "ffffff")))
		var r := Rect2(Vector2(c) * TILE + Vector2(7, 7), Vector2(18, 18))
		draw_rect(r, col)
		draw_rect(r, col.darkened(0.5), false, 1.5)
		draw_string_outline(font, Vector2(c) * TILE + Vector2(2, 30), str(it["count"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, 3, Color.BLACK)
		draw_string(font, Vector2(c) * TILE + Vector2(2, 30), str(it["count"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.WHITE)
	for c in layers.designations:
		var st: Array = DESIGNATION_STYLE.get(layers.designations[c], [Color.WHITE, "?"])
		var center := Vector2(c) * TILE + Vector2(TILE - 9, 9)
		draw_circle(center, 7, Color(0, 0, 0, 0.55))
		draw_arc(center, 7, 0, TAU, 16, st[0], 1.5)
		draw_string(font, center + Vector2(-3.5, 4), st[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, st[0])
	if drag_rect.size != Vector2i.ZERO:
		var rr := Rect2(Vector2(drag_rect.position) * TILE, Vector2(drag_rect.size) * TILE)
		draw_rect(rr, Color(drag_color, 0.15))
		draw_rect(rr, drag_color, false, 2.0)


func _draw_building(c: Vector2i, b: Dictionary) -> void:
	var d: Dictionary = Defs.get_def("buildings", b["def"])
	var col := Color(String(d.get("color", "888888")))
	var r := Rect2(Vector2(c) * TILE, Vector2(TILE, TILE))
	if not b["built"]:
		# Plano: celeste translúcido, con barra de avance.
		draw_rect(r.grow(-2), Color(0.35, 0.65, 1.0, 0.25))
		draw_rect(r.grow(-2), Color(0.35, 0.65, 1.0, 0.8), false, 1.5)
		if b["progress"] > 0:
			draw_rect(Rect2(r.position + Vector2(3, TILE - 6), Vector2((TILE - 6) * b["progress"], 3)), Color("8fd16a"))
		return
	match b["def"]:
		"pared", "pared_piedra":
			draw_rect(r, col)
			draw_rect(r, col.darkened(0.4), false, 2.0)
			draw_line(r.position + Vector2(0, 11), r.position + Vector2(TILE, 11), col.darkened(0.25), 1.0)
			draw_line(r.position + Vector2(0, 22), r.position + Vector2(TILE, 22), col.darkened(0.25), 1.0)
		"puerta":
			draw_rect(r.grow(-3), col)
			draw_rect(r.grow(-3), col.darkened(0.45), false, 2.0)
			draw_circle(r.position + Vector2(TILE - 9, TILE / 2.0), 2, Color("e0c070"))
		"cama":
			draw_rect(Rect2(r.position + Vector2(5, 2), Vector2(22, 28)), Color("6b4a2f"))
			draw_rect(Rect2(r.position + Vector2(7, 9), Vector2(18, 19)), col)
			draw_rect(Rect2(r.position + Vector2(8, 4), Vector2(16, 5)), Color("eeeeee"))
		"fogata":
			draw_circle(r.get_center(), 11, Color("4a4540"))
			draw_circle(r.get_center(), 7, col)
			draw_circle(r.get_center() + Vector2(0, -2), 4, Color("ffd36b"))
		"mesa_investigacion":
			draw_rect(Rect2(r.position + Vector2(2, 6), Vector2(TILE - 4, TILE - 12)), Color("5d4037"))
			draw_rect(Rect2(r.position + Vector2(4, 8), Vector2(TILE - 8, TILE - 16)), col)
			draw_rect(Rect2(r.position + Vector2(8, 10), Vector2(8, 6)), Color("eceff1"))
			draw_circle(r.position + Vector2(TILE - 10, 13), 3, Color("80deea"))
		_:
			draw_rect(r.grow(-4), col)
