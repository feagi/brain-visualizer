extends Node3D
class_name UI_BrainMonitor_FiringAnchor
## Marks where one drawn copy of a cortical area sits, so the scene's [UI_BrainMonitor_FiringField] draws its firing there.
## Child of the area's body, whose unit cube is the area's volume. Reports to the firing store only when it moves, is
## resized, hidden or shown.

## A firing voxel is slightly smaller than its cell, so neighbours stay apart.
const VOXEL_SIZE: float = 0.8
const GROUP: StringName = &"firing_anchors"

var cortical_id: String:
	get: return _cortical_id

var _cortical_id: String = ""
var _dimensions: Vector3i = Vector3i.ONE
var _voxel_size: Vector3 = Vector3.ONE * VOXEL_SIZE
var _view: int = 0


func _init() -> void:
	name = "FiringAnchor"
	add_to_group(GROUP)
	set_notify_transform(true)


## [param granularity] is how many neurons one voxel stands for along each axis (1 for a voxel per neuron).
func configure(cortical_id: String, dimensions: Vector3i, granularity: Vector3i) -> void:
	_cortical_id = cortical_id
	_dimensions = dimensions.max(Vector3i.ONE)
	_voxel_size = Vector3(
		float(granularity.x) if granularity.x > 1 else VOXEL_SIZE,
		float(granularity.y) if granularity.y > 1 else VOXEL_SIZE,
		float(granularity.z) if granularity.z > 1 else VOXEL_SIZE)
	_report()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_ENTER_TREE:
			_view = _find_view()
			_report()
		NOTIFICATION_TRANSFORM_CHANGED, NOTIFICATION_VISIBILITY_CHANGED:
			_report()
		NOTIFICATION_EXIT_TREE:
			_withdraw()


func _report() -> void:
	if not is_inside_tree() or _view == 0 or _cortical_id.is_empty():
		return
	var store := UI_BrainMonitor_FiringField.get_store()
	if store == null:
		return
	if not is_visible_in_tree():
		_withdraw()
		return
	# Steps from voxel to voxel inside the body's unit cube. FEAGI depth runs away from the viewer, along -Z.
	var cell := Vector3.ONE / Vector3(_dimensions)
	var voxels := Transform3D(Basis.from_scale(Vector3(cell.x, cell.y, -cell.z)), Vector3(cell.x - 1.0, cell.y - 1.0, 1.0 - cell.z) * 0.5)
	if not store.place(_view, get_instance_id(), _cortical_id, _dimensions, global_transform * voxels, _voxel_size):
		push_warning("Firing in area %s cannot be drawn: its id or its position is not usable." % _cortical_id)


func _withdraw() -> void:
	var store := UI_BrainMonitor_FiringField.get_store()
	if store != null and _view != 0:
		store.unplace(_view, get_instance_id())


func _find_view() -> int:
	var node: Node = get_parent()
	while node != null:
		if node is UI_BrainMonitor_3DScene:
			return (node as UI_BrainMonitor_3DScene).firing_field.get_instance_id()
		node = node.get_parent()
	return 0
