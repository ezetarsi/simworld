extends Node
## Sonido: efectos (con o sin posición en el mapa), ambiente en loop y música
## que cambia según el momento (día, noche, amenaza). Si falta un archivo, calla.

const SFX_DIR := "res://assets/audio/sfx/%s.mp3"
const MUSIC_DIR := "res://assets/audio/music/%s.mp3"
const MAX_VOICES := 14

var master_volume := 1.0
var music_volume := 0.55
var sfx_volume := 0.9

var _cache: Dictionary = {}
var _voices: Array = []
var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _music_mood := ""
var _ambience: AudioStreamPlayer
var _ambience_name := ""
var _last_play: Dictionary = {}  # nombre -> ms, para no amontonar el mismo sonido


func _ready() -> void:
	_music_a = AudioStreamPlayer.new()
	_music_b = AudioStreamPlayer.new()
	_ambience = AudioStreamPlayer.new()
	for p in [_music_a, _music_b, _ambience]:
		p.volume_db = -80
		add_child(p)


func stream(name: String, music := false) -> AudioStream:
	var key := ("m:" if music else "s:") + name
	if _cache.has(key):
		return _cache[key]
	var path := (MUSIC_DIR if music else SFX_DIR) % name
	var s: AudioStream = load(path) if ResourceLoader.exists(path) else null
	if s is AudioStreamMP3 and (music or name.ends_with("_loop")):
		(s as AudioStreamMP3).loop = true
	_cache[key] = s
	return s


func _linear_db(v: float) -> float:
	return linear_to_db(maxf(v, 0.0001))


## Efecto suelto. Con `at` suena en ese punto del mundo (más bajo si está lejos de la cámara).
func play(name: String, at = null, volume := 1.0, pitch_var := 0.08, parent: Node = null) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var now := Time.get_ticks_msec()
	if now - int(_last_play.get(name, -1000)) < 60:
		return
	_last_play[name] = now
	var s := stream(name)
	if s == null:
		return
	_voices = _voices.filter(func(v): return is_instance_valid(v))
	if _voices.size() >= MAX_VOICES:
		return
	var p: Node
	if at is Vector2 and parent != null:
		var p2 := AudioStreamPlayer2D.new()
		p2.position = at
		p2.max_distance = 1400
		p2.attenuation = 1.6
		p = p2
		parent.add_child(p2)
		p2.stream = s
		p2.volume_db = _linear_db(volume * sfx_volume * master_volume)
		p2.pitch_scale = 1.0 + randf_range(-pitch_var, pitch_var)
		p2.play()
		p2.finished.connect(p2.queue_free)
	else:
		var p1 := AudioStreamPlayer.new()
		p = p1
		add_child(p1)
		p1.stream = s
		p1.volume_db = _linear_db(volume * sfx_volume * master_volume)
		p1.pitch_scale = 1.0 + randf_range(-pitch_var, pitch_var)
		p1.play()
		p1.finished.connect(p1.queue_free)
	_voices.append(p)


func ui_click() -> void:
	play("ui_click", null, 0.55, 0.05)


## Música según el momento: "day", "night", "threat" o "" (silencio). Cruza en 3 s.
func set_music(mood: String) -> void:
	if mood == _music_mood or DisplayServer.get_name() == "headless":
		return
	_music_mood = mood
	var s := stream(mood, true) if mood != "" else null
	var old := _music_a if _music_a.playing and _music_a.volume_db > -60 else _music_b
	var new := _music_b if old == _music_a else _music_a
	var tw := create_tween().set_parallel(true)
	tw.tween_property(old, "volume_db", -80.0, 3.0)
	if s != null:
		new.stream = s
		new.volume_db = -80
		new.play()
		tw.tween_property(new, "volume_db", _linear_db(music_volume * master_volume), 3.0)


func set_ambience(name: String, volume := 0.5) -> void:
	if name == _ambience_name or DisplayServer.get_name() == "headless":
		return
	_ambience_name = name
	var s := stream(name) if name != "" else null
	var tw := create_tween()
	tw.tween_property(_ambience, "volume_db", -80.0, 1.5)
	if s != null:
		tw.tween_callback(func():
			_ambience.stream = s
			_ambience.play())
		tw.tween_property(_ambience, "volume_db", _linear_db(volume * sfx_volume * master_volume), 2.0)


## Loop atado a un lugar del mapa (por ejemplo, el crepitar de una fogata).
func loop_at(name: String, parent: Node, at: Vector2, volume := 0.6) -> AudioStreamPlayer2D:
	if DisplayServer.get_name() == "headless":
		return null
	var s := stream(name)
	if s == null:
		return null
	var p := AudioStreamPlayer2D.new()
	p.stream = s
	p.position = at
	p.max_distance = 700
	p.attenuation = 2.0
	p.volume_db = _linear_db(volume * sfx_volume * master_volume)
	parent.add_child(p)
	p.play()
	return p
