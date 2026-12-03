extends Node3D

const WORLD_SIZE: float = 2048.0
const WORLD_HALF: float = WORLD_SIZE * 0.5
const TERRAIN_CELLS: int = 192
const TERRAIN_RECENTER_GRID: float = 512.0
const WALK_SPEED: float = 4.8
const SPRINT_SPEED: float = 7.4
const SAND_ALBEDO: Texture2D = preload("res://assets/textures/aerial_beach_01/aerial_beach_01_diff_4k.jpg")
const SAND_NORMAL: Texture2D = preload("res://assets/textures/aerial_beach_01/aerial_beach_01_nor_gl_4k.jpg")
const SAND_SHADER: Shader = preload("uid://fyklqrg3q6rr")
const DESERT_SKY_SHADER: Shader = preload("uid://dlb4h18826e7w")
const HEAT_SHIMMER_SHADER: Shader = preload("uid://bsijrto2d0b5h")
const LIGHTING_UPDATE_INTERVAL: float = 0.1
const NIGHT_AMBIENT_COLOR: Color = Color(0.35, 0.43, 0.65)
const NIGHT_AMBIENT_ENERGY: float = 1.1
const DAY_AMBIENT_COLOR: Color = Color(0.66, 0.66, 0.68)
const DAY_AMBIENT_ENERGY: float = 0.6
const GOLDEN_AMBIENT_COLOR: Color = Color(0.46, 0.50, 0.68)
const SKY_NIGHT_TOP: Color = Color(0.012, 0.023, 0.07)
const SKY_NIGHT_HORIZON: Color = Color(0.04, 0.06, 0.12)
const SKY_NIGHT_GROUND_HORIZON: Color = Color(0.05, 0.05, 0.07)
const SKY_DAY_TOP: Color = Color(0.20, 0.40, 0.72)
const SKY_DAY_HORIZON: Color = Color(0.70, 0.76, 0.81)
const SKY_DAY_GROUND_HORIZON: Color = Color(0.78, 0.62, 0.44)
const SKY_GOLDEN_TOP: Color = Color(0.24, 0.38, 0.64)
const SKY_GOLDEN_HORIZON: Color = Color(0.93, 0.74, 0.54)
const SKY_GOLDEN_GROUND_HORIZON: Color = Color(0.74, 0.52, 0.34)
const SKY_DUSK_TOP: Color = Color(0.13, 0.15, 0.32)
const SKY_DUSK_HORIZON: Color = Color(0.96, 0.48, 0.24)
const SKY_DUSK_GROUND_HORIZON: Color = Color(0.52, 0.29, 0.19)

signal sun_danger_changed(level: int)
enum SunLevel { SAFE, HOT, CRITICAL }

@export_range(300.0, 3600.0, 30.0) var day_length_seconds: float = 2100.0
@export_range(0.0, 24.0, 0.25) var start_hour: float = 12.0
@export_range(5.0, 60.0) var sun_tilt_degrees: float = 35.0

@export_group("Sun danger")
@export var night_temperature: float = 18.0
@export var peak_temperature: float = 47.0
@export var hot_temperature: float = 36.0
@export var critical_temperature: float = 43.0
@export var hot_heat_rate: float = 0.12
@export var critical_heat_rate: float = 0.30

@export_group("Performance")
@export_range(0.5, 1.0, 0.01) var render_scale: float = 0.77

var _terrain_noise: FastNoiseLite
var _terrain_root: Node3D
var _terrain_mesh_instance: MeshInstance3D
var _terrain_collision: CollisionShape3D
var _terrain_indices: PackedInt32Array
var _terrain_center: Vector2 = Vector2.ZERO
var _terrain_recenter_pending: bool = false
var _player: CharacterBody3D
var _camera_pivot: Node3D
var _water_bar: ProgressBar
var _heat_bar: ProgressBar
var _water_label: Label
var _heat_label: Label
var _time_label: Label
var _hint_label: Label
var _environment: Environment
var _sky_material: ShaderMaterial
var _moon_dir: Vector3 = Vector3.UP
var _sun: DirectionalLight3D
var _moon: DirectionalLight3D
var _heat_haze_quad: MeshInstance3D
var _heat_haze_material: ShaderMaterial
var _day_phase: float = 0.5
var _sun_elevation: float = 1.0
var _solar_exposure: float = 1.0
var _sun_dir: Vector3 = Vector3.UP
var _sun_level: int = SunLevel.SAFE
var _air_temperature: float = 30.0
var _in_shade: bool = false
var _shade_accumulator: float = 0.0
var _sun_label: Label
var _terrain_task: int = -1
var _lighting_update_accumulator: float = 0.0
var _sun_shadows_active: bool = false
var _moon_active: bool = false
var _shown_clock_minute: int = -1
var _water: float = 64.0
var _heat: float = 28.0
var _shown_water_percent: int = -1
var _shown_heat_percent: int = -1
var _pitch: float = 0.0
var _sprinting: bool = false

