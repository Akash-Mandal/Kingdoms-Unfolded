extends RefCounted
## Structure-of-arrays agent positions on the ground plane. Ids are slot
## indices and are reused after removal.

var _position := PackedVector2Array()
var _target := PackedVector2Array()
var _speed := PackedFloat32Array()
var _alive := PackedByteArray()
var _free := PackedInt32Array()

func add(at: Vector2, speed: float) -> int:
	var id: int
	if _free.is_empty():
		id = _alive.size()
		_position.append(at)
		_target.append(at)
		_speed.append(speed)
		_alive.append(1)
	else:
		id = _free[_free.size() - 1]
		_free.resize(_free.size() - 1)
		_position[id] = at
		_target[id] = at
		_speed[id] = speed
		_alive[id] = 1
	return id

func remove(id: int) -> void:
	if is_alive(id):
		_alive[id] = 0
		_free.append(id)

func is_alive(id: int) -> bool:
	return id >= 0 and id < _alive.size() and _alive[id] == 1

func count() -> int:
	return _alive.size() - _free.size()

func position(id: int) -> Vector2:
	return _position[id]

func set_target(id: int, target: Vector2) -> void:
	if is_alive(id):
		_target[id] = target

func step(dt: float) -> void:
	for id in _alive.size():
		if _alive[id] == 1:
			_position[id] = _position[id].move_toward(_target[id], _speed[id] * dt)

func query(at: Vector2, radius: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	for id in _alive.size():
		if _alive[id] == 1 and _position[id].distance_squared_to(at) <= radius * radius:
			out.append(id)
	return out
