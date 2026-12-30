extends RefCounted
class_name UI_BrainMonitor_SpecialArea
## The shapes of areas that are more than a box of neurons: blocks with a symbol. A memory area grows as it learns.

const SceneStyle = preload("res://addons/UI_BrainMonitor/Style/UI_BrainMonitor_SceneStyle.gd")
const BLOCK_SHADER: Shader = preload("res://addons/UI_BrainMonitor/Style/SpecialArea.gdshader")

enum SYMBOL { NONE, POWER, DEATH, FATIGUE, PAIN, PLEASURE, FEAR, HOPE, MODULATOR, HEALTH, ENERGY, STATUS, MEMORY }

## Side of a core area's block, and how high its middle is above the area's own place.
const BLOCK_SIZE: float = 3.0
const BLOCK_Y: float = 2.0
## The block holds one unit of volume for each memory, like a box of neurons does.
static func memory_size(neuron_count: int) -> float:
	return pow(float(maxi(neuron_count, 1)), 1.0 / 3.0)


static func symbol_of(area: AbstractCorticalArea) -> SYMBOL:
	var id: StringName = area.cortical_ID
	if AbstractCorticalArea.is_power_area(id):
		return SYMBOL.POWER
	if AbstractCorticalArea.is_death_area(id):
		return SYMBOL.DEATH
	if AbstractCorticalArea.is_fatigue_area(id):
		return SYMBOL.FATIGUE
	if AbstractCorticalArea.is_pain_area(id):
		return SYMBOL.PAIN
	if AbstractCorticalArea.is_pleasure_area(id):
		return SYMBOL.PLEASURE
	if AbstractCorticalArea.is_fear_area(id):
		return SYMBOL.FEAR
	if AbstractCorticalArea.is_hope_area(id):
		return SYMBOL.HOPE
	if area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MODULATOR:
		return SYMBOL.MODULATOR
	match String(id):
		"_health":
			return SYMBOL.HEALTH
		"_energy":
			return SYMBOL.ENERGY
		"_status":
			return SYMBOL.STATUS
	return SYMBOL.NONE


static func make_block_material(symbol: SYMBOL) -> ShaderMaterial:
	var material := _make_material(BLOCK_SHADER)
	material.set_shader_parameter("symbol", symbol)
	return material


static func _make_material(shader: Shader) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	style_material(material)
	return material


static func style_material(material: ShaderMaterial) -> void:
	material.set_shader_parameter("area_color", SceneStyle.AREA_COLOR)
	material.set_shader_parameter("firing_edge_color", SceneStyle.FIRING_EDGE_COLOR)
	set_outline(material, false, false)


static func set_outline(material: ShaderMaterial, hovered: bool, selected: bool) -> void:
	var color := Color(SceneStyle.AREA_EDGE_COLOR, 0.6)
	if hovered:
		color = SceneStyle.HOVER_EDGE_COLOR
	if selected:
		color = SceneStyle.SELECTED_EDGE_COLOR
	material.set_shader_parameter("edge_color", color)
	material.set_shader_parameter("edge_px", 2.5 if hovered or selected else 1.25)
