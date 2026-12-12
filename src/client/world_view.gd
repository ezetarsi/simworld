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
	"cut": ["designate", "cut", Color("f0c05a")],
	"mine": ["designate", "mine", Color("d6cbb8")],
	"harvest": ["designate", "harvest", Color("d0503e")],
	"cancel": ["designate", "cancel", Color("ff5555")],
	"stockpile": ["stockpile", true, Color("e0b050")],
	"unstockpile": ["stockpile", false, Color("e08a3c")],
	"pared": ["build", "pared", Color("86c9ae")],
	"puerta": ["build", "puerta", Color("86c9ae")],
	"cama": ["build", "cama", Color("86c9ae")],
	"fogata": ["build", "fogata", Color("86c9ae")],
	"mesa_investigacion": ["build", "mesa_investigacion", Color("86c9ae")],
	"pared_piedra": ["build", "pared_piedra", Color("86c9ae")],
}
const FLORA_SHADER := preload("res://src/client/flora.gdshader")

const TILE := Art.TILE

var client: ClientState
var camera: WorldCamera
var selected_id: int = -1
var tool: String = TOOL_SELECT
var overlay: WorldOverlay  # marcas arriba de todo (órdenes, cursor, área que se marca)
var ground: WorldOverlay  # piso: zonas, construcciones y objetos

var _terrain: TerrainView
var _sorted: Node2D  # todo lo que se ordena por altura (árboles, colonos, animales, fogatas)
var _flora: TileMapLayer
var _rocks: TileMapLayer
var _fx: Node2D
var _pawn_views: Dictionary = {}  # id -> PawnView
var _animal_views: Dictionary = {}  # id -> AnimalView
var _hover := Vector2i(-1, -1)
var _drag_start := Vector2i(-1, -1)
var _night: CanvasModulate
var _fires: Dictionary = {}  # celda de fogata -> {light, node, sound}
var _built: Dictionary = {}  # celda -> def ya construida (para festejar cuando termina)
var _features := PackedByteArray()
var _light_texture: GradientTexture2D
var _fireflies: CPUParticles2D
var _motes: CPUParticles2D
var _mood_t := 0.0
var my_peer: int = 1
var possessed_id: int = -1
var _walk_cooldown := 0.0


func setup(p_client: ClientState) -> void:
	client = p_client
	_terrain = TerrainView.new()
	add_child(_terrain)
	ground = WorldOverlay.new()
	add_child(ground)
	ground.setup(client)
	_sorted = Node2D.new()
	_sorted.y_sort_enabled = true
	add_child(_sorted)
	overlay = WorldOverlay.new()
	overlay.top = true
	overlay.z_index = 4
	overlay.setup(client)
	var ts := _build_flora_tileset()
	_flora = TileMapLayer.new()
	_flora.tile_set = ts
	_flora.y_sort_enabled = true
	var mat := ShaderMaterial.new()
	mat.shader = FLORA_SHADER
	_flora.material = mat
	_sorted.add_child(_flora)
	_rocks = TileMapLayer.new()
	_rocks.tile_set = ts
	_rocks.y_sort_enabled = true
	_sorted.add_child(_rocks)
	_fx = Node2D.new()
	_fx.z_index = 5
	add_child(_fx)
	add_child(overlay)
	_build_ambient()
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
	client.layers.changed.connect(_sync_buildings)
	camera = WorldCamera.new()
	add_child(camera)
	camera.make_current()
	client.map_loaded.connect(_on_map_loaded)
	client.pawns_changed.connect(_on_pawns_changed)
	client.animals_changed.connect(_on_animals_changed)
	client.layers.feature_changed.connect(_on_feature_changed)
	client.layers.journal_added.connect(_on_journal)
	if client.map:
		_on_map_loaded()
		_on_pawns_changed()


func _build_flora_tileset() -> TileSet:
	var src := TileSetAtlasSource.new()
	src.texture = Art.FLORA
	src.texture_region_size = Vector2i(32, 48)
	var ts := TileSet.new()
	ts.tile_size = Vector2i(TILE, TILE)
	ts.add_source(src, 0)
	for i in 9:
		src.create_tile(Vector2i(i, 0))
		var td := src.get_tile_data(Vector2i(i, 0), 0)
		td.texture_origin = Vector2i(0, 10)
		td.y_sort_origin = 6
	return ts


