extends GraphEdit
class_name CircuitBuilder
## A 2D Node based representation of a specific Genome Region

@export var move_time_delay_before_update_FEAGI: float = 5.0
@export var keyboard_movement_speed: Vector2 = Vector2(1,1)
@export var keyboard_move_speed: float = 50.0
@export var initial_fit_padding: Vector2 = Vector2(128, 128)
## Built-in minimap is sized as this fraction of the CircuitBuilder size.
@export var minimap_size_ratio: Vector2 = Vector2(0.20, 0.20)
## Minimum minimap size so it stays usable when the CircuitBuilder is small.
@export var minimap_min_size: Vector2 = Vector2(120, 90)

const PREFAB_NODE_CORTICALAREA: PackedScene = preload("res://BrainVisualizer/UI/CircuitBuilder/CBNodeCorticalArea/CBNodeCorticalArea.tscn")
const PREFAB_NODE_BRAINREGION: PackedScene = preload("res://BrainVisualizer/UI/CircuitBuilder/CBNodeBrainRegion/CBNodeRegion.tscn")
const PREFAB_NODE_CLASSIFIER: PackedScene = preload("res://BrainVisualizer/UI/CircuitBuilder/CBNodeClassifier/CBNodeClassifier.tscn")
const PREFAB_NODE_REGIONIO: PackedScene = preload("res://BrainVisualizer/UI/CircuitBuilder/CBRegionIONode/CBRegionIONode.tscn")
const PREFAB_NODE_TERMINAL: PackedScene = preload("res://BrainVisualizer/UI/CircuitBuilder/CBNodeTerminal/CBNodeTerminal.tscn")#WARNING DELETE ME
const PREFAB_ENDPOINT: PackedScene = preload("res://BrainVisualizer/UI/CircuitBuilder/CBLineEndpoint/CBLineEndPoint.tscn")
const PREFAB_NODE_PORT: PackedScene = preload("res://BrainVisualizer/UI/CircuitBuilder/CBLine/CBLineInterTerminal.tscn")
const BOX_SIZE := preload("res://BrainVisualizer/UI/GraphLayout/LayoutBoxSize.gd")
const FREE_SPOT := preload("res://BrainVisualizer/UI/GraphLayout/FreeSpot.gd")
const LAYOUT_COLUMN_GAP: float = 480.0
const LAYOUT_ROW_GAP: float = 48.0
## Horizontal spacing between hierarchical layers inside the interconnect (middle) zone.
const LAYOUT_MIDDLE_LAYER_GAP: float = 480.0
## Frames to wait for GraphNode to report a size before placing with the authored cortical box.
const LAYOUT_SIZE_WAIT_FRAMES: int = 8
const SETTLE_FRAMES_MAX: int = 10
## Duration of the modulate-only focus flash when centering from the combo (no transform; wires stay aligned).
const FOCUS_FLASH_DURATION_S: float = 1.0

var representing_region: BrainRegion:
	get: return _representing_region
var cortical_nodes: Dictionary:## All cortical nodes on CB, key'd by their cortical ID 
	get: return  _cortical_nodes 
var subregion_nodes: Dictionary: ## All subregion nodes on CB, key'd by their region ID
	get: return _subregion_nodes

var culling: CircuitBuilderCulling = CircuitBuilderCulling.new(self)
## All lines, behind the boxes, in one element, so that scrolling moves that instead of a thousand lines.
var lines: Control = Control.new()
var _line_layer: GraphElement = _make_line_layer(lines)

var _cortical_nodes: Dictionary = {}
var _subregion_nodes: Dictionary = {}
var _classifier_nodes: Dictionary = {}
var _classifier_twin_visual_ids: Dictionary = {}
var _representing_region: BrainRegion
var _moved_genome_objects_buffer: Dictionary = {} # Key'd by object ref, value is new vector2 position
## First 2D coordinate of each object in the current drag flush. Captured before FEAGI accepts the move.
var _move_origin_2d: Dictionary = {}
## Model coordinates at the start of a multi-relocate gesture.
var _multi_relocate_model_starts: Dictionary = {}
var _move_flush_pending: bool = false
var _multi_relocate_active: bool = false
var _multi_relocate_anchor_mouse: Vector2 = Vector2.ZERO
var _multi_relocate_node_start_positions: Dictionary = {}
var _multi_relocate_nodes: Array[CBNodeConnectableBase] = []
var _suppress_move_buffer: bool = false
## True while [setup] is populating nodes/links so saved 2D coordinates are kept.
var _cb_setup_in_progress: bool = false
var _initial_fit_done: bool = false
var _initial_fit_in_progress: bool = false
const INITIAL_FIT_RETRY_MAX: int = 12
const META_CB_GRAPH_TEARDOWN_SCHEDULED: StringName = &"_cb_graph_teardown_scheduled"

var _mouse_clicked_background: bool = false
var _mouse_clicked_prev_position: Vector2
## Prevents duplicate CBLine / terminals for the same ConnectionChainLink (phantom overlapping connections).
var _active_connection_link_render_ids: Dictionary = {}

## Hosted [UITabContainer] owns the styled tooltip overlay used by region description hover.
func get_custom_tooltip_manager() -> Node:
	var current: Node = get_parent()
	while current != null:
		if current.has_method("get_custom_tooltip_manager") and current != self:
			var manager: Node = current.get_custom_tooltip_manager()
			if manager != null:
				return manager
		current = current.get_parent()
	return null


static func _make_line_layer(canvas: Control) -> GraphElement:
	var layer := GraphElement.new()
	layer.name = "Lines"
	layer.draggable = false
	layer.selectable = false
	canvas.name = "Canvas" # the element is a container and would arrange the lines itself
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(canvas)
	return layer


func _ready():
	_watch_wires()
	add_child(_line_layer)
	move_child(_line_layer, 0)
	_line_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE # GraphEdit has just turned it on
	lines.child_order_changed.connect(culling.request)
	focus_entered.connect(_toggle_draggability_based_on_focus)
	focus_exited.connect(_toggle_draggability_based_on_focus)
	connection_request.connect(_on_connection_request)
	node_selected.connect(_node_select)
	node_deselected.connect(_node_deselect)
	zoom_min = 0.04 # Godot stops at 0.23, which cannot show a circuit of a hundred boxes whole
	visibility_changed.connect(_attempt_initial_fit)
	resized.connect(func() -> void:
		if not _nav.was_used:
			_initial_fit_done = false
		_attempt_initial_fit())
	popup_request.connect(_show_empty_space_menu)
	_nav.empty_space_clicked.connect(func() -> void:
		if not BV.UI.selection_system.is_picking_for_a_window():
			BV.UI.selection_system.clear_all_highlighted())
	resized.connect(_update_minimap_size_from_ratio)
	child_entered_tree.connect(_attempt_initial_fit)
	child_entered_tree.connect(_stop_following_moves_of, CONNECT_DEFERRED) # GraphEdit connects after this signal
	child_exiting_tree.connect(_follow_moves_of)
	child_order_changed.connect(culling.request)
	node_selected.connect(culling.request.unbind(1))
	node_deselected.connect(culling.request.unbind(1))
	_update_minimap_size_from_ratio()
	AreaTypeLegend.add_to(self, CBNodeClassifier.CLASSIFIER_BOX_COLOR)
	set_process(is_visible_in_tree())

func _notification(what: int) -> void:
	if what != NOTIFICATION_VISIBILITY_CHANGED:
		return
	set_process(is_visible_in_tree())
	culling.forget()
	if is_visible_in_tree():
		request_initial_fit()


func _process(_delta: float) -> void:
	culling.update()


## Binds this GraphEdit to region and spawns graph nodes/lines. Call only after this node is in the
## scene tree so GraphEdit internal _connection_layer is in-tree when GraphElements are added (Godot 4.5
## skips item_rect_changed wiring otherwise, causing disconnect errors on removal).
func setup(region: BrainRegion) -> void:
	_cb_setup_in_progress = true
	_representing_region = region
	_initial_fit_done = false
	for area: AbstractCorticalArea in _representing_region.contained_cortical_areas:
		_CACHE_add_cortical_area(area)
	
	for subregion: BrainRegion in _representing_region.contained_regions:
		_CACHE_add_subregion(subregion)

	for classifier: GenomeClassifier in _representing_region.contained_classifiers:
		_CACHE_add_classifier(classifier)
	for classifier: GenomeClassifier in _representing_region.contained_classifiers:
		_CACHE_add_classifier_twin_visual(classifier)
	
	for bridge_link: ConnectionChainLink in _representing_region.bridge_chain_links:
		_CACHE_link_bridge_added(bridge_link)
	
	for parent_input: ConnectionChainLink in _representing_region.input_chain_links:
		if parent_input.parent_region != _representing_region:
			continue # We do not care about conneciton links that are inside other regions
		_CACHE_link_parent_input_added(parent_input)
	
	for parent_output: ConnectionChainLink in _representing_region.output_chain_links:
		if parent_output.parent_region != _representing_region:
			continue # We do not care about conneciton links that are inside other regions
		_CACHE_link_parent_output_added(parent_output)
	
	
	_CACHE_this_region_name_update(region.friendly_name)
	
	if not region.friendly_name_updated.is_connected(_CACHE_this_region_name_update):
		region.friendly_name_updated.connect(_CACHE_this_region_name_update)
	if not region.cortical_area_added_to_region.is_connected(_CACHE_add_cortical_area):
		region.cortical_area_added_to_region.connect(_CACHE_add_cortical_area)
	if not region.cortical_area_removed_from_region.is_connected(_CACHE_remove_cortical_area):
		region.cortical_area_removed_from_region.connect(_CACHE_remove_cortical_area)
	if not region.subregion_added_to_region.is_connected(_CACHE_add_subregion):
		region.subregion_added_to_region.connect(_CACHE_add_subregion)
	if not region.subregion_removed_from_region.is_connected(_CACHE_remove_subregion):
		region.subregion_removed_from_region.connect(_CACHE_remove_subregion)
	if not region.classifier_added_to_region.is_connected(_CACHE_add_classifier):
		region.classifier_added_to_region.connect(_CACHE_add_classifier)
	if not region.classifier_removed_from_region.is_connected(_CACHE_remove_classifier):
		region.classifier_removed_from_region.connect(_CACHE_remove_classifier)
	if not region.bridge_link_added.is_connected(_CACHE_link_bridge_added):
		region.bridge_link_added.connect(_CACHE_link_bridge_added)
	if not region.input_link_added.is_connected(_CACHE_link_parent_input_added):
		region.input_link_added.connect(_CACHE_link_parent_input_added)
	if not region.output_link_added.is_connected(_CACHE_link_parent_output_added):
		region.output_link_added.connect(_CACHE_link_parent_output_added)
	if not region.input_open_link_added.is_connected(_CACHE_link_region_input_open_added):
		region.input_open_link_added.connect(_CACHE_link_region_input_open_added)
	if not region.output_open_link_added.is_connected(_CACHE_link_region_output_open_added):
		region.output_open_link_added.connect(_CACHE_link_region_output_open_added)
	_cb_setup_in_progress = false
	_boxes_placed = false
	call_deferred("_attempt_initial_fit")
	

