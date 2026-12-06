class_name SimSystem
extends RefCounted
## Base de los sistemas de simulación (necesidades, salud, trabajos, clima...).
## Un sistema no toca nodos visuales: solo lee y escribe el estado.

var name: String = "system"


func setup(_sim: Simulation) -> void:
	pass


func tick(_sim: Simulation) -> void:
	pass