func _ready() -> void:
	_terrain_noise = FastNoiseLite.new()
	_terrain_noise.seed = 26481
	_terrain_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_terrain_noise.frequency = 0.009
	_terrain_noise.fractal_octaves = 3
	_day_phase = fposmod(start_hour / 24.0, 1.0)
	get_viewport().scaling_3d_scale = render_scale
	RenderingServer.directional_shadow_atlas_set_size(2048, true)
	_build_environment()
	_build_terrain()
	_build_player()
	_build_hud()
	_build_heat_haze()
	_update_sun_danger()
	_update_heat_haze()
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

func _process(delta: float) -> void:
	if _player == null:
		return
	_day_phase = fposmod(_day_phase + delta / maxf(day_length_seconds, 1.0), 1.0)
	_lighting_update_accumulator += delta
	if _lighting_update_accumulator >= LIGHTING_UPDATE_INTERVAL:
		_lighting_update_accumulator = fposmod(_lighting_update_accumulator, LIGHTING_UPDATE_INTERVAL)
		_update_day_night()
		_update_sun_danger()
		_update_heat_haze()
	_sprinting = Input.is_key_pressed(KEY_SHIFT)
	_water = maxf(0.0, _water - delta * (0.12 if not _sprinting else 0.20))
	var heat_rate: float = -0.05
	if _in_shade or _sun_elevation <= 0.1:
		heat_rate = -0.25
	elif _sun_level == SunLevel.CRITICAL:
		heat_rate = critical_heat_rate
	elif _sun_level == SunLevel.HOT:
		heat_rate = hot_heat_rate
	if _sprinting:
		heat_rate += 0.08
	_heat = clampf(_heat + heat_rate * delta, 0.0, 100.0)
	if _water_bar != null:
		_water_bar.value = _water
		_heat_bar.value = _heat
		var water_percent: int = int(_water)
		var heat_percent: int = int(_heat)
		if water_percent != _shown_water_percent:
			_water_label.text = "WATER RESERVE   %02d%%" % water_percent
			_shown_water_percent = water_percent
		if heat_percent != _shown_heat_percent:
			if heat_percent >= 85:
				_heat_label.text = "HEAT CRITICAL   %02d%%" % heat_percent
				_heat_label.add_theme_color_override("font_color", Color(1.0, 0.34, 0.20))
			else:
				_heat_label.text = "HEAT LOAD             %02d%%" % heat_percent
				_heat_label.add_theme_color_override("font_color", Color(0.95, 0.70, 0.48))
			_shown_heat_percent = heat_percent