## Registers a single graph representation per [ConnectionChainLink]. Without this, duplicate handler
## invocations (e.g. signal connected twice) spawn overlapping lines and extra ports ("phantom" connections).
func _try_begin_connection_link_visual(link: ConnectionChainLink) -> bool:
	var link_id: int = link.get_instance_id()
	if _active_connection_link_render_ids.has(link_id):
		return false
	_active_connection_link_render_ids[link_id] = true
	link.about_to_be_removed.connect(_on_connection_chain_link_visual_cleared.bind(link_id))
	return true

func _on_connection_chain_link_visual_cleared(link_id: int) -> void:
	_active_connection_link_render_ids.erase(link_id)

#region Responses to Cache Signals

## Twin is a standard interconnect node with a visual edge from the classifier.
func ensure_classifier_twin_visuals(classifier: GenomeClassifier) -> void:
	if classifier == null:
		return
	strip_hidden_classifier_areas()
	if not classifier.classifier_id in _classifier_nodes.keys():
		_CACHE_add_classifier(classifier)
	_CACHE_add_classifier_twin_visual(classifier)


func _CACHE_add_classifier_twin_visual(classifier: GenomeClassifier) -> void:
	if classifier == null:
		return
	for twin in classifier.get_visible_output_areas():
		_CACHE_add_one_classifier_twin_visual(classifier, twin)


func _CACHE_add_one_classifier_twin_visual(classifier: GenomeClassifier, twin: AbstractCorticalArea) -> void:
	if twin == null or GenomeClassifier.should_hide_area_in_circuit_builder(twin):
		return
	if not twin.cortical_ID in _cortical_nodes.keys():
		_CACHE_add_cortical_area(twin)
	if twin.cortical_ID in _classifier_twin_visual_ids:
		return
	if not classifier.classifier_id in _classifier_nodes.keys():
		return
	if not twin.cortical_ID in _cortical_nodes.keys():
		return
	var source_node: CBNodeConnectableBase = _classifier_nodes[classifier.classifier_id]
	var destination_node: CBNodeConnectableBase = _cortical_nodes[twin.cortical_ID]
	var source_terminal: CBNodeTerminal = source_node.CB_add_connection_terminal(CBNodeTerminal.TYPE.OUTPUT, destination_node.title, PREFAB_NODE_TERMINAL)
	var destination_terminal: CBNodeTerminal = destination_node.CB_add_connection_terminal(CBNodeTerminal.TYPE.INPUT, source_node.title, PREFAB_NODE_TERMINAL)
	if source_terminal == null or destination_terminal == null:
		return
	source_terminal.follow_name_of(twin)
	destination_terminal.follow_name_of(classifier)
	var line: CBLineInterTerminal = PREFAB_NODE_PORT.instantiate()
	lines.add_child(line)
	line.call_deferred("setup_visual_alias", source_terminal.active_port, destination_terminal.active_port)
	_classifier_twin_visual_ids[twin.cortical_ID] = true


func strip_hidden_classifier_areas() -> void:
	var stale_ids: Array[StringName] = []
	for cortical_id in _cortical_nodes.keys():
		var node: CBNodeCorticalArea = _cortical_nodes[cortical_id]
		if node == null or not is_instance_valid(node):
			stale_ids.append(cortical_id)
			continue
		var area: AbstractCorticalArea = node.representing_cortical_area
		if area != null and GenomeClassifier.should_hide_area_in_circuit_builder(area):
			stale_ids.append(cortical_id)
	for cortical_id in stale_ids:
		var node: CBNodeCorticalArea = _cortical_nodes.get(cortical_id, null)
		if node != null and is_instance_valid(node) and node.representing_cortical_area != null:
			_CACHE_remove_cortical_area(node.representing_cortical_area)
		else:
			_cortical_nodes.erase(cortical_id)


func _CACHE_add_cortical_area(area: AbstractCorticalArea) -> void:
	if area != null and GenomeClassifier.should_hide_area_in_circuit_builder(area):
		if area.cortical_ID in cortical_nodes.keys():
			_CACHE_remove_cortical_area(area)
		return
	if (area.cortical_ID in cortical_nodes.keys()):
		push_warning("UI CB: Cortical area %s node already exists; skipping duplicate add (can occur during FEAGI restart/cache resync)." % area.cortical_ID)
		return
	var cortical_node: CBNodeCorticalArea = PREFAB_NODE_CORTICALAREA.instantiate()
	_cortical_nodes[area.cortical_ID] = cortical_node
	add_child(cortical_node)
	cortical_node.setup(area)
	cortical_node.node_moved.connect(_genome_object_moved)
	cortical_node.resized.connect(_on_box_resized.bind(cortical_node))
	if FeagiCore != null and FeagiCore.feagi_local_cache != null:
		var owner: GenomeClassifier = FeagiCore.feagi_local_cache.get_classifier_owning_area(area.cortical_ID)
		if owner != null and (owner.is_class_output_id(area.cortical_ID) or owner.is_answer_area_id(area.cortical_ID)):
			_CACHE_add_classifier_twin_visual(owner)
	_uncover_new_node(cortical_node)

func _CACHE_remove_cortical_area(area: AbstractCorticalArea) -> void:
	if !(area.cortical_ID in cortical_nodes.keys()):
		push_error("UI CB: Unable to find cortical area %s to remove node of!" % area.cortical_ID)
		return
	_classifier_twin_visual_ids.erase(area.cortical_ID)
	var node: CBNodeCorticalArea = _cortical_nodes[area.cortical_ID]
	_cortical_nodes.erase(area.cortical_ID)
	if node != null and is_instance_valid(node) and not node.is_queued_for_deletion():
		_schedule_graph_node_removal(node)

func _CACHE_add_classifier(classifier: GenomeClassifier) -> void:
	if classifier == null:
		return
	if classifier.classifier_id in _classifier_nodes.keys():
		push_warning("UI CB: Classifier %s node already exists; skipping duplicate add." % classifier.classifier_id)
		return
	var classifier_node: CBNodeClassifier = PREFAB_NODE_CLASSIFIER.instantiate()
	_classifier_nodes[classifier.classifier_id] = classifier_node
	add_child(classifier_node)
	classifier_node.setup(classifier)
	classifier_node.node_moved.connect(_genome_object_moved)
	classifier_node.resized.connect(_on_box_resized.bind(classifier_node))
	_CACHE_add_classifier_twin_visual(classifier)
	_uncover_new_node(classifier_node)

func _CACHE_remove_classifier(classifier: GenomeClassifier) -> void:
	if classifier == null:
		return
	if !(classifier.classifier_id in _classifier_nodes.keys()):
		push_error("UI CB: Unable to find classifier %s to remove node of!" % classifier.classifier_id)
		return
	for twin_id in classifier.class_output_ids():
		_classifier_twin_visual_ids.erase(twin_id)
	_classifier_twin_visual_ids.erase(classifier.error_area_id)
	_classifier_twin_visual_ids.erase(classifier.correct_area_id)
	var node: CBNodeClassifier = _classifier_nodes[classifier.classifier_id]
	_classifier_nodes.erase(classifier.classifier_id)
	if node != null and is_instance_valid(node) and not node.is_queued_for_deletion():
		_schedule_graph_node_removal(node)
	
func _CACHE_add_subregion(subregion: BrainRegion) -> void:
	if (subregion.region_ID in subregion_nodes.keys()):
		push_error("UI CB: Unable to add region %s node when a node of it already exists!!" % subregion.region_ID)
		return
	var region_node: CBNodeRegion = PREFAB_NODE_BRAINREGION.instantiate()
	_subregion_nodes[subregion.region_ID] = region_node
	add_child(region_node)
	region_node.setup(subregion)
	region_node.double_clicked.connect(_user_double_clicked_region)
	region_node.node_moved.connect(_genome_object_moved)
	region_node.resized.connect(_on_box_resized.bind(region_node))
	for link: ConnectionChainLink in subregion.input_open_chain_links:
		_CACHE_link_region_input_open_added(link)
	for link: ConnectionChainLink in subregion.output_open_chain_links:
		_CACHE_link_region_output_open_added(link)
	#TODO  _CACHE_link_region_input_open_added _CACHE_link_region_output_open_added need to be signal responsive!
	_uncover_new_node(region_node)

