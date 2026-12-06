class_name WorldOverlay
extends Node2D
## Lo que está apoyado sobre el terreno: almacenes, construcciones, planos,
## objetos en el suelo, órdenes, la celda bajo el mouse y el área que se marca.

const TILE := Art.TILE
const DESIGNATION_ICON := {"cut": "cut", "mine": "mine", "harvest": "harvest"}
## def -> columna en la fila 2 de buildings.png
const SINGLE := {"puerta": 0, "cama": 1, "fogata": 2, "mesa_investigacion": 3}
const WALLS := {"pared": 0, "pared_piedra": 1}

var client: ClientState
var drag_rect := Rect2i()  # vista previa del área que se está marcando
var drag_color := Color.WHITE
var hover_cell := Vector2i(-1, -1)
var tool := "select"
var top := false  # false: piso (zonas, construcciones, objetos); true: marcas (órdenes, cursor, área)
var _pings: Array = []  # [celda, tiempo restante]


func setup(p_client: ClientState) -> void:
	client = p_client
	client.layers.changed.connect(queue_redraw)
	client.map_loaded.connect(queue_redraw)


func ping(c: Vector2i) -> void:
	_pings.append([c, 0.5])
	set_process(true)


func _process(delta: float) -> void:
	for p in _pings:
		p[1] -= delta
	_pings = _pings.filter(func(p): return p[1] > 0)
	queue_redraw()
	if _pings.is_empty():
		set_process(false)


func _draw() -> void:
	if client == null or client.map == null:
		return
	var layers := client.layers
	var font := ThemeDB.fallback_font
	if top:
		_draw_marks(font)
		return
	for c in layers.stockpile:
		var r := Rect2(Vector2(c) * TILE, Vector2(TILE, TILE))
		draw_rect(r, Color(0.94, 0.75, 0.35, 0.12))
		# rayas diagonales de zona
		for k in range(0, TILE * 2, 8):
			var a := r.position + Vector2(k, 0)
			var b := r.position + Vector2(k - TILE, TILE)
			draw_line(_clip(a, b, r)[0], _clip(a, b, r)[1], Color(0.94, 0.75, 0.35, 0.22), 1.0)
		for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			if not layers.stockpile.has(c + d):
				_edge(r, d, Color(0.94, 0.75, 0.35, 0.6))
	for c in layers.buildings:
		_draw_building(c, layers.buildings[c])
	for c in layers.items:
		var it: Dictionary = layers.items[c]
		var p := Vector2(c) * TILE
		draw_texture_rect(Art.item_icon(it["def"]), Rect2(p + Vector2(4, 4), Vector2(24, 24)), false)
		var txt := str(it["count"])
		draw_string_outline(font, p + Vector2(TILE - 2 - 6 * txt.length(), TILE - 2), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, 4, Art.INK)
		draw_string(font, p + Vector2(TILE - 2 - 6 * txt.length(), TILE - 2), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Art.CREAM)


func _draw_marks(font: Font) -> void:
	var layers := client.layers
	for c in layers.designations:
		var icon: String = DESIGNATION_ICON.get(layers.designations[c], "select")
		var center := Vector2(c) * TILE + Vector2(TILE - 8, 8)
		var pulse := 0.85 + 0.15 * sin(Time.get_ticks_msec() / 300.0)
		draw_circle(center, 8, Art.INK)
		draw_circle(center, 7, Color(0.16, 0.13, 0.11, 0.9))
		draw_arc(center, 7, 0, TAU, 16, Art.BRASS * Color(1, 1, 1, pulse), 1.0)
		draw_texture_rect(Art.icon(icon), Rect2(center - Vector2(6, 6), Vector2(12, 12)), false)
	if hover_cell != Vector2i(-1, -1) and client.map.in_bounds(hover_cell):
		var hr := Rect2(Vector2(hover_cell) * TILE, Vector2(TILE, TILE))
		_corners(hr, Color(1, 1, 1, 0.55) if tool == "select" else drag_color)
		if tool in WorldView.TOOLS and WorldView.TOOLS[tool][0] == "build" and drag_rect.size == Vector2i.ZERO:
			_ghost(hover_cell, tool)
	if drag_rect.size != Vector2i.ZERO:
		var rr := Rect2(Vector2(drag_rect.position) * TILE, Vector2(drag_rect.size) * TILE)
		draw_rect(rr, Color(drag_color, 0.14))
		draw_rect(rr, Color(Art.INK, 0.8), false, 4.0)
		draw_rect(rr, drag_color, false, 2.0)
		var label := "%d×%d" % [drag_rect.size.x, drag_rect.size.y]
		draw_string_outline(font, rr.position + Vector2(4, -6), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 4, Art.INK)
		draw_string(font, rr.position + Vector2(4, -6), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, drag_color)
	for p in _pings:
		var k: float = 1.0 - p[1] / 0.5
		var ctr := Vector2(p[0]) * TILE + Vector2(TILE, TILE) * 0.5
		draw_arc(ctr, 4 + 12 * k, 0, TAU, 20, Color(Art.GOLD, 1.0 - k), 2.0)