func _physics_process(delta: float) -> void:
	if _player == null:
		return
	_shade_accumulator += delta
	if _shade_accumulator >= 0.25:
		_shade_accumulator = 0.0
		_in_shade = _check_shade()
		_refresh_sun_label()
	var input_direction: Vector3 = Vector3.ZERO
	if Input.is_key_pressed(KEY_W):
		input_direction.z -= 1.0
	if Input.is_key_pressed(KEY_S):
		input_direction.z += 1.0
	if Input.is_key_pressed(KEY_A):
		input_direction.x -= 1.0
	if Input.is_key_pressed(KEY_D):
		input_direction.x += 1.0
	input_direction = input_direction.normalized()
	var move_direction: Vector3 = _player.global_basis * input_direction
	move_direction.y = 0.0
	move_direction = move_direction.normalized()
	var speed: float = SPRINT_SPEED if _sprinting else WALK_SPEED
	if _heat >= 94.0 or _water <= 0.0:
		speed *= 0.65
	elif _heat >= 85.0:
		speed *= 0.82
	_player.velocity.x = move_direction.x * speed
	_player.velocity.z = move_direction.z * speed
	if not _player.is_on_floor():
		_player.velocity.y -= 24.0 * delta
	elif _player.velocity.y < 0.0:
		_player.velocity.y = -0.5
	_player.move_and_slide()
	_recenter_terrain_if_needed()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	elif event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion: InputEventMouseMotion = event
		if _player != null:
			_player.rotation.y -= motion.screen_relative.x * 0.0024
		_pitch = clampf(_pitch - motion.screen_relative.y * 0.0022, -1.42, 1.42)
		if _camera_pivot != null:
			_camera_pivot.rotation.x = _pitch
	elif event is InputEventKey and event.pressed and not event.echo:
		var key: InputEventKey = event
		if key.keycode == KEY_ESCAPE:
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		elif key.keycode == KEY_L:
			_look_at_sky_body()
		elif key.keycode == KEY_PAGEUP or key.keycode == KEY_PAGEDOWN:
			# Testing helper: jump one hour forward or back.
			var step: float = 1.0 if key.keycode == KEY_PAGEUP else -1.0
			_day_phase = fposmod(_day_phase + step / 24.0, 1.0)
			_update_day_night()
			_update_sun_danger()
			_update_heat_haze()

# Turns the view toward the sun by day, or the moon by night.
func _look_at_sky_body() -> void:
	if _player == null:
		return
	var target: Vector3 = _sun_dir if _sun_elevation > 0.0 else _moon_dir
	_player.rotation.y = atan2(-target.x, -target.z)
	_pitch = clampf(asin(target.y), -1.42, 1.42)
	_camera_pivot.rotation.x = _pitch

func _terrain_height(x: float, z: float) -> float:
	var broad_noise: float = _terrain_noise.get_noise_2d(x * 0.42, z * 0.42)
	var warp: float = _terrain_noise.get_noise_2d(x * 0.28 + 71.0, z * 0.28 - 39.0)
	var along_wind: float = x * 0.82 + z * 0.57
	var ridge_phase: float = fposmod(along_wind / 420.0 + warp * 0.12 + 0.38, 1.0)
	var dune_profile: float
	if ridge_phase < 0.78:
		var windward_t: float = ridge_phase / 0.78
		var eased_windward: float = windward_t * windward_t * (3.0 - 2.0 * windward_t)
		dune_profile = eased_windward * 2.0 - 1.0
	else:
		var slipface_t: float = (ridge_phase - 0.78) / 0.22
		var eased_slipface: float = slipface_t * slipface_t * (3.0 - 2.0 * slipface_t)
		dune_profile = 1.0 - eased_slipface * 2.0
	var cross_wind: float = _terrain_noise.get_noise_2d(x * 0.55 - 83.0, z * 0.55 + 27.0)
	var dune_amplitude: float = 22.0 + broad_noise * 2.0
	return 12.0 + dune_profile * dune_amplitude + cross_wind * 1.2

func _build_environment() -> void:
	_environment = Environment.new()
	_environment.background_mode = Environment.BG_SKY
	var sky: Sky = Sky.new()
	_sky_material = ShaderMaterial.new()
	_sky_material.shader = DESERT_SKY_SHADER
	sky.sky_material = _sky_material
	# Small, spread-out sky updates; re-filtering reflections every tick is costly.
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	_environment.sky = sky
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_environment.ambient_light_sky_contribution = 0.0
	_environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	_environment.adjustment_enabled = true
	_environment.adjustment_contrast = 1.06
	_environment.adjustment_saturation = 1.1
	_environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	_environment.fog_enabled = true
	_environment.fog_light_color = Color(0.78, 0.68, 0.52)
	_environment.fog_density = 0.0013
	_environment.fog_sky_affect = 0.0
	_environment.fog_depth_begin = 280.0
	_environment.fog_depth_end = 850.0
	_environment.fog_depth_curve = 1.0
	var world_environment: WorldEnvironment = WorldEnvironment.new()
	world_environment.environment = _environment
	add_child(world_environment)

	_sun = DirectionalLight3D.new()
	_sun.name = "DesertSun"
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_sun.directional_shadow_max_distance = 160.0
	_sun.directional_shadow_fade_start = 0.78
	_sun.light_angular_distance = 0.53
	_sun.shadow_blur = 0.8
	add_child(_sun)

	_moon = DirectionalLight3D.new()
	_moon.name = "DesertMoonlight"
	_moon.light_color = Color(0.48, 0.60, 0.88)
	_moon.light_energy = 0.0
	_moon.shadow_enabled = false
	_moon.light_angular_distance = 0.7
	_moon.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_AND_SKY
	_moon.visible = false
	add_child(_moon)
	_update_day_night()