func _CACHE_remove_subregion(subregion: BrainRegion) -> void:
	if !(subregion.region_ID in subregion_nodes.keys()):
		push_error("UI CB: Unable to find region %s to remove node of!" % subregion.region_ID)
		return
	#NOTE: We assume that all connections to / from this region have already been called to beremoved by the cache FIRST
	var node: CBNodeRegion = subregion_nodes[subregion.region_ID]
	subregion_nodes.erase(subregion.region_ID)
	if node != null and is_instance_valid(node) and not node.is_queued_for_deletion():
		_schedule_graph_node_removal(node)

## The name of the region this instance of CB has changed. Updating the Node name causes the tab name to update too
func _CACHE_this_region_name_update(new_name: StringName) -> void:
	name = new_name # Godot adds a number when another tab has the name, so the title is set as well
	var tabs := get_parent() as UITabContainer
	if tabs != null:
		tabs.name_tabs()

func _CACHE_link_bridge_added(link: ConnectionChainLink) -> void:
	if link.parent_region != representing_region:
		return
	# Match parent input/output handlers: do not draw bridge lines or terminals when the mapping
	# set has no rules (count 0). Otherwise CB shows phantom ports/lines until BV restart.
	if link.parent_chain != null and link.parent_chain.is_registered_to_established_mapping_set() and link.parent_chain.mapping_set != null and link.parent_chain.mapping_set.number_mappings == 0:
		return
	if link.parent_chain != null and link.parent_chain.is_registered_to_partial_mapping_set() and link.parent_chain.partial_mapping_set != null and link.parent_chain.partial_mapping_set.number_mappings == 0:
		return
	if _is_hidden_classifier_internal_mapping(link.source, link.destination):
		return
	var source_node: CBNodeConnectableBase = _get_associated_connectable_graph_node(link.source)
	var destination_node: CBNodeConnectableBase = _get_associated_connectable_graph_node(link.destination)

	if (source_node == null) or (destination_node == null):
		push_error("UI CB: Failed to add link in CB of region %s" % _representing_region.region_ID)
		return

	if not _try_begin_connection_link_visual(link):
		push_warning("UI CB: Skipping duplicate graph render for same ConnectionChainLink (bridge).")
		return

	if source_node == destination_node:
		#This is a recursive connection
		var loop: CBNodeTerminal = source_node.CB_add_connection_terminal(CBNodeTerminal.TYPE.RECURSIVE, source_node.title, PREFAB_NODE_TERMINAL)
		if loop != null:
			loop.follow_name_of(_object_of(source_node))
		return
	
	var source_title: StringName
	var destination_title: StringName
	if link.parent_chain.is_registered_to_established_mapping_set():
		source_title = source_node.title
		destination_title = destination_node.title
	else:
		# TODO fallback for partial mapping set
		source_title = source_node.title
		destination_title = destination_node.title
	
	var source_terminal: CBNodeTerminal = source_node.CB_add_connection_terminal(CBNodeTerminal.TYPE.OUTPUT, destination_title, PREFAB_NODE_TERMINAL)
	var destination_terminal: CBNodeTerminal = destination_node.CB_add_connection_terminal(CBNodeTerminal.TYPE.INPUT, source_title, PREFAB_NODE_TERMINAL)
	source_terminal.follow_name_of(_object_of(destination_node))
	destination_terminal.follow_name_of(_object_of(source_node))
	
	var line: CBLineInterTerminal = PREFAB_NODE_PORT.instantiate()
	lines.add_child(line)
	line.call_deferred("setup", source_terminal.active_port, destination_terminal.active_port, link)


static func _object_of(node: CBNodeConnectableBase) -> GenomeObject:
	if node is CBNodeRegion:
		return (node as CBNodeRegion).representing_region
	if node is CBNodeClassifier:
		return (node as CBNodeClassifier).representing_classifier
	return (node as CBNodeCorticalArea).representing_cortical_area if node is CBNodeCorticalArea else null

func _CACHE_link_parent_input_added(link: ConnectionChainLink) -> void:
	if _representing_region != null and _representing_region.is_root_region():
		return
	if link.parent_region != representing_region:
		return
	if link.parent_chain != null and link.parent_chain.is_registered_to_established_mapping_set() and link.parent_chain.mapping_set != null and link.parent_chain.mapping_set.number_mappings == 0:
		return
	if link.parent_chain != null and link.parent_chain.is_registered_to_partial_mapping_set() and link.parent_chain.partial_mapping_set != null and link.parent_chain.partial_mapping_set.number_mappings == 0:
		return
	var destination_node: CBNodeConnectableBase = _get_associated_connectable_graph_node(link.destination)
	
	if destination_node == null:
		push_error("UI CB: Failed to add link in CB of region %s" % _representing_region.region_ID)
		return

	if not _try_begin_connection_link_visual(link):
		push_warning("UI CB: Skipping duplicate graph render for same ConnectionChainLink (parent input).")
		return
	
	var source_node: CBRegionIONode = _spawn_and_position_region_IO_node(true, destination_node, destination_node.get_number_inputs())
	source_node.setup(link.parent_chain.source, link.parent_chain.destination, true)
	
	var source_title: StringName
	if link.parent_chain.source is AbstractCorticalArea: # a new connection comes here before its chain knows its mapping
		source_title = link.parent_chain.source.friendly_name
	else:
		# TODO fallback for partial mapping set
		pass
	
	#var source_terminal: CBNodeTerminal = source_node.CB_add_connection_terminal(CBNodeTerminal.TYPE.OUTPUT, destination_title, PREFAB_NODE_TERMINAL)
	var source_endpoint: CBLineEndpoint = source_node.add_output_endpoint(PREFAB_ENDPOINT, CBLineEndpoint.PORT_STYLE.FULL)
	var destination_terminal: CBNodeTerminal = destination_node.CB_add_connection_terminal(CBNodeTerminal.TYPE.INPUT, source_title, PREFAB_NODE_TERMINAL)
	if source_title != &"":
		destination_terminal.follow_name_of(link.parent_chain.source)
	
	var line: CBLineInterTerminal = PREFAB_NODE_PORT.instantiate()
	lines.add_child(line)
	line.call_deferred("setup", source_endpoint, destination_terminal.active_port, link)

func _CACHE_link_parent_output_added(link: ConnectionChainLink) -> void:
	if _representing_region != null and _representing_region.is_root_region():
		return
	if link.parent_region != representing_region:
		return
	if link.parent_chain != null and link.parent_chain.is_registered_to_established_mapping_set() and link.parent_chain.mapping_set != null and link.parent_chain.mapping_set.number_mappings == 0:
		return
	if link.parent_chain != null and link.parent_chain.is_registered_to_partial_mapping_set() and link.parent_chain.partial_mapping_set != null and link.parent_chain.partial_mapping_set.number_mappings == 0:
		return
	var source_node: CBNodeConnectableBase = _get_associated_connectable_graph_node(link.source)
	
	if source_node == null:
		push_error("UI CB: Failed to add link in CB of region %s" % _representing_region.region_ID)
		return

	if not _try_begin_connection_link_visual(link):
		push_warning("UI CB: Skipping duplicate graph render for same ConnectionChainLink (parent output).")
		return
	
	var destination_node: CBRegionIONode = _spawn_and_position_region_IO_node(false, source_node, source_node.get_number_outputs())
	destination_node.setup(link.parent_chain.destination, link.parent_chain.source, false)
	
	var destination_title: StringName
	if link.parent_chain.destination is AbstractCorticalArea: # a new connection comes here before its chain knows its mapping
		destination_title = link.parent_chain.destination.friendly_name
	else:
		# TODO fallback for partial mapping set
		pass
	
	var source_terminal: CBNodeTerminal = source_node.CB_add_connection_terminal(CBNodeTerminal.TYPE.OUTPUT, destination_title, PREFAB_NODE_TERMINAL)
	if destination_title != &"":
		source_terminal.follow_name_of(link.parent_chain.destination)
	var destination_endpoint: CBLineEndpoint = destination_node.add_input_endpoint(PREFAB_ENDPOINT, CBLineEndpoint.PORT_STYLE.FULL)

	var line: CBLineInterTerminal = PREFAB_NODE_PORT.instantiate()
	lines.add_child(line)
	line.call_deferred("setup", source_terminal.active_port, destination_endpoint, link)

# This is called from the Brain Region nodes directly
func _CACHE_link_region_input_open_added(link: ConnectionChainLink) -> void:
	var target_region: BrainRegion = null
	if link.is_destination_region():
		target_region = link.destination as BrainRegion
	elif link.is_source_region():
		target_region = link.source as BrainRegion
	
	if target_region == null:
		return
	if link.parent_chain != null and link.parent_chain.is_registered_to_partial_mapping_set():
		var partial_mapping := link.parent_chain.partial_mapping_set
		if partial_mapping != null and partial_mapping.number_mappings == 0:
			return
	if !(target_region.region_ID in _subregion_nodes):
		return
	
	var region_node: CBNodeRegion = _subregion_nodes[target_region.region_ID]
	region_node.CB_add_connection_terminal(
		CBNodeTerminal.TYPE.INPUT_OPEN,
		link.parent_chain.partial_mapping_set.internal_target_cortical_area.friendly_name,
		PREFAB_NODE_TERMINAL
	).follow_name_of(link.parent_chain.partial_mapping_set.internal_target_cortical_area)
	
