extends Node
## Paints a world's chart on a worker thread. Only the latest request answers.

signal painted(image: Image, world: RefCounted)

const Generator := preload("res://scripts/world/gen/world_generator.gd")
const MapPainter := preload("res://scripts/world/gen/map_painter.gd")

var _ticket := 0
var _tasks: PackedInt64Array = []

## Pass an existing world to paint it, or null to generate one from the seed.
func request(world: Generator.World, seed_value: int, territory: String, pixels: int) -> void:
	_ticket += 1
	var ticket := _ticket
	_tasks.append(WorkerThreadPool.add_task(func() -> void:
		var made: Generator.World = world if world != null else Generator.generate(seed_value, territory, 2)
		var image := MapPainter.paint(made.field, pixels)
		_deliver.call_deferred(ticket, image, made)))

func _deliver(ticket: int, image: Image, world: Generator.World) -> void:
	if ticket == _ticket:
		painted.emit(image, world)

func _exit_tree() -> void:
	_ticket += 1
	for task in _tasks:
		WorkerThreadPool.wait_for_task_completion(task)
	_tasks.clear()