func _update_day_night() -> void:
	# The sun rises on one side, arcs across the sky and sets on the other.
	var angle: float = (_day_phase - 0.25) * TAU
	var tilt: float = deg_to_rad(sun_tilt_degrees)
	_sun_dir = Vector3(cos(angle), sin(angle) * cos(tilt), -sin(angle) * sin(tilt)).normalized()
	_sun_elevation = _sun_dir.y
	_solar_exposure = smoothstep(0.02, 0.62, _sun_elevation)
	var daylight: float = smoothstep(-0.12, 0.10, _sun_elevation)
	var golden: float = (1.0 - smoothstep(0.06, 0.40, _sun_elevation)) * smoothstep(-0.02, 0.08, _sun_elevation)
	var dusk: float = 1.0 - smoothstep(0.02, 0.14, absf(_sun_elevation))

	_sun.basis = Basis.looking_at(-_sun_dir, Vector3.UP)
	# A low sun stays strong: the surface angle already dims flat ground.
	_sun.light_energy = smoothstep(-0.02, 0.22, _sun_elevation) * lerpf(1.45, 1.75, _solar_exposure)
	_sun.light_color = Color(1.0, 0.96, 0.89).lerp(Color(1.0, 0.74, 0.47), golden).lerp(Color(1.0, 0.46, 0.22), dusk)

	# Cool fill light in the golden hour gives bluish shadows against warm sand.
	_environment.ambient_light_color = NIGHT_AMBIENT_COLOR.lerp(DAY_AMBIENT_COLOR, daylight).lerp(GOLDEN_AMBIENT_COLOR, maxf(golden, dusk))
	_environment.ambient_light_energy = lerpf(NIGHT_AMBIENT_ENERGY, DAY_AMBIENT_ENERGY, daylight)

	var horizon: Color = SKY_NIGHT_HORIZON.lerp(SKY_DAY_HORIZON, daylight).lerp(SKY_GOLDEN_HORIZON, golden).lerp(SKY_DUSK_HORIZON, dusk)
	_sky_material.set_shader_parameter("top_color", SKY_NIGHT_TOP.lerp(SKY_DAY_TOP, daylight).lerp(SKY_GOLDEN_TOP, golden).lerp(SKY_DUSK_TOP, dusk))
	_sky_material.set_shader_parameter("horizon_color", horizon)
	_sky_material.set_shader_parameter("ground_color", SKY_NIGHT_GROUND_HORIZON.lerp(SKY_DAY_GROUND_HORIZON, daylight).lerp(SKY_GOLDEN_GROUND_HORIZON, golden).lerp(SKY_DUSK_GROUND_HORIZON, dusk))
	_sky_material.set_shader_parameter("sun_dir", _sun_dir)
	_sky_material.set_shader_parameter("sun_color", _sun.light_color)
	_sky_material.set_shader_parameter("dusk", dusk)
	_sky_material.set_shader_parameter("night", 1.0 - smoothstep(-0.18, 0.0, _sun_elevation))
	_sky_material.set_shader_parameter("moon_amount", 1.0 - smoothstep(-0.06, 0.06, _sun_elevation))
	_sky_material.set_shader_parameter("glare", _solar_exposure * 0.5)
	_environment.fog_light_color = horizon
	_environment.fog_density = lerpf(0.0012, 0.0010, daylight) + dusk * 0.0004
	_environment.fog_sun_scatter = golden * 0.2
	_environment.tonemap_exposure = 1.05 + _solar_exposure * 0.07

	var moon_height: float = clampf(-_sun_elevation * 0.55, 0.12, 0.65)
	_moon_dir = Vector3(-_sun_dir.x, moon_height, -0.6).normalized()
	_moon.basis = Basis.looking_at(-_moon_dir, Vector3.UP)
	_sky_material.set_shader_parameter("moon_dir", _moon_dir)
	_moon.light_energy = 0.40 * smoothstep(0.0, 0.20, -_sun_elevation)
	var moon_active: bool = _sun_elevation < 0.0
	if moon_active != _moon_active:
		_moon.visible = moon_active
		_moon_active = moon_active
	var shadows_active: bool = _sun_elevation > 0.04
	if shadows_active != _sun_shadows_active:
		_sun.shadow_enabled = shadows_active
		_sun_shadows_active = shadows_active
	if _time_label != null:
		var minute_of_day: int = int(_day_phase * 1440.0) % 1440
		if minute_of_day != _shown_clock_minute:
			var hour_of_day: int = floori(minute_of_day / 60.0)
			var minute_of_hour: int = minute_of_day % 60
			_time_label.text = "LOCAL TIME        %02d:%02d" % [hour_of_day, minute_of_hour]
			_shown_clock_minute = minute_of_day