# This is called from the Brain Region nodes directly
func _CACHE_link_region_output_open_added(link: ConnectionChainLink) -> void:
	var target_region: BrainRegion = null
	if link.is_source_region():
		target_region = link.source as BrainRegion
	elif link.is_destination_region():
		target_region = link.destination as BrainRegion
	
	if target_region == null:
		return
	if link.parent_chain != null and link.parent_chain.is_registered_to_partial_mapping_set():
		var partial_mapping := link.parent_chain.partial_mapping_set
		if partial_mapping != null and partial_mapping.number_mappings == 0:
			return
	if !(target_region.region_ID in _subregion_nodes):
		return
	
	var region_node: CBNodeRegion = _subregion_nodes[target_region.region_ID]
	region_node.CB_add_connection_terminal(
		CBNodeTerminal.TYPE.OUTPUT_OPEN,
		link.parent_chain.partial_mapping_set.internal_target_cortical_area.friendly_name,
		PREFAB_NODE_TERMINAL
	).follow_name_of(link.parent_chain.partial_mapping_set.internal_target_cortical_area)
	

#endregion


#region User Interactions
signal user_request_viewing_subregion(region: BrainRegion)

const GraphEditNavScript = preload("res://BrainVisualizer/UI/GraphEditNav/GraphEditNav.gd")
var _nav: GraphEditNavScript = GraphEditNavScript.new()

const GROUP: StringName = &"circuit_builders"
var _wire_from: StringName = &"" ## The box a wire is being dragged from


func _watch_wires() -> void:
	add_to_group(GROUP)
	connection_drag_started.connect(func(from: StringName, _port: int, _is_output: bool) -> void: _wire_from = from)
	connection_drag_ended.connect(func() -> void: _wire_from = &"")
	connection_to_empty.connect(func(from: StringName, port: int, at: Vector2) -> void:
		var box := _box_at(at)
		if box != null:
			_on_connection_request(from, port, box.name, 0))
	connection_from_empty.connect(func(to: StringName, port: int, at: Vector2) -> void:
		var box := _box_at(at)
		if box != null:
			_on_connection_request(box.name, 0, to, port))
	connection_lines_thickness = QuickConnectLine.WIDTH * BV.UI.theming.loaded_theme_scale.x


## A wire can be let go anywhere on a box, not only on its small circle.
func _box_at(at: Vector2) -> CBNodeConnectableBase:
	for node: Node in get_children():
		if node is CBNodeConnectableBase and node.visible and (node as Control).get_rect().has_point(at):
			return node
	return null


## Only the wire being dragged is drawn by GraphEdit. It ends in an arrow, as finished ones do.
func _get_connection_line(from: Vector2, to: Vector2) -> PackedVector2Array:
	var reach := Vector2(clampf(absf(to.x - from.x) * 0.5, 24.0, 120.0), 0.0)
	var out := PackedVector2Array()
	for i in 25:
		out.append(from.bezier_interpolate(from + reach, to - reach, to, i / 24.0))
	var back: Vector2 = (out[-3] - to).normalized() * QuickConnectLine.ARROW * BV.UI.theming.loaded_theme_scale.x
	for barb: float in [0.45, -0.45]:
		out.append(to + back.rotated(barb))
		out.append(to)
	return out


## Lets go of the wire that is being dragged, without a connection. False when there is none.
func drop_wire() -> bool:
	if _wire_from == &"":
		return false
	force_connection_drag_end()
	_wire_from = &""
	return true


## Where the box of [param area] is on the screen. No size when it is not in view.
func box_on_screen(area: AbstractCorticalArea) -> Rect2:
	for node: Node in get_children():
		if node is CBNodeCorticalArea and node.visible and (node as CBNodeCorticalArea).representing_cortical_area == area:
			var box: Rect2 = (node as Control).get_global_rect()
			return box if box.intersects(get_global_rect()) else Rect2()
	return Rect2()


## Where the boxes of areas are on the screen, as far as they are in view.
func boxes_on_screen() -> Array[Rect2]:
	var boxes: Array[Rect2] = []
	for node: Node in get_children():
		if node is CBNodeCorticalArea and node.visible:
			var box: Rect2 = (node as Control).get_global_rect().intersection(get_global_rect())
			if box.has_area():
				boxes.append(box)
	return boxes


func area_under_pointer() -> AbstractCorticalArea:
	var box := _box_at(get_local_mouse_position()) as CBNodeCorticalArea
	return box.representing_cortical_area if box != null else null


func _gui_input(event):
	if _multi_relocate_active:
		_handle_multi_relocate_input(event)
		return
	# Left-drag pans, wheel / two-finger drag zoom, Shift+left-drag is the selection box.
	if _nav.handle_input(self, event):
		accept_event()
		return
	if !(event is InputEventMouseButton):
		return
	var mouse_event: InputEventMouseButton = event as InputEventMouseButton
	if mouse_event.button_index != MOUSE_BUTTON_LEFT:
		return
	if mouse_event.pressed:
		for node in get_children(): # BAD
			if !(node is GraphElement):
				continue
			if (node as GraphElement).get_global_rect().has_point(get_global_mouse_position()):
				return
		
		if !_mouse_clicked_background:
			_mouse_clicked_background = true
			_mouse_clicked_prev_position = get_global_mouse_position()
		return
	else:
		if _mouse_clicked_background:
			_mouse_clicked_background = false
			if (_mouse_clicked_prev_position - get_global_mouse_position()).length() > 1.0:
				BV.UI.selection_system.select_objects(SelectionSystem.SOURCE_CONTEXT.FROM_CIRCUIT_BUILDER_DRAG)


## Right click on empty space.
func _show_empty_space_menu(at: Vector2) -> void:
	if _representing_region == null or _multi_relocate_active:
		return
	var menu := PopupMenu.new()
	menu.name = "EmptySpaceMenu"
	menu.theme = BV.UI.theming.loaded_theme
	menu.add_item("Create Cortical Area", 0)
	menu.add_item("Create Circuit", 1)
	menu.add_separator()
	menu.add_item("Fit All", 2)
	menu.add_item("Arrange...", 3)
	menu.set_item_disabled(menu.get_item_index(0), _representing_region.is_display_only)
	menu.set_item_disabled(menu.get_item_index(1), _representing_region.is_display_only)
	var actions: Array[Callable] = [
		BV.WM.spawn_create_cortical_for_region.bind(_representing_region),
		SelectionActions.add_circuit.bind(_representing_region),
		_fit_circuit_to_viewport,
		ask_to_arrange,
	]
	menu.id_pressed.connect(func(id: int) -> void: actions[id].call())
	menu.popup_hide.connect(menu.queue_free, CONNECT_DEFERRED)
	add_child(menu)
	menu.popup(Rect2i(Vector2i(get_screen_position() + at), Vector2i.ZERO))


func _node_select(element: GraphElement) -> void:
	if element is CBNodeRegion:
		if not (element as CBNodeRegion).representing_region.UI_is_highlighted: # else the box only follows the selection
			BV.UI.selection_system.add_to_highlighted((element as CBNodeRegion).representing_region)
		return
	if element is CBNodeCorticalArea:
		if not (element as CBNodeCorticalArea).representing_cortical_area.UI_is_highlighted: # else the box only follows the selection
			BV.UI.selection_system.add_to_highlighted((element as CBNodeCorticalArea).representing_cortical_area)
		return
	if element is CBNodeClassifier:
		if not (element as CBNodeClassifier).representing_classifier.UI_is_highlighted: # else the box only follows the selection
			BV.UI.selection_system.add_to_highlighted((element as CBNodeClassifier).representing_classifier)
		return

func _node_deselect(element: GraphElement) -> void:
	if element.has_meta(META_CB_GRAPH_TEARDOWN_SCHEDULED): # its box goes, for example into another circuit. What it stands for stays selected
		return
	if element is CBNodeRegion:
		if (element as CBNodeRegion).representing_region.UI_is_highlighted: # else the box only follows the selection
			BV.UI.selection_system.remove_from_highlighted((element as CBNodeRegion).representing_region)
		return
	if element is CBNodeCorticalArea:
		if (element as CBNodeCorticalArea).representing_cortical_area.UI_is_highlighted: # else the box only follows the selection
			BV.UI.selection_system.remove_from_highlighted((element as CBNodeCorticalArea).representing_cortical_area)
		return
	if element is CBNodeClassifier:
		if (element as CBNodeClassifier).representing_classifier.UI_is_highlighted: # else the box only follows the selection
			BV.UI.selection_system.remove_from_highlighted((element as CBNodeClassifier).representing_classifier)
		return

## Ensure only the provided element remains selected in GraphEdit.
func _select_single_graph_element(element: GraphElement) -> void:
	for node in get_children():
		if node is GraphElement and node != element:
			(node as GraphElement).selected = false
	if element != null:
		element.selected = true

func _user_double_clicked_region(region_node: CBNodeRegion) -> void:
	var region: BrainRegion = region_node.representing_region
	if GenomeClassifier.region_hides_interior(region):
		BV.NOTIF.add_notification(GenomeClassifier.INTEGRATED_CIRCUIT_INTERNALS_TOOLTIP)
		return
	BV.UI.selection_system.clear_all_highlighted()
	user_request_viewing_subregion.emit(region)

