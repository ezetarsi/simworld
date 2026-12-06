class_name MovementSystem
extends SimSystem
## Mueve a los colonos por su camino. Velocidad base: 4 tiles por segundo a x1.

signal pawn_arrived(pawn: Pawn)

const TILES_PER_TICK := 0.2
const DIAGONAL := 1.41421356


func _init() -> void:
	name = "movement"


func tick(sim: Simulation) -> void:
	for pawn: Pawn in sim.pawns.values():
		if not pawn.is_moving():
			continue
		if not HealthSystem.can_act(pawn):
			pawn.path.clear()
			pawn.progress = 0.0
			continue
		var next := pawn.next_cell()
		if not sim.pathfinder.is_walkable(next):
			_replan(sim, pawn)
			continue
		var step_len := DIAGONAL if (next - pawn.cell).abs() == Vector2i.ONE else 1.0
		pawn.progress += TILES_PER_TICK * float(pawn.health.get("move", 1.0)) / (step_len * sim.map.move_cost(next))
		pawn.dirty = true
		if pawn.progress >= 1.0:
			pawn.cell = pawn.path.pop_front()
			pawn.progress = pawn.progress - 1.0 if pawn.is_moving() else 0.0
			if not pawn.is_moving():
				pawn_arrived.emit(pawn)


func _replan(sim: Simulation, pawn: Pawn) -> void:
	var target: Vector2i = pawn.path.back()
	var new_path := sim.pathfinder.find_path(pawn.cell, target)
	pawn.progress = 0.0
	pawn.path = new_path.slice(1) if not new_path.is_empty() else []
	pawn.dirty = true
