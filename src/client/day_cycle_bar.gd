class_name DayCycleBar
extends Control
## Tira con el ciclo de 24 h (noche, amanecer, día, atardecer) y una marca en la hora actual.

var minute := 720


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_rect(r.grow(1), Color("0f0b0a"))
	var steps := 48
	var w := size.x / steps
	for i in steps:
		var m := int(i * 1440.0 / steps)
		var c := WorldView.daylight(m) * Color(0.62, 0.78, 0.95)
		if m >= 7 * 60 and m < 18 * 60:
			c = Color("c9a05a").lerp(Color("e6c98f"), 1.0 - absf(m - 750.0) / 330.0)
		draw_rect(Rect2(i * w, 0, ceilf(w), size.y), c)
	var x := clampf(minute / 1440.0 * size.x, 1, size.x - 1)
	draw_rect(Rect2(x - 2, -2, 4, size.y + 4), Color("241c1c"))
	draw_rect(Rect2(x - 1, -1, 2, size.y + 2), Color("f2e6c9"))