## Luciérnagas de noche y polvo flotando de día, alrededor de la cámara.
func _build_ambient() -> void:
	_fireflies = CPUParticles2D.new()
	_fireflies.texture = Art.particle("firefly")
	_fireflies.amount = 40
	_fireflies.lifetime = 5.0
	_fireflies.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_fireflies.gravity = Vector2.ZERO
	_fireflies.direction = Vector2.UP
	_fireflies.spread = 180
	_fireflies.initial_velocity_min = 3
	_fireflies.initial_velocity_max = 10
	_fireflies.local_coords = false
	var blink := Gradient.new()
	blink.set_color(0, Color(1, 1, 0.7, 0))
	blink.set_color(1, Color(1, 1, 0.7, 0))
	blink.add_point(0.3, Color(1.4, 1.4, 0.8, 1))
	blink.add_point(0.5, Color(1, 1, 0.7, 0.2))
	blink.add_point(0.7, Color(1.4, 1.4, 0.8, 1))
	_fireflies.color_ramp = blink
	_fireflies.emitting = false
	_fireflies.z_index = 6
	add_child(_fireflies)
	_motes = CPUParticles2D.new()
	_motes.texture = Art.particle("dust")
	_motes.amount = 24
	_motes.lifetime = 6.0
	_motes.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_motes.gravity = Vector2(6, 1)
	_motes.initial_velocity_min = 2
	_motes.initial_velocity_max = 6
	_motes.scale_amount_min = 0.4
	_motes.scale_amount_max = 0.8
	_motes.local_coords = false
	var mf := Gradient.new()
	mf.set_color(0, Color(1, 0.95, 0.8, 0))
	mf.set_color(1, Color(1, 0.95, 0.8, 0))
	mf.add_point(0.5, Color(1, 0.95, 0.8, 0.35))
	_motes.color_ramp = mf
	_motes.z_index = 6
	add_child(_motes)


static func cell_to_world(c: Vector2) -> Vector2:
	return c * TILE + Vector2(TILE, TILE) * 0.5


func world_to_cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / TILE), floori(p.y / TILE))


static func _flora_frame(f: int, c: Vector2i) -> int:
	var h := absi(hash(c))
	match f:
		WorldMap.Feature.TREE:
			var r := h % 20
			return Art.Flora.ALIEN if r < 3 else (Art.Flora.PINE if r < 8 else (Art.Flora.TREE_A if r < 14 else Art.Flora.TREE_B))
		WorldMap.Feature.BERRY_BUSH:
			return Art.Flora.BUSH_A + h % 2
		WorldMap.Feature.ROCK:
			return Art.Flora.ROCK_A + h % 2
	return -1


func _set_feature_tile(c: Vector2i, f: int) -> void:
	_flora.erase_cell(c)
	_rocks.erase_cell(c)
	if f == WorldMap.Feature.NONE:
		return
	var frame := _flora_frame(f, c)
	(_rocks if f == WorldMap.Feature.ROCK else _flora).set_cell(c, 0, Vector2i(frame, 0))


func _on_map_loaded() -> void:
	var map := client.map
	_terrain.build(map)
	_flora.clear()
	_rocks.clear()
	_features = map.features.duplicate()
	for y in map.height:
		for x in map.width:
			var c := Vector2i(x, y)
			_set_feature_tile(c, map.get_feature(c))
	for v in _pawn_views.values():
		v.queue_free()
	_pawn_views.clear()
	selected_id = -1
	# La cámara arranca sobre el grupo de colonos (o el centro del mapa si no hay).
	var center := Vector2(map.width, map.height) * 0.5
	if not client.pawns.is_empty():
		center = Vector2.ZERO
		for id in client.pawns:
			center += Vector2(client.pawns[id]["cell"])
		center /= client.pawns.size()
	camera.position = cell_to_world(center)
	camera.bounds = Rect2(Vector2.ZERO, Vector2(map.width, map.height) * TILE)
	_built.clear()
	for c in client.layers.buildings:
		if client.layers.buildings[c]["built"]:
			_built[c] = true
	_sync_buildings()
	Log.info("vista", "Mapa dibujado: %dx%d" % [map.width, map.height])


