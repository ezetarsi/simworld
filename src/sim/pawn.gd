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


func next_cell() -> Vector2i:
	return path[0] if not path.is_empty() else cell


func is_moving() -> bool:
	return not path.is_empty()


func to_dict() -> Dictionary:
	return {"id": id, "name": name, "bio": bio, "cell": cell, "path": Array(path), "progress": progress,
		"job": job.duplicate(true), "carry": carry.duplicate(), "priorities": priorities.duplicate(), "forced": forced}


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
	return p


## Lo mínimo que necesita un cliente para dibujarlo.
func to_sync() -> Dictionary:
	return {"id": id, "cell": cell, "next": next_cell(), "progress": progress,
		"job": JobSystem.label(job, forced), "carry": carry, "priorities": priorities}
