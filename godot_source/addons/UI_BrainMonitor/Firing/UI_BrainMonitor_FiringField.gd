extends MultiMeshInstance3D
class_name UI_BrainMonitor_FiringField
## Draws every firing neuron of one 3D scene in a single call. What to show comes from the visualization sink's firing
## store; where each area sits comes from its [UI_BrainMonitor_FiringAnchor].

const SceneStyle = preload("res://addons/UI_BrainMonitor/Style/UI_BrainMonitor_SceneStyle.gd")
const LAYER_SHADER: Shader = preload("res://addons/UI_BrainMonitor/Style/NeuronFiringLayer.gdshader")

const FADE_SHADER: Shader = preload("res://addons/UI_BrainMonitor/Style/NeuronFiringFade.gdshader")

## Firing voxels on screen after the last change.
var shown_count: int = 0

var _next: MultiMesh ## What fires now is written here, and then takes the place of what was shown
var _layer: AABB ## The one that is shown alone, empty when all are
var _fade: UI_BrainMonitor_FiringFade ## What was shown before many neurons stopped at once


func _init() -> void:
	name = "FiringField"
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3.ONE * -1e6, Vector3.ONE * 2e6) # never culled, and spares Godot measuring every voxel
	sorting_offset = 1e6 # the picked layer goes over see-through areas
	process_priority = 1000 # after the transports have delivered this frame's bursts
	multimesh = _new_voxels()
	_next = _new_voxels()
	material_override = SceneStyle.make_firing_material()
	var fading := ShaderMaterial.new()
	fading.shader = FADE_SHADER
	_fade = UI_BrainMonitor_FiringFade.new(_new_voxels(), fading, func(strength: float) -> void: fading.set_shader_parameter("strength", strength))
	_fade.top_level = true
	_fade.sorting_offset = sorting_offset # else the see-through face of an area is drawn over it
	add_child(_fade)


static func _new_voxels() -> MultiMesh:
	var voxels := MultiMesh.new()
	voxels.transform_format = MultiMesh.TRANSFORM_3D
	voxels.use_custom_data = true
	voxels.mesh = BoxMesh.new()
	return voxels


## Inside [param area] only the neurons in [param layer] are shown, over everything. Other areas fire as usual.
func isolate(area: AABB, layer: AABB) -> void:
	if layer != _layer:
		_fade.stop() # it would show the other layer
	_layer = layer
	if material_override.next_pass == null:
		var over := ShaderMaterial.new()
		over.shader = LAYER_SHADER
		over.render_priority = 12 # the sheet of the layer has 10 and 11, see NeuronPicker
		material_override.next_pass = over
	for material: ShaderMaterial in [material_override, material_override.next_pass, _fade.material_override]:
		material.set_shader_parameter("isolating", true)
		material.set_shader_parameter("area_from", area.position)
		material.set_shader_parameter("area_to", area.end)
		material.set_shader_parameter("layer_from", layer.position)
		material.set_shader_parameter("layer_to", layer.end)
	_fade.material_override.render_priority = 12 # over the sheet too


func show_all_layers() -> void:
	material_override.next_pass = null
	(material_override as ShaderMaterial).set_shader_parameter("isolating", false)
	_layer = AABB()
	_fade.stop() # it would show only that layer
	(_fade.material_override as ShaderMaterial).set_shader_parameter("isolating", false)
	_fade.material_override.render_priority = 0


## The firing store, or null when the Rust extension is missing.
static func get_store() -> RefCounted:
	if FeagiCore == null or FeagiCore.network == null or FeagiCore.network.visualization_sink == null:
		return null
	return FeagiCore.network.visualization_sink.firing_store


func _process(delta: float) -> void:
	_fade.advance(delta)
	var store := get_store()
	if store == null:
		return
	var shown: int = FeagiCore.network.visualization_sink.draw_firing(get_instance_id(), _next)
	if shown < 0:
		return
	var before := multimesh
	multimesh = _next
	_next = before
	if UI_BrainMonitor_FiringFade.is_flash(shown_count, shown):
		_next = _fade.start(before)
	shown_count = shown


func _exit_tree() -> void:
	var store := get_store()
	if store != null:
		store.drop_view(get_instance_id())
