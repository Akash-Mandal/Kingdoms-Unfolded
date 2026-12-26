extends RefCounted
## Structure-of-arrays plants with growth from 0 (sapling) to 1 (mature).

var _position := PackedVector2Array()
var _kind := PackedByteArray()
var _growth := PackedFloat32Array()
var _maturity_days := PackedFloat32Array()
var _alive := PackedByteArray()
var _free := PackedInt32Array()

func add(at: Vector2, kind: int, maturity_days: float) -> int:
	var id: int
	if _free.is_empty():
		id = _alive.size()
		_position.append(at)
		_kind.append(kind)
		_growth.append(0.0)
		_maturity_days.append(maturity_days)
		_alive.append(1)
	else:
		id = _free[_free.size() - 1]
		_free.resize(_free.size() - 1)
		_position[id] = at
		_kind[id] = kind
		_growth[id] = 0.0
		_maturity_days[id] = maturity_days
		_alive[id] = 1
	return id

func remove(id: int) -> void:
	if id >= 0 and id < _alive.size() and _alive[id] == 1:
		_alive[id] = 0
		_free.append(id)

func count() -> int:
	return _alive.size() - _free.size()

func kind(id: int) -> int:
	return _kind[id]

func growth(id: int) -> float:
	return _growth[id]

func step(days: float) -> void:
	for id in _alive.size():
		if _alive[id] == 1:
			_growth[id] = minf(1.0, _growth[id] + days / maxf(_maturity_days[id], 0.001))

func query(at: Vector2, radius: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	for id in _alive.size():
		if _alive[id] == 1 and _position[id].distance_squared_to(at) <= radius * radius:
			out.append(id)
	return out