func _on_connection_request(from_node: StringName, _from_port: int, to_node: StringName, _to_port: int) -> void:
	var source: GenomeObject = null
	var destination: GenomeObject = null
	
	if (from_node in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas):
		source = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas[from_node]
	elif from_node in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions:
		source = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions[from_node]
	
	if (to_node in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas):
			destination = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas[to_node]
	elif to_node in FeagiCore.feagi_local_cache.brain_regions.available_brain_regions:
		destination = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions[to_node]

	var destination_classifier: GenomeClassifier = FeagiCore.feagi_local_cache.classifiers.get(to_node, null) as GenomeClassifier
	if destination_classifier != null and source is AbstractCorticalArea:
		var quick_connect: WindowQuickConnect = BV.UI.window_manager.spawn_quick_connect(source as AbstractCorticalArea)
		if quick_connect != null:
			quick_connect.offer_classifier_destination(destination_classifier)
		return
	if source is GenomeClassifier or destination is GenomeClassifier:
		return
	if from_node in FeagiCore.feagi_local_cache.classifiers or to_node in FeagiCore.feagi_local_cache.classifiers:
		return

	# A circuit is not an end. Which area in it is meant is clicked next.
	var editor: WindowMappingEditor = BV.UI.window_manager.spawn_mapping_editor(source as AbstractCorticalArea, destination as AbstractCorticalArea)
	if editor != null:
		editor.offer_first_mapping()


#endregion

#region multi-select







#endregion

#region Internals

var _move_listeners: Dictionary[Node, Callable] = {} ## What GraphEdit has connected to each box

## Whenever a box moves on screen, GraphEdit looks through every box again to redraw its own connections. BV draws the
## connections itself, so with hundreds of boxes that only makes scrolling and zooming slow.
func _stop_following_moves_of(child: Variant) -> void: # it may be freed by now
	if not is_instance_valid(child):
		return
	var box := child as GraphNode
	if box == null or box.get_parent() != self or not box.is_inside_tree() or _move_listeners.has(box):
		return
	for connection: Dictionary in box.item_rect_changed.get_connections():
		var listener: Callable = connection["callable"]
		if listener.get_object() == self and listener.get_bound_arguments_count() == 1: # it has no name in release builds
			_move_listeners[box] = listener
			box.item_rect_changed.disconnect(listener)
			return


## GraphEdit disconnects its listener when a box leaves, and reports an error if it is not there.
func _follow_moves_of(child: Node) -> void:
	if _move_listeners.has(child):
		(child as GraphNode).item_rect_changed.connect(_move_listeners[child])
		_move_listeners.erase(child)


## GraphEdit wires GraphElement/GraphNode internals (e.g. item_rect_changed -> connections_layer /
## minimap queue_redraw). Use this for any direct GraphEdit child that is a [GraphElement].
func schedule_graph_element_removal(node: Node) -> void:
	_schedule_graph_node_removal(node)


## GraphEdit wires GraphElement/GraphNode internals (e.g. item_rect_changed -> queue_redraw). Calling
## remove_child on GraphEdit (Godot 4.5+) can trigger "disconnect nonexistent" in engine cleanup.
## Deferred path: clear selection, ensure expected item_rect_changed hooks exist, then queue_free.
func _schedule_graph_node_removal(node: Node) -> void:
	if node == null or not is_instance_valid(node) or node.is_queued_for_deletion():
		return
	if node.get_meta(META_CB_GRAPH_TEARDOWN_SCHEDULED, false):
		return
	node.set_meta(META_CB_GRAPH_TEARDOWN_SCHEDULED, true)
	if node.name == _wire_from:
		drop_wire()
	call_deferred("_deferred_remove_graph_child", node)


func _deferred_remove_graph_child(node: Node) -> void:
	if node == null or not is_instance_valid(node) or node.is_queued_for_deletion():
		return
	if node is GraphElement:
		(node as GraphElement).selected = false
	node.queue_free()


## Every time a cortical node moves, store and send it when time is ready
func _genome_object_moved(node: CBNodeConnectableBase, new_position: Vector2i) -> void:
	if _suppress_move_buffer:
		return
	var genome_object: GenomeObject 
	if node is CBNodeCorticalArea:
		genome_object = (node as CBNodeCorticalArea).representing_cortical_area
	elif node is CBNodeRegion:
		genome_object = (node as CBNodeRegion).representing_region
	elif node is CBNodeClassifier:
		var classifier: GenomeClassifier = (node as CBNodeClassifier).representing_classifier
		classifier.FEAGI_change_coordinates_2D(new_position)
		var stamp: AbstractCorticalArea = classifier.get_stamp_area()
		if stamp == null:
			return
		genome_object = stamp
	else:
		return
	if not _move_origin_2d.has(genome_object):
		_move_origin_2d[genome_object] = genome_object.coordinates_2D
	_moved_genome_objects_buffer[genome_object] = new_position
	_request_immediate_move_flush()

## When the move timer goes off, send all the buffered genome objects with their new positions to feagi
func _move_timer_finished():
	await _flush_move_buffer()

func _request_immediate_move_flush() -> void:
	if _move_flush_pending:
		return
	_move_flush_pending = true
	get_tree().create_timer(0.0).timeout.connect(_move_timer_finished)

func _flush_move_buffer() -> void:
	_move_flush_pending = false
	if _moved_genome_objects_buffer.is_empty():
		return
	var moves := _moved_genome_objects_buffer
	_moved_genome_objects_buffer = {}
	var origins: Dictionary = {}
	for genome_object in moves:
		origins[genome_object] = _move_origin_2d.get(genome_object, genome_object.coordinates_2D)
		_move_origin_2d.erase(genome_object)
	await _send_moves("Move", moves, origins)


## Tells FEAGI about boxes that already moved on screen. Boxes FEAGI refuses go back.
## [param moves] and [param origins]: genome object -> Vector2i.
func _send_moves(label: String, moves: Dictionary, origins: Dictionary) -> void:
	var all_moves: Dictionary = moves.duplicate()
	for placed: GenomeObject in _unsaved_places:
		if placed.current_parent_region == _representing_region: # it may be gone by now
			all_moves.get_or_add(placed, _unsaved_places[placed])
	_unsaved_places.clear()
	var result: FeagiRequestOutput = await FeagiCore.requests.circuits.mass_move_genome_objects_2D(all_moves)
	if result != null and not result.has_errored:
		_record_position_edit(PositionEdit.from_2d_moves(label, origins, moves))
		FeagiCore.requests.genome.save_genome_soon()
		return
	print("CB_RELAYOUT_DEBUG: %s save failed -> " % label.to_lower(), result.decode_response_as_generic_error_code() if result != null else "no answer")
	for genome_object: GenomeObject in moves:
		var node: CBNodeConnectableBase = _get_associated_connectable_graph_node(genome_object)
		if node != null:
			node.CACHE_updated_2D_position(genome_object.coordinates_2D)
	BV.NOTIF.add_notification(
		"FEAGI did not accept the new 2D positions, so the boxes went back.",
		NotificationSystemNotification.NOTIFICATION_TYPE.ERROR
	)

func start_multi_relocate(selection: Array[GenomeObject]) -> void:
	_multi_relocate_nodes.clear()
	_multi_relocate_node_start_positions.clear()
	_multi_relocate_model_starts.clear()
	for obj in selection:
		if obj is AbstractCorticalArea or obj is BrainRegion or obj is GenomeClassifier:
			var node = _get_associated_connectable_graph_node(obj)
			if node != null:
				_multi_relocate_nodes.append(node)
				_multi_relocate_node_start_positions[node] = node.position_offset
				var model: GenomeObject = _relocate_model_object(node)
				if model != null:
					_multi_relocate_model_starts[model] = model.coordinates_2D
	if _multi_relocate_nodes.is_empty():
		BV.NOTIF.add_notification("No selectable areas found for relocate.")
		return
	_multi_relocate_active = true
	_suppress_move_buffer = true
	_multi_relocate_anchor_mouse = get_global_mouse_position()
	BV.NOTIF.add_notification("Relocate mode: move mouse, left-click to commit.")

func _handle_multi_relocate_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var delta_pixels: Vector2 = get_global_mouse_position() - _multi_relocate_anchor_mouse
		var delta_graph: Vector2 = delta_pixels / max(zoom, 0.0001)
		for node in _multi_relocate_nodes:
			if _multi_relocate_node_start_positions.has(node):
				var start_pos: Vector2 = _multi_relocate_node_start_positions[node]
				node.position_offset = start_pos + delta_graph
		return
	if event is InputEventMouseButton:
		var mouse_event: InputEventMouseButton = event as InputEventMouseButton
		if mouse_event.button_index == MOUSE_BUTTON_LEFT and mouse_event.pressed:
			_end_multi_relocate(true)
		return

func _end_multi_relocate(commit: bool) -> void:
	_multi_relocate_active = false
	_suppress_move_buffer = false
	if not commit:
		return
	call_deferred("_commit_multi_relocate")

func _commit_multi_relocate() -> void:
	var origins: Dictionary = _multi_relocate_model_starts.duplicate()
	_multi_relocate_model_starts.clear()
	var moves: Dictionary = {}
	for node in _multi_relocate_nodes:
		var model: GenomeObject = _relocate_model_object(node)
		if model == null:
			continue
		moves[model] = Vector2i(node.position_offset)
		if node is CBNodeClassifier:
			(node as CBNodeClassifier).representing_classifier.FEAGI_change_coordinates_2D(moves[model])
	if not moves.is_empty():
		await _send_moves("Move", moves, origins)

func _relocate_model_object(node: CBNodeConnectableBase) -> GenomeObject:
	if node is CBNodeCorticalArea:
		return (node as CBNodeCorticalArea).representing_cortical_area
	if node is CBNodeRegion:
		return (node as CBNodeRegion).representing_region
	if node is CBNodeClassifier:
		var classifier: GenomeClassifier = (node as CBNodeClassifier).representing_classifier
		if classifier == null:
			return null
		return classifier.get_stamp_area()
	return null


func _record_position_edit(edit: PositionEdit) -> void:
	if BV == null or BV.UI == null:
		return
	BV.UI.undo.record_position_edit(edit)


