class_name WorldLayers
extends RefCounted
## Lo que hay sobre el mapa además del terreno: objetos en el suelo, órdenes
## (talar, minar, recolectar), construcciones y planos, y zonas de almacén.
## Lo usan el servidor y los clientes: el servidor registra cada cambio y
## los clientes aplican esa misma lista, así ambos quedan iguales.

signal changed
signal feature_changed(cell: Vector2i, feature: int)
signal event_logged(text: String)
signal pawn_added(data: Dictionary)  # llegó un colono nuevo a mitad de partida

const DESIGNATION_CUT := "cut"
const DESIGNATION_MINE := "mine"
const DESIGNATION_HARVEST := "harvest"

var map: WorldMap
var items: Dictionary = {}         # Vector2i -> {"def": String, "count": int}
var designations: Dictionary = {}  # Vector2i -> String
var buildings: Dictionary = {}     # Vector2i -> {"def", "built", "progress", "delivered": {def: n}}
var stockpile: Dictionary = {}     # Vector2i -> true
var events: Array = []  # últimos sucesos para mostrar ("Murió Mara: se desangró")
var record: bool = false
## Registro detallado de lo que hacen y ven los colonos (ver ChronicleSystem).
## Cada entrada: {"t": tick, "who": [ids], "k": tipo, "txt": texto, ...}
var journal: Array = []
const JOURNAL_MAX := 3000
const JOURNAL_SAVED := 600
signal journal_added(entry: Dictionary)
var _changes: Array = []


func _init(p_map: WorldMap = null) -> void:
	map = p_map


# --- Cambios (el servidor los registra) ---

func set_item(c: Vector2i, item: Dictionary) -> void:
	if item.is_empty() or int(item.get("count", 0)) <= 0:
		items.erase(c)
		_log("item", c, {})
	else:
		items[c] = {"def": item["def"], "count": int(item["count"])}
		_log("item", c, items[c])


func set_designation(c: Vector2i, kind: String) -> void:
	if kind == "":
		designations.erase(c)
	else:
		designations[c] = kind
	_log("designation", c, kind)


func set_building(c: Vector2i, b: Dictionary) -> void:
	if b.is_empty():
		buildings.erase(c)
	else:
		buildings[c] = b.duplicate(true)
	_log("building", c, b.duplicate(true))


func set_stockpile(c: Vector2i, on: bool) -> void:
	if on:
		stockpile[c] = true
	else:
		stockpile.erase(c)
	_log("stockpile", c, on)


func set_feature(c: Vector2i, f: int) -> void:
	map.set_feature(c, f)
	_log("feature", c, f)
	feature_changed.emit(c, f)


func set_blocked(c: Vector2i, on: bool) -> void:
	if on:
		map.blocked[c] = true
	else:
		map.blocked.erase(c)
	_log("blocked", c, on)


func log_event(text: String) -> void:
	events.append(text)
	if events.size() > 30:
		events.pop_front()
	_log("event", Vector2i.ZERO, text)
	event_logged.emit(text)


func log_journal(entry: Dictionary) -> void:
	journal.append(entry)
	if journal.size() > JOURNAL_MAX:
		journal = journal.slice(journal.size() - JOURNAL_MAX)
	_log("journal", Vector2i.ZERO, entry)
	journal_added.emit(entry)


func _log(layer: String, c: Vector2i, value) -> void:
	if record:
		_changes.append([layer, c, value])


func log_new_pawn(data: Dictionary) -> void:
	_log("pawn", Vector2i.ZERO, data)


func take_changes() -> Array:
	var out := _changes
	_changes = []
	return out


## Aplica cambios recibidos del servidor (sin volver a registrarlos).
func apply_changes(list: Array) -> void:
	var was := record
	record = false
	for ch in list:
		var c: Vector2i = ch[1]
		match ch[0]:
			"item": set_item(c, ch[2])
			"designation": set_designation(c, ch[2])
			"building": set_building(c, ch[2])
			"stockpile": set_stockpile(c, ch[2])
			"feature": set_feature(c, ch[2])
			"blocked": set_blocked(c, ch[2])
			"event": log_event(ch[2])
			"journal": log_journal(ch[2])
			"pawn": pawn_added.emit(ch[2])
	record = was
	if not list.is_empty():
		changed.emit()


# --- Consultas ---

func item_at(c: Vector2i) -> Dictionary:
	return items.get(c, {})


func is_blueprint(c: Vector2i) -> bool:
	return buildings.has(c) and not buildings[c]["built"]


## Cuánto falta entregar de cada material para un plano.
static func missing_materials(b: Dictionary, building_def: Dictionary) -> Dictionary:
	var out := {}
	var cost: Dictionary = building_def.get("cost", {})
	for m in cost:
		var left := int(cost[m]) - int(b["delivered"].get(m, 0))
		if left > 0:
			out[m] = left
	return out


func count_items(def_id: String, only_stockpile: bool = false) -> int:
	var n := 0
	for c in items:
		if items[c]["def"] == def_id and (not only_stockpile or stockpile.has(c)):
			n += items[c]["count"]
	return n


# --- Foto completa ---

func serialize() -> Dictionary:
	return {
		"items": _pairs(items),
		"designations": _pairs(designations),
		"buildings": _pairs(buildings),
		"stockpile": stockpile.keys(),
		"events": events.duplicate(),
		"journal": journal.slice(maxi(0, journal.size() - JOURNAL_SAVED)),
	}


func load_from(d: Dictionary) -> void:
	items.clear()
	designations.clear()
	buildings.clear()
	stockpile.clear()
	for p in d.get("items", []):
		items[p[0]] = p[1]
	for p in d.get("designations", []):
		designations[p[0]] = p[1]
	for p in d.get("buildings", []):
		buildings[p[0]] = p[1]
	for c in d.get("stockpile", []):
		stockpile[c] = true
	events = d.get("events", []).duplicate()
	journal = d.get("journal", []).duplicate(true)
	changed.emit()


static func _pairs(dict: Dictionary) -> Array:
	var out := []
	for k in dict:
		out.append([k, dict[k]])
	return out
