extends SceneTree
## Camera & input tests: gesture classification, projection math, settings
## persistence, and the camera controller on a stand-in terrain. Headless-safe.
## Run in CI: godot --headless --path . --script res://scripts/tests/test_camera.gd

const Tracker := preload("res://scripts/world/gesture_tracker.gd")
const Pose := preload("res://scripts/world/camera_pose.gd")
const Settings := preload("res://scripts/core/camera_settings.gd")
const Controller := preload("res://scripts/world/camera_controller.gd")

var _fails := 0
var _sections := 0
var _log: Array[Dictionary] = []

class FlatTerrain extends Node3D:
	var height := 2.0
	func ground_height(_x: float, _z: float) -> float:
		return height

class HillTerrain extends Node3D:
	func ground_height(x: float, z: float) -> float:
		return 30.0 if Vector2(x, z - 40.0).length() < 20.0 else 0.0

class BlockBuildings extends Node3D:
	var selected_id := ""
	func clearance_height(_x: float, _z: float) -> float:
		return 25.0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	_check_tracker_one_finger()
	_check_tracker_two_finger()
	_check_tracker_interruptions()
	_check_tracker_placement()
	_check_pose()
	_check_settings()
	await _check_controller()
	# A script error aborts a section without failing it, so count completions.
	_expect(_sections == 7, "every section ran to the end (%d of 7)" % _sections)
	if _fails > 0:
		printerr("FAILED: %d camera checks" % _fails)
		quit(1)
		return
	print("OK: camera (gestures, projection, settings, controller)")
	quit(0)

func _expect(ok: bool, msg: String) -> void:
	if not ok:
		printerr("FAIL: " + msg)
		_fails += 1

func _near(a: float, b: float, eps: float, msg: String) -> void:
	_expect(absf(a - b) <= eps, "%s (got %f, expected %f)" % [msg, a, b])

# ───────── GestureTracker ─────────

func _tracker() -> Tracker:
	_log.clear()
	var t := Tracker.new()
	t.panned.connect(func(a: Vector2, b: Vector2) -> void: _log.append({"k": "pan", "from": a, "to": b}))
	t.pan_ended.connect(func(p: Vector2, v: Vector2) -> void: _log.append({"k": "pan_end", "pos": p, "vel": v}))
	t.two_finger_moved.connect(func(a: Vector2, b: Vector2, s: float, w: float) -> void: _log.append({"k": "two", "from": a, "to": b, "scale": s, "twist": w}))
	t.tilted.connect(func(dy: float) -> void: _log.append({"k": "tilt", "dy": dy}))
	t.tapped.connect(func(p: Vector2) -> void: _log.append({"k": "tap", "pos": p}))
	t.double_tapped.connect(func(p: Vector2) -> void: _log.append({"k": "double", "pos": p}))
	t.placement_moved.connect(func(p: Vector2) -> void: _log.append({"k": "place_move", "pos": p}))
	t.placement_released.connect(func(p: Vector2) -> void: _log.append({"k": "place_release", "pos": p}))
	t.placement_aborted.connect(func() -> void: _log.append({"k": "place_abort"}))
	return t

func _count(kind: String) -> int:
	return _of(kind).size()

func _of(kind: String) -> Array[Dictionary]:
	return _log.filter(func(e: Dictionary) -> bool: return str(e["k"]) == kind)

## Moves two fingers along straight lines in `steps` frames.
func _drag_two(t: Tracker, a0: Vector2, a1: Vector2, b0: Vector2, b1: Vector2, steps: int = 20) -> void:
	t.press(0, a0, 0)
	t.press(1, b0, 0)
	for i in range(1, steps + 1):
		var f := float(i) / float(steps)
		t.move(0, a0.lerp(a1, f), i * 16)
		t.move(1, b0.lerp(b1, f), i * 16)
		t.flush(i * 16)