## Attempts to return the associated graph node for a given genome cache object. Returns null if fails
func _get_associated_connectable_graph_node(genome_object: GenomeObject) -> CBNodeConnectableBase:
	var resolved: GenomeObject = _resolve_visual_connectable(genome_object)
	if resolved is GenomeClassifier:
		var classifier: GenomeClassifier = resolved as GenomeClassifier
		if !(classifier.classifier_id in _classifier_nodes.keys()):
			push_error("UI CB: Unable to find classifier %s node in CB for region %s" % [classifier.classifier_id, _representing_region.region_ID])
			return null
		return _classifier_nodes[classifier.classifier_id]
	if resolved is AbstractCorticalArea:
		if !((resolved as AbstractCorticalArea).cortical_ID in _cortical_nodes.keys()):
			push_error("UI CB: Unable to find area %s node in CB for region %s" % [(resolved as AbstractCorticalArea).cortical_ID, _representing_region.region_ID])
			return null
		return _cortical_nodes[(resolved as AbstractCorticalArea).cortical_ID]
	if resolved is BrainRegion:
		if !((resolved as BrainRegion).region_ID in _subregion_nodes.keys()):
			push_error("UI CB: Unable to find region %s node in CB for region %s" % [(resolved as BrainRegion).region_ID, _representing_region.region_ID])
			return null
		return _subregion_nodes[(resolved as BrainRegion).region_ID]
	return null


func _resolve_visual_connectable(genome_object: GenomeObject) -> GenomeObject:
	if FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return genome_object
	return FeagiCore.feagi_local_cache.resolve_visual_connectable(genome_object)


func _is_hidden_classifier_internal_mapping(source: GenomeObject, destination: GenomeObject) -> bool:
	if FeagiCore == null or FeagiCore.feagi_local_cache == null:
		return false
	return GenomeClassifier.is_internal_only_classifier_mapping(source, destination, FeagiCore.feagi_local_cache.classifiers)

func _spawn_and_position_region_IO_node(is_region_input: bool, target_node: CBNodeConnectableBase, y_offset_index: int) -> CBRegionIONode:
	var IO_node: CBRegionIONode = PREFAB_NODE_REGIONIO.instantiate()
	add_child(IO_node)
	if is_region_input:
		IO_node.position_offset = target_node.position_offset - CBRegionIONode.CONNECTED_NODE_OFFSET + Vector2(0, (y_offset_index * CBRegionIONode.CONNECTED_NODE_OFFSET.y))
	else:
		IO_node.position_offset = target_node.position_offset + CBRegionIONode.CONNECTED_NODE_OFFSET - Vector2(0, (y_offset_index * CBRegionIONode.CONNECTED_NODE_OFFSET.y))
	IO_node.follow(target_node)
	if not _cb_setup_in_progress:
		_line_up_new_arrow(IO_node, is_region_input)
	return IO_node


## An arrow that comes while the circuit is open stands with the others of its side, as it does when the circuit is opened again.
func _line_up_new_arrow(arrow: CBRegionIONode, is_input: bool) -> void:
	for i in LAYOUT_SIZE_WAIT_FRAMES:
		await get_tree().process_frame
		if not is_instance_valid(arrow) or arrow.is_queued_for_deletion() or not is_inside_tree():
			return
		if arrow.size.x >= 1.0 and arrow.size.y >= 1.0:
			break
	var taken: Array[Rect2] = []
	for other in _collect_region_io_nodes():
		if other != arrow and other is CBRegionIONode and not other.is_queued_for_deletion() and _is_region_io_input(other) == is_input:
			taken.append(Rect2(other.position_offset, _measured_layout_size(other)))
	if taken.is_empty():
		return
	var room: Vector2 = _measured_layout_size(arrow)
	var x: float = taken[0].end.x - room.x if is_input else taken[0].position.x
	arrow.position_offset = FREE_SPOT.find(Vector2(x, arrow.level()), room, taken, LAYOUT_ROW_GAP)

func _toggle_draggability_based_on_focus() -> void:
	var are_nodes_draggable = has_focus()
	for child in get_children():
		if child is CBNodeConnectableBase:
			(child as CBNodeConnectableBase).draggable = are_nodes_draggable
			continue

func focus_on_cortical_area(area: AbstractCorticalArea) -> void:
	var node: CBNodeConnectableBase = _get_associated_connectable_graph_node(area)
	if node == null:
		return
	_deferred_center_and_emphasize(node)

func focus_on_classifier(classifier: GenomeClassifier) -> void:
	var node: CBNodeConnectableBase = _get_associated_connectable_graph_node(classifier)
	if node == null:
		return
	_deferred_center_and_emphasize(node)


func _deferred_center_and_emphasize(node: CBNodeConnectableBase) -> void:
	## GraphEdit [member size] can be zero when the combo callback runs before layout; defer one frame.
	if size == Vector2.ZERO:
		await get_tree().process_frame
	if not is_instance_valid(node):
		return
	_center_on_graph_element(node)
	_bring_node_to_front_and_flash(node)

## Asks first, because every box moves.
func ask_to_arrange() -> void:
	var question: WindowConfigurablePopup = BV.WM.spawn_popup(ConfigurablePopupDefinition.create_cancel_and_action_popup(
		"Arrange",
		"Put the boxes of %s in order, inputs left and outputs right? The places in 3D stay the same." % _representing_region.shown_name,
		func() -> void:
			if is_instance_valid(self): # its tab may be closed by now
				relayout_nodes(),
		"Arrange",
		"Cancel"
	))
	question.set_enter_confirms_button("Arrange")


## Rearrange nodes: inputs left, outputs right; interconnect in layered columns by bridge direction
## (downstream right); cycles share a layer via SCC + longest path on the component DAG.
## Runs only when the user asks for it.
func relayout_nodes() -> void:
	var layout_positions: Dictionary = _compute_relayout_positions()
	var moves: Dictionary = {}
	var origins: Dictionary = {}
	for node in layout_positions:
		var genome_object: GenomeObject = _relocate_model_object(node) if node is CBNodeConnectableBase else null
		if genome_object == null:
			continue
		moves[genome_object] = Vector2i(layout_positions[node])
		origins[genome_object] = genome_object.coordinates_2D
		if node is CBNodeClassifier:
			(node as CBNodeClassifier).representing_classifier.FEAGI_change_coordinates_2D(moves[genome_object])
	_show_layout(layout_positions)
	request_initial_fit()
	if not moves.is_empty():
		await _send_moves("Arrange", moves, origins)


## Boxes at their saved places. Those without one are laid out, and none lies on another. Nothing is saved by this.
var _unsaved_places: Dictionary[GenomeObject, Vector2i] = {}
var _boxes_placed: bool = false

func _put_boxes_in_place() -> void:
	await FeagiCore.requests.areas.learn_2d_places(_representing_region.contained_cortical_areas.duplicate())
	if not is_inside_tree():
		return
	var sizes: Array = []
	for i in SETTLE_FRAMES_MAX: # the rows of a box come in over a few frames, and it grows with them
		for frame in 3:
			await get_tree().process_frame
			if not is_inside_tree():
				return
		var sizes_now: Array = _layout_target_nodes().filter(is_instance_valid).map(_measured_layout_size)
		if sizes_now == sizes:
			break
		sizes = sizes_now
	var boxes: Array[CBNodeConnectableBase] = []
	for box in _layout_target_nodes():
		if box is CBNodeConnectableBase and is_instance_valid(box) and not box.is_queued_for_deletion():
			boxes.append(box)
	if boxes.is_empty():
		return
	var taken: Array[Rect2] = []
	var covering: Array[CBNodeConnectableBase] = []
	for box in boxes:
		var place := Rect2(box.position_offset, _measured_layout_size(box))
		if taken.any(func(other: Rect2) -> bool: return other.intersects(place)):
			covering.append(box)
		else:
			taken.append(place)
	if covering.size() * 2 >= boxes.size(): # a pile, not an arrangement somebody made
		var layout: Dictionary = _compute_relayout_positions()
		for box in boxes:
			_take_place(box, layout.get(box, box.position_offset))
		_show_layout(layout)
	else:
		for box in covering:
			var room: Vector2 = _measured_layout_size(box)
			var spot: Vector2 = FREE_SPOT.find(box.position_offset, room, taken, LAYOUT_ROW_GAP)
			_take_place(box, spot)
			taken.append(Rect2(spot, room))
		_put_arrows_beside(taken)


## What comes in stands left of all boxes, what goes out right of them, each level with its own box.
func _put_arrows_beside(boxes: Array[Rect2]) -> void:
	var whole: Rect2 = boxes[0]
	for box in boxes:
		whole = whole.merge(box)
	var taken: Array[Rect2] = []
	for arrow in _collect_region_io_nodes():
		if not (arrow is CBRegionIONode) or arrow.is_queued_for_deletion():
			continue
		var room: Vector2 = _measured_layout_size(arrow)
		var x: float = whole.position.x - LAYOUT_COLUMN_GAP - room.x if _is_region_io_input(arrow) else whole.end.x + LAYOUT_COLUMN_GAP
		arrow.position_offset = FREE_SPOT.find(Vector2(x, (arrow as CBRegionIONode).level()), room, taken, LAYOUT_ROW_GAP)
		taken.append(Rect2(arrow.position_offset, room))


## Gives a box a place FEAGI hears of only when the user moves something here.
func _take_place(box: CBNodeConnectableBase, spot: Vector2) -> void:
	box.apply_model_position_offset(Vector2i(spot))
	var shown: GenomeObject = (box as CBNodeClassifier).representing_classifier if box is CBNodeClassifier else _relocate_model_object(box)
	if shown == null:
		return
	shown.show_in_2D_place(Vector2i(spot))
	if shown is AbstractCorticalArea or shown is BrainRegion:
		_unsaved_places[shown] = Vector2i(spot)


