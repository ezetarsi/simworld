class_name SimClock
extends RefCounted
## Reloj de tick fijo. Acumula el tiempo real y dice cuántos ticks de
## simulación corresponden, según la velocidad elegida.

const TICKS_PER_SECOND := 20
const TICK_DELTA := 1.0 / TICKS_PER_SECOND
const MAX_TICKS_PER_FRAME := 12  # evita la espiral de la muerte si un frame tarda mucho
const SPEEDS := [0, 1, 2, 3]  # 0 = pausa

var speed: int = 1:
	set(value):
		speed = clampi(value, 0, SPEEDS.size() - 1)

var _accum: float = 0.0


func advance(real_delta: float) -> int:
	if speed == 0:
		return 0
	# Acumulamos en "ticks" (no en segundos) para no perder precisión.
	_accum += real_delta * SPEEDS[speed] * TICKS_PER_SECOND
	var ticks := floori(_accum + 1e-6)
	_accum = maxf(_accum - ticks, 0.0)
	if ticks > MAX_TICKS_PER_FRAME:
		ticks = MAX_TICKS_PER_FRAME
		_accum = 0.0
	return ticks
