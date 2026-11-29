extends StaticBody3D

@export var plc_mode: bool = false
@export var active: bool = false:
	set(value):
		active = value
		_update_visuals()

@onready var rotor: Node3D = get_node_or_null("RotorPivot")
@onready var dome: MeshInstance3D = get_node_or_null("DomeMesh")
@onready var beacon_light: OmniLight3D = get_node_or_null("BeaconLight")

var _dome_mat: StandardMaterial3D
var _loop_audio: AudioStreamPlayer3D
var _pulse_phase: float = 0.0
var _last_working: bool = false


func _ready() -> void:
	if dome != null:
		_dome_mat = dome.material_override as StandardMaterial3D
	var fa := get_node_or_null("/root/FactoryAudio")
	if fa != null:
		_loop_audio = fa.call("attach_loop", self, "alarm_loop", -10.0, 22.0) as AudioStreamPlayer3D
	_update_visuals()


func _is_running() -> bool:
	var scene := get_parent()
	if scene != null:
		if scene.get("edit_mode") != null and bool(scene.get("edit_mode")):
			return false
		if scene.get("running") != null and not bool(scene.get("running")):
			return false
	return active


func _physics_process(delta: float) -> void:
	var working := _is_running()
	if working:
		if rotor != null:
			rotor.rotation.y += 11.0 * delta
		_pulse_phase += 11.0 * delta
		var pulse := 0.5 + 0.5 * sin(_pulse_phase)
		if _dome_mat != null:
			_dome_mat.albedo_color = Color(0.98, 0.24, 0.12, 0.84)
			_dome_mat.emission_enabled = true
			_dome_mat.emission = Color("ff3b1f")
			_dome_mat.emission_energy_multiplier = lerpf(1.2, 3.8, pulse)
		if beacon_light != null:
			beacon_light.visible = true
			beacon_light.light_energy = lerpf(1.0, 3.2, pulse)
	elif _last_working:
		_update_visuals()
	_last_working = working
	var fa := get_node_or_null("/root/FactoryAudio")
	if fa != null and _loop_audio != null:
		fa.call("set_loop_active", _loop_audio, working)


func _update_visuals() -> void:
	var working := _is_running()
	_last_working = working
	if _dome_mat != null:
		_dome_mat.albedo_color = Color(0.98, 0.24, 0.12, 0.84) if working else Color(0.68, 0.16, 0.1, 0.65)
		_dome_mat.emission_enabled = working
		_dome_mat.emission = Color("ff3b1f")
		_dome_mat.emission_energy_multiplier = 2.4 if working else 0.0
	if beacon_light != null:
		beacon_light.visible = working
	var fa := get_node_or_null("/root/FactoryAudio")
	if fa != null and _loop_audio != null:
		fa.call("set_loop_active", _loop_audio, working)