## The arrow boxes last: they follow the box they belong to.
func _show_layout(positions: Dictionary) -> void:
	for box in positions:
		if box is CBNodeConnectableBase:
			box.apply_model_position_offset(Vector2i(positions[box]))
	for box in positions:
		if not (box is CBNodeConnectableBase):
			box.position_offset = positions[box]


## A box grows with every connection. Those it grows over step aside, like boxes that are opened on top of each other.
func _on_box_resized(box: CBNodeConnectableBase) -> void:
	var before: Vector2 = box.get_meta(&"room", box.size)
	box.set_meta(&"room", box.size)
	if _cb_setup_in_progress or not (_boxes_placed or _initial_fit_done) or not is_inside_tree() or (box.size.x <= before.x and box.size.y <= before.y):
		return
	if BV.UI != null and not BV.UI.genome_history.is_accepting():
		return
	var was := Rect2(box.position_offset, before)
	var now := Rect2(box.position_offset, box.size)
	var taken: Array[Rect2] = []
	var covered: Array[CBNodeConnectableBase] = []
	for other in _layout_target_nodes():
		if not is_instance_valid(other) or other.is_queued_for_deletion():
			continue
		var place := Rect2(other.position_offset, _measured_layout_size(other))
		if other != box and other is CBNodeConnectableBase and now.intersects(place) and not was.intersects(place):
			covered.append(other)
		else:
			taken.append(place)
	for other in covered:
		var room: Vector2 = _measured_layout_size(other)
		var spot: Vector2 = FREE_SPOT.find(other.position_offset, room, taken, LAYOUT_ROW_GAP)
		_take_place(other, spot)
		taken.append(Rect2(spot, room))


## A box that appears on top of others is shown in the nearest free spot. Nothing else moves and nothing is saved.
func _uncover_new_node(node: CBNodeConnectableBase) -> void:
	if _cb_setup_in_progress or not is_inside_tree():
		return
	if BV.UI != null and not BV.UI.genome_history.is_accepting(): # undo brought it back: it stands where it stood
		return
	for i in LAYOUT_SIZE_WAIT_FRAMES:
		await get_tree().process_frame
		if not is_instance_valid(node) or node.is_queued_for_deletion():
			return
		if node.size.x >= 1.0 and node.size.y >= 1.0:
			break
	var taken: Array[Rect2] = []
	for other in _layout_target_nodes():
		if other != node and is_instance_valid(other):
			taken.append(Rect2(other.position_offset, _measured_layout_size(other)))
	var spot: Vector2 = FREE_SPOT.find(node.position_offset, _measured_layout_size(node), taken, LAYOUT_ROW_GAP)
	if spot != node.position_offset:
		_take_place(node, spot) # or the next thing read from FEAGI puts it back on top
	var in_view := Rect2(scroll_offset / zoom, size / zoom)
	if not in_view.encloses(Rect2(spot, node.size)): # else it looks as if nothing was made
		scroll_offset = (spot + node.size * 0.5) * zoom - size * 0.5


## Gives objects the user just created a free spot in [param region]'s 2D view and saves it. Everything else stays put.
## Works whether or not the region's Circuit Builder is open.
static func place_new_members(region: BrainRegion, members: Array) -> void:
	if region == null:
		return
	await FeagiCore.requests.areas.learn_2d_places(region.contained_cortical_areas.filter(func(area: AbstractCorticalArea) -> bool: return area not in members))
	var taken: Array[Rect2] = []
	var column_x: Dictionary = {} # layout column -> x of the boxes already in it
	var others: Array = [] # untyped: circuits and classifiers go in as well
	others.append_array(region.contained_cortical_areas.filter(func(area: AbstractCorticalArea) -> bool: return not GenomeClassifier.should_hide_area_in_circuit_builder(area)))
	others.append_array(region.contained_regions)
	others.append_array(region.contained_classifiers)
	var builder: CircuitBuilder = BV.UI.views.get_circuit_builder_for_region(region) if BV != null and BV.UI != null else null
	for other: GenomeObject in others:
		if other in members:
			continue
		var node: CBNodeConnectableBase = builder._node_for_genome_object(other) if builder != null else null
		taken.append(Rect2(Vector2(other.coordinates_2D), builder._measured_layout_size(node) if node != null else BOX_SIZE.UNMEASURED))
		var column: int = _layout_column(other)
		column_x[column] = minf(column_x.get(column, INF), other.coordinates_2D.x)
	var moves: Dictionary = {}
	for member in members:
		if member == null or not (member is AbstractCorticalArea or member is BrainRegion):
			continue
		var wanted: Vector2 = Vector2(member.coordinates_2D)
		if wanted == Vector2.ZERO: # no place was chosen for it: under the boxes of its own kind
			wanted.x = column_x.get(_layout_column(member), 0.0)
		var spot: Vector2 = FREE_SPOT.find(wanted, BOX_SIZE.UNMEASURED, taken, LAYOUT_ROW_GAP)
		taken.append(Rect2(spot, BOX_SIZE.UNMEASURED))
		if Vector2i(spot) != member.coordinates_2D:
			moves[member] = Vector2i(spot)
	if moves.is_empty():
		return
	var result: FeagiRequestOutput = await FeagiCore.requests.circuits.mass_move_genome_objects_2D(moves)
	if result != null and not result.has_errored:
		FeagiCore.requests.genome.save_genome_soon()
	else:
		print("CB_RELAYOUT_DEBUG: placing new boxes failed -> ", result.decode_response_as_generic_error_code() if result != null else "no answer")


static func _layout_column(genome_object: GenomeObject) -> int:
	if genome_object is AbstractCorticalArea:
		return CorticalLayoutSide.layout_column(genome_object as AbstractCorticalArea)
	return LayeredGraphLayout.COLUMN.MIDDLE


## Compute layout positions with [LayeredGraphLayout]: IPU/OPU fixed columns, region IO in the inner
## columns, interconnect in directed-bridge SCC layers (longest path on the condensation DAG) for
## increasing X, barycenter Y within each layer. Returns graph node -> Vector2.
func _compute_relayout_positions() -> Dictionary:
	var items: Array = []
	for node: CBNodeConnectableBase in _cortical_nodes.values():
		items.append(_layout_item(node))
	for node: CBNodeConnectableBase in _subregion_nodes.values():
		items.append(_layout_item(node))
	for node: CBNodeConnectableBase in _classifier_nodes.values():
		items.append(_layout_item(node))
	for io_node: CBAbstractNode in _collect_region_io_nodes():
		var io_column: LayeredGraphLayout.COLUMN = LayeredGraphLayout.COLUMN.INNER_INPUT if _is_region_io_input(io_node) else LayeredGraphLayout.COLUMN.INNER_OUTPUT
		items.append({"key": io_node, "size": _measured_layout_size(io_node), "position": io_node.position_offset, "column": io_column})
	var names: Dictionary = {}
	for item in items:
		names[item["key"]] = _layout_name(item["key"])
	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return names[a["key"]] < names[b["key"]])
	var edges: Array = _build_bridge_edges()
	edges.sort_custom(func(a: Array, b: Array) -> bool:
		return names[a[1]] < names[b[1]] if names[a[0]] == names[b[0]] else names[a[0]] < names[b[0]])
	var layout: Dictionary = LayeredGraphLayout.compute(items, edges, LAYOUT_COLUMN_GAP, LAYOUT_ROW_GAP, LAYOUT_MIDDLE_LAYER_GAP)
	var corner_now := Vector2(INF, INF)
	var corner_then := Vector2(INF, INF)
	for item in items:
		corner_now = corner_now.min(item["position"])
		corner_then = corner_then.min(layout.get(item["key"], item["position"]))
	for key in layout: # where the boxes are now, or they wander off a little further each time
		layout[key] = (layout[key] + corner_now - corner_then).round()
	return layout


## Boxes are laid out in the order of these. FEAGI lists areas in another order each time, and the same circuit must look the same.
func _layout_name(box: Variant) -> String:
	if box is CBRegionIONode:
		return (box as CBRegionIONode).sorting_name()
	var shown: GenomeObject = (box as CBNodeClassifier).representing_classifier if box is CBNodeClassifier else _relocate_model_object(box)
	return "" if shown == null else "%s %s" % [String(shown.friendly_name).to_lower(), shown.genome_ID]


func _layout_item(node: CBNodeConnectableBase) -> Dictionary:
	var column: LayeredGraphLayout.COLUMN = LayeredGraphLayout.COLUMN.MIDDLE
	var priority: int = 0
	if node is CBNodeCorticalArea:
		var area: AbstractCorticalArea = (node as CBNodeCorticalArea).representing_cortical_area
		column = CorticalLayoutSide.layout_column(area)
		if column != LayeredGraphLayout.COLUMN.MIDDLE:
			priority = CorticalLayoutSide.io_priority(area, column == LayeredGraphLayout.COLUMN.INPUT)
	return {"key": node, "size": _measured_layout_size(node), "position": node.position_offset, "column": column, "priority": priority}


func _layout_target_nodes() -> Array:
	var nodes: Array = []
	for node in _cortical_nodes.values():
		nodes.append(node)
	for node in _subregion_nodes.values():
		nodes.append(node)
	for node in _classifier_nodes.values():
		nodes.append(node)
	for io_node in _collect_region_io_nodes():
		nodes.append(io_node)
	return nodes


