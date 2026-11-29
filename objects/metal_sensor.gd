extends Area3D

const METAL_KINDS := ["box_metal", "workpiece"]

@export var active: bool = false

signal state_changed(active: bool)

var _detected_bodies: Array[Node3D] = []

@onready var indicator: MeshInstance3D = get_node_or_null("Indicator")
@onready var ring_led: MeshInstance3D = get_node_or_null("ProbeHead/RingLED")
@onready var sense_field: MeshInstance3D = get_node_or_null("SenseField")
@onready var status_label: Label3D = get_node_or_null("StatusLabel")


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	set_detected(false)


func _is_metal_product(body: Node3D) -> bool:
	return is_instance_valid(body) and body.is_in_group("product_boxes") and str(body.get_meta("kind", "")) in METAL_KINDS


func _prune_detected() -> void:
	for i in range(_detected_bodies.size() - 1, -1, -1):
		if not _is_metal_product(_detected_bodies[i]):
			_detected_bodies.remove_at(i)


func _on_body_entered(body: Node3D) -> void:
	_prune_detected()
	if _is_metal_product(body) and body not in _detected_bodies:
		_detected_bodies.append(body)
	set_detected(not _detected_bodies.is_empty())


func _on_body_exited(body: Node3D) -> void:
	_detected_bodies.erase(body)
	_prune_detected()
	set_detected(not _detected_bodies.is_empty())


func _apply_emissive(mesh: MeshInstance3D, col: Color, energy: float) -> void:
	if mesh == null:
		return
	var mat := mesh.material_override as StandardMaterial3D
	if mat == null:
		return
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = energy


func set_detected(is_active: bool) -> void:
	var changed := active != is_active
	active = is_active
	var col := Color("ff9e1b") if active else Color("28c8ff")
	var energy := 2.8 if active else 0.8
	_apply_emissive(indicator, col, energy)
	_apply_emissive(ring_led, col, energy)
	if sense_field != null:
		var fmat := sense_field.material_override as StandardMaterial3D
		if fmat != null:
			fmat.albedo_color = Color(col.r, col.g, col.b, 0.36 if active else 0.12)
			fmat.emission_enabled = true
			fmat.emission = col
			fmat.emission_energy_multiplier = 1.6 if active else 0.45
	if status_label != null:
		status_label.text = "METAL: DETECT" if active else "METAL: IDLE"
		status_label.modulate = Color("ffb84d") if active else Color("6fe6ff")
	if changed:
		state_changed.emit(active)
