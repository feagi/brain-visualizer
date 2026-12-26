extends TextureRect
class_name NeuronGridFiring
## Shows in a [NeuronLayerGrid] which neurons of its layer are firing, from the same store the 3D views draw from.
## The store writes 3D voxels, so they are drawn by a small 3D view that looks straight at the layer.

const FAR: float = 1e5 ## Neurons of other layers land this many cells aside, out of sight
const PART_OF_CELL: float = 0.8

var _placed: Array = []
var _viewport := SubViewport.new()
var _camera := Camera3D.new()
var _voxels := MultiMeshInstance3D.new()


func _init() -> void:
	name = "Firing"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_priority = 1000 # after the transports have delivered this frame's bursts
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.gui_disable_input = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.position.z = 5.0
	_viewport.add_child(_camera)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_color = Color(1.0, 0.16, 0.10) # hot_color of NeuronFiring.gdshader
	_voxels.material_override = material
	_voxels.custom_aabb = AABB(Vector3.ONE * -1e6, Vector3.ONE * 2e6) # never culled, and spares Godot measuring every voxel
	_voxels.multimesh = MultiMesh.new()
	_voxels.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_voxels.multimesh.use_custom_data = true
	_voxels.multimesh.mesh = BoxMesh.new()
	_viewport.add_child(_voxels)
	texture = _viewport.get_texture()


## [param offset] is the top left corner of the layer in the grid, [param cell] the size of a cell, both in pixels.
func follow(room: Vector2, offset: Vector2, cell: float) -> void:
	size = room
	_viewport.size = Vector2i(room.max(Vector2.ONE * 2.0))
	_camera.size = _viewport.size.y / cell
	(_voxels.multimesh.mesh as BoxMesh).size = Vector3.ONE * (1.0 if cell > 8.0 else 1.0 / PART_OF_CELL) # small ones fill their cell
	var middle := (Vector2(_viewport.size) * 0.5 - offset) / cell
	_camera.position = Vector3(middle.x, -middle.y, 5.0)
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func show_layer(area: AbstractCorticalArea, along: int, at: int) -> void:
	var wanted := [area.cortical_ID, area.dimensions_3D, along, at]
	if wanted == _placed:
		return
	var store := UI_BrainMonitor_FiringField.get_store()
	if store != null and store.place(get_instance_id(), 0, String(area.cortical_ID), area.dimensions_3D, cells_of(along, at, area.dimensions_3D), edges(along)):
		_placed = wanted


## Turns a neuron's coordinates into the middle of its cell, counted in cells. Up is positive, so rows are negative.
static func cells_of(along: int, at: int, dimensions: Vector3i) -> Transform3D:
	var axes := NeuronPicker.grid_axes(along, dimensions)
	var steps := Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)
	steps[axes.x] = Vector3.RIGHT
	steps[axes.y] = Vector3.UP
	steps[along] = Vector3(FAR, 0.0, 0.0)
	return Transform3D(steps, Vector3(0.5 - at * FAR, 0.5 - dimensions[axes.y], 0.0))


## A cell is flat: its box has no size along the layers, or it would stretch across the whole grid.
static func edges(along: int) -> Vector3:
	var size := Vector3.ONE * PART_OF_CELL
	size[along] = 0.0
	return size


func _process(_delta: float) -> void:
	var store := UI_BrainMonitor_FiringField.get_store()
	if store == null or _placed.is_empty() or not is_visible_in_tree():
		return
	if store.draw(get_instance_id(), _voxels.multimesh, Time.get_ticks_msec(), FeagiCore.delay_between_bursts * 1000.0) >= 0:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _exit_tree() -> void:
	_placed = []
	var store := UI_BrainMonitor_FiringField.get_store()
	if store != null:
		store.drop_view(get_instance_id())
