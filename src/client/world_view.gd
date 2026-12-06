class_name WorldView
extends Node2D
## Dibuja el mapa y los colonos a partir del ClientState.
## Clic izquierdo: elegir colono. Clic derecho: mandarlo a esa celda.

signal hovered_cell_changed(cell: Vector2i)
signal selection_changed(pawn_id: int)

const TILE := TileArt.TILE

var client: ClientState
var camera: WorldCamera
var selected_id: int = -1

var _ground: TileMapLayer
var _objects: TileMapLayer
var _pawn_layer: Node2D
var _pawn_views: Dictionary = {}  # id -> PawnView
var _hover := Vector2i(-1, -1)


func setup(p_client: ClientState) -> void:
	client = p_client
	var ts := TileArt.build_tileset()
	_ground = TileMapLayer.new()
	_ground.tile_set = ts
	add_child(_ground)
	_objects = TileMapLayer.new()
	_objects.tile_set = ts
	add_child(_objects)
	_pawn_layer = Node2D.new()
	add_child(_pawn_layer)
	camera = WorldCamera.new()
	add_child(camera)
	camera.make_current()
	client.map_loaded.connect(_on_map_loaded)
	client.pawns_changed.connect(_on_pawns_changed)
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


func _unhandled_input(event: InputEvent) -> void:
	if client == null or client.map == null:
		return
	if not (event is InputEventMouseButton and event.pressed):
		return
	var mb := event as InputEventMouseButton
	var mouse := get_global_mouse_position()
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
