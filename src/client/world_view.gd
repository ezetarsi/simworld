class_name WorldView
extends Node2D
## Dibuja el mapa y los colonos a partir del ClientState.
## Con la herramienta "Seleccionar": clic izquierdo elige colono, clic derecho lo manda.
## Con otra herramienta: arrastrar con clic izquierdo marca el área; clic derecho o Esc vuelve a seleccionar.

signal hovered_cell_changed(cell: Vector2i)
signal selection_changed(pawn_id: int)
signal tool_changed(tool: String)

const TOOL_SELECT := "select"
## herramienta -> [tipo de orden, parámetro, color de vista previa]
const TOOLS := {
	"cut": ["designate", "cut", Color("f2c14e")],
	"mine": ["designate", "mine", Color("c9d1d9")],
	"harvest": ["designate", "harvest", Color("ef6f6c")],
	"cancel": ["designate", "cancel", Color("ff5555")],
	"stockpile": ["stockpile", true, Color("f2d64e")],
	"unstockpile": ["stockpile", false, Color("ff9955")],
	"pared": ["build", "pared", Color("5aa9ff")],
	"puerta": ["build", "puerta", Color("5aa9ff")],
	"cama": ["build", "cama", Color("5aa9ff")],
	"fogata": ["build", "fogata", Color("5aa9ff")],
}

const TILE := TileArt.TILE

var client: ClientState
var camera: WorldCamera
var selected_id: int = -1
var tool: String = TOOL_SELECT
var overlay: WorldOverlay

var _ground: TileMapLayer
var _objects: TileMapLayer
var _pawn_layer: Node2D
var _pawn_views: Dictionary = {}  # id -> PawnView
var _hover := Vector2i(-1, -1)
var _drag_start := Vector2i(-1, -1)


func setup(p_client: ClientState) -> void:
	client = p_client
	var ts := TileArt.build_tileset()
	_ground = TileMapLayer.new()
	_ground.tile_set = ts
	add_child(_ground)
	_objects = TileMapLayer.new()
	_objects.tile_set = ts
	add_child(_objects)
	overlay = WorldOverlay.new()
	add_child(overlay)
	overlay.setup(client)
	_pawn_layer = Node2D.new()
	add_child(_pawn_layer)
	camera = WorldCamera.new()
	add_child(camera)
	camera.make_current()
	client.map_loaded.connect(_on_map_loaded)
	client.pawns_changed.connect(_on_pawns_changed)
	client.layers.feature_changed.connect(_on_feature_changed)
	if client.map:
		_on_map_loaded()
		_on_pawns_changed()


static func cell_to_world(c: Vector2) -> Vector2:
	return c * TILE + Vector2(TILE, TILE) * 0.5


func world_to_cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / TILE), floori(p.y / TILE))


func _on_map_loaded() -> void:
	var map := client.map
	_ground.clear()
	_objects.clear()
	for y in map.height:
		for x in map.width:
			var c := Vector2i(x, y)
			_ground.set_cell(c, 0, Vector2i(map.get_terrain(c), 0))
			var f := map.get_feature(c)
			if f != WorldMap.Feature.NONE:
				_objects.set_cell(c, 0, Vector2i(TileArt.FEATURE_COLUMN + f, 0))
	for v in _pawn_views.values():
		v.queue_free()
	_pawn_views.clear()
	selected_id = -1
	camera.position = cell_to_world(Vector2(map.width, map.height) * 0.5)
	Log.info("vista", "Mapa dibujado: %dx%d" % [map.width, map.height])


func _on_feature_changed(c: Vector2i, f: int) -> void:
	if f == WorldMap.Feature.NONE:
		_objects.erase_cell(c)
	else:
		_objects.set_cell(c, 0, Vector2i(TileArt.FEATURE_COLUMN + f, 0))


func set_tool(t: String) -> void:
	tool = t
	_drag_start = Vector2i(-1, -1)
	overlay.drag_rect = Rect2i()
	overlay.queue_redraw()
	tool_changed.emit(t)


func _on_pawns_changed() -> void:
	for id in client.pawns:
		var pos := cell_to_world(client.pawn_position(id))
		var view: PawnView = _pawn_views.get(id)
		if view == null:
			view = PawnView.new()
			view.setup(id, client.pawns[id]["name"], pos)
			_pawn_layer.add_child(view)
			_pawn_views[id] = view
			if selected_id == -1:
				_select(id)
		view.target = pos
		view.set_status(client.pawns[id].get("job", ""), client.pawns[id].get("carry", {}))


func _select(id: int) -> void:
	if _pawn_views.has(selected_id):
		_pawn_views[selected_id].selected = false
	selected_id = id
	if _pawn_views.has(id):
		_pawn_views[id].selected = true
	selection_changed.emit(id)


func _process(_delta: float) -> void:
	if client == null or client.map == null:
		return
	var c := world_to_cell(get_global_mouse_position())
	if c != _hover:
		_hover = c
		hovered_cell_changed.emit(c)
		if _drag_start != Vector2i(-1, -1):
			overlay.drag_rect = _rect_between(_drag_start, c)
			overlay.drag_color = TOOLS[tool][2]
			overlay.queue_redraw()


func _rect_between(a: Vector2i, b: Vector2i) -> Rect2i:
	var p := Vector2i(mini(a.x, b.x), mini(a.y, b.y))
	return Rect2i(p, (a - b).abs() + Vector2i.ONE)


func _apply_tool(rect: Rect2i) -> void:
	var spec: Array = TOOLS[tool]
	match spec[0]:
		"designate":
			Net.send_command(SimCommands.designate(spec[1], rect))
		"stockpile":
			Net.send_command(SimCommands.stockpile(rect, spec[1]))
		"build":
			var cells: Array = []
			if spec[1] == "pared":
				for y in range(rect.position.y, rect.end.y):
					for x in range(rect.position.x, rect.end.x):
						# Paredes: solo el borde del rectángulo (así se arma una habitación).
						if x == rect.position.x or y == rect.position.y or x == rect.end.x - 1 or y == rect.end.y - 1:
							cells.append(Vector2i(x, y))
			else:
				cells.append(rect.end - Vector2i.ONE)
			Net.send_command(SimCommands.place_building(spec[1], cells))


func _unhandled_input(event: InputEvent) -> void:
	if client == null or client.map == null:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		set_tool(TOOL_SELECT)
		return
	if not event is InputEventMouseButton:
		return
	var mb := event as InputEventMouseButton
	var mouse := get_global_mouse_position()
	if tool != TOOL_SELECT:
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_drag_start = world_to_cell(mouse)
			overlay.drag_rect = Rect2i(_drag_start, Vector2i.ONE)
			overlay.drag_color = TOOLS[tool][2]
			overlay.queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed and _drag_start != Vector2i(-1, -1):
			_apply_tool(_rect_between(_drag_start, world_to_cell(mouse)))
			_drag_start = Vector2i(-1, -1)
			overlay.drag_rect = Rect2i()
			overlay.queue_redraw()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			set_tool(TOOL_SELECT)
		return
	if not mb.pressed:
		return
	if mb.button_index == MOUSE_BUTTON_LEFT:
		var best := -1
		var best_d := TILE * 0.75
		for id in _pawn_views:
			var d: float = _pawn_views[id].position.distance_to(mouse)
			if d < best_d:
				best = id
				best_d = d
		if best != -1:
			_select(best)
	elif mb.button_index == MOUSE_BUTTON_RIGHT and selected_id != -1:
		Net.send_command(SimCommands.move_pawn(selected_id, world_to_cell(mouse)))
