extends SceneTree
## Input integration tests: real input events pushed through the running main
## scene (HUD, drawer, building manager, camera). Headless-safe.
## Run in CI: godot --headless --path . --script res://scripts/tests/test_input_scene.gd

var _fails := 0
var _sections := 0
var _main: Node
var _cam: Camera3D
var _bm: Node
var _drawer: CanvasLayer
var _taps := 0

func _initialize() -> void:
	_run.call_deferred()

func _expect(ok: bool, msg: String) -> void:
	if not ok:
		printerr("FAIL: " + msg)
		_fails += 1

func _frames(n: int) -> void:
	for i in n:
		await process_frame

## Real time, because headless frames are far shorter than 16 ms.
func _settle(sec: float = 1.6) -> void:
	await create_timer(sec).timeout

func _touch(id: int, pos: Vector2, pressed: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = id
	ev.position = pos
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func _slide(id: int, from: Vector2, to: Vector2, steps: int = 6) -> void:
	for i in range(1, steps + 1):
		var ev := InputEventScreenDrag.new()
		ev.index = id
		ev.position = from.lerp(to, float(i) / steps)
		ev.relative = (to - from) / steps
		Input.parse_input_event(ev)
		await process_frame

func _placed() -> int:
	return (root.get_node("Game").get("placed_buildings") as Array).size()

func _target() -> Vector3:
	return _cam.get("target")

## A screen point over buildable land with no UI on it.
func _free_spot() -> Vector2:
	for y in range(200, 540, 20):
		for x in range(120, 1160, 40):
			var p := Vector2(x, y)
			var at: Variant = _bm.call("_ray_to_terrain", p)
			if at != null and (at as Vector3).y > 1.2 and bool(_bm.call("_has_space", at)):
				return p
	return Vector2(-1, -1)

func _run() -> void:
	# Headless windows start at 64x64, which would rescale every event position.
	root.size = Vector2i(1280, 720)
	var prefs: Node = root.get_node("CameraSettings")
	prefs.set("save_path", "user://settings/camera_test.json")
	prefs.call("reset_defaults")
	_main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	await _frames(5)
	_main.call("_build_hud_and_overlays")
	var start: Node = _main.get_node_or_null("StartScreen")
	if start != null:
		start.free()
	var tut := _main.get_node_or_null("Tutorial") as CanvasLayer
	if tut != null:
		tut.visible = false
	_cam = _main.get_node("MainCamera")
	_bm = _main.get_node("BuildingManager")
	_drawer = _main.get_node("KingdomDrawer")
	_cam.set("auto_orbit", false)
	_cam.call("focus_on", Vector3(0, 3.5, 0), 60.0)
	_cam.connect("tapped", func(_p: Vector2) -> void: _taps += 1)
	root.get_node("TimeClock").call("set_speed", 0)
	await _settle()
	await physics_frame
	_check_citizen_culling()
	await _check_pan_and_ui()
	await _check_drawer()
	await _check_placement()
	await _check_dock()
	DirAccess.remove_absolute("user://settings/camera_test.json")
	# A script error aborts a section without failing it, so count completions.
	_expect(_sections == 5, "every section ran to the end (%d of 5)" % _sections)
	if _fails > 0:
		printerr("FAILED: %d input scene checks" % _fails)
		quit(1)
		return
	print("OK: input scene (HUD ownership, drawer, placement)")
	quit(0)

func _check_citizen_culling() -> void:
	var mgr: Node = _main.get_node("AgentManager")
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.global_transform = Transform3D(Basis.looking_at(Vector3(0, -20, -40)), Vector3(0, 20, 40))
	var frustum := cam.get_frustum()
	_expect(mgr.call("in_view", frustum, Vector3.ZERO), "a citizen at screen centre is drawn")
	_expect(not mgr.call("in_view", frustum, Vector3(0, 0, 90)), "a citizen behind the camera is culled")
	_expect(not mgr.call("in_view", frustum, Vector3(300, 0, 0)), "a citizen far to the side is culled")
	# Hidden citizens must stay inside the crowd's bounds, or the whole crowd is culled.
	_expect((mgr.call("_hidden_at", Vector3(5, 1, 5)) as Transform3D).origin == Vector3(5, 1, 5), "hidden citizens stay in place")
	cam.free()
	_sections += 1

func _check_pan_and_ui() -> void:
	var t0 := _target()
	_touch(0, Vector2(640, 360), true)
	await _slide(0, Vector2(640, 360), Vector2(800, 360))
	_expect(_target().distance_to(t0) > 3.0, "one finger pans the world")
	# Carry on across the bottom dock without lifting.
	var t1 := _target()
	await _slide(0, Vector2(800, 360), Vector2(800, 705))
	_expect(_target().distance_to(t1) > 3.0, "a pan keeps going over the HUD")
	_touch(0, Vector2(800, 705), false)
	await _settle()

	var t2 := _target()
	_touch(0, Vector2(500, 690), true)
	await _slide(0, Vector2(500, 690), Vector2(500, 300))
	_touch(0, Vector2(500, 300), false)
	await _frames(5)
	_expect(_target().distance_to(t2) < 0.01, "a drag that starts on the HUD leaves the camera alone")

	_taps = 0
	_touch(0, Vector2(600, 330), true)
	await _frames(1)
	_touch(0, Vector2(600, 330), false)
	await _frames(1)
	_expect(_taps == 1, "one touch is one tap, got %d" % _taps)
	_sections += 1

func _check_drawer() -> void:
	_drawer.call("open_tab", "build")
	await _frames(3)
	_taps = 0
	var t0 := _target()
	_touch(0, Vector2(8, 360), true)
	await _frames(1)
	_expect(_drawer.visible, "backdrop waits for the finger to lift")
	_touch(0, Vector2(8, 360), false)
	await _frames(3)
	_expect(not _drawer.visible, "tapping the backdrop closes the drawer")
	_expect(_taps == 0 and _target().distance_to(t0) < 0.01, "closing the drawer does not touch the world")

	_drawer.call("open_tab", "build")
	await _frames(3)
	t0 = _target()
	_touch(0, Vector2(640, 400), true)
	await _slide(0, Vector2(640, 400), Vector2(640, 250))
	_touch(0, Vector2(640, 250), false)
	await _frames(2)
	_expect(_drawer.visible and _target().distance_to(t0) < 0.01, "scrolling the drawer does not pan the world")
	_drawer.call("close")
	await _frames(2)
	_sections += 1

func _check_placement() -> void:
	var game: Node = root.get_node("Game")
	for key: String in (game.get("resources") as Dictionary):
		((game.get("resources") as Dictionary)[key] as Dictionary)["stock"] = 9999.0
	_cam.call("focus_on", Vector3(0, 3.5, 0), 90.0)
	await _settle()
	_bm.set("selected_id", "house")

	var spot := _free_spot()
	_expect(spot.x > 0.0, "found somewhere to build")
	var n := _placed()
	_touch(0, spot, true)
	await _frames(1)
	_expect(_placed() == n, "touching down does not build yet")
	_touch(0, spot, false)
	await _frames(2)
	_expect(_placed() == n + 1, "a tap builds exactly one, got %d" % (_placed() - n))

	spot = _free_spot()
	n = _placed()
	var t0 := _target()
	var finger := spot + Vector2(0, 64)
	_touch(0, finger + Vector2(150, 30), true)
	await _slide(0, finger + Vector2(150, 30), finger)
	_expect(_target().distance_to(t0) < 0.01, "dragging the ghost does not pan")
	_touch(0, finger, false)
	await _frames(2)
	_expect(_placed() == n + 1, "drag and release builds one, got %d" % (_placed() - n))

	n = _placed()
	spot = _free_spot()
	_touch(0, spot + Vector2(100, 60), true)
	await _slide(0, spot + Vector2(100, 60), spot + Vector2(0, 64))
	_touch(1, Vector2(900, 300), true)
	await _frames(1)
	_touch(1, Vector2(900, 300), false)
	_touch(0, spot + Vector2(0, 64), false)
	await _frames(2)
	_expect(_placed() == n, "a second finger cancels the drop")

	_touch(0, Vector2(640, 500), true)
	await _slide(0, Vector2(640, 500), Vector2(640, 700))
	_touch(0, Vector2(640, 700), false)
	await _frames(2)
	_expect(_placed() == n, "letting go over the HUD builds nothing")
	_expect(str(_bm.get("selected_id")) == "house", "and placement stays active")
	_bm.call("cancel_placement")
	await _frames(1)
	_sections += 1

func _tap(pos: Vector2) -> void:
	_touch(0, pos, true)
	await _frames(1)
	_touch(0, pos, false)
	await _frames(2)

func _check_dock() -> void:
	var dock: Node = _main.get_node("CameraDock")
	var npcs: Node = _main.get_node("AgentManager")
	var hud := _main.get_node("HUD") as CanvasLayer
	var ag: Agent = npcs.call("get_agent", 0)
	_cam.call("focus_on", ag.pos, 24.0)
	await _settle()
	await _tap(_cam.unproject_position(ag.pos + Vector3(0, 0.8, 0)))
	var chip := dock.get("_chip") as Control
	_expect(chip.visible, "tapping a citizen shows the chip")
	var action := dock.get("_chip_action") as Button
	await _tap(action.get_global_rect().get_center())
	_expect(int(_cam.get("mode")) == 2, "Follow follows, mode %d" % int(_cam.get("mode")))
	var id := int((dock.get("_info") as Dictionary)["id"])
	npcs.call("remove_agent", id)
	await _frames(3)
	_expect(int(_cam.get("mode")) == 0, "a citizen leaving frees the camera")

	_cam.call("set_photo", true)
	await _frames(2)
	_expect(not hud.visible, "photo mode hides the HUD")
	var bar := dock.get("_photo_bar") as Control
	await _tap((bar.get_child(1) as Control).get_global_rect().get_center())
	_expect(hud.visible and int(_cam.get("mode")) == 0, "Done leaves photo mode")

	var panel := _main.get_node("CameraControls") as CanvasLayer
	await _tap(((dock.get("_dock") as Control).get_child(2) as Control).get_global_rect().get_center())
	_expect(panel.visible, "controls button opens the panel")
	_taps = 0
	await _tap(Vector2(60, 360))
	_expect(not panel.visible and _taps == 0, "its backdrop closes it without tapping the world")
	_sections += 1
