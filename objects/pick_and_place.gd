extends StaticBody3D

const X_HOME := -0.75
const X_EXT := 0.75
const Z_STROKE := 0.72
const X_SPEED := 1.8
const Z_SPEED := 1.6

@export var plc_mode: bool = false
@export var active: bool = false
@export var move_x: bool = false
@export var move_z: bool = false
@export var grab: bool = false
@export var at_x_home: bool = true
@export var at_x_ext: bool = false
@export var at_z_up: bool = true
@export var at_z_down: bool = false
@export var part_gripped: bool = false

var _x_pos: float = X_HOME
var _z_ext: float = 0.0
var _head_z_base_y: float = -0.22
var _gripped_body: RigidBody3D = null
var _gripped_offset_y: float = 0.325
var _vacuum_mat: StandardMaterial3D
var _was_grab: bool = false
var _last_label_text: String = ""
var _last_label_color: Color = Color.TRANSPARENT

@onready var carriage_x: Node3D = get_node_or_null("CarriageX")
@onready var head_z: Node3D = get_node_or_null("CarriageX/HeadZ")
@onready var suction_cup: Node3D = get_node_or_null("CarriageX/HeadZ/SuctionCup")
@onready var grip_zone: Area3D = get_node_or_null("CarriageX/HeadZ/GripZone")
@onready var vacuum_led: MeshInstance3D = get_node_or_null("CarriageX/HeadZ/VacuumLED")
@onready var status_label: Label3D = get_node_or_null("StatusLabel")


func _ready() -> void:
	if carriage_x != null:
		_x_pos = carriage_x.position.x
	if head_z != null:
		_head_z_base_y = head_z.position.y
	if vacuum_led != null and vacuum_led.material_override is StandardMaterial3D:
		_vacuum_mat = vacuum_led.material_override as StandardMaterial3D
		_vacuum_mat.resource_local_to_scene = true
	at_x_home = _x_pos <= X_HOME + 0.01
	at_x_ext = _x_pos >= X_EXT - 0.01
	at_z_up = _z_ext <= 0.01
	at_z_down = _z_ext >= Z_STROKE - 0.01
	part_gripped = false
	_update_visuals()


func reset_commands() -> void:
	active = false
	move_x = false
	move_z = false
	grab = false
	_was_grab = false
	_release_body()
	_update_visuals()


func set_force_state(val: bool) -> void:
	active = val
	move_x = val
	move_z = val
	grab = val
	if not val:
		_release_body()
	_update_visuals()


func _is_sim_running() -> bool:
	var scene := get_parent()
	if scene != null:
		if scene.get("edit_mode") != null and bool(scene.get("edit_mode")):
			return false
		if scene.get("running") != null and not bool(scene.get("running")):
			return false
	return true


func _half_height_for_kind(kind: String) -> float:
	match kind:
		"box":
			return 0.325
		"box_metal":
			return 0.22
		"box_small":
			return 0.18
		"box_plastic":
			return 0.16
		"workpiece":
			return 0.11
		"pallet":
			return 0.08
		_:
			return 0.325


func _release_body() -> void:
	if _gripped_body != null and is_instance_valid(_gripped_body):
		_gripped_body.freeze = false
		_gripped_body.linear_velocity = Vector3.ZERO
		_gripped_body.angular_velocity = Vector3.ZERO
	_gripped_body = null
	part_gripped = false


func _physics_process(delta: float) -> void:
	var bodies: Array = grip_zone.get_overlapping_bodies() if grip_zone != null else []
	step_gantry(delta, bodies)


func step_gantry(delta: float, candidate_bodies: Array) -> void:
	if not _is_sim_running():
		_update_visuals()
		return

	var target_x := X_EXT if move_x else X_HOME
	_x_pos = move_toward(_x_pos, target_x, X_SPEED * delta)
	var target_z := Z_STROKE if move_z else 0.0
	_z_ext = move_toward(_z_ext, target_z, Z_SPEED * delta)

	if carriage_x != null:
		carriage_x.position.x = _x_pos
	if head_z != null:
		head_z.position.y = _head_z_base_y - _z_ext

	at_x_home = _x_pos <= X_HOME + 0.01
	at_x_ext = _x_pos >= X_EXT - 0.01
	at_z_up = _z_ext <= 0.01
	at_z_down = _z_ext >= Z_STROKE - 0.01

	if grab:
		if not _was_grab and is_inside_tree():
			var fa := get_node_or_null("/root/FactoryAudio")
			if fa != null:
				fa.call("play_one_shot", self, "pneumatic", -9.0, 14.0)
		if _gripped_body == null or not is_instance_valid(_gripped_body):
			_gripped_body = null
			for body in candidate_bodies:
				if is_instance_valid(body) and body is RigidBody3D and body.is_in_group("product_boxes"):
					_gripped_body = body as RigidBody3D
					_gripped_offset_y = _half_height_for_kind(str(_gripped_body.get_meta("kind", "")))
					_gripped_body.freeze = true
					_gripped_body.linear_velocity = Vector3.ZERO
					_gripped_body.angular_velocity = Vector3.ZERO
					break
		if _gripped_body != null and is_instance_valid(_gripped_body):
			_gripped_body.freeze = true
			if suction_cup != null and suction_cup.is_inside_tree():
				_gripped_body.global_position = suction_cup.global_position + Vector3(0.0, -_gripped_offset_y * 2.0, 0.0)
			part_gripped = true
		else:
			part_gripped = false
	else:
		if _gripped_body != null:
			_release_body()
		else:
			part_gripped = false

	_was_grab = grab
	active = move_x or move_z or grab or part_gripped
	_update_visuals()


func _update_visuals() -> void:
	var running_sim := _is_sim_running()
	var moving := running_sim and (move_x or move_z)
	if _vacuum_mat != null:
		var led_col := Color("2ee878") if part_gripped else (Color("ff9e1b") if grab else Color("28c8ff"))
		var energy := 2.6 if part_gripped else (2.2 if grab else (1.4 if moving else 0.7))
		_vacuum_mat.albedo_color = led_col
		_vacuum_mat.emission_enabled = true
		_vacuum_mat.emission = led_col
		_vacuum_mat.emission_energy_multiplier = energy

	if status_label != null:
		var mode_str := "GRIP" if part_gripped else ("VACUUM" if grab else ("MOVING" if moving else "IDLE"))
		var x_str := "EXT" if at_x_ext else ("HOME" if at_x_home else "MID")
		var z_str := "DOWN" if at_z_down else ("UP" if at_z_up else "MID")
		var txt := "GANTRY: %s\nX:%s Z:%s" % [mode_str, x_str, z_str]
		var col := Color("5ef29c") if part_gripped else (Color("ffb84d") if (grab or moving) else Color("6fe6ff"))
		if txt != _last_label_text:
			_last_label_text = txt
			status_label.text = txt
		if col != _last_label_color:
			_last_label_color = col
			status_label.modulate = col
