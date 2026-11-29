extends StaticBody3D

const LIFT_TRAVEL := 1.50
const LIFT_SPEED := 1.10
const BELT_TEXTURE_REPEAT_METERS := 1.5
const BELT_SHADER := preload("res://objects/belt_surface.gdshader")
const BELT_ALBEDO := preload("res://assets/conveyor/rubber_belt_con01.jpeg")
const BELT_NORMAL := preload("res://assets/conveyor/rubber_belt_normal.png")

@export var plc_mode: bool = false
@export var active: bool = false
@export var cmd_up: bool = false
@export var cmd_down: bool = false
@export var belt_active: bool = false
@export var speed: float = 1.8
@export var lift_height: float = 0.0
@export var at_bottom: bool = true
@export var at_top: bool = false
@export var part_on_lift: bool = false

var belt_material: ShaderMaterial
var scroll_offset: float = 0.0
var _indicator_mat: StandardMaterial3D
var _loop_audio: AudioStreamPlayer3D
var _last_label_text: String = ""
var _last_label_color: Color = Color.TRANSPARENT

@onready var carriage: AnimatableBody3D = get_node_or_null("CarriageBody")
@onready var belt_surface: MeshInstance3D = get_node_or_null("CarriageBody/BeltSurface")
@onready var carriage_zone: Area3D = get_node_or_null("CarriageBody/CarriageZone")
@onready var indicator: MeshInstance3D = get_node_or_null("Indicator")
@onready var status_label: Label3D = get_node_or_null("StatusLabel")


func _ready() -> void:
	set_notify_transform(true)
	if indicator != null and indicator.material_override is StandardMaterial3D:
		_indicator_mat = indicator.material_override as StandardMaterial3D
		_indicator_mat.resource_local_to_scene = true
	if belt_surface != null:
		belt_material = ShaderMaterial.new()
		belt_material.shader = BELT_SHADER
		belt_material.set_shader_parameter("belt_albedo", BELT_ALBEDO)
		belt_material.set_shader_parameter("belt_normal", BELT_NORMAL)
		belt_material.set_shader_parameter("belt_roughness", 0.88)
		belt_material.set_shader_parameter("normal_strength", 0.25)
		belt_material.set_shader_parameter("has_normal", true)
		belt_surface.material_override = belt_material
	if is_inside_tree():
		var fa := get_node_or_null("/root/FactoryAudio")
		if fa != null:
			_loop_audio = fa.call("attach_loop", self, "lift_loop", -14.0, 16.0) as AudioStreamPlayer3D
	lift_height = clampf(lift_height, 0.0, LIFT_TRAVEL)
	if carriage != null:
		carriage.position.y = lift_height
		carriage.constant_linear_velocity = Vector3.ZERO
	at_bottom = lift_height <= 0.01
	at_top = lift_height >= LIFT_TRAVEL - 0.01
	_update_visuals(false, false)


func reset_commands() -> void:
	active = false
	cmd_up = false
	cmd_down = false
	belt_active = false
	if carriage != null:
		carriage.constant_linear_velocity = Vector3.ZERO
	_update_visuals(false, false)


func set_force_state(val: bool) -> void:
	active = val
	cmd_up = val
	cmd_down = not val
	belt_active = val
	_update_visuals(false, false)


func _is_sim_running() -> bool:
	var scene := get_parent()
	if scene != null:
		if scene.get("edit_mode") != null and bool(scene.get("edit_mode")):
			return false
		if scene.get("running") != null and not bool(scene.get("running")):
			return false
	return true


func _physics_process(delta: float) -> void:
	var bodies: Array = carriage_zone.get_overlapping_bodies() if carriage_zone != null else []
	step_lift(delta, bodies)


func step_lift(delta: float, bodies: Array) -> void:
	var found := false
	for body in bodies:
		if is_instance_valid(body) and body is Node3D and body.is_in_group("product_boxes"):
			found = true
			break
	part_on_lift = found

	if not _is_sim_running():
		if carriage != null:
			carriage.constant_linear_velocity = Vector3.ZERO
		_update_visuals(false, false)
		return

	var prev_height := lift_height
	if cmd_up and not cmd_down:
		lift_height = minf(lift_height + LIFT_SPEED * delta, LIFT_TRAVEL)
	elif cmd_down and not cmd_up:
		lift_height = maxf(lift_height - LIFT_SPEED * delta, 0.0)

	var moving_vert := not is_equal_approx(lift_height, prev_height)
	if carriage != null:
		carriage.position.y = lift_height
	at_bottom = lift_height <= 0.01
	at_top = lift_height >= LIFT_TRAVEL - 0.01

	var belt_running := belt_active and not moving_vert
	if carriage != null:
		if belt_running:
			var forward := carriage.global_basis.x.normalized() if carriage.is_inside_tree() else (global_basis.x.normalized() if is_inside_tree() else basis.x.normalized())
			carriage.constant_linear_velocity = forward * speed
		else:
			carriage.constant_linear_velocity = Vector3.ZERO

	if belt_running and belt_material != null and not is_zero_approx(speed):
		scroll_offset = fposmod(scroll_offset + delta * speed / BELT_TEXTURE_REPEAT_METERS, 1.0)
		belt_material.set_shader_parameter("scroll_offset", scroll_offset)

	active = moving_vert or belt_running or cmd_up or cmd_down or belt_active
	_update_visuals(moving_vert, belt_running)


func _update_visuals(moving_vert: bool, belt_running: bool) -> void:
	var running_sim := _is_sim_running()
	if is_inside_tree():
		var fa := get_node_or_null("/root/FactoryAudio")
		if fa != null and _loop_audio != null:
			fa.call("set_loop_active", _loop_audio, moving_vert and running_sim)

	if _indicator_mat != null:
		var ind_col := Color("ff9e1b") if moving_vert else (Color("2ee878") if (belt_running or part_on_lift) else Color("28c8ff"))
		var energy := 2.8 if moving_vert else (2.2 if belt_running else (1.4 if part_on_lift else 0.7))
		_indicator_mat.albedo_color = ind_col
		_indicator_mat.emission_enabled = true
		_indicator_mat.emission = ind_col
		_indicator_mat.emission_energy_multiplier = energy

	if status_label != null:
		var state_str := "MOVING" if moving_vert else ("BELT RUN" if belt_running else ("PART" if part_on_lift else "IDLE"))
		var pos_str := "TOP" if at_top else ("BOT" if at_bottom else "MID")
		var txt := "LIFT: %s\nH:%.2fm (%s)" % [state_str, lift_height, pos_str]
		var col := Color("ffb84d") if moving_vert else (Color("5ef29c") if (belt_running or part_on_lift) else Color("6fe6ff"))
		if txt != _last_label_text:
			_last_label_text = txt
			status_label.text = txt
		if col != _last_label_color:
			_last_label_color = col
			status_label.modulate = col
