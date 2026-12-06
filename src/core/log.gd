extends Node
## Log simple con nivel y etiqueta. Godot ya guarda todo lo impreso en
## user://logs/godot.log, así que alcanza con imprimir con formato uniforme.

enum Level { DEBUG, INFO, WARN, ERROR }

var min_level: int = Level.INFO


func _fmt(level_name: String, tag: String, msg: String) -> String:
	var t := Time.get_datetime_string_from_system(false, true)
	return "%s [%s] %s: %s" % [t, level_name, tag, msg]


func debug(tag: String, msg: String) -> void:
	if min_level <= Level.DEBUG:
		print(_fmt("DEBUG", tag, msg))


func info(tag: String, msg: String) -> void:
	if min_level <= Level.INFO:
		print(_fmt("INFO", tag, msg))


func warn(tag: String, msg: String) -> void:
	if min_level <= Level.WARN:
		push_warning(_fmt("WARN", tag, msg))
		print(_fmt("WARN", tag, msg))


func error(tag: String, msg: String) -> void:
	push_error(_fmt("ERROR", tag, msg))
	printerr(_fmt("ERROR", tag, msg))
