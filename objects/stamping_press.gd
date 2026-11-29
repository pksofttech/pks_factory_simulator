extends StaticBody3D

enum PressState { HOME, MOVING_DOWN, DWELL, RETURNING }

const STROKE_LENGTH := 0.40
const DOWN_SPEED := 2.0
const UP_SPEED := 1.6
const DWELL_TIME := 0.22

@export var plc_mode: bool = false
@export var active: bool = false
@export var part_present: bool = false
@export var ram_home: bool = true
@export var cycle_done: bool = false
@export var stamped_count: int = 0

var state: PressState = PressState.HOME
var _stroke: float = 0.0
var _dwell_timer: float = 0.0
var _ram_base_y: float = 1.74
var _stamped_this_cycle: bool = false
var _latched_active: bool = false
var _indicator_mat: StandardMaterial3D
var _stamp_mat: StandardMaterial3D
var _last_label_text: String = ""
var _last_label_color: Color = Color.TRANSPARENT

@onready var ram_pivot: Node3D = get_node_or_null("RamPivot")
@onready var part_zone: Area3D = get_node_or_null("PartZone")
@onready var indicator: MeshInstance3D = get_node_or_null("Indicator")
@onready var status_label: Label3D = get_node_or_null("StatusLabel")


func _ready() -> void:
	if ram_pivot != null:
		_ram_base_y = ram_pivot.position.y
	if indicator != null and indicator.material_override is StandardMaterial3D:
		_indicator_mat = indicator.material_override as StandardMaterial3D
		_indicator_mat.resource_local_to_scene = true
	ram_home = _stroke <= 0.01
	_update_visuals()


func _is_sim_running() -> bool:
	var scene := get_parent()
	if scene != null:
		if scene.get("edit_mode") != null and bool(scene.get("edit_mode")):
			return false
		if scene.get("running") != null and not bool(scene.get("running")):
			return false
	return true


func _physics_process(delta: float) -> void:
	var bodies: Array = part_zone.get_overlapping_bodies() if part_zone != null else []
	step_cycle(delta, bodies)


func step_cycle(delta: float, bodies: Array) -> void:
	var found_part := false
	for body in bodies:
		if is_instance_valid(body) and body is Node3D and body.is_in_group("product_boxes"):
			found_part = true
			break
	part_present = found_part

	if not _is_sim_running():
		ram_home = _stroke <= 0.01
		_update_visuals()
		return

	if not active:
		_latched_active = false
		if state == PressState.HOME:
			cycle_done = false

	match state:
		PressState.HOME:
			_stroke = 0.0
			ram_home = true
			if active and not _latched_active:
				_latched_active = true
				cycle_done = false
				_stamped_this_cycle = false
				state = PressState.MOVING_DOWN
				if is_inside_tree():
					var fa := get_node_or_null("/root/FactoryAudio")
					if fa != null:
						fa.call("play_one_shot", self, "pneumatic", -9.0, 14.0)
		PressState.MOVING_DOWN:
			_stroke = minf(_stroke + DOWN_SPEED * delta, STROKE_LENGTH)
			ram_home = false
			if _stroke >= STROKE_LENGTH - 0.0001:
				_stroke = STROKE_LENGTH
				state = PressState.DWELL
				_dwell_timer = DWELL_TIME
				if not _stamped_this_cycle:
					_stamped_this_cycle = true
					_stamp_bodies(bodies)
					if is_inside_tree():
						var fa := get_node_or_null("/root/FactoryAudio")
						if fa != null:
							fa.call("play_one_shot", self, "stamp", -4.0, 18.0)
		PressState.DWELL:
			ram_home = false
			_dwell_timer -= delta
			if _dwell_timer <= 0.0:
				state = PressState.RETURNING
		PressState.RETURNING:
			_stroke = maxf(_stroke - UP_SPEED * delta, 0.0)
			ram_home = _stroke <= 0.01
			if _stroke <= 0.0001:
				_stroke = 0.0
				ram_home = true
				cycle_done = true
				state = PressState.HOME

	if ram_pivot != null:
		ram_pivot.position.y = _ram_base_y - _stroke
	_update_visuals()


func _get_stamp_top_y(kind: String) -> float:
	match kind:
		"box":
			return 0.656
		"box_metal":
			return 0.446
		"box_small":
			return 0.366
		"box_plastic":
			return 0.320
		"workpiece":
			return 0.226
		"pallet":
			return 0.166
		_:
			return 0.656


func _get_stamp_material() -> StandardMaterial3D:
	if _stamp_mat == null:
		_stamp_mat = StandardMaterial3D.new()
		_stamp_mat.albedo_color = Color("2ee878")
		_stamp_mat.emission_enabled = true
		_stamp_mat.emission = Color("2ee878")
		_stamp_mat.emission_energy_multiplier = 0.65
		_stamp_mat.roughness = 0.35
	return _stamp_mat


func _stamp_bodies(bodies: Array) -> void:
	for body in bodies:
		if not is_instance_valid(body) or not (body is Node3D):
			continue
		var node := body as Node3D
		if not node.is_in_group("product_boxes"):
			continue
		if not bool(node.get_meta("is_stamped", false)):
			node.set_meta("is_stamped", true)
			stamped_count += 1
		if node.get_node_or_null("StampMarker") == null:
			var kind := str(node.get_meta("kind", ""))
			var marker := MeshInstance3D.new()
			marker.name = "StampMarker"
			var mesh := BoxMesh.new()
			var plate_sz := 0.12 if kind in ["box_small", "workpiece"] else 0.18
			mesh.size = Vector3(plate_sz, 0.012, plate_sz)
			marker.mesh = mesh
			marker.material_override = _get_stamp_material()
			marker.position = Vector3(0.0, _get_stamp_top_y(kind), 0.0)
			node.add_child(marker)


func _update_visuals() -> void:
	var pressing := state != PressState.HOME
	if _indicator_mat != null:
		var ind_col := Color("ff9e1b") if pressing else (Color("2ee878") if part_present else Color("28c8ff"))
		var energy := 2.8 if pressing else (1.8 if part_present else 0.8)
		_indicator_mat.albedo_color = ind_col
		_indicator_mat.emission_enabled = true
		_indicator_mat.emission = ind_col
		_indicator_mat.emission_energy_multiplier = energy

	if status_label != null:
		var state_str := "STAMPING" if pressing else ("PART READY" if part_present else "IDLE")
		var txt := "PRESS: %s\nCNT: %d" % [state_str, stamped_count]
		var col := Color("ffb84d") if pressing else (Color("5ef29c") if part_present else Color("6fe6ff"))
		if txt != _last_label_text:
			_last_label_text = txt
			status_label.text = txt
		if col != _last_label_color:
			_last_label_color = col
			status_label.modulate = col
