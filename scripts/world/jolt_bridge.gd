extends Node3D
## One-way bridge from the simulation to Jolt: kinematic proxies that follow
## sim positions, for visual physics. Nothing is read back into the simulation.

const CAPS := {"minimal": 0, "lite": 32, "balanced": 128, "full": 512}

var _cap := 128
var _bodies: Dictionary = {} # sim id -> AnimatableBody3D
var _shape := CapsuleShape3D.new()

func _init() -> void:
	_shape.radius = 0.4
	_shape.height = 1.8

func set_fidelity(level: String) -> void:
	_cap = CAPS.get(level, 128)
	for id: int in _bodies.keys().slice(_cap):
		_drop(id)

func body_count() -> int:
	return _bodies.size()

## Makes the proxies match `ids`/`positions` (parallel arrays), up to the cap.
func sync(ids: PackedInt32Array, positions: PackedVector3Array) -> void:
	var wanted: Dictionary = {}
	for i in mini(mini(ids.size(), positions.size()), _cap):
		wanted[ids[i]] = positions[i]
	for id: int in _bodies.keys():
		if not wanted.has(id):
			_drop(id)
	for id: int in wanted:
		var body: AnimatableBody3D = _bodies.get(id)
		if body == null:
			body = AnimatableBody3D.new()
			var holder := CollisionShape3D.new()
			holder.shape = _shape
			body.add_child(holder)
			body.position = wanted[id]
			add_child(body)
			_bodies[id] = body
		else:
			body.position = wanted[id]

func _drop(id: int) -> void:
	(_bodies[id] as Node).queue_free()
	_bodies.erase(id)
