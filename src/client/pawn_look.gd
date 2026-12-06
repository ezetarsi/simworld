class_name PawnLook
extends RefCounted
## Aspecto de un colono (piel, pelo, ropa, sombrero, mochila). Sale del nombre,
## así todos los jugadores ven lo mismo sin mandarlo por la red.

const SKIN := ["f3d2b3", "e8be96", "d6a47a", "b98257", "93603f", "6e452e", "4f3122"]
const HAIR := ["2a1f1c", "3b2a22", "5a3a26", "7a4a2a", "a0643a", "c9954f", "e2c07a", "8a3b2a"]
const HAIR_DYED := ["4f9a8a", "b5532e", "7a5c8f"]
const SHIRTS := ["c8783f", "a8323a", "4f7fae", "6a924a", "e0b050", "d6cbb8", "7a5c8f", "4f9a8a", "8c6440"]
const PANTS := ["4a5470", "5a4a3a", "3e3a3a", "6b5a40", "40504a", "57524e"]
const COATS := ["8c6440", "5e4527", "4a5470", "6b3a30", "40504a", "a0703c"]
const HATS := ["b07a46", "4f7fae", "a8323a", "6a924a", "77706a", "e0b050"]
const STYLES := ["corto", "corto", "largo", "rulos", "rodete", "cresta", "rapado", "pelado"]


static func make(name: String, age: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = name.hash()
	var pick := func(a: Array) -> Color: return Color(String(a[rng.randi() % a.size()]))
	var look := {}
	look["skin"] = pick.call(SKIN)
	var hair: Color = pick.call(HAIR)
	if rng.randf() < 0.08:
		hair = pick.call(HAIR_DYED)
	if age > 55:
		hair = hair.lerp(Color("c9c2b8"), clampf((age - 50) / 25.0, 0.3, 0.9))
	look["hair_col"] = hair
	look["hair"] = STYLES[rng.randi() % STYLES.size()]
	look["beard"] = rng.randf() < 0.28
	look["shirt"] = pick.call(SHIRTS)
	look["pants"] = pick.call(PANTS)
	var r := rng.randf()
	look["coat"] = "" if r < 0.5 else ("chaleco" if r < 0.8 else "saco")
	look["coat_col"] = pick.call(COATS)
	r = rng.randf()
	look["hat"] = "" if r < 0.5 else ["gorra", "sombrero", "casco", "panuelo"][rng.randi() % 4]
	look["hat_col"] = pick.call(HATS)
	look["pack"] = rng.randf() < 0.45
	return look


## Capas en orden de dibujo para una dirección (0 abajo, 1 arriba, 2 costado).
## Cada elemento: [nombre de la hoja, color o null si no se tiñe].
static func layers(look: Dictionary, dir: int) -> Array:
	var out := []
	if look["pack"] and dir == 0:
		out.append(["pack", null])
	out.append(["body", look["skin"]])
	out.append(["face", null])
	out.append(["pants", look["pants"]])
	out.append(["boots", null])
	out.append(["shirt", look["shirt"]])
	if look["coat"] != "":
		out.append(["coat_" + look["coat"], look["coat_col"]])
	if look["beard"]:
		out.append(["beard", look["hair_col"]])
	if look["hair"] != "pelado":
		out.append(["hair_" + look["hair"], look["hair_col"]])
	if look["hat"] != "":
		out.append(["hat_" + look["hat"], look["hat_col"]])
	if look["pack"] and dir != 0:
		out.append(["pack", null])
	return out


## Dibuja el colono en un CanvasItem (para retratos de la interfaz).
static func draw_on(ci: CanvasItem, look: Dictionary, dest: Rect2, dir := 0, frame := 0) -> void:
	for l in layers(look, dir):
		var tex := Art.char_layer(l[0])
		var col: Color = l[1] if l[1] != null else Color.WHITE
		ci.draw_texture_rect_region(tex, dest, Rect2(frame * 32, dir * 32, 32, 32), col)
