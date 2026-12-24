extends MultiMeshInstance3D
class_name UI_BrainMonitor_FiringField
## Draws every firing neuron of one 3D scene in a single call. What to show comes from the visualization sink's firing
## store; where each area sits comes from its [UI_BrainMonitor_FiringAnchor].

const SceneStyle = preload("res://addons/UI_BrainMonitor/Style/UI_BrainMonitor_SceneStyle.gd")
const LAYER_SHADER: Shader = preload("res://addons/UI_BrainMonitor/Style/NeuronFiringLayer.gdshader")

## Firing voxels on screen after the last change.
var shown_count: int = 0


func _init() -> void:
	name = "FiringField"
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3.ONE * -1e6, Vector3.ONE * 2e6) # never culled, and spares Godot measuring every voxel
	sorting_offset = 1e6 # the picked layer goes over see-through areas
	process_priority = 1000 # after the transports have delivered this frame's bursts
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = BoxMesh.new()
	material_override = SceneStyle.make_firing_material()


## Inside [param area] only the neurons in [param layer] are shown, over everything. Other areas fire as usual.
func isolate(area: AABB, layer: AABB) -> void:
	if material_override.next_pass == null:
		var over := ShaderMaterial.new()
		over.shader = LAYER_SHADER
		over.render_priority = 12 # the sheet of the layer has 10 and 11, see NeuronPicker
		material_override.next_pass = over
	for material: ShaderMaterial in [material_override, material_override.next_pass]:
		material.set_shader_parameter("isolating", true)
		material.set_shader_parameter("area_from", area.position)
		material.set_shader_parameter("area_to", area.end)
		material.set_shader_parameter("layer_from", layer.position)
		material.set_shader_parameter("layer_to", layer.end)


func show_all_layers() -> void:
	material_override.next_pass = null
	(material_override as ShaderMaterial).set_shader_parameter("isolating", false)


## The firing store, or null when the Rust extension is missing.
static func get_store() -> RefCounted:
	if FeagiCore == null or FeagiCore.network == null or FeagiCore.network.visualization_sink == null:
		return null
	return FeagiCore.network.visualization_sink.firing_store


func _process(_delta: float) -> void:
	var store := get_store()
	if store == null:
		return
	var shown: int = store.draw(get_instance_id(), multimesh, Time.get_ticks_msec(), FeagiCore.delay_between_bursts * 1000.0)
	if shown >= 0:
		shown_count = shown


func _exit_tree() -> void:
	var store := get_store()
	if store != null:
		store.drop_view(get_instance_id())
