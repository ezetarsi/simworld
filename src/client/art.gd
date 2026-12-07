class_name Art
extends RefCounted
## Acceso al arte generado por tools/gen_art.py (estilo "Frontera Ocre") y a la
## paleta que comparten el mundo y la interfaz.

const TILE := 32

# Paleta compartida (ver docs/estilo.md).
const INK := Color("241c1c")
const CREAM := Color("f2e6c9")
const GOLD := Color("f0c05a")
const BRASS := Color("c9a05a")
const BRASS_DARK := Color("8a6a3e")
const RUST := Color("d0643b")
const LEAF := Color("8fb04f")
const TEAL := Color("86c9ae")
const SKY := Color("9cc6d6")
const MUTED := Color("a39a8e")
const BLOOD := Color("d0503e")

const TERRAIN := preload("res://assets/art/terrain.png")
const FLORA := preload("res://assets/art/flora.png")
const BUILDINGS := preload("res://assets/art/buildings.png")
const FIRE := preload("res://assets/art/fire.png")
const PARTICLES := preload("res://assets/art/particles.png")
const ICONS := preload("res://assets/art/icons.png")
const ICONS_X2 := preload("res://assets/art/icons_x2.png")
const RASTRERO := preload("res://assets/art/rastrero.png")
const TOOLS := preload("res://assets/art/chars/tools.png")

## Cuadros de flora.png (32x48).
enum Flora { TREE_A, TREE_B, PINE, ALIEN, BUSH_A, BUSH_B, ROCK_A, ROCK_B, STUMP }

## Orden de íconos en icons.png (mismo orden que ICONS en gen_art.py).
const ICON_NAMES := ["select", "cut", "mine", "harvest", "cancel", "stockpile", "unstockpile", "pared",
	"pared_piedra", "puerta", "cama", "fogata", "mesa_investigacion", "work", "save", "predator", "possess",
	"pause", "play1", "play2", "play3", "item_madera", "item_piedra", "item_bayas", "item_comida", "item_carne",
	"food", "rest", "mood", "temp", "sun", "moon", "blood", "downed", "skull", "star", "colonist", "relations", "journal"]

const TOOL_NAMES := ["hacha", "pico", "martillo", "cuchillo", "libro", "bolsa"]
const PARTICLE_NAMES := ["leaf", "chip", "pebble", "spark", "smoke", "blood", "dust", "firefly"]

static var _icon_cache: Dictionary = {}
static var _ui_icon_cache: Dictionary = {}
static var _char_cache: Dictionary = {}


static func icon(name: String) -> AtlasTexture:
	if _icon_cache.has(name):
		return _icon_cache[name]
	var i := ICON_NAMES.find(name)
	var t := AtlasTexture.new()
	t.atlas = ICONS
	t.region = Rect2(maxi(i, 0) * 16, 0, 16, 16)
	_icon_cache[name] = t
	return t


## Ícono al doble (32x32) para la interfaz: así el pixel art queda nítido.
static func ui_icon(name: String) -> AtlasTexture:
	if _ui_icon_cache.has(name):
		return _ui_icon_cache[name]
	var i := ICON_NAMES.find(name)
	var t := AtlasTexture.new()
	t.atlas = ICONS_X2
	t.region = Rect2(maxi(i, 0) * 32, 0, 32, 32)
	_ui_icon_cache[name] = t
	return t


static func item_icon(def_id: String) -> AtlasTexture:
	return icon("item_" + def_id) if ICON_NAMES.has("item_" + def_id) else icon("stockpile")


static func region(tex: Texture2D, r: Rect2) -> AtlasTexture:
	var t := AtlasTexture.new()
	t.atlas = tex
	t.region = r
	return t


static func particle(name: String) -> AtlasTexture:
	return region(PARTICLES, Rect2(PARTICLE_NAMES.find(name) * 8, 0, 8, 8))


static func tool_tex(name: String) -> AtlasTexture:
	return region(TOOLS, Rect2(TOOL_NAMES.find(name) * 16, 0, 16, 16))


## Hoja de una capa de personaje (4 cuadros x 3 direcciones de 32x32).
static func char_layer(name: String) -> Texture2D:
	if not _char_cache.has(name):
		_char_cache[name] = load("res://assets/art/chars/%s.png" % name)
	return _char_cache[name]