func _update_sun_danger() -> void:
	# Air temperature lags the sun: hottest near 15:00, coldest near 03:00.
	var wave: float = cos((_day_phase * 24.0 - 15.0) / 24.0 * TAU)
	_air_temperature = lerpf(night_temperature, peak_temperature, wave * 0.5 + 0.5)
	var level: int = SunLevel.SAFE
	if _sun_elevation > 0.3 and _air_temperature >= critical_temperature:
		level = SunLevel.CRITICAL
	elif _sun_elevation > 0.15 and _air_temperature >= hot_temperature:
		level = SunLevel.HOT
	if level != _sun_level:
		_sun_level = level
		sun_danger_changed.emit(level)
	_refresh_sun_label()

func _refresh_sun_label() -> void:
	if _sun_label == null:
		return
	var text: String = "SAFE"
	var color: Color = Color(0.75, 0.84, 0.82)
	if _sun_level == SunLevel.HOT:
		text = "HOT"
		color = Color(1.0, 0.72, 0.30)
	elif _sun_level == SunLevel.CRITICAL:
		text = "CRITICAL"
		color = Color(1.0, 0.34, 0.20)
	if _in_shade and _sun_elevation > 0.0:
		text += " (SHADE)"
	elif _sun_level == SunLevel.CRITICAL:
		text += " - FIND SHADE"
	_sun_label.text = "SUN   %d°C   %s" % [roundi(_air_temperature), text]
	_sun_label.add_theme_color_override("font_color", color)

func _check_shade() -> bool:
	if _sun_elevation <= 0.0:
		return true
	var from: Vector3 = _player.global_position + Vector3.UP * 1.5
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, from + _sun_dir * 400.0, 1)
	return not get_world_3d().direct_space_state.intersect_ray(query).is_empty()

func _build_heat_haze() -> void:
	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.frequency = 0.06
	var texture: NoiseTexture2D = NoiseTexture2D.new()
	texture.width = 128
	texture.height = 128
	texture.seamless = true
	texture.noise = noise
	_heat_haze_material = ShaderMaterial.new()
	_heat_haze_material.shader = HEAT_SHIMMER_SHADER
	_heat_haze_material.render_priority = Material.RENDER_PRIORITY_MIN
	_heat_haze_material.set_shader_parameter("noise_tex", texture)
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	_heat_haze_quad = MeshInstance3D.new()
	_heat_haze_quad.name = "HeatShimmer"
	_heat_haze_quad.mesh = quad
	_heat_haze_quad.material_override = _heat_haze_material
	_heat_haze_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_heat_haze_quad.extra_cull_margin = 16384.0
	_heat_haze_quad.position.z = -1.0
	_heat_haze_quad.visible = false
	_camera_pivot.add_child(_heat_haze_quad)