func _measured_layout_size(node: Control) -> Vector2:
	if node == null or not is_instance_valid(node):
		return BOX_SIZE.UNMEASURED
	var needed: Vector2 = node.get_combined_minimum_size() # grows with new rows before the box itself does
	return BOX_SIZE.measure(node.size.max(needed), needed)


## Directed bridge edges between this region's graph nodes, in link order (FEAGI direction: source -> destination).
func _build_bridge_edges() -> Array:
	var edges: Array = []
	if _representing_region == null:
		return edges
	for link: ConnectionChainLink in _representing_region.bridge_chain_links:
		if _is_hidden_classifier_internal_mapping(link.source, link.destination):
			continue
		var source_node: CBNodeConnectableBase = _node_for_genome_object(link.source)
		var destination_node: CBNodeConnectableBase = _node_for_genome_object(link.destination)
		if source_node == null or destination_node == null:
			continue
		edges.append([source_node, destination_node])
	return edges


func _node_for_genome_object(obj: GenomeObject) -> CBNodeConnectableBase:
	var resolved: GenomeObject = _resolve_visual_connectable(obj)
	if resolved is AbstractCorticalArea:
		return _cortical_nodes.get((resolved as AbstractCorticalArea).cortical_ID, null)
	if resolved is BrainRegion:
		return _subregion_nodes.get((resolved as BrainRegion).region_ID, null)
	if resolved is GenomeClassifier:
		return _classifier_nodes.get((resolved as GenomeClassifier).classifier_id, null)
	return null

func _collect_region_io_nodes() -> Array[CBAbstractNode]:
	var nodes: Array[CBAbstractNode] = []
	for child in get_children():
		if child is CBRegionIONode:
			nodes.append(child)
	return nodes

func _is_region_io_input(node: Node) -> bool:
	if node is CBRegionIONode:
		return (node as CBRegionIONode)._is_region_input
	return false

## Ensure the chosen node is on top and visually emphasized.
func _bring_node_to_front_and_flash(node: GraphElement) -> void:
	if node == null or not is_instance_valid(node):
		return
	# Raise above overlapping nodes in the GraphEdit canvas.
	var parent_node := node.get_parent()
	if parent_node != null:
		parent_node.move_child(node, parent_node.get_child_count() - 1)
	node.z_index = 4096
	# Do not tween rotation or scale: GraphEdit connection lines use port geometry; transforming the
	# GraphNode desyncs wires until a full redraw (e.g. pan). Brightness flash via modulate/self_modulate only.
	# A small RGB multiplier is often invisible on GraphNode's themed titlebar; lerp toward white is obvious.
	var base_m: Color = node.modulate
	var base_s: Color = node.self_modulate
	var rise_s: float = FOCUS_FLASH_DURATION_S * 0.22
	var fall_s: float = FOCUS_FLASH_DURATION_S - rise_s
	const FLASH_LERP_TO_WHITE: float = 0.88
	# Bound to the flashed node so the tween dies with it (apply_lerp captures it).
	var tween := create_tween().bind_node(node)
	tween.set_trans(Tween.TRANS_SINE)
	tween.set_ease(Tween.EASE_IN_OUT)
	var apply_lerp := func(lerp_w: float) -> void:
		if not is_instance_valid(node):
			return
		node.modulate = base_m.lerp(Color.WHITE, lerp_w)
		node.self_modulate = base_s.lerp(Color.WHITE, lerp_w)
	tween.tween_method(apply_lerp, 0.0, FLASH_LERP_TO_WHITE, rise_s)
	tween.tween_method(apply_lerp, FLASH_LERP_TO_WHITE, 0.0, fall_s)

func _center_on_graph_element(element: GraphElement) -> void:
	# Determine a target zoom to fit the node comfortably in the current viewport, then zoom out a bit
	var viewport_px: Vector2 = size
	var node_px: Vector2 = element.size + Vector2(64, 64) # padding margin
	var fit_zoom_x: float = viewport_px.x / max(node_px.x, 1.0)
	var fit_zoom_y: float = viewport_px.y / max(node_px.y, 1.0)
	# Zoom out aggressively so the chosen node is clearly visible within split views
	var target_zoom: float = min(fit_zoom_x, fit_zoom_y) * 0.3 # zoom out 70%
	# Clamp to GraphEdit zoom limits
	target_zoom = clamp(target_zoom, zoom_min, zoom_max)
	self.zoom = target_zoom

	# Match [method _fit_circuit_to_viewport]: scroll_offset is in screen pixels; center is in graph space.
	var zoom_value: float = max(self.zoom, 0.0001)
	var node_center_graph: Vector2 = element.position_offset + (element.size * 0.5)
	var viewport_center_px: Vector2 = viewport_px * 0.5
	scroll_offset = (node_center_graph * zoom_value) - viewport_center_px

## The view the user had set was for a wide pane, and a tall one now would cut it off, or the other way round.
func fit_to_new_shape() -> void:
	_nav.was_used = false
	request_initial_fit()


## Home shows everything again, as in the 3D views.
func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_HOME and is_visible_in_tree() \
			and get_global_rect().has_point(get_global_mouse_position()):
		_fit_circuit_to_viewport()
		get_viewport().set_input_as_handled()


func _fit_circuit_to_viewport() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if size == Vector2.ZERO:
		return
	var view_px: Vector2 = size
	if view_px == Vector2.ZERO:
		return
	var elements: Array[GraphElement] = []
	for child in get_children():
		if child is GraphElement and child != _line_layer:
			elements.append(child)
	if elements.is_empty():
		return
	var min_pos: Vector2 = elements[0].position_offset
	var max_pos: Vector2 = elements[0].position_offset + elements[0].size
	for element in elements:
		min_pos.x = min(min_pos.x, element.position_offset.x)
		min_pos.y = min(min_pos.y, element.position_offset.y)
		max_pos.x = max(max_pos.x, element.position_offset.x + element.size.x)
		max_pos.y = max(max_pos.y, element.position_offset.y + element.size.y)
	var boxes: Array[Rect2] = []
	for element in elements:
		boxes.append(Rect2(element.position_offset, element.size))
	var fitted: Dictionary = fit_beside_map(boxes, Rect2(min_pos, max_pos - min_pos), view_px, minimap_size if minimap_enabled else Vector2.ZERO, initial_fit_padding, Vector2(zoom_min, minf(zoom_max, 1.0))) # never larger than drawn
	self.zoom = fitted["zoom"]
	scroll_offset = fitted["scroll"]


## Zoom and scroll that show [param bounds] whole, with no box under the small map in the lower right corner. The circuit moves
## aside for it only when it has to, to the side where it stays larger.
static func fit_beside_map(boxes: Array[Rect2], bounds: Rect2, view: Vector2, map: Vector2, padding: Vector2, zooms: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var corner := Rect2(view - map - MAP_GAP, map + MAP_GAP)
	for room: Vector2 in [view, Vector2(view.x - corner.size.x, view.y), Vector2(view.x, view.y - corner.size.y)]:
		if room.x < view.x * 0.3 or room.y < view.y * 0.3:
			continue
		var across := (room / (bounds.size + padding).max(Vector2.ONE))
		var at: float = clampf(minf(across.x, across.y), zooms.x, zooms.y)
		var scroll: Vector2 = bounds.get_center() * at - room * 0.5
		var hides := func(box: Rect2) -> bool: return corner.intersects(Rect2(box.position * at - scroll, box.size * at))
		if map == Vector2.ZERO or not boxes.any(hides):
			if best.is_empty() or room == view or at > best["zoom"]:
				best = {"zoom": at, "scroll": scroll}
			if room == view:
				break
	if best.is_empty():
		var whole := view / (bounds.size + padding).max(Vector2.ONE)
		var at: float = clampf(minf(whole.x, whole.y), zooms.x, zooms.y)
		best = {"zoom": at, "scroll": bounds.get_center() * at - view * 0.5}
	return best


const MAP_GAP: Vector2 = Vector2(16.0, 16.0) ## Between the small map and the edge

## Sizes the built-in GraphEdit minimap to a fraction of the CircuitBuilder size,
## clamped to a usable minimum so it stays visible at small CB dimensions.
func _update_minimap_size_from_ratio() -> void:
	var ratio: Vector2 = Vector2(maxf(minimap_size_ratio.x, 0.0), maxf(minimap_size_ratio.y, 0.0))
	var target: Vector2 = size * ratio
	target.x = maxf(target.x, minimap_min_size.x)
	target.y = maxf(target.y, minimap_min_size.y)
	minimap_size = target

## Attempts initial layout fit, ignoring optional signal args.
func _attempt_initial_fit(_node: Node = null) -> void:
	if _initial_fit_done or _initial_fit_in_progress or !is_visible_in_tree() or _representing_region == null:
		return # setup() asks again once it has its circuit
	_initial_fit_in_progress = true
	if not _boxes_placed: # not before it is seen: the main one is set up while the connections are still loading
		_boxes_placed = true
		await _put_boxes_in_place()
	await _run_initial_fit_retries()
	_initial_fit_in_progress = false

## Try multiple frames until elements exist and size is ready.
func _run_initial_fit_retries() -> void:
	for _i in range(INITIAL_FIT_RETRY_MAX):
		if await _try_fit_once():
			_initial_fit_done = true
			return
		await get_tree().process_frame

## Returns true when we successfully fit content.
func _try_fit_once() -> bool:
	if size == Vector2.ZERO:
		return false
	var elements: Array[GraphElement] = []
	for child in get_children():
		if child is GraphElement and child != _line_layer:
			elements.append(child)
	if elements.is_empty():
		return false
	await _fit_circuit_to_viewport()
	return true

func request_initial_fit() -> void:
	_initial_fit_done = false
	call_deferred("_attempt_initial_fit")
#endregion
