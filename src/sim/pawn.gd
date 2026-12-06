class_name Pawn
extends RefCounted
## Un colono: quién es (bio, fija) y dónde está (posición, cambia seguido).

var id: int
var name: String
var bio: Dictionary = {}  # ver ColonistGen.generate()
var cell: Vector2i
var path: Array[Vector2i] = []  # celdas que faltan, sin incluir la actual
var progress: float = 0.0       # 0..1 hacia path[0]
var dirty: bool = true          # cambió desde la última sincronización
var job: Dictionary = {}        # trabajo actual (ver JobSystem), vacío si está libre
var carry: Dictionary = {}      # lo que lleva en las manos {"def", "count"}
var priorities: Dictionary = {} # tipo de trabajo -> 0 (no hace) o 1..4 (1 = primero)
var forced: bool = false        # un jugador lo mandó a moverse: no busca trabajo hasta llegar
var needs: Dictionary = {"food": 0.8, "rest": 0.9}  # 0..1
var mood: float = 0.5           # 0..1
var thoughts: Array = []        # [[id, valor], ...] lo que hoy le pesa en el ánimo
var memories: Array = []        # [{"id", "until"}] pensamientos que duran un tiempo
var sleeping: bool = false
var bed: Vector2i = Vector2i(-1, -1)  # cama asignada
var temp: float = 14.0          # temperatura donde está parado


func _init() -> void:
	# Cada colono con sus propios diccionarios y listas (nunca compartidos).
	path = []
	job = {}
	carry = {}
	priorities = {}
	needs = {"food": 0.8, "rest": 0.9}
	thoughts = []
	memories = []
	bio = {}


func next_cell() -> Vector2i:
	return path[0] if not path.is_empty() else cell


func is_moving() -> bool:
	return not path.is_empty()


func to_dict() -> Dictionary:
	return {"id": id, "name": name, "bio": bio, "cell": cell, "path": Array(path), "progress": progress,
		"job": job.duplicate(true), "carry": carry.duplicate(), "priorities": priorities.duplicate(), "forced": forced,
		"needs": needs.duplicate(), "mood": mood, "thoughts": thoughts.duplicate(true), "memories": memories.duplicate(true),
		"sleeping": sleeping, "bed": bed, "temp": temp}


static func from_dict(d: Dictionary) -> Pawn:
	var p := Pawn.new()
	p.id = int(d["id"])
	p.name = String(d["name"])
	p.bio = d.get("bio", {})
	p.cell = d["cell"]
	for c in d.get("path", []):
		p.path.append(c)
	p.progress = float(d.get("progress", 0.0))
	p.job = d.get("job", {})
	p.carry = d.get("carry", {})
	p.priorities = d.get("priorities", {})
	p.forced = d.get("forced", false)
	p.needs = d.get("needs", p.needs)
	p.mood = d.get("mood", 0.5)
	p.thoughts = d.get("thoughts", [])
	p.memories = d.get("memories", [])
	p.sleeping = d.get("sleeping", false)
	p.bed = d.get("bed", Vector2i(-1, -1))
	p.temp = d.get("temp", 14.0)
	return p


## Lo mínimo que necesita un cliente para dibujarlo.
func to_sync() -> Dictionary:
	return {"id": id, "cell": cell, "next": next_cell(), "progress": progress,
		"job": JobSystem.label(job, forced), "carry": carry, "sleeping": sleeping}


## Estado que cambia despacio (necesidades, ánimo, prioridades). Viaja por canal
## confiable una vez por segundo, aparte de las posiciones.
func to_status() -> Dictionary:
	return {"id": id, "priorities": priorities,
		"needs": {"food": snappedf(needs["food"], 0.01), "rest": snappedf(needs["rest"], 0.01)},
		"mood": snappedf(mood, 0.01), "thoughts": thoughts, "temp": temp}
