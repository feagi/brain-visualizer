extends CBAbstractNode
class_name CBRegionIONode

const CONNECTED_NODE_OFFSET: Vector2 = Vector2(500, -50)

const ICON_UNKNOWN_INPUT: StringName = "res://BrainVisualizer/UI/GenericResources/CorticalAreaIcons/unknowns/unknown-input.png"
const ICON_UNKNOWN_OUTPUT: StringName = "res://BrainVisualizer/UI/GenericResources/CorticalAreaIcons/unknowns/unknown-output.png"

var _is_region_input: bool
var _outside: GenomeObject
var _inside: GenomeObject
var _path_between_objects: Array[GenomeObject]

var _icon: TextureRect
var _path: Button
var _arrow: Button
var _endpoint: CBLineEndpoint
var _followed: GraphElement
var _followed_at: Vector2




func setup(outside_object: GenomeObject, inside_object: GenomeObject, is_region_input: bool) -> void:
	setup_base()
	_icon = $HBoxContainer/Icon
	_path = $HBoxContainer/Path
	_arrow = $HBoxContainer/Arrow
	_endpoint = $HBoxContainer/CbLineEndPoint
	# [CBLineInterTerminal] calls request_deletion() on endpoints when the line is removed. The base
	# [CBAbstractNode] wires deletion_requested for spawned endpoints; we embed one endpoint from the
	# scene and must hook it so this whole node is removed with the connection (otherwise the bar
	# stays as a phantom after the line is disposed).
	if not _endpoint.deletion_requested.is_connected(_on_embedded_endpoint_deletion_requested):
		_endpoint.deletion_requested.connect(_on_embedded_endpoint_deletion_requested)
	
	_outside = outside_object
	_inside = inside_object
	
	_set_direction(is_region_input)
	_path_updated()
	
	outside_object.friendly_name_updated.connect(_outside_name_updated)
	outside_object.parent_region_updated.connect(_path_updated)
	inside_object.parent_region_updated.connect(_path_updated)
	_path.set_pressed_no_signal(true) # or the next change of a name would close it
	_toggle_path_button(true)
	
	

## Creates and adds an input CBLineEndpoint # NOTE: Does not call the base implementation since we dont need to spawn a CBLineEndpoint
func add_input_endpoint(_endpoint_prefab: PackedScene, port_style: CBLineEndpoint.PORT_STYLE) -> CBLineEndpoint:
	_endpoint.setup(self, node_moved, port_style)
	return _endpoint

## Creates and adds an output CBLineEndpoint # NOTE: Does not call the base implementation since we dont need to spawn a CBLineEndpoint
func add_output_endpoint(_endpoint_prefab: PackedScene, port_style: CBLineEndpoint.PORT_STYLE) -> CBLineEndpoint:
	_endpoint.setup(self, node_moved, port_style)
	return _endpoint


func _on_embedded_endpoint_deletion_requested(_ref: CBLineEndpoint) -> void:
	if is_queued_for_deletion():
		return
	if _outside != null and _outside.friendly_name_updated.is_connected(_outside_name_updated):
		_outside.friendly_name_updated.disconnect(_outside_name_updated)
	for object: GenomeObject in _path_between_objects:
		if object.friendly_name_updated.is_connected(_name_on_path_updated):
			object.friendly_name_updated.disconnect(_name_on_path_updated)
	if _outside != null and _outside.parent_region_updated.is_connected(_path_updated):
		_outside.parent_region_updated.disconnect(_path_updated)
	if _inside != null and _inside.parent_region_updated.is_connected(_path_updated):
		_inside.parent_region_updated.disconnect(_path_updated)
	var p := get_parent()
	if p is CircuitBuilder:
		(p as CircuitBuilder).schedule_graph_element_removal(self)
		return
	queue_free()

## Keeps its distance to the box it feeds or is fed by, wherever that goes.
func follow(box: GraphElement) -> void:
	_followed = box
	_followed_at = box.position_offset
	box.position_offset_changed.connect(_on_followed_moved)


func sorting_name() -> String:
	return "%s %s %s" % [String(_outside.friendly_name).to_lower(), _outside.genome_ID, _inside.genome_ID]


