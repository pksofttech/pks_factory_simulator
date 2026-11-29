extends StaticBody3D

const DOOR_SPEED := 0.65
const DOOR_HEIGHT := 2.30

@export var plc_mode: bool = false
@export var active: bool = false
@export var cmd_open: bool = false
@export var cmd_close: bool = false
@export var open_ratio: float = 0.0
@export var is_open: bool = false
@export var is_closed: bool = true
@export var obstacle_detected: bool = false

var _beacon_mat: StandardMaterial3D
var _loop_audio: AudioStreamPlayer3D
var _last_label_text: String = ""
var _last_label_color: Color = Color.TRANSPARENT

@onready var door_panel: Node3D = get_node_or_null("DoorPanel")
@onready var door_col: CollisionShape3D = get_node_or_null("DoorCollision")
@onready var safety_zone: Area3D = get_node_or_null("SafetyZone")
@onready var beacon_led: MeshInstance3D = get_node_or_null("HeaderBox/BeaconLED")
@onready var status_label: Label3D = get_node_or_null("StatusLabel")


func _ready() -> void:
	if beacon_led != null and beacon_led.material_override is StandardMaterial3D:
		_beacon_mat = beacon_led.material_override as StandardMaterial3D
		_beacon_mat.resource_local_to_scene = true
	if is_inside_tree():
		var fa := get_node_or_null("/root/FactoryAudio")
		if fa != null:
			_loop_audio = fa.call("attach_loop", self, "door_loop", -14.0, 16.0) as AudioStreamPlayer3D
	open_ratio = clampf(open_ratio, 0.0, 1.0)
	is_open = open_ratio >= 0.99
	is_closed = open_ratio <= 0.01
	_apply_door_geometry()
	_update_visuals(false)


func reset_commands() -> void:
	active = false
	cmd_open = false
	cmd_close = false
	_update_visuals(false)


func set_force_state(val: bool) -> void:
	active = val
	cmd_open = val
	cmd_close = not val
	_update_visuals(false)


func _is_sim_running() -> bool:
	var scene := get_parent()
	if scene != null:
		if scene.get("edit_mode") != null and bool(scene.get("edit_mode")):
			return false
		if scene.get("running") != null and not bool(scene.get("running")):
			return false
	return true


func _physics_process(delta: float) -> void:
	var bodies: Array = safety_zone.get_overlapping_bodies() if safety_zone != null else []
	step_door(delta, bodies)


func step_door(delta: float, bodies: Array) -> void:
	var blocked := false
	for body in bodies:
		if not is_instance_valid(body) or not (body is Node):
			continue
		if body.is_in_group("product_boxes") or body.is_in_group("factory_npcs"):
			blocked = true
			break
	obstacle_detected = blocked

	if not _is_sim_running():
		_update_visuals(false)
		return

	var prev_ratio := open_ratio
	if cmd_open:
		open_ratio = minf(open_ratio + DOOR_SPEED * delta, 1.0)
	elif cmd_close and not obstacle_detected:
		open_ratio = maxf(open_ratio - DOOR_SPEED * delta, 0.0)

	var moving := not is_equal_approx(open_ratio, prev_ratio)
	is_open = open_ratio >= 0.99
	is_closed = open_ratio <= 0.01
	active = cmd_open or moving
	_apply_door_geometry()
	_update_visuals(moving)


func _apply_door_geometry() -> void:
	var closed_frac := 1.0 - clampf(open_ratio, 0.0, 1.0)
	var y_scale := maxf(0.02, closed_frac)
	var y_pos := 2.34 - (DOOR_HEIGHT * closed_frac) * 0.5
	if door_panel != null:
		door_panel.scale.y = y_scale
		door_panel.position.y = y_pos
	if door_col != null:
		door_col.disabled = open_ratio > 0.75
		door_col.scale.y = y_scale
		door_col.position.y = y_pos


func _update_visuals(moving: bool) -> void:
	var running_sim := _is_sim_running()
	if is_inside_tree():
		var fa := get_node_or_null("/root/FactoryAudio")
		if fa != null and _loop_audio != null:
			fa.call("set_loop_active", _loop_audio, moving and running_sim)

	if _beacon_mat != null:
		var led_col := Color("ff3b3b") if obstacle_detected else (Color("ff9e1b") if moving else (Color("2ee878") if is_open else Color("28c8ff")))
		var energy := 3.0 if obstacle_detected else (2.6 if moving else (1.8 if is_open else 0.7))
		_beacon_mat.albedo_color = led_col
		_beacon_mat.emission_enabled = true
		_beacon_mat.emission = led_col
		_beacon_mat.emission_energy_multiplier = energy

	if status_label != null:
		var txt := "DOOR: BLOCKED!" if obstacle_detected else ("DOOR: %d%%" % roundi(open_ratio * 100.0) if moving else ("DOOR: OPEN" if is_open else "DOOR: CLOSED"))
		var col := Color("ff5e5e") if obstacle_detected else (Color("ffb84d") if moving else (Color("5ef29c") if is_open else Color("6fe6ff")))
		if txt != _last_label_text:
			_last_label_text = txt
			status_label.text = txt
		if col != _last_label_color:
			_last_label_color = col
			status_label.modulate = col