func _update_heat_haze() -> void:
	if _heat_haze_quad == null:
		return
	# Shimmer needs sun-baked ground: it builds late morning and fades before sunset.
	var baked: float = smoothstep(0.35, 0.8, _sun_elevation) * 0.4
	var hot: float = smoothstep(hot_temperature - 3.0, critical_temperature + 2.0, _air_temperature)
	var amount: float = maxf(baked, hot) * smoothstep(0.1, 0.4, _sun_elevation)
	if _heat >= 85.0:
		amount *= 1.25
	amount = clampf(amount, 0.0, 1.0)
	_heat_haze_material.set_shader_parameter("amount", amount)
	_heat_haze_quad.visible = amount > 0.03

func _build_terrain() -> void:
	_terrain_root = Node3D.new()
	_terrain_root.name = "DuneTerrain"
	add_child(_terrain_root)

	_terrain_mesh_instance = MeshInstance3D.new()
	_terrain_mesh_instance.name = "DuneSurface"
	_terrain_mesh_instance.material_override = _make_sand_material()
	_terrain_root.add_child(_terrain_mesh_instance)

	var terrain_body: StaticBody3D = StaticBody3D.new()
	terrain_body.name = "DuneCollision"
	terrain_body.collision_layer = 1
	terrain_body.collision_mask = 2
	_terrain_root.add_child(terrain_body)
	_terrain_collision = CollisionShape3D.new()
	terrain_body.add_child(_terrain_collision)

	var row_size: int = TERRAIN_CELLS + 1
	_terrain_indices.resize(TERRAIN_CELLS * TERRAIN_CELLS * 6)
	var index_offset: int = 0
	for z_index in range(TERRAIN_CELLS):
		for x_index in range(TERRAIN_CELLS):
			var top_left: int = z_index * row_size + x_index
			var top_right: int = top_left + 1
			var bottom_left: int = top_left + row_size
			var bottom_right: int = bottom_left + 1
			_terrain_indices[index_offset] = top_left
			_terrain_indices[index_offset + 1] = top_right
			_terrain_indices[index_offset + 2] = bottom_left
			_terrain_indices[index_offset + 3] = top_right
			_terrain_indices[index_offset + 4] = bottom_right
			_terrain_indices[index_offset + 5] = bottom_left
			index_offset += 6
	_apply_terrain(Vector2.ZERO, _compute_terrain(Vector2.ZERO))

# Pure maths, safe to run on a worker thread.
func _compute_terrain(center: Vector2) -> Dictionary:
	var vertex_count: int = (TERRAIN_CELLS + 1) * (TERRAIN_CELLS + 1)
	var vertices: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var uvs: PackedVector2Array = PackedVector2Array()
	var tangents: PackedFloat32Array = PackedFloat32Array()
	vertices.resize(vertex_count)
	normals.resize(vertex_count)
	uvs.resize(vertex_count)
	tangents.resize(vertex_count * 4)
	var spacing: float = WORLD_SIZE / float(TERRAIN_CELLS)
	var row_size: int = TERRAIN_CELLS + 1
	for z_index in range(row_size):
		for x_index in range(row_size):
			var x: float = -WORLD_HALF + float(x_index) * spacing
			var z: float = -WORLD_HALF + float(z_index) * spacing
			var world_x: float = center.x + x
			var world_z: float = center.y + z
			var index: int = z_index * row_size + x_index
			vertices[index] = Vector3(x, _terrain_height(world_x, world_z), z)
			uvs[index] = Vector2(world_x / 30.0, world_z / 30.0)
	for z_index in range(row_size):
		for x_index in range(row_size):
			var index: int = z_index * row_size + x_index
			var left_x: int = maxi(0, x_index - 1)
			var right_x: int = mini(TERRAIN_CELLS, x_index + 1)
			var back_z: int = maxi(0, z_index - 1)
			var front_z: int = mini(TERRAIN_CELLS, z_index + 1)
			var left_index: int = z_index * row_size + left_x
			var right_index: int = z_index * row_size + right_x
			var back_index: int = back_z * row_size + x_index
			var front_index: int = front_z * row_size + x_index
			var slope_x: float = (vertices[right_index].y - vertices[left_index].y) / (float(right_x - left_x) * spacing)
			var slope_z: float = (vertices[front_index].y - vertices[back_index].y) / (float(front_z - back_z) * spacing)
			normals[index] = Vector3(-slope_x, 1.0, -slope_z).normalized()
			var tangent: Vector3 = Vector3(1.0, slope_x, 0.0).normalized()
			var tangent_offset: int = index * 4
			tangents[tangent_offset] = tangent.x
			tangents[tangent_offset + 1] = tangent.y
			tangents[tangent_offset + 2] = tangent.z
			tangents[tangent_offset + 3] = -1.0
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = _terrain_indices
	var height_data: PackedFloat32Array = PackedFloat32Array()
	height_data.resize(vertex_count)
	for index in range(vertex_count):
		height_data[index] = vertices[index].y
	return {"arrays": arrays, "heights": height_data}