func level() -> float:
	return _followed.position_offset.y


func _on_followed_moved() -> void:
	var step: Vector2 = _followed.position_offset - _followed_at
	_followed_at = _followed.position_offset
	if not selected: # else it is dragged along already
		position_offset += step


func _outside_name_updated(_new_name: StringName) -> void:
	_update_arrow_label()
	_keep_end_in_place()

func _name_on_path_updated(_new_name: StringName) -> void:
	_toggle_path_button(_path.button_pressed)
	_update_arrow_label()
	_keep_end_in_place()


var _end_before: float = -1.0 ## How far the line's end is from the left side, while a new name is laid out

## A new name makes the box wider or narrower. The side with the line stays where it is, and the line follows.
func _keep_end_in_place() -> void:
	if _end_before >= 0.0: # several names in one frame
		return
	_end_before = maxf(_end_in_box(), 0.0)
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_inside_tree():
		return
	size = Vector2.ZERO
	position_offset.x -= _end_in_box() - _end_before
	_end_before = -1.0
	node_moved.emit()


func _end_in_box() -> float:
	return (_endpoint.global_position.x - global_position.x) / maxf(get_global_transform().get_scale().x, 0.01)


func _set_direction(is_input: bool) -> void:
	_is_region_input = is_input
	if is_input:
		$HBoxContainer.move_child(_icon, 0)
		$HBoxContainer.move_child(_path, 1)
		$HBoxContainer.move_child(_arrow, 2)
		$HBoxContainer.move_child(_endpoint, 3)
	else:
		$HBoxContainer.move_child(_endpoint, 0)
		$HBoxContainer.move_child(_arrow, 1)
		$HBoxContainer.move_child(_path, 2)
		$HBoxContainer.move_child(_icon, 3)

func _path_updated(_irrelevant1 = null, _irrelevant2 = null) -> void:
	if _is_region_input:
		_path_between_objects = FeagiCore.feagi_local_cache.brain_regions.get_total_path_between_objects(_outside, _inside)
	else:
		_path_between_objects = FeagiCore.feagi_local_cache.brain_regions.get_total_path_between_objects(_inside, _outside)
	for object: GenomeObject in _path_between_objects:
		if not object.friendly_name_updated.is_connected(_name_on_path_updated):
			object.friendly_name_updated.connect(_name_on_path_updated)
	_toggle_path_button(_path.button_pressed)
	_update_arrow_label()
	_set_icon()

func _toggle_path_button(toggled_open: bool) -> void:
	var text: String
	if toggled_open:
		text = ""
		for object in _path_between_objects:
			text += "/" + object.friendly_name
	else:
		text = str(len(_path_between_objects))
	_path.text = text
	size = Vector2(0,0)
	# TODO line shenanigans

## When the chain endpoint is a [BrainRegion] (partial / region-boundary mappings), use the first cortical area on the path for the icon instead of unknown placeholders.
func _resolve_cortical_for_icon() -> AbstractCorticalArea:
	if _outside is AbstractCorticalArea:
		return _outside as AbstractCorticalArea
	for obj in _path_between_objects:
		if obj is AbstractCorticalArea:
			return obj as AbstractCorticalArea
	if _inside is AbstractCorticalArea:
		return _inside as AbstractCorticalArea
	return null

func _update_arrow_label() -> void:
	if _outside == null:
		return
	# Avoid repeating the region name: path already shows /Region/Area; arrow should name the cortical peer when outside is a region.
	if _outside is BrainRegion:
		var cortical_label: AbstractCorticalArea = _resolve_cortical_for_icon()
		if cortical_label != null:
			_arrow.text = str(cortical_label.friendly_name)
			return
	_arrow.text = str(_outside.friendly_name)

func _set_icon() -> void:
	var area: AbstractCorticalArea = _resolve_cortical_for_icon()
	if area == null:
		if _is_region_input:
			_icon.texture = load(ICON_UNKNOWN_INPUT)
		else:
			_icon.texture = load(ICON_UNKNOWN_OUTPUT)
		return
	_icon.texture = AreaIcons.get_icon_texture_by_ID(area.cortical_ID, _is_region_input)