func _on_feature_changed(c: Vector2i, f: int) -> void:
	var i := client.map.idx(c)
	var old := int(_features[i]) if i < _features.size() else 0
	if i < _features.size():
		_features[i] = f
	if f == WorldMap.Feature.NONE and old != WorldMap.Feature.NONE:
		_feature_removed(c, old)
	_set_feature_tile(c, f)


## Efecto cuando desaparece un árbol (cae), una roca (se parte) o un arbusto.
func _feature_removed(c: Vector2i, old: int) -> void:
	var pos := cell_to_world(Vector2(c))
	match old:
		WorldMap.Feature.TREE:
			var s := Sprite2D.new()
			s.texture = Art.region(Art.FLORA, Rect2(_flora_frame(old, c) * 32, 0, 32, 48))
			s.offset = Vector2(0, -14)
			s.position = pos + Vector2(0, 12)
			_sorted.add_child(s)
			var side := 1.0 if absi(hash(c)) % 2 == 0 else -1.0
			var tw := s.create_tween()
			tw.tween_property(s, "rotation", side * PI / 2, 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.tween_callback(func(): Fx.burst(_fx, "leaves_big", pos + Vector2(side * 28, 4)))
			tw.tween_property(s, "modulate:a", 0.0, 0.6)
			tw.tween_callback(s.queue_free)
			Sfx.play("tree_fall", pos, 0.8, 0.1, _fx)
			var stump := Sprite2D.new()
			stump.texture = Art.region(Art.FLORA, Rect2(Art.Flora.STUMP * 32, 0, 32, 48))
			stump.position = pos + Vector2(0, -10)
			stump.z_index = -1
			_fx.add_child(stump)
			var t2 := stump.create_tween()
			t2.tween_interval(40.0)
			t2.tween_property(stump, "modulate:a", 0.0, 3.0)
			t2.tween_callback(stump.queue_free)
		WorldMap.Feature.ROCK:
			Fx.burst(_fx, "pebbles", pos)
			Fx.burst(_fx, "dust", pos)
			Sfx.play("mine", pos, 0.8, 0.1, _fx)
		WorldMap.Feature.BERRY_BUSH:
			Fx.burst(_fx, "leaves", pos)


## Luz ambiente según la hora: día claro, atardecer cálido, noche azulada.
static func daylight(minute: int) -> Color:
	var h := minute / 60.0
	var day := Color(1, 1, 1)
	var dusk := Color(1.0, 0.76, 0.58)
	var night := Color(0.26, 0.3, 0.5)
	if h >= 7.0 and h < 18.0:
		return day
	if h >= 18.0 and h < 19.5:
		return day.lerp(dusk, (h - 18.0) / 1.5)
	if h >= 19.5 and h < 21.0:
		return dusk.lerp(night, (h - 19.5) / 1.5)
	if h >= 5.0 and h < 6.0:
		return night.lerp(dusk, h - 5.0)
	if h >= 6.0 and h < 7.0:
		return dusk.lerp(day, h - 6.0)
	return night


## Fogatas (fuego, luz y sonido) y polvo cuando se termina una construcción.
func _sync_buildings() -> void:
	var fires := {}
	for c in client.layers.buildings:
		var b: Dictionary = client.layers.buildings[c]
		if b["built"]:
			if not _built.has(c):
				_built[c] = true
				var pos := cell_to_world(Vector2(c))
				Fx.burst(_fx, "dust", pos)
				Sfx.play("hammer", pos, 0.7, 0.1, _fx)
			if b["def"] == "fogata":
				fires[c] = true
	for c in _built.keys():
		if not client.layers.buildings.has(c):
			_built.erase(c)
	for c in _fires.keys():
		if not fires.has(c):
			for n in _fires[c].values():
				if is_instance_valid(n):
					n.queue_free()
			_fires.erase(c)
	for c in fires:
		if not _fires.has(c):
			var pos := cell_to_world(Vector2(c))
			var l := PointLight2D.new()
			l.texture = _light_texture
			l.texture_scale = 1.7
			l.color = Color(1.0, 0.68, 0.38)
			l.energy = 1.1
			l.position = pos
			add_child(l)
			var f := Fx.campfire()
			f.position = pos + Vector2(0, 6)
			_sorted.add_child(f)
			_fires[c] = {"light": l, "node": f, "sound": Sfx.loop_at("fire_loop", self, pos, 0.5)}


func set_tool(t: String) -> void:
	tool = t
	_drag_start = Vector2i(-1, -1)
	overlay.drag_rect = Rect2i()
	overlay.tool = t
	overlay.queue_redraw()
	tool_changed.emit(t)


func _on_pawns_changed() -> void:
	for id in client.pawns:
		var pd: Dictionary = client.pawns[id]
		var pos := cell_to_world(client.pawn_position(id))
		var view: PawnView = _pawn_views.get(id)
		if view == null:
			view = PawnView.new()
			view.fx_parent = _fx
			view.setup(id, pd["name"], pos, int(pd.get("bio", {}).get("age", 30)))
			_sorted.add_child(view)
			_pawn_views[id] = view
			if selected_id == -1:
				_select(id)
		view.target = pos
		view.set_status(pd.get("job", ""), pd.get("carry", {}))
		view.work_dir = _work_dir(pd)
		view.set_sleeping(pd.get("sleeping", false))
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


## Hacia qué celda vecina trabaja el colono (para mirar y soltar partículas ahí).
func _work_dir(pd: Dictionary) -> Vector2:
	var job: String = pd.get("job", "")
	var cell: Vector2i = pd["cell"]
	var want := ""
	match job:
		"Talando": want = "cut"
		"Minando": want = "mine"
		"Recolectando": want = "harvest"
	for d in JobSystem.NEIGHBORS:
		var c: Vector2i = cell + d
		if want != "" and client.layers.designations.get(c, "") == want:
			return Vector2(d).normalized()
		if job == "Construyendo" and client.layers.buildings.has(c) and not client.layers.buildings[c]["built"]:
			return Vector2(d).normalized()
		if job == "Investigando" and client.layers.buildings.has(c) and client.layers.buildings[c]["def"] == "mesa_investigacion":
			return Vector2(d).normalized()
		if job == "Cocinando" and client.layers.buildings.has(c) and client.layers.buildings[c]["def"] == "fogata":
			return Vector2(d).normalized()
	if job == "Defendiendo":
		var best := Vector2.ZERO
		var bd := 3.0
		for a in client.animals.values():
			var dv := Vector2(a["cell"] - cell)
			if dv.length() < bd and dv != Vector2.ZERO:
				bd = dv.length()
				best = dv.normalized()
		return best
	return Vector2.DOWN if job in PawnView.WORK_FX else Vector2.ZERO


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
			v.fx_parent = _fx
			v.setup(id, a["def"], pos)
			_sorted.add_child(v)
			_animal_views[id] = v
			Sfx.play("growl", pos, 0.9, 0.1, _fx)
		v.target = pos
		v.set_state(a["hp"], a["state"] == "flee")


## Elige un colono (o ninguno con -1) como si se hubiera hecho clic.
## Cada charla, pelea o favor muestra sobre la cabeza de cada uno cómo le cayó:
## ++, +, - o --, como en las novelas de convivencia.
func _on_journal(e: Dictionary) -> void:
	if e.get("k", "") != "social" or not e.has("d"):
		return
	var who: Array = e["who"]
	if e.get("i", "") == "pelea" and _pawn_views.has(who[0]):
		var at: Vector2 = _pawn_views[who[0]].position
		Fx.burst(_fx, "dust", at + Vector2(0, 6))
		Sfx.play("hit", at, 0.6, 0.1, _fx)
	for i in mini(2, who.size()):
		var pv = _pawn_views.get(who[i])
		if pv == null:
			continue
		var d := int(e["d"][i])
		var l := Label.new()
		l.text = SocialSystem.symbol(d)
		l.add_theme_font_size_override("font_size", 13)
		l.add_theme_color_override("font_color", UIWindow.delta_color(d))
		l.add_theme_color_override("font_outline_color", Color(0.06, 0.04, 0.03))
		l.add_theme_constant_override("outline_size", 4)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.size = Vector2(40, 18)
		l.position = pv.position + Vector2(-20, -46 - i * 2)
		l.modulate.a = 0.0
		_fx.add_child(l)
		var tw := l.create_tween()
		tw.tween_property(l, "modulate:a", 1.0, 0.15)
		tw.parallel().tween_property(l, "position:y", l.position.y - 14.0, 1.8).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
		tw.tween_property(l, "modulate:a", 0.0, 0.5)
		tw.tween_callback(l.queue_free)


func select(id: int) -> void:
	_select(id)


func _select(id: int) -> void:
	if _pawn_views.has(selected_id):
		_pawn_views[selected_id].selected = false
	selected_id = id
	if _pawn_views.has(id):
		_pawn_views[id].selected = true
	selection_changed.emit(id)


func focus_pawn(id: int) -> void:
	_select(id)
	if _pawn_views.has(id):
		var tw := create_tween()
		tw.tween_property(camera, "position", _pawn_views[id].position, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _process(delta: float) -> void:
	if client == null or client.map == null:
		return
	var minute: int = client.state.get("minute_of_day", 720)
	_night.color = daylight(minute)
	PawnView.anim_speed = maxf(1.0, float(client.state.get("speed", 1)))
	_walk_input(delta)
	var t := Time.get_ticks_msec() / 1000.0
	# La luz del fuego se nota de noche; de día apenas un resplandor, si no lava los colores.
	var dark := clampf(1.0 - _night.color.v, 0.0, 1.0)
	var glow := 0.18 + 0.95 * smoothstep(0.0, 0.5, dark)
	for f in _fires.values():
		var l: PointLight2D = f["light"]
		l.energy = glow * (1.0 + 0.1 * sin(t * 11.0 + l.position.x) + 0.06 * sin(t * 23.0))
	_update_ambient(minute, delta)
	var c := world_to_cell(get_global_mouse_position())
	if c != _hover:
		_hover = c
		overlay.hover_cell = c
		overlay.queue_redraw()
		hovered_cell_changed.emit(c)
		if _drag_start != Vector2i(-1, -1):
			overlay.drag_rect = _rect_between(_drag_start, c)
			overlay.drag_color = TOOLS[tool][2]
			overlay.queue_redraw()


func _update_ambient(minute: int, delta: float) -> void:
	var h := minute / 60.0
	var night := h >= 20.0 or h < 5.5
	var view_size := get_viewport_rect().size / camera.zoom
	for p in [_fireflies, _motes]:
		p.position = camera.get_screen_center_position()
		p.emission_rect_extents = view_size * 0.55
	_fireflies.emitting = night
	_motes.emitting = not night and h > 7.0 and h < 18.5
	_mood_t -= delta
	if _mood_t <= 0:
		_mood_t = 1.0
		var threat := not client.animals.is_empty()
		Sfx.set_music("threat" if threat else ("night" if night else "day"))
		Sfx.set_ambience("night_loop" if night else "wind_loop", 0.35)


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
	Sfx.play("ui_click", null, 0.5)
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
			Sfx.ui_click()
	elif mb.button_index == MOUSE_BUTTON_RIGHT and possessed_id != -1:
		# Encarnado: clic derecho hace lo que corresponda ahí (talar, comer, curar...) o camina.
		Net.send_command(SimCommands.pawn_act(possessed_id, world_to_cell(mouse)))
		overlay.ping(world_to_cell(mouse))
	elif mb.button_index == MOUSE_BUTTON_RIGHT and selected_id != -1:
		Net.send_command(SimCommands.move_pawn(selected_id, world_to_cell(mouse)))
		overlay.ping(world_to_cell(mouse))
