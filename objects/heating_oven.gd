extends StaticBody3D

const AMBIENT_TEMP := 25.0
const MAX_TEMP := 250.0
const FAN_COOL_RADIUS := 4.5

@export var plc_mode: bool = false
@export var active: bool = false:
	set(value):
		active = value
		_update_visuals()

@export_range(0, 100, 1) var heater_power_pct: int = 100:
	set(value):
		heater_power_pct = clampi(value, 0, 100)
		_update_visuals()

@export var overtemp_limit: float = 180.0
@export var temperature_c: float = 25.0
@export var temp_x10: int = 250
@export var over_temp: bool = false

var _loop_audio: AudioStreamPlayer3D
var _tube_mats: Array[StandardMaterial3D] = []
var _led_mat: StandardMaterial3D
var _last_temp_text: String = ""
var _last_temp_color: Color = Color.TRANSPARENT

@onready var heater_tube_1: MeshInstance3D = get_node_or_null("HeaterGroup/HeaterTube1")
@onready var heater_tube_2: MeshInstance3D = get_node_or_null("HeaterGroup/HeaterTube2")
@onready var heater_tube_3: MeshInstance3D = get_node_or_null("HeaterGroup/HeaterTube3")
@onready var heat_light: OmniLight3D = get_node_or_null("HeatLight")
@onready var status_led: MeshInstance3D = get_node_or_null("ControlBox/StatusLED")
@onready var temp_label: Label3D = get_node_or_null("ControlBox/TempLabel")


func _ready() -> void:
	for tube in [heater_tube_1, heater_tube_2, heater_tube_3]:
		if tube != null and tube.material_override is StandardMaterial3D:
			var mat := tube.material_override as StandardMaterial3D
			mat.resource_local_to_scene = true
			_tube_mats.append(mat)
	if status_led != null and status_led.material_override is StandardMaterial3D:
		_led_mat = status_led.material_override as StandardMaterial3D
		_led_mat.resource_local_to_scene = true
	if is_inside_tree():
		var fa := get_node_or_null("/root/FactoryAudio")
		if fa != null:
			_loop_audio = fa.call("attach_loop", self, "oven_loop", -14.0, 16.0) as AudioStreamPlayer3D
	temp_x10 = clampi(roundi(temperature_c * 10.0), 0, 65535)
	over_temp = temperature_c >= overtemp_limit
	_update_visuals()


func _is_sim_running() -> bool:
	var scene := get_parent()
	if scene != null:
		if scene.get("edit_mode") != null and bool(scene.get("edit_mode")):
			return false
		if scene.get("running") != null and not bool(scene.get("running")):
			return false
	return true


func _count_nearby_active_fans() -> int:
	if not is_inside_tree():
		return 0
	var count := 0
	for obj in get_tree().get_nodes_in_group("sandbox_objects"):
		if not is_instance_valid(obj) or not (obj is Node3D):
			continue
		if str(obj.get_meta("kind", "")) != "motor_fan":
			continue
		if not bool(obj.get("active")):
			continue
		if global_position.distance_to((obj as Node3D).global_position) <= FAN_COOL_RADIUS:
			count += 1
	return count


func step_thermal(delta: float, nearby_fans: int) -> void:
	var power_frac := (float(heater_power_pct if heater_power_pct > 0 else 100) / 100.0) if active else 0.0
	var heat_rate := power_frac * 28.0
	var cool_coeff := 0.04 + float(nearby_fans) * 0.14
	var cool_rate := (temperature_c - AMBIENT_TEMP) * cool_coeff
	temperature_c = clampf(temperature_c + (heat_rate - cool_rate) * delta, AMBIENT_TEMP, MAX_TEMP)
	temp_x10 = clampi(roundi(temperature_c * 10.0), 0, 65535)
	over_temp = temperature_c >= overtemp_limit
	_update_visuals()


func _physics_process(delta: float) -> void:
	if _is_sim_running():
		step_thermal(delta, _count_nearby_active_fans())
	else:
		if is_inside_tree():
			var fa := get_node_or_null("/root/FactoryAudio")
			if fa != null and _loop_audio != null:
				fa.call("set_loop_active", _loop_audio, false)


func _update_visuals() -> void:
	var running_sim := _is_sim_running()
	var heating_now := active and running_sim
	var glow := clampf((temperature_c - 40.0) / 160.0, 0.0, 1.0)
	if heating_now:
		glow = clampf(glow + 0.18, 0.0, 1.0)

	var tube_base := Color(0.24, 0.21, 0.22, 1.0)
	var tube_hot := Color(1.0, 0.40, 0.10, 1.0)
	var tube_col := tube_base.lerp(tube_hot, glow)
	for mat in _tube_mats:
		mat.albedo_color = tube_col
		mat.emission_enabled = glow > 0.01
		mat.emission = Color(1.0, 0.34, 0.06).lerp(Color(1.0, 0.62, 0.18), glow)
		mat.emission_energy_multiplier = glow * 3.8

	if heat_light != null:
		heat_light.visible = glow > 0.02
		heat_light.light_color = Color(1.0, 0.45, 0.12)
		heat_light.light_energy = glow * 2.4

	if temp_label != null:
		var state_tag := "OVER-TEMP!" if over_temp else ("HEATING" if heating_now else "IDLE")
		var txt := "%.1f C\n%s" % [temperature_c, state_tag]
		var col := Color("ff4d4d") if over_temp else (Color("ff9e44") if heating_now else Color("6fe6ff"))
		if txt != _last_temp_text:
			_last_temp_text = txt
			temp_label.text = txt
		if col != _last_temp_color:
			_last_temp_color = col
			temp_label.modulate = col

	if _led_mat != null:
		var led_col := Color("ff2e2e") if over_temp else (Color("ff8c1a") if heating_now else Color("28c8ff"))
		var energy := 3.0 if over_temp else (2.4 if heating_now else 0.7)
		_led_mat.albedo_color = led_col
		_led_mat.emission_enabled = true
		_led_mat.emission = led_col
		_led_mat.emission_energy_multiplier = energy

	if is_inside_tree():
		var fa := get_node_or_null("/root/FactoryAudio")
		if fa != null and _loop_audio != null:
			fa.call("set_loop_active", _loop_audio, heating_now)
