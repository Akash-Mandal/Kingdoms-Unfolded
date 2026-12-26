extends RefCounted
## Road/path graph. Node ids are stable.

var _graph := AStar2D.new()

func add_node(at: Vector2) -> int:
	var id: int = _graph.get_available_point_id()
	_graph.add_point(id, at)
	return id

func connect_nodes(a: int, b: int) -> void:
	if a != b and _graph.has_point(a) and _graph.has_point(b):
		_graph.connect_points(a, b)

func disconnect_nodes(a: int, b: int) -> void:
	if _graph.has_point(a) and _graph.has_point(b):
		_graph.disconnect_points(a, b)

## Node ids from `a` to `b`; empty when there is no route.
func find_path(a: int, b: int) -> PackedInt32Array:
	if not _graph.has_point(a) or not _graph.has_point(b):
		return PackedInt32Array()
	var out := PackedInt32Array()
	for id in _graph.get_id_path(a, b):
		out.append(id)
	return out
