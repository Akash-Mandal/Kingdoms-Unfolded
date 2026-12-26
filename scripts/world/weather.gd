extends Node
## Weather — seasonal state machine + camera-following 3D rain/snow particles.

signal weather_changed(state: String)

var state := "clear"
var _rng := RandomNumberGenerator.new()
var _rain: CPUParticles3D
var _snow: CPUParticles3D

func _ready() -> void:
	_rng.seed = int(Game.settings.world_seed) + 9001
	_build_particles()
	if TimeClock.has_signal("day_changed"):
		TimeClock.day_changed.connect(_on_day)
	_roll()
	_apply_particles()

func apply_graphics(cfg: Dictionary) -> void:
	var scale: float = float(cfg.get("particle_scale", 1.0))
	if _rain == null or _snow == null:
		return
	# Assigning `amount` restarts the emitter, so only do it on a change.
	if _rain.amount != roundi(240 * scale):
		_rain.amount = roundi(240 * scale)
		_snow.amount = roundi(200 * scale)

func _build_particles() -> void:
	_rain = CPUParticles3D.new()
	_rain.name = "RainParticles"
	_rain.amount = 240
	_rain.lifetime = 0.9
	_rain.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_rain.emission_box_extents = Vector3(55, 2, 55)
	_rain.direction = Vector3(0.08, -1.0, 0.04)
	_rain.spread = 4.0
	_rain.initial_velocity_min = 34.0
	_rain.initial_velocity_max = 42.0
	_rain.gravity = Vector3(0, -18, 0)
	var rm := BoxMesh.new()
	rm.size = Vector3(0.05, 1.4, 0.05)
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = Color(0.68, 0.80, 0.96, 0.55)
	rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.material = rmat
	_rain.mesh = rm
	_rain.emitting = false
	add_child(_rain)

	_snow = CPUParticles3D.new()
	_snow.name = "SnowParticles"
	_snow.amount = 200
	_snow.lifetime = 4.0
	_snow.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_snow.emission_box_extents = Vector3(55, 2, 55)
	_snow.direction = Vector3(0.18, -1.0, 0.12)
	_snow.spread = 18.0
	_snow.initial_velocity_min = 4.0
	_snow.initial_velocity_max = 7.0
	_snow.gravity = Vector3(0, -1.2, 0)
	var sm := SphereMesh.new()
	sm.radius = 0.16
	sm.height = 0.32
	sm.radial_segments = 6
	sm.rings = 3
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color(0.96, 0.98, 1.0, 0.82)
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.material = smat
	_snow.mesh = sm
	_snow.emitting = false
	add_child(_snow)

func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		var pos := cam.global_position + Vector3(0, 26, 0)
		if _rain != null and _rain.emitting:
			_rain.global_position = pos
		if _snow != null and _snow.emitting:
			_snow.global_position = pos

func _on_day(_d: int) -> void:
	_roll()

func _roll() -> void:
	var s: String = Game.season()
	var roll := _rng.randf()
	var next := "clear"
	match s:
		"winter":
			if roll < 0.25:
				next = "snow"
			elif roll < 0.40:
				next = "fog"
			elif roll < 0.55:
				next = "cloudy"
		"spring":
			if roll < 0.20:
				next = "rain"
			elif roll < 0.34:
				next = "fog"
		"summer":
			if roll < 0.10:
				next = "rain"
			elif roll < 0.20:
				next = "cloudy"
		"autumn":
			if roll < 0.18:
				next = "rain"
			elif roll < 0.30:
				next = "fog"
	if next != state:
		state = next
		_apply_particles()
		weather_changed.emit(state)

func _apply_particles() -> void:
	if _rain != null:
		_rain.emitting = (state == "rain")
	if _snow != null:
		_snow.emitting = (state == "snow")

func set_weather(w: String) -> void:
	if w != state:
		state = w
		_apply_particles()
		weather_changed.emit(state)

func is_rainy() -> bool:
	return state == "rain"

func is_snowy() -> bool:
	return state == "snow"

func is_foggy() -> bool:
	return state == "fog"
