extends UI_BrainMonitor_AbstractInteractableVolumeRenderer
class_name UI_BrainMonitor_InteractivePreviewRenderer
## Handles rendering Interactive Previews

const PREFAB: PackedScene = preload("res://addons/UI_BrainMonitor/Interactable_Volumes/Interactive_Previews/Preview_Body.tscn")
const SHADER_SIMPLE_MAT_PATH: StringName = "res://addons/UI_BrainMonitor/Interactable_Volumes/Interactive_Previews/PreviewShaderMatSimple.tres"
const CLASSIFIER_STAMP_MAT_PATH: StringName = "res://addons/UI_BrainMonitor/Interactable_Volumes/Cortical_Areas/Renderer_DirectPoints/ClassifierStampMaterial.tres"

var _showing_voxels: bool
var _static_body: StaticBody3D
var _mat: ShaderMaterial
var _existing_cortical_area: AbstractCorticalArea  # Store reference to existing area for dynamic sizing
var _is_memory_preview: bool = false
var _is_classifier_stamp_preview: bool = false

func setup(initial_FEAGI_position: Vector3i, initial_dimensions: Vector3i, show_voxels: bool, cortical_area_type: AbstractCorticalArea.CORTICAL_AREA_TYPE = AbstractCorticalArea.CORTICAL_AREA_TYPE.UNKNOWN, existing_cortical_area: AbstractCorticalArea = null) -> void:
	_showing_voxels = show_voxels
	_existing_cortical_area = existing_cortical_area  # Store reference for dynamic sizing
	_static_body = PREFAB.instantiate()
	
	# Create the appropriate mesh based on cortical area type
	var mesh_instance = _static_body.get_node("MeshInstance3D") as MeshInstance3D
	if cortical_area_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY:
		_is_memory_preview = true
	else:
		# Keep default box mesh for other types (including power, which would need special handling for cone shape)
		print("   📦 Using default BOX preview for cortical area type: ", cortical_area_type)
	
	if _showing_voxels:
		pass # todo
	else:
		_mat = load(SHADER_SIMPLE_MAT_PATH).duplicate()
	
	mesh_instance.material_override = _mat
	add_child(_static_body)
	
	_position_FEAGI_space = initial_FEAGI_position
	update_dimensions(initial_dimensions)

func update_position_with_new_FEAGI_coordinate(new_FEAGI_coordinate_position: Vector3i) -> void:
	super(new_FEAGI_coordinate_position)
	_static_body.position = _position_godot_space
	
func update_dimensions(new_dimensions: Vector3i) -> void:
	super(new_dimensions)
	
	_static_body.scale = _dimensions
	_static_body.position = _position_godot_space # Update position stuff too since these are based in Godot space
	
	if _is_memory_preview: # as big as the block it stands for
		var size: Vector3 = Vector3.ONE * _memory_size(new_dimensions)
		(_static_body.get_node("MeshInstance3D") as MeshInstance3D).scale = size
		(_static_body.get_node("CollisionShape3D") as CollisionShape3D).scale = size
	else: # a little larger than the area it starts on, or the two flicker through each other
		var more: float = maxf(0.1, 0.006 * maxf(_dimensions.x, maxf(_dimensions.y, _dimensions.z)))
		(_static_body.get_node("MeshInstance3D") as MeshInstance3D).scale = Vector3.ONE + Vector3.ONE * more / Vector3(_dimensions)
	
	if _showing_voxels:
		pass # todo

## The side of a memory area's block, the same as UI_BrainMonitor_DirectPointsCorticalAreaRenderer draws it.
func _memory_size(dimensions: Vector3i) -> float:
	var neuron_count: int = dimensions.x * dimensions.y * dimensions.z # of a new area, one neuron for each voxel
	if _existing_cortical_area != null and _existing_cortical_area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY:
		neuron_count = _existing_cortical_area.neuron_count
	var size: float = UI_BrainMonitor_SpecialArea.memory_size(neuron_count)
	return size if _existing_cortical_area == null else maxf(size, UI_BrainMonitor_SpecialArea.BLOCK_SIZE)

func is_classifier_stamp_preview() -> bool:
	return _is_classifier_stamp_preview


func apply_classifier_stamp_look(class_count: int) -> void:
	_is_classifier_stamp_preview = true
	if _static_body == null:
		return
	var mesh_instance = _static_body.get_node("MeshInstance3D") as MeshInstance3D
	if mesh_instance == null:
		return
	_mat = load(CLASSIFIER_STAMP_MAT_PATH).duplicate() as ShaderMaterial
	if _mat == null:
		return
	_mat.set_shader_parameter("class_count", float(max(class_count, 1)))
	_mat.set_shader_parameter("hover", 1.0)
	_mat.set_shader_parameter("activity", 0.35)
	var stamp_mesh = BoxMesh.new()
	stamp_mesh.size = Vector3.ONE
	stamp_mesh.subdivide_width = 8
	stamp_mesh.subdivide_height = 8
	stamp_mesh.subdivide_depth = 8
	mesh_instance.mesh = stamp_mesh
	mesh_instance.material_override = _mat


func set_warning_color(is_warning: bool) -> void:
	if not _mat:
		return
	
	if is_warning:
		# Set to red/orange warning color
		print("🔴 PREVIEW: Turning RED (capacity overflow warning)")
		_mat.set_shader_parameter("color", Color(1.0, 0.2, 0.2, 0.7))  # Red with transparency
	else:
		# Reset to default preview color (mustard for visibility)
		_mat.set_shader_parameter("color", Color(0.85, 0.7, 0.15, 0.6))
