extends BaseDraggableWindow
class_name WindowAddToRegion

const WINDOW_NAME: StringName = "add_to_region"

var _region_to_move_to: BrainRegion = null
var _objects_adding: Array[GenomeObject]
var _explorer: ScrollGenomeObjectSelector
var _region_label: Label
var _select: Button

func _ready():
	super()
	_explorer = _window_internals.get_node("ScrollGenomeObjectSelector")
	_region_label = _window_internals.get_node("Label")
	_select = _window_internals.get_node("HBoxContainer/Select")

func setup(adding: Array[GenomeObject], current_parent: BrainRegion) -> void:
	_setup_base_window(WINDOW_NAME)
	_objects_adding = adding
	var config: SelectGenomeObjectSettings = SelectGenomeObjectSettings.config_for_selecting_new_parent_region(current_parent, _objects_adding)
	_titlebar.title = "Move %s" % (adding[0].friendly_name if adding.size() == 1 else "%d Objects" % adding.size())
	_region_label.text = "It is in %s now. Pick where it goes." % current_parent.shown_name if adding.size() == 1 else "They are in %s now. Pick where they go." % current_parent.shown_name
	_explorer.setup_from_starting_region(config)
	for field: LineEdit in find_children("*", "LineEdit", true, false): # the filter: what is typed belongs there
		if field.is_visible_in_tree():
			field.grab_focus.call_deferred()
			break
	

func _region_selected(object: GenomeObject) -> void:
	if !object is BrainRegion:
		return
	
	var region: BrainRegion = (object as BrainRegion)
	_region_to_move_to = region
	_region_label.text = "Goes into %s" % region.shown_name
	_select.disabled = _objects_adding.all(func(adding: GenomeObject) -> bool: return adding.current_parent_region == region)
	if _select.disabled:
		_region_label.text = "Already in %s" % region.shown_name

func _add_region_pressed() -> void:
	var top_region: BrainRegion
	if len(_objects_adding) > 0:
		top_region = _objects_adding[0].current_parent_region
	else:
		top_region = FeagiCore.feagi_local_cache.brain_regions.get_root_region()
	SelectionActions.add_circuit(top_region, _objects_adding)
	close_window()

func _move_pressed() -> void:
	FeagiCore.requests.circuits.move_objects_to_region(_region_to_move_to, _objects_adding)
	close_window()