func _check_tracker_one_finger() -> void:
	var t := _tracker()
	t.press(0, Vector2(100, 100), 0)
	t.move(0, Vector2(107, 104), 30)
	t.flush(30)
	t.release(0, Vector2(107, 104), 80)
	_expect(_count("tap") == 1 and _count("pan") == 0, "small wobble is a tap")
	_expect(t.state == Tracker.State.IDLE, "idle after tap")

	t.press(0, Vector2(104, 102), 200)
	t.release(0, Vector2(104, 102), 250)
	_expect(_count("double") == 1, "second quick tap is a double tap")
	t.press(0, Vector2(104, 102), 350)
	t.release(0, Vector2(104, 102), 400)
	_expect(_count("double") == 1, "third tap does not chain another double")

	t = _tracker()
	t.press(0, Vector2(100, 100), 0)
	t.release(0, Vector2(100, 100), 900)
	_expect(_count("tap") == 0, "long hold is not a tap")

	t = _tracker()
	t.press(0, Vector2(100, 100), 0)
	for i in range(1, 11):
		t.move(0, Vector2(100 + i * 10, 100), i * 16)
		t.flush(i * 16)
	_expect(t.state == Tracker.State.PAN_1F, "drag past slop pans")
	t.move(0, Vector2(100, 100), 176)
	t.release(0, Vector2(100, 100), 180)
	_expect(_count("tap") == 0, "returning to the start is still not a tap")

	t = _tracker()
	t.press(0, Vector2(100, 100), 0)
	for i in range(1, 11):
		t.move(0, Vector2(100 + i * 10, 100), i * 16)
		t.flush(i * 16)
	t.release(0, Vector2(200, 100), 164)
	var vel: Vector2 = _of("pan_end")[0]["vel"]
	_near(vel.x, 625.0, 80.0, "fling velocity is px/s")

	t = _tracker()
	t.press(0, Vector2(100, 100), 0)
	for i in range(1, 11):
		t.move(0, Vector2(100 + i * 10, 100), i * 16)
		t.flush(i * 16)
	t.release(0, Vector2(200, 100), 500)
	_expect((_of("pan_end")[0]["vel"] as Vector2) == Vector2.ZERO, "pausing before lift gives no fling")
	_sections += 1

func _check_tracker_two_finger() -> void:
	var t := _tracker()
	_drag_two(t, Vector2(500, 360), Vector2(400, 360), Vector2(780, 360), Vector2(880, 360))
	_expect(t.state == Tracker.State.PINCH_ZOOM_2F, "spread is a pinch")
	var total := 1.0
	for e in _of("two"):
		total *= float(e["scale"])
	_expect(total > 1.4 and total < 1.72, "pinch scale accumulates once, got %f" % total)
	_expect(_count("two") <= 20, "one update per frame, got %d" % _count("two"))
	for e in _of("two"):
		_near((e["to"] as Vector2).distance_to(Vector2(640, 360)), 0.0, 0.01, "pinch centre stays put")

	# Two fingers dragged sideways together must move the view by the finger distance, not double.
	t = _tracker()
	_drag_two(t, Vector2(500, 360), Vector2(700, 360), Vector2(780, 360), Vector2(980, 360), 40)
	var moved := 0.0
	for e in _of("two"):
		moved += ((e["to"] as Vector2) - (e["from"] as Vector2)).x
	_expect(moved > 170.0 and moved <= 200.0, "two-finger pan is 1:1, got %f" % moved)

	t = _tracker()
	var c := Vector2(640, 360)
	t.press(0, c + Vector2(-150, 0), 0)
	t.press(1, c + Vector2(150, 0), 0)
	for i in range(1, 31):
		var r := Vector2(150, 0).rotated(deg_to_rad(float(i)))
		t.move(0, c - r, i * 16)
		t.move(1, c + r, i * 16)
		t.flush(i * 16)
	_expect(t.state == Tracker.State.TWIST_ROTATE, "rotation is a twist")
	var twist := 0.0
	for e in _of("two"):
		twist += float(e["twist"])
		_near(float(e["scale"]), 1.0, 0.001, "pure twist does not zoom")
	_expect(twist > deg_to_rad(20.0) and twist < deg_to_rad(30.1), "twist angle, got %f deg" % rad_to_deg(twist))

	t = _tracker()
	_drag_two(t, Vector2(500, 300), Vector2(504, 420), Vector2(780, 310), Vector2(778, 428))
	_expect(t.state == Tracker.State.TILT_2F, "parallel vertical drag is a tilt")
	_expect(_count("two") == 0, "tilt never pans or zooms")
	var dy := 0.0
	for e in _of("tilt"):
		dy += float(e["dy"])
	_expect(dy > 90.0 and dy < 121.0, "tilt distance, got %f" % dy)

	# One finger's event arriving a frame late must not be mistaken for a twist or pinch.
	t = _tracker()
	t.press(0, Vector2(500, 300), 0)
	t.press(1, Vector2(780, 300), 0)
	for i in range(1, 16):
		t.move(0, Vector2(500, 300 + i * 6), i * 16)
		t.move(1, Vector2(780, 300 + (i - 1) * 6), i * 16)
		t.flush(i * 16)
	_expect(t.state == Tracker.State.TILT_2F, "tilt survives finger lag")
	_sections += 1

