class_name Pathfinder
extends RefCounted
## Búsqueda de caminos sobre la grilla con AStarGrid2D (hecho en C++ dentro de Godot).

var _astar := AStarGrid2D.new()


func build(map: WorldMap) -> void:
	_astar.region = Rect2i(0, 0, map.width, map.height)
	_astar.cell_size = Vector2(1, 1)
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_astar.update()
	for y in map.height:
		for x in map.width:
			update_cell(map, Vector2i(x, y))


func update_cell(map: WorldMap, c: Vector2i) -> void:
	var solid := not map.is_passable(c)
	_astar.set_point_solid(c, solid)
	if not solid:
		_astar.set_point_weight_scale(c, map.move_cost(c))


func is_walkable(c: Vector2i) -> bool:
	return _astar.is_in_boundsv(c) and not _astar.is_point_solid(c)


## Devuelve el camino incluyendo la celda de origen, o vacío si no hay camino.
func find_path(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	if not is_walkable(from) or not is_walkable(to):
		return []
	return _astar.get_id_path(from, to)
