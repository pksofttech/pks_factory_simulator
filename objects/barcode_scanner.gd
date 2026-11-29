extends Area3D

const PRODUCT_SKU_MAP := {
	"box": 101,
	"box_plastic": 102,
	"box_small": 103,
	"box_metal": 104,
	"pallet": 105,
	"workpiece": 106,
}

const SKU_SHORT_NAMES := {
	101: "CARTON",
	102: "CRATE",
	103: "SMALL",
	104: "METAL",
	105: "PALLET",
	106: "PART",
	999: "NG-ERR",
}

@export var active: bool = false
@export var scanned_sku: int = 0
@export var last_sku: int = 0

signal state_changed(active: bool)

var _detected_bodies: Array[Node3D] = []
var _sweep_phase: float = 0.0

@onready var indicator: MeshInstance3D = get_node_or_null("Indicator")
@onready var laser_beam: MeshInstance3D = get_node_or_null("LaserBeam")
@onready var scan_label: Label3D = get_node_or_null("ScanLabel")


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	set_detected(false)


func _process(delta: float) -> void:
	if laser_beam != null:
		_sweep_phase += delta * (10.0 if active else 3.5)
		laser_beam.rotation.z = sin(_sweep_phase) * 0.18


func _is_valid_product(body: Node3D) -> bool:
	return is_instance_valid(body) and body.is_in_group("product_boxes")


func _prune_detected() -> void:
	for i in range(_detected_bodies.size() - 1, -1, -1):
		if not _is_valid_product(_detected_bodies[i]):
			_detected_bodies.remove_at(i)


func get_body_sku(body: Node3D) -> int:
	if not is_instance_valid(body):
		return 0
	if bool(body.get_meta("is_defective", false)):
		return 999
	if body.has_meta("sku_id"):
		return int(body.get_meta("sku_id", 101))
	var kind := str(body.get_meta("kind", ""))
	return int(PRODUCT_SKU_MAP.get(kind, 101))


func _on_body_entered(body: Node3D) -> void:
	_prune_detected()
	if _is_valid_product(body) and body not in _detected_bodies:
		_detected_bodies.append(body)
	set_detected(not _detected_bodies.is_empty())


func _on_body_exited(body: Node3D) -> void:
	_detected_bodies.erase(body)
	_prune_detected()
	set_detected(not _detected_bodies.is_empty())


func set_detected(is_active: bool) -> void:
	var new_sku := 0
	if is_active:
		for body in _detected_bodies:
			if is_instance_valid(body):
				new_sku = get_body_sku(body)
				break
		if new_sku == 0:
			new_sku = 101

	var rising := is_active and not active
	var changed := active != is_active or scanned_sku != new_sku
	active = is_active
	scanned_sku = new_sku
	if is_active and new_sku > 0:
		last_sku = new_sku

	if rising and is_inside_tree():
		var fa := get_node_or_null("/root/FactoryAudio")
		if fa != null:
			fa.call("play_one_shot", self, "scan_beep", -6.0, 14.0)

	var is_ng := active and scanned_sku == 999
	var ind_col := Color("ff3b3b") if is_ng else (Color("2ee878") if active else Color("28c8ff"))
	if indicator != null and indicator.material_override is StandardMaterial3D:
		var imat := indicator.material_override as StandardMaterial3D
		imat.albedo_color = ind_col
		imat.emission_enabled = true
		imat.emission = ind_col
		imat.emission_energy_multiplier = 2.8 if active else 0.9

	if laser_beam != null and laser_beam.material_override is StandardMaterial3D:
		var bmat := laser_beam.material_override as StandardMaterial3D
		var bcol := Color(1.0, 0.22, 0.22) if is_ng else (Color(0.18, 0.94, 0.48) if active else Color(1.0, 0.25, 0.25))
		bmat.albedo_color = Color(bcol.r, bcol.g, bcol.b, 0.40 if active else 0.20)
		bmat.emission_enabled = true
		bmat.emission = bcol
		bmat.emission_energy_multiplier = 2.4 if active else 1.0

	if scan_label != null:
		if active:
			var short_name := str(SKU_SHORT_NAMES.get(scanned_sku, "ITEM"))
			scan_label.text = "SKU-%d\n%s" % [scanned_sku, short_name]
			scan_label.modulate = Color("ff5e5e") if is_ng else Color("5ef29c")
		elif last_sku > 0:
			scan_label.text = "READY\nLAST:%d" % last_sku
			scan_label.modulate = Color("6fe6ff")
		else:
			scan_label.text = "SCANNER\nREADY"
			scan_label.modulate = Color("6fe6ff")

	if changed:
		state_changed.emit(active)