func _check_tracker_interruptions() -> void:
	var t := _tracker()
	_drag_two(t, Vector2(500, 360), Vector2(400, 360), Vector2(780, 360), Vector2(880, 360))
	t.release(1, Vector2(880, 360), 330)
	_expect(t.state == Tracker.State.PAN_1F, "remaining finger keeps panning")
	t.release(0, Vector2(400, 360), 345)
	_expect(_count("tap") == 0, "ending a pinch is never a tap")
	_expect((_of("pan_end")[0]["vel"] as Vector2) == Vector2.ZERO, "ending a pinch does not fling")
	_expect(t.state == Tracker.State.IDLE, "idle after both lift")

	t = _tracker()
	t.press(0, Vector2(100, 100), 0)
	t.release(0, Vector2(100, 100), 40, true)
	_expect(_count("tap") == 0 and t.state == Tracker.State.IDLE, "cancelled touch is not a tap")

	t = _tracker()
	t.press(0, Vector2(100, 100), 0)
	t.reset()
	_expect(not t.owns(0), "reset drops ownership")
	t.release(0, Vector2(100, 100), 40)
	_expect(_count("tap") == 0, "late release after reset is ignored")

	t = _tracker()
	_drag_two(t, Vector2(500, 360), Vector2(400, 360), Vector2(780, 360), Vector2(880, 360))
	_log.clear()
	t.press(2, Vector2(100, 700), 340)
	t.flush(340)
	t.release(0, Vector2(400, 360), 356)
	t.move(1, Vector2(881, 360), 372)
	t.flush(372)
	for e in _of("two"):
		_near(float(e["scale"]), 1.0, 0.05, "third finger causes no zoom jump")
		_expect((e["to"] as Vector2).distance_to(e["from"]) < 5.0, "third finger causes no pan jump")
	_sections += 1

