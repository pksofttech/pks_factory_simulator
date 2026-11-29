extends StaticBody3D

const BELT_TEXTURE_REPEAT_METERS := 1.5
const BELT_SHADER := preload("res://objects/belt_surface.gdshader")
const BELT_ALBEDO := preload("res://assets/conveyor/rubber_belt_con01.jpeg")
const BELT_NORMAL := preload("res://assets/conveyor/rubber_belt_normal.png")
const PRODUCT_WEIGHTS_G := {
	"box_small": 500,
	"box": 1200,
	"box_plastic": 1500,
	"workpiece": 2000,
	"box_metal": 4000,
	"pallet": 5000,
}

@export var active: bool = false:
	set(value):
		if active == value:
			return
		active = value
		_update_velocity()

@export var speed: float = 1.8:
	set(value):
		if is_equal_approx(speed, value):
			return
		speed = value
		_update_velocity()

@export var weight_grams: int = 0
@export var item_present: bool = false
@export var weight_limit_g: int = 2500:
	set(value):
		weight_limit_g = maxi(0, value)
		overweight = item_present and weight_grams > weight_limit_g
		_update_display()

@export var overweight: bool = false

var belt_material: ShaderMaterial
var scroll_offset := 0.0
var indicator_mat: StandardMaterial3D
var status_led_mat: StandardMaterial3D
var _last_working := false
var _last_blink := false
var _loop_audio: AudioStreamPlayer3D

@onready var indicator: MeshInstance3D = get_node_or_null("Indicator")
@onready var beacon_light: OmniLight3D = get_node_or_null("BeaconLight")
@onready var weigh_zone: Area3D = get_node_or_null("WeighZone")
@onready var belt_surface: MeshInstance3D = get_node_or_null("BeltSurface")
@onready var weight_label: Label3D = get_node_or_null("DisplayPole/WeightLabel")
@onready var status_led: MeshInstance3D = get_node_or_null("DisplayPole/StatusLED")


func _ready() -> void:
	set_notify_transform(true)
	if indicator != null:
		indicator_mat = indicator.material_override as StandardMaterial3D
	if status_led != null:
		status_led_mat = status_led.material_override as StandardMaterial3D
	if belt_surface != null:
		belt_material = ShaderMaterial.new()
		belt_material.shader = BELT_SHADER
		belt_material.set_shader_parameter("belt_albedo", BELT_ALBEDO)
		belt_material.set_shader_parameter("belt_normal", BELT_NORMAL)
		belt_material.set_shader_parameter("belt_roughness", 0.88)
		belt_material.set_shader_parameter("normal_strength", 0.25)
		belt_material.set_shader_parameter("has_normal", true)
		belt_surface.material_override = belt_material
	var fa := get_node_or_null("/root/FactoryAudio")
	if fa != null:
		_loop_audio = fa.call("attach_loop", self, "conveyor_loop", -18.0, 14.0) as AudioStreamPlayer3D
	_update_velocity()
	_update_display()


func _is_system_running() -> bool:
	var scene := get_parent()
	if scene == null or scene.get("running") == null:
		return true
	return bool(scene.get("running"))


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED:
		_update_velocity()


func _process(delta: float) -> void:
	var working := active and _is_system_running()
	var blink_on := (Time.get_ticks_msec() / 350) % 2 == 0
	if working != _last_working or (working and blink_on != _last_blink):
		_update_indicator()
	if not working or belt_material == null or is_zero_approx(speed):
		return
	scroll_offset = fposmod(scroll_offset + delta * speed / BELT_TEXTURE_REPEAT_METERS, 1.0)
	belt_material.set_shader_parameter("scroll_offset", scroll_offset)


func _physics_process(_delta: float) -> void:
	if weigh_zone == null:
		return
	evaluate_bodies(weigh_zone.get_overlapping_bodies())


func evaluate_bodies(bodies: Array) -> void:
	var total_g := 0
	var found := false
	for body in bodies:
		if not is_instance_valid(body) or not (body is Node3D):
			continue
		var node := body as Node3D
		if not node.is_in_group("product_boxes"):
			continue
		found = true
		var kind := str(node.get_meta("kind", ""))
		var base_w := int(PRODUCT_WEIGHTS_G.get(kind, 1200))
		if bool(node.get_meta("is_defective", false)):
			base_w = int(round(float(base_w) * 0.65))
		total_g += base_w
	var clamped_g := clampi(total_g, 0, 65535)
	var is_over := found and clamped_g > weight_limit_g
	if item_present != found or weight_grams != clamped_g or overweight != is_over:
		item_present = found
		weight_grams = clamped_g
		overweight = is_over
		_update_display()


func _update_indicator() -> void:
	var working := active and _is_system_running()
	var blink_on := (Time.get_ticks_msec() / 350) % 2 == 0
	_last_working = working
	_last_blink = blink_on
	if beacon_light != null:
		beacon_light.visible = working and blink_on
	var fa := get_node_or_null("/root/FactoryAudio")
	if fa != null and _loop_audio != null:
		fa.call("set_loop_active", _loop_audio, working)
	if indicator_mat != null:
		indicator_mat.albedo_color = Color("f22929") if working else Color("4a5a66")
		indicator_mat.emission_enabled = true
		indicator_mat.emission = Color("f22929")
		indicator_mat.emission_energy_multiplier = (3.2 if blink_on else 0.15) if working else 0.0


func _update_velocity() -> void:
	var forward := global_basis.x.normalized() if is_inside_tree() else basis.x.normalized()
	constant_linear_velocity = forward * (speed if (active and _is_system_running()) else 0.0)
	_update_indicator()


func _update_display() -> void:
	if weight_label != null:
		if not item_present:
			weight_label.text = "0 g\nREADY"
			weight_label.modulate = Color("6fe6ff")
		elif overweight:
			weight_label.text = "%d g\nOVER!" % weight_grams
			weight_label.modulate = Color("ff5e5e")
		else:
			weight_label.text = "%d g\nOK" % weight_grams
			weight_label.modulate = Color("5ef29c")
	if status_led_mat != null:
		var led_col := Color("28c8ff")
		var energy := 0.7
		if item_present:
			led_col = Color("ff3b3b") if overweight else Color("29d66f")
			energy = 2.8 if overweight else 2.2
		status_led_mat.albedo_color = led_col
		status_led_mat.emission_enabled = true
		status_led_mat.emission = led_col
		status_led_mat.emission_energy_multiplier = energy
