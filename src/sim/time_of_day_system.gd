class_name TimeOfDaySystem
extends SimSystem
## Hora del día dentro del juego. 1 minuto de juego por tick:
## un día completo = 1440 ticks = 72 segundos reales a velocidad x1.

const MINUTES_PER_DAY := 1440
const START_MINUTE := 6 * 60  # la partida arranca a las 6:00


func _init() -> void:
	name = "time_of_day"


func tick(sim: Simulation) -> void:
	var total: int = sim.start_minute + sim.tick_count
	sim.state["day"] = total / MINUTES_PER_DAY + 1
	sim.state["minute_of_day"] = total % MINUTES_PER_DAY


static func format_time(state: Dictionary) -> String:
	var m: int = state.get("minute_of_day", 0)
	return "Día %d, %02d:%02d" % [state.get("day", 1), m / 60, m % 60]