func _check_tracker_placement() -> void:
	var t := _tracker()
	t.placement_mode = true
	t.press(0, Vector2(300, 300), 0)
	t.release(0, Vector2(302, 300), 60)
	_expect(_count("tap") == 1 and _count("place_release") == 0, "tap while placing is a tap")
	t.press(0, Vector2(300, 300), 1000)
	t.release(0, Vector2(302, 300), 2500)
	_expect(_count("tap") == 2, "a slow press still places")

	t = _tracker()
	t.placement_mode = true
	t.press(0, Vector2(300, 300), 0)
	t.move(0, Vector2(360, 300), 16)
	t.flush(16)
	_expect(t.state == Tracker.State.PLACEMENT_DRAG, "drag while placing moves the ghost")
	t.release(0, Vector2(380, 300), 32)
	_expect(_count("place_release") == 1 and _count("pan") == 0, "drag while placing drops once and never pans")

	t = _tracker()
	t.placement_mode = true
	t.press(0, Vector2(300, 300), 0)
	t.move(0, Vector2(360, 300), 16)
	t.flush(16)
	t.press(1, Vector2(700, 300), 32)
	_expect(_count("place_abort") == 1, "second finger aborts the drop")
	t.release(1, Vector2(700, 300), 60)
	t.release(0, Vector2(360, 300), 70)
	_expect(_count("place_release") == 0 and _count("tap") == 0, "nothing is placed after an abort")
	_sections += 1

# ───────── CameraPose ─────────

func _check_pose() -> void:
	var cam := Camera3D.new()
	cam.fov = 52.0
	root.add_child(cam)
	var eye := Pose.offset(0.7, 0.6, 50.0)
	var xf := Pose.transform_for(eye, Vector3.ZERO)
	cam.global_transform = xf
	var size := root.get_visible_rect().size
	for p: Vector2 in [Vector2.ZERO, size * 0.5, size * Vector2(0.8, 0.3)]:
		var mine := Pose.ray_dir(xf, p, size, cam.fov)
		_near(mine.distance_to(cam.project_ray_normal(p)), 0.0, 0.0005, "ray matches Camera3D at %s" % p)
	cam.free()
	var flat := Pose.transform_for(Vector3(0, 5, 50), Vector3(0, 4, 0))
	var sky := Pose.plane_point(flat, Vector2(640, 0), Vector2(1280, 720), 52.0, 0.0, 300.0)
	_expect(sky.is_finite() and sky.distance_to(flat.origin) <= 300.1, "rays above the horizon stay in range")
	_sections += 1

# ───────── CameraSettings ─────────

func _check_settings() -> void:
	var path := "user://settings/camera_test.json"
	var s := Settings.new()
	s.save_path = path
	s.set_value("pan_sens", 99.0)
	s.set_value("invert_y", true)
	s.set_value("inertia", "yes")
	s.set_value("nonsense", 1.0)
	var r := Settings.new()
	r.save_path = path
	r.load_settings()
	_near(float(r.value("pan_sens")), Settings.SENS_MAX, 0.0001, "sensitivity is clamped")
	_expect(bool(r.value("invert_y")), "toggle survives a reload")
	_expect(bool(r.value("inertia")), "wrong type is rejected")
	for bad: String in ["{oops", "[1,2]", "{\"pan_sens\": \"fast\", \"invert_x\": 3}"]:
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string(bad)
		f.close()
		r.load_settings()
		_near(float(r.value("pan_sens")), 1.0, 0.0001, "bad file falls back to defaults: %s" % bad)
		_expect(not bool(r.value("invert_x")), "bad toggle falls back: %s" % bad)
	DirAccess.remove_absolute(path)
	s.free()
	r.free()
	_sections += 1

# ───────── Camera controller ─────────

func _make_camera(terrain: Node3D, buildings: Node3D = null) -> Camera3D:
	var world := Node3D.new()
	terrain.name = "TerrainSource"
	world.add_child(terrain)
	if buildings != null:
		buildings.name = "BuildingManager"
		world.add_child(buildings)
	var cam := Camera3D.new()
	cam.set_script(Controller)
	cam.fov = 52.0
	world.add_child(cam)
	root.add_child(world)
	cam.set_process(false)  # stepped by hand for determinism
	return cam

func _ground(cam: Camera3D, screen: Vector2, y: float) -> Vector3:
	return Pose.plane_point(cam.global_transform, screen, root.get_visible_rect().size, cam.fov, y, 2000.0)