func _apply_terrain(center: Vector2, data: Dictionary) -> void:
	_terrain_center = center
	_terrain_root.position = Vector3(center.x, 0.0, center.y)
	var terrain_mesh: ArrayMesh = ArrayMesh.new()
	terrain_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data["arrays"])
	_terrain_mesh_instance.mesh = terrain_mesh
	var height_shape: HeightMapShape3D = HeightMapShape3D.new()
	height_shape.map_width = TERRAIN_CELLS + 1
	height_shape.map_depth = TERRAIN_CELLS + 1
	height_shape.map_data = data["heights"]
	_terrain_collision.shape = height_shape
	var spacing: float = WORLD_SIZE / float(TERRAIN_CELLS)
	_terrain_collision.scale = Vector3(spacing, 1.0, spacing)

func _recenter_terrain_if_needed() -> void:
	if _terrain_recenter_pending:
		return
	var new_center: Vector2 = Vector2(
		roundf(_player.global_position.x / TERRAIN_RECENTER_GRID) * TERRAIN_RECENTER_GRID,
		roundf(_player.global_position.z / TERRAIN_RECENTER_GRID) * TERRAIN_RECENTER_GRID
	)
	if new_center != _terrain_center:
		_terrain_recenter_pending = true
		_terrain_task = WorkerThreadPool.add_task(_terrain_worker.bind(new_center))

func _terrain_worker(center: Vector2) -> void:
	var data: Dictionary = _compute_terrain(center)
	_finish_recenter.call_deferred(center, data)

func _finish_recenter(center: Vector2, data: Dictionary) -> void:
	_apply_terrain(center, data)
	if _terrain_task != -1:
		WorkerThreadPool.wait_for_task_completion(_terrain_task)
		_terrain_task = -1
	_terrain_recenter_pending = false

func _exit_tree() -> void:
	if _terrain_task != -1:
		WorkerThreadPool.wait_for_task_completion(_terrain_task)
		_terrain_task = -1

func _make_sand_material() -> ShaderMaterial:
	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = SAND_SHADER
	material.set_shader_parameter("sand_albedo", SAND_ALBEDO)
	material.set_shader_parameter("sand_normal", SAND_NORMAL)
	return material

func _build_player() -> void:
	_player = CharacterBody3D.new()
	_player.name = "Player"
	_player.position = Vector3(0.0, _terrain_height(0.0, 12.0) + 0.08, 12.0)
	_player.floor_snap_length = 0.35
	_player.floor_max_angle = deg_to_rad(48.0)
	_player.collision_layer = 2
	_player.collision_mask = 1
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = 0.34
	capsule.height = 1.78
	var collision: CollisionShape3D = CollisionShape3D.new()
	collision.shape = capsule
	collision.position.y = 0.89
	_player.add_child(collision)
	_camera_pivot = Node3D.new()
	_camera_pivot.name = "LookPivot"
	_camera_pivot.position.y = 1.58
	_player.add_child(_camera_pivot)
	var camera: Camera3D = Camera3D.new()
	camera.name = "FirstPersonCamera"
	camera.current = true
	camera.fov = 76.0
	camera.near = 0.08
	camera.far = 600.0
	_camera_pivot.add_child(camera)
	add_child(_player)

