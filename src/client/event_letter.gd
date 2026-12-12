class_name EventLetter
extends PanelContainer
## Carta ilustrada para los sucesos grandes (ola de frío, cápsula, un recién
## llegado, una muerte, un noviazgo, una pelea...). Aparece arriba al centro,
## no pausa el juego y se cierra con Entendido o Esc. Si llegan varias juntas,
## se muestran de a una.

## id -> [título, ilustración]
const LETTERS := {
	"frio": ["Ola de frío", "frio"],
	"capsula": ["Cápsula de suministros", "capsula"],
	"recien_llegado": ["Alguien pide quedarse", "recien_llegado"],
	"plaga": ["Plaga de hongos", "plaga"],
	"rastrero": ["Un depredador acecha", "rastrero"],
	"muerte": ["Una pérdida", "funeral"],
	"noviazgo": ["Amor en la frontera", "romance"],
	"pelea": ["Se fueron a las manos", "pelea"],
}

var _queue: Array = []  # [id, texto]
var _image: TextureRect
var _title: Label
var _body: Label


func _ready() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	add_child(box)
	_title = Label.new()
	_title.theme_type_variation = "TitleLabel"
	_title.add_theme_font_size_override("font_size", 20)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_title)
	var frame := PanelContainer.new()
	frame.theme_type_variation = "HudPanel"
	box.add_child(frame)
	_image = TextureRect.new()
	_image.custom_minimum_size = Vector2(480, 270)
	_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_image.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	frame.add_child(_image)
	_body = Label.new()
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.custom_minimum_size = Vector2(480, 0)
	_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_body.add_theme_font_size_override("font_size", 15)
	box.add_child(_body)
	var ok := Button.new()
	ok.text = "Entendido"
	ok.focus_mode = Control.FOCUS_NONE
	ok.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ok.custom_minimum_size = Vector2(140, 32)
	ok.pressed.connect(func():
		Sfx.ui_click()
		close())
	box.add_child(ok)
	hide()


## Qué carta corresponde a un aviso del juego ("" si es un aviso común).
static func letter_for_event(text: String) -> String:
	if text.begins_with("Ola de frío"):
		return "frio"
	if text.begins_with("Cayó una cápsula"):
		return "capsula"
	if text.begins_with("Llegó") and "quedarse" in text:
		return "recien_llegado"
	if text.begins_with("Plaga de hongos"):
		return "plaga"
	if text.begins_with("Apareció un rastrero"):
		return "rastrero"
	if text.begins_with("Murió"):
		return "muerte"
	return ""


static func texture(id: String) -> Texture2D:
	var path := "res://assets/art/events/%s.png" % LETTERS[id][1]
	return load(path) if ResourceLoader.exists(path) else null


func push(id: String, text: String) -> void:
	if not LETTERS.has(id):
		return
	_queue.append([id, text])
	if not visible:
		_next()


func _next() -> void:
	if _queue.is_empty():
		hide()
		return
	var item: Array = _queue.pop_front()
	_title.text = LETTERS[item[0]][0]
	_image.texture = texture(item[0])
	_image.get_parent().visible = _image.texture != null
	_body.text = item[1]
	modulate.a = 0.0
	show()
	create_tween().tween_property(self, "modulate:a", 1.0, 0.3)
	Sfx.play("ui_open", null, 0.6)


func close() -> void:
	_next()