func _step(cam: Camera3D, frames: int, dt: float = 0.016) -> void:
	for i in frames:
		cam.call("_process", dt)

func _finger(cam: Camera3D, id: int, pos: Vector2, pressed: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = id
	ev.position = pos
	ev.pressed = pressed
	cam.call("_unhandled_input" if pressed else "_input", ev)

func _slide(cam: Camera3D, id: int, pos: Vector2) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = id
	ev.position = pos
	cam.call("_input", ev)

func _drop(cam: Camera3D) -> void:
	cam.get_parent().free()

func _check_controller() -> void:
	await process_frame
	# Nothing here may touch the player's real preferences.
	var prefs: Node = root.get_node("CameraSettings")
	prefs.set("save_path", "user://settings/camera_test.json")
	prefs.call("reset_defaults")

	# One-finger pan keeps the grabbed ground point under the finger.
	var cam := _make_camera(FlatTerrain.new())
	_step(cam, 1)
	_finger(cam, 0, Vector2(640, 400), true)
	_slide(cam, 0, Vector2(660, 410))
	_step(cam, 1)
	var grabbed := _ground(cam, Vector2(660, 410), 2.0)
	for i in range(1, 11):
		_slide(cam, 0, Vector2(660, 410).lerp(Vector2(900, 250), i / 10.0))
		_step(cam, 1)
	_near(cam.unproject_position(grabbed).distance_to(Vector2(900, 250)), 0.0, 1.0, "pan pins the ground")

	# Fling coasts on, then stops completely, and the pivot re-seat is invisible.
	var at_release := cam.global_position
	OS.delay_msec(2)
	_finger(cam, 0, Vector2(900, 250), false)
	_step(cam, 400)
	var rest := cam.global_position
	_step(cam, 20)
	_near(cam.global_position.distance_to(rest), 0.0, 0.001, "camera comes to rest")
	_expect(at_release.is_finite(), "release position is finite")
	_drop(cam)

	cam = _make_camera(FlatTerrain.new())
	cam.call("_on_pan_ended", Vector2(640, 360), Vector2(-900, 0))
	var before := cam.global_position
	_step(cam, 10)
	var early := cam.global_position.distance_to(before)
	_step(cam, 400)
	_expect(early > 0.5 and cam.global_position.distance_to(before) > early, "fling coasts")
	prefs.call("set_value", "inertia", false)
	before = cam.global_position
	cam.call("_on_pan_ended", Vector2(640, 360), Vector2(-900, 0))
	_step(cam, 30)
	_near(cam.global_position.distance_to(before), 0.0, 0.01, "inertia can be turned off")
	prefs.call("reset_defaults")
	_drop(cam)

	# Pinch zooms about the fingers' centre.
	cam = _make_camera(FlatTerrain.new())
	_step(cam, 1)
	var mid := Vector2(900, 480)
	_finger(cam, 0, mid - Vector2(80, 0), true)
	_finger(cam, 1, mid + Vector2(80, 0), true)
	_slide(cam, 0, mid - Vector2(100, 0))
	_slide(cam, 1, mid + Vector2(100, 0))
	_step(cam, 1)
	var focus := _ground(cam, mid, 2.0)
	var d0 := float(cam.get("distance"))
	for i in range(1, 11):
		_slide(cam, 0, mid - Vector2(100 + i * 10, 0))
		_slide(cam, 1, mid + Vector2(100 + i * 10, 0))
		_step(cam, 1)
	_near(cam.unproject_position(focus).distance_to(mid), 0.0, 1.0, "pinch pins its centre")
	_near(float(cam.get("distance")), d0 * 0.5, d0 * 0.02, "doubling the spread halves the distance")
	_drop(cam)

	# Twist turns the world with the fingers: both contact points stay put.
	cam = _make_camera(FlatTerrain.new())
	cam.set("pitch", 1.25)
	cam.set("_pitch_goal", 1.25)
	_step(cam, 1)
	mid = Vector2(640, 360)
	var arm := Vector2(160, 0)
	_finger(cam, 0, mid - arm, true)
	_finger(cam, 1, mid + arm, true)
	for deg in [4.0, 8.0]:
		_slide(cam, 0, mid - arm.rotated(deg_to_rad(deg)))
		_slide(cam, 1, mid + arm.rotated(deg_to_rad(deg)))
		_step(cam, 1)
	var wp := _ground(cam, mid + arm.rotated(deg_to_rad(8.0)), 2.0)
	for deg in range(9, 39):
		_slide(cam, 0, mid - arm.rotated(deg_to_rad(deg)))
		_slide(cam, 1, mid + arm.rotated(deg_to_rad(deg)))
		_step(cam, 1)
	_near(cam.unproject_position(wp).distance_to(mid + arm.rotated(deg_to_rad(38.0))), 0.0, 16.0, "twist follows the fingers")
	_drop(cam)

	# Tilt.
	cam = _make_camera(FlatTerrain.new())
	var p0 := float(cam.get("pitch"))
	cam.call("_on_tilted", 60.0)
	_step(cam, 2)
	_expect(float(cam.get("pitch")) > p0, "two fingers down looks further down")
	prefs.call("set_value", "invert_y", true)
	p0 = float(cam.get("pitch"))
	cam.call("_on_tilted", 60.0)
	_step(cam, 2)
	_expect(float(cam.get("pitch")) < p0, "invert_y flips tilt")
	prefs.call("reset_defaults")
	_drop(cam)

	# One-finger orbit preference.
	cam = _make_camera(FlatTerrain.new())
	prefs.call("set_value", "one_finger_orbit", true)
	var t0: Vector3 = cam.get("target")
	var y0 := float(cam.get("yaw"))
	cam.call("_on_panned", Vector2(600, 300), Vector2(700, 300))
	_step(cam, 2)
	_expect(absf(float(cam.get("yaw")) - y0) > 0.1 and (cam.get("target") as Vector3).distance_to(t0) < 0.01, "one-finger orbit turns in place")
	prefs.call("reset_defaults")
	_drop(cam)

	# Edge of the world gives a little, then springs back.
	cam = _make_camera(FlatTerrain.new())
	_finger(cam, 0, Vector2(100, 360), true)
	for i in 400:
		_slide(cam, 0, Vector2(100 + (i % 20) * 55, 360 + (i % 2)))
		if i % 20 == 19:
			_finger(cam, 0, Vector2(1145, 360), false)
			_finger(cam, 0, Vector2(100, 360), true)
		_step(cam, 1)
	var limit := float(Controller.WORLD_LIMIT)
	var tg: Vector3 = cam.get("target")
	_expect(absf(tg.x) <= limit + 41.0 and absf(tg.z) <= limit + 41.0, "edge resists, target %s" % tg)
	_finger(cam, 0, Vector2(100, 360), false)
	_step(cam, 400)
	tg = cam.get("target")
	_expect(absf(tg.x) <= limit + 3.0 and absf(tg.z) <= limit + 3.0, "edge springs back, target %s" % tg)
	_drop(cam)

	# Clearance over hills and buildings.
	cam = _make_camera(HillTerrain.new())
	cam.call("focus_on", Vector3.ZERO, 40.0)
	cam.set("_yaw_goal", 0.0)
	cam.set("_pitch_goal", 0.25)
	_step(cam, 200)
	_expect(cam.global_position.y >= 32.9, "eye clears a hill, y=%f" % cam.global_position.y)
	_drop(cam)
	cam = _make_camera(FlatTerrain.new(), BlockBuildings.new())
	cam.set("_pitch_goal", 0.25)
	_step(cam, 200)
	_expect(cam.global_position.y >= 25.0, "eye clears buildings, y=%f" % cam.global_position.y)
	_drop(cam)

	# Compass.
	cam = _make_camera(FlatTerrain.new())
	cam.set("yaw", TAU * 2.0 - 0.4)
	cam.set("_yaw_goal", TAU * 2.0 - 0.4)
	cam.call("reset_north")
	_step(cam, 1)
	_expect(wrapf(float(cam.get("yaw")), -PI, PI) > -0.4, "north reset takes the short way")
	_step(cam, 300)
	_near(wrapf(float(cam.get("yaw")), -PI, PI), 0.0, 0.01, "north reset arrives")
	_drop(cam)

	# Follow, and losing the followed entity.
	cam = _make_camera(FlatTerrain.new())
	var who := {"pos": Vector3(30, 2, 10)}
	cam.call("follow", func() -> Variant: return who.get("pos"), 24.0)
	_step(cam, 300)
	_near((cam.get("target") as Vector3).distance_to(Vector3(30, 2, 10)), 0.0, 0.1, "follow centres the entity")
	_expect(int(cam.get("mode")) == Controller.Mode.FOLLOW_SELECTED, "follow mode")
	who.erase("pos")
	_step(cam, 2)
	_expect(int(cam.get("mode")) == Controller.Mode.FREE_RTS, "losing the entity frees the camera")
	who["pos"] = Vector3(5, 2, 5)
	cam.call("follow", func() -> Variant: return who.get("pos"), 24.0)
	cam.call("_on_panned", Vector2(600, 300), Vector2(620, 300))
	_expect(int(cam.get("mode")) == Controller.Mode.FREE_RTS, "panning stops following")

	# Observing a far region moves the bounds with it.
	cam.call("observe_region", Vector3(1500, 0, 0), 150.0, 120.0)
	_step(cam, 400)
	_near((cam.get("target") as Vector3).x, 1500.0, 1.0, "observe reaches a distant island")
	cam.call("set_free")
	_step(cam, 600)
	_expect((cam.get("target") as Vector3).x <= limit + 1.0, "leaving observe returns home")

	# Re-seating the pivot must not move the picture.
	cam.call("focus_on", Vector3(0, 12, 0), 60.0)
	_step(cam, 400)
	var eye := cam.global_transform
	cam.call("_reseat_pivot")
	_step(cam, 1)
	_near((cam.get("target") as Vector3).y, 2.0, 0.05, "pivot lands on the ground")
	_near(cam.global_position.distance_to(eye.origin), 0.0, 0.05, "re-seat keeps the eye still")
	_near(cam.global_basis.z.distance_to(eye.basis.z), 0.0, 0.001, "re-seat keeps the view direction")

	# Interrupted touch.
	_finger(cam, 0, Vector2(300, 300), true)
	cam.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	var held := cam.global_position
	_slide(cam, 0, Vector2(900, 300))
	_step(cam, 5)
	_near(cam.global_position.distance_to(held), 0.0, 0.01, "losing focus drops the finger")

	# The world ignores the mouse events Godot synthesises from touches.
	var ghost := InputEventMouseButton.new()
	ghost.device = InputEvent.DEVICE_ID_EMULATION
	ghost.button_index = MOUSE_BUTTON_LEFT
	ghost.pressed = true
	ghost.position = Vector2(300, 300)
	cam.call("_unhandled_input", ghost)
	_expect(not bool(cam.call("is_gesturing")), "emulated mouse is ignored")

	# Wheel zoom holds the point under the cursor for the whole animation.
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = Vector2(950, 500)
	wheel.factor = 1.0
	_step(cam, 50)
	var under := cam.call("pick_ground", wheel.position) as Vector3
	cam.call("_unhandled_input", wheel)
	for i in 30:
		_step(cam, 1)
		_near(cam.unproject_position(under).distance_to(wheel.position), 0.0, 1.5, "wheel zoom pins the cursor")
	_drop(cam)
	DirAccess.remove_absolute("user://settings/camera_test.json")
	_sections += 1