func _build_hud() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	layer.name = "SurvivalHUD"
	add_child(layer)
	var root: Control = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	var panel: PanelContainer = PanelContainer.new()
	panel.position = Vector2(22.0, 22.0)
	panel.custom_minimum_size = Vector2(315.0, 164.0)
	var panel_style: StyleBoxFlat = StyleBoxFlat.new()
	panel_style.bg_color = Color(0.055, 0.047, 0.038, 0.84)
	panel_style.border_color = Color(0.70, 0.47, 0.27, 0.55)
	panel_style.set_border_width_all(1)
	panel_style.set_corner_radius_all(4)
	panel_style.content_margin_left = 14.0
	panel_style.content_margin_right = 14.0
	panel_style.content_margin_top = 10.0
	panel_style.content_margin_bottom = 10.0
	panel.add_theme_stylebox_override("panel", panel_style)
	root.add_child(panel)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 5)
	panel.add_child(column)
	var title: Label = Label.new()
	title.text = "SOUTHERN ALGERIA / DUNE FIELD"
	title.add_theme_color_override("font_color", Color(0.94, 0.75, 0.49))
	title.add_theme_font_size_override("font_size", 15)
	column.add_child(title)
	var subtitle: Label = Label.new()
	subtitle.text = "ENDLESS SAND DUNES"
	subtitle.add_theme_color_override("font_color", Color(0.72, 0.66, 0.56))
	subtitle.add_theme_font_size_override("font_size", 11)
	column.add_child(subtitle)
	_time_label = Label.new()
	_time_label.text = "LOCAL TIME        12:00"
	_time_label.add_theme_color_override("font_color", Color(0.91, 0.81, 0.67))
	_time_label.add_theme_font_size_override("font_size", 12)
	column.add_child(_time_label)
	_sun_label = Label.new()
	_sun_label.add_theme_font_size_override("font_size", 12)
	column.add_child(_sun_label)
	_water_label = Label.new()
	_water_label.text = "WATER RESERVE   64%"
	_water_label.add_theme_color_override("font_color", Color(0.75, 0.84, 0.82))
	_water_label.add_theme_font_size_override("font_size", 12)
	column.add_child(_water_label)
	_water_bar = _make_bar(Color(0.29, 0.63, 0.59))
	column.add_child(_water_bar)
	_heat_label = Label.new()
	_heat_label.text = "HEAT LOAD             28%"
	_heat_label.add_theme_color_override("font_color", Color(0.95, 0.70, 0.48))
	_heat_label.add_theme_font_size_override("font_size", 12)
	column.add_child(_heat_label)
	_heat_bar = _make_bar(Color(0.85, 0.43, 0.24))
	_heat_bar.value = _heat
	column.add_child(_heat_bar)
	var crosshair: Label = Label.new()
	crosshair.text = "+"
	crosshair.set_anchors_preset(Control.PRESET_CENTER)
	crosshair.position = Vector2(-5.0, -13.0)
	crosshair.add_theme_color_override("font_color", Color(1.0, 0.91, 0.73, 0.72))
	crosshair.add_theme_font_size_override("font_size", 18)
	root.add_child(crosshair)
	_hint_label = Label.new()
	_hint_label.text = "WASD MOVE  /  SHIFT SPRINT  /  L FIND SUN OR MOON  /  PGUP PGDN TIME  /  ESC MOUSE"
	_hint_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_hint_label.offset_left = 20.0
	_hint_label.offset_right = -20.0
	_hint_label.offset_top = -42.0
	_hint_label.offset_bottom = -16.0
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.add_theme_color_override("font_color", Color(0.97, 0.88, 0.74))
	_hint_label.add_theme_font_size_override("font_size", 12)
	root.add_child(_hint_label)
	var credit_label: Label = Label.new()
	credit_label.text = "SAND TEXTURES: POLY HAVEN / CC0"
	credit_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	credit_label.offset_left = -230.0
	credit_label.offset_right = -20.0
	credit_label.offset_top = -68.0
	credit_label.offset_bottom = -44.0
	credit_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	credit_label.add_theme_color_override("font_color", Color(0.90, 0.82, 0.67, 0.62))
	credit_label.add_theme_font_size_override("font_size", 9)
	root.add_child(credit_label)

func _make_bar(fill_color: Color) -> ProgressBar:
	var bar: ProgressBar = ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.value = _water
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(280.0, 12.0)
	var background: StyleBoxFlat = StyleBoxFlat.new()
	background.bg_color = Color(0.18, 0.16, 0.13)
	background.set_corner_radius_all(3)
	var fill: StyleBoxFlat = StyleBoxFlat.new()
	fill.bg_color = fill_color
	fill.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("background", background)
	bar.add_theme_stylebox_override("fill", fill)
	return bar