func _clip(a: Vector2, b: Vector2, r: Rect2) -> Array:
	# Recorta un segmento diagonal (pendiente -1) al cuadrado de la celda.
	var t0 := 0.0
	var t1 := 1.0
	var d := b - a
	for i in 2:
		var lo := r.position[i]
		var hi := r.end[i]
		if absf(d[i]) < 0.0001:
			continue
		var ta := (lo - a[i]) / d[i]
		var tb := (hi - a[i]) / d[i]
		t0 = maxf(t0, minf(ta, tb))
		t1 = minf(t1, maxf(ta, tb))
	if t1 < t0:
		return [a, a]
	return [a + d * t0, a + d * t1]


func _edge(r: Rect2, d: Vector2i, col: Color) -> void:
	match d:
		Vector2i.UP: draw_line(r.position, Vector2(r.end.x, r.position.y), col, 1.0)
		Vector2i.DOWN: draw_line(Vector2(r.position.x, r.end.y), r.end, col, 1.0)
		Vector2i.LEFT: draw_line(r.position, Vector2(r.position.x, r.end.y), col, 1.0)
		Vector2i.RIGHT: draw_line(Vector2(r.end.x, r.position.y), r.end, col, 1.0)


func _corners(r: Rect2, col: Color) -> void:
	var l := 7.0
	for corner in [[r.position, Vector2(1, 1)], [Vector2(r.end.x, r.position.y), Vector2(-1, 1)],
			[Vector2(r.position.x, r.end.y), Vector2(1, -1)], [r.end, Vector2(-1, -1)]]:
		var p: Vector2 = corner[0]
		var s: Vector2 = corner[1]
		draw_line(p, p + Vector2(s.x * l, 0), col, 2.0)
		draw_line(p, p + Vector2(0, s.y * l), col, 2.0)


func _wall_mask(c: Vector2i) -> int:
	var m := 0
	var bits := [[Vector2i.UP, 1], [Vector2i.RIGHT, 2], [Vector2i.DOWN, 4], [Vector2i.LEFT, 8]]
	for b in bits:
		var n: Dictionary = client.layers.buildings.get(c + b[0], {})
		if not n.is_empty() and (n["def"] in WALLS or n["def"] == "puerta"):
			m |= b[1]
	return m


func _src_rect(c: Vector2i, def_id: String) -> Rect2:
	if WALLS.has(def_id):
		return Rect2(_wall_mask(c) * 32, WALLS[def_id] * 32, 32, 32)
	return Rect2(SINGLE.get(def_id, 0) * 32, 64, 32, 32)


func _ghost(c: Vector2i, def_id: String) -> void:
	var r := Rect2(Vector2(c) * TILE, Vector2(TILE, TILE))
	draw_texture_rect_region(Art.BUILDINGS, r, _src_rect(c, def_id), Color(0.55, 0.85, 0.8, 0.45))


func _draw_building(c: Vector2i, b: Dictionary) -> void:
	var r := Rect2(Vector2(c) * TILE, Vector2(TILE, TILE))
	var src := _src_rect(c, b["def"])
	if not b["built"]:
		# Plano: la pieza en celeste translúcido y una barra de avance.
		draw_texture_rect_region(Art.BUILDINGS, r, src, Color(0.45, 0.8, 0.85, 0.42))
		draw_rect(r.grow(-1), Color(0.53, 0.79, 0.68, 0.5), false, 1.0)
		if b["progress"] > 0:
			var bar := Rect2(r.position + Vector2(4, TILE - 7), Vector2(TILE - 8, 4))
			draw_rect(bar, Art.INK)
			draw_rect(Rect2(bar.position + Vector2.ONE, Vector2((bar.size.x - 2) * b["progress"], 2)), Art.LEAF)
		return
	draw_texture_rect_region(Art.BUILDINGS, r, src)
