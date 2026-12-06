class_name WorldView
extends Node2D
## Dibuja el mapa y los colonos a partir del ClientState.
## Con la herramienta "Seleccionar": clic izquierdo elige colono, clic derecho lo manda.
## Con otra herramienta: arrastrar con clic izquierdo marca el área; clic derecho o Esc vuelve a seleccionar.

signal hovered_cell_changed(cell: Vector2i)
signal selection_changed(pawn_id: int)
signal tool_changed(tool: String)
signal possessed_changed(pawn_id: int)  # -1 = modo Supervisor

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
	"mesa_investigacion": ["build", "mesa_investigacion", Color("5aa9ff")],
	"pared_piedra": ["build", "pared_piedra", Color("5aa9ff")],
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
var _animal_views: Dictionary = {}  # id -> AnimalView
var _hover := Vector2i(-1, -1)
var _drag_start := Vector2i(-1, -1)
var _night: CanvasModulate
var _lights: Dictionary = {}  # celda de fogata -> PointLight2D
var _light_texture: GradientTexture2D
var my_peer: int = 1
var possessed_id: int = -1
var _walk_cooldown := 0.0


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
	_night = CanvasModulate.new()
	add_child(_night)
	_light_texture = GradientTexture2D.new()
	_light_texture.width = 256
	_light_texture.height = 256
	_light_texture.fill = GradientTexture2D.FILL_RADIAL
	_light_texture.fill_from = Vector2(0.5, 0.5)
	_light_texture.fill_to = Vector2(1.0, 0.5)
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	_light_texture.gradient = g
	client.layers.changed.connect(_update_lights)
	camera = WorldCamera.new()
	add_child(camera)
	camera.make_current()
	client.map_loaded.connect(_on_map_loaded)
	client.pawns_changed.connect(_on_pawns_changed)
	client.animals_changed.connect(_on_animals_changed)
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


## Luz ambiente según la hora: día claro, atardecer cálido, noche azulada.
static func daylight(minute: int) -> Color:
	var h := minute / 60.0
	var day := Color(1, 1, 1)
	var dusk := Color(1.0, 0.78, 0.6)
	var night := Color(0.28, 0.32, 0.5)
	if h >= 7.0 and h < 18.0:
		return day
	if h >= 18.0 and h < 19.5:
		return day.lerp(dusk, (h - 18.0) / 1.5)
	if h >= 19.5 and h < 21.0:
		return dusk.lerp(night, (h - 19.5) / 1.5)
	if h >= 5.0 and h < 7.0:
		return night.lerp(day, (h - 5.0) / 2.0)
	return night


func _update_lights() -> void:
	var fires := {}
	for c in client.layers.buildings:
		var b: Dictionary = client.layers.buildings[c]
		if b["def"] == "fogata" and b["built"]:
			fires[c] = true
	for c in _lights.keys():
		if not fires.has(c):
			_lights[c].queue_free()
			_lights.erase(c)
	for c in fires:
		if not _lights.has(c):
			var l := PointLight2D.new()
			l.texture = _light_texture
			l.texture_scale = 1.6
			l.color = Color(1.0, 0.7, 0.4)
			l.energy = 1.1
			l.position = cell_to_world(Vector2(c))
			add_child(l)
			_lights[c] = l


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
		view.set_sleeping(client.pawns[id].get("sleeping", false))
		var pd: Dictionary = client.pawns[id]
		view.set_health(pd.get("downed", false), pd.get("dead", false), pd.get("bleeding", false))
		var ctrl := int(pd.get("ctrl", 0))
		var info := client.player_info(ctrl) if ctrl != 0 else {}
		view.set_controller(String(info.get("name", "Jugador" if ctrl != 0 else "")),
			Color(String(info.get("color", "ffffff"))))
	var mine := client.pawn_of(my_peer)
	if mine != possessed_id:
		possessed_id = mine
		camera.follow = _pawn_views.get(mine) if mine != -1 else null
		if mine != -1:
			_select(mine)
		possessed_changed.emit(mine)


func _on_animals_changed() -> void:
	for id in _animal_views.keys():
		if not client.animals.has(id):
			_animal_views[id].queue_free()
			_animal_views.erase(id)
	for id in client.animals:
		var a: Dictionary = client.animals[id]
		var pos := cell_to_world(client.animal_position(id))
		var v: AnimalView = _animal_views.get(id)
		if v == null:
			v = AnimalView.new()
			v.setup(id, a["def"], pos)
			_pawn_layer.add_child(v)
			_animal_views[id] = v
		v.target = pos
		v.set_state(a["hp"], a["state"] == "flee")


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
	_night.color = daylight(client.state.get("minute_of_day", 720))
	_walk_input(_delta)
	for l in _lights.values():
		l.energy = 1.0 + 0.12 * sin(Time.get_ticks_msec() / 90.0 + l.position.x)
	var c := world_to_cell(get_global_mouse_position())
	if c != _hover:
		_hover = c
		hovered_cell_changed.emit(c)
		if _drag_start != Vector2i(-1, -1):
			overlay.drag_rect = _rect_between(_drag_start, c)
			overlay.drag_color = TOOLS[tool][2]
			overlay.queue_redraw()


## Modo Encarnado: WASD camina con el colono propio, de a pasos cortos.
func _walk_input(delta: float) -> void:
	_walk_cooldown -= delta
	if possessed_id == -1 or _walk_cooldown > 0 or not client.pawns.has(possessed_id):
		return
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return
	var dir := Vector2i.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		dir.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		dir.x += 1
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		dir.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		dir.y += 1
	if dir == Vector2i.ZERO:
		return
	var p: Dictionary = client.pawns[possessed_id]
	var from: Vector2i = p["next"]
	# Apuntamos un par de celdas adelante para que camine sin cortes; si está tapado, una.
	for steps in [3, 2, 1]:
		var to: Vector2i = from + dir * steps
		if client.map.in_bounds(to) and client.map.is_passable(to):
			Net.send_command(SimCommands.move_pawn(possessed_id, to))
			_walk_cooldown = 0.18
			return
	_walk_cooldown = 0.18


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
			if spec[1] in ["pared", "pared_piedra"]:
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
	elif mb.button_index == MOUSE_BUTTON_RIGHT and possessed_id != -1:
		# Encarnado: clic derecho hace lo que corresponda ahí (talar, comer, curar...) o camina.
		Net.send_command(SimCommands.pawn_act(possessed_id, world_to_cell(mouse)))
	elif mb.button_index == MOUSE_BUTTON_RIGHT and selected_id != -1:
		Net.send_command(SimCommands.move_pawn(selected_id, world_to_cell(mouse)))
