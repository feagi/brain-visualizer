extends PanelContainer
class_name UIView

const PREFAB_UI_VIEW: PackedScene = preload("res://BrainVisualizer/UI/UIView/UIView.tscn")
const PREFAB_UI_TAB_CONTAINER: PackedScene = preload("res://BrainVisualizer/UI/UIView/UITabContainer/UITabContainer.tscn")

enum MODE {
	SPLIT,
	TAB
}

## Region split: circuit builder (primary) 40%, brain monitor tabs (secondary) 60%.
## Godot sizes two expanded children by stretch ratio; 2:3 is 40:60.
const REGION_SPLIT_CIRCUIT_BUILDER_STRETCH: float = 2.0
const REGION_SPLIT_BRAIN_MONITOR_STRETCH: float = 3.0

var mode: MODE: ## Is this [UIView] acting as a split container holding 2 [UIView]s or holding a tab container?
	get: return _mode

var _is_root_view: bool = false
var _mode: MODE
var _split_container: SplitContainer
var _primary_container: MarginContainer
var _secondary_container: MarginContainer


# Called when the node enters the scene tree for the first time.
func _ready():
	_split_container = $SplitContainer
	_primary_container = $SplitContainer/Primary
	_secondary_container = $SplitContainer/Secondary

## Only called for the root view [UIView] by [UIManager]. NOTE: NOTHING TO DO WITH BRAIN REGIONS
func set_this_as_root_view() -> void: 
	_is_root_view = true

func setup_as_single_tab(tabs: Array[Control]) -> void:
	_mode = MODE.TAB
	_secondary_container.visible = false
	_split_container.collapsed = true
	var new_tab: UITabContainer = PREFAB_UI_TAB_CONTAINER.instantiate()
	_primary_container.add_child(new_tab)
	new_tab.setup(tabs)
	new_tab.requested_view_region_as_CB.connect(show_or_create_CB_of_region)
	new_tab.requested_view_region_as_BM.connect(show_or_create_BM_of_region)

## Sets up the UIView as a split view with secondary container visible.
## The primary pane holds Circuit Builder (2D) and stays hidden until asked for, see [method show_2d_pane].
## The secondary pane holds the Brain Monitor (3D) tabs.
func setup_as_split() -> void:
	_mode = MODE.SPLIT
	_primary_container.size_flags_stretch_ratio = REGION_SPLIT_CIRCUIT_BUILDER_STRETCH
	_secondary_container.size_flags_stretch_ratio = REGION_SPLIT_BRAIN_MONITOR_STRETCH
	_secondary_container.visible = true
	_split_container.collapsed = false
	_split_container.dragger_visibility = SplitContainer.DRAGGER_VISIBLE
	
	var first_tabs := _get_primary_child() as UITabContainer
	if first_tabs != null and not first_tabs.all_tabs_removed.is_connected(_on_last_2d_tab_closed):
		first_tabs.all_tabs_removed.connect(_on_last_2d_tab_closed)
	
	# Create a new tab container for the secondary view if it doesn't exist
	if _secondary_container.get_child_count() == 0:
		var secondary_tab: UITabContainer = PREFAB_UI_TAB_CONTAINER.instantiate()
		_secondary_container.add_child(secondary_tab)
		secondary_tab.requested_view_region_as_CB.connect(show_or_create_CB_of_region)
		secondary_tab.requested_view_region_as_BM.connect(show_or_create_BM_of_region)
		secondary_tab.all_tabs_removed.connect(_on_last_3d_tab_closed)
		secondary_tab.child_order_changed.connect(_show_3d_pane_with_tabs)


## Shows or hides the 2D pane of a split view. Without it the 3D tabs get the whole width, and a hidden Circuit Builder costs nothing to draw.
func show_2d_pane(shown: bool) -> void:
	_primary_container.visible = shown or _mode != MODE.SPLIT
	_show_3d_pane_with_tabs()


func is_2d_pane_shown() -> bool:
	return _primary_container.visible


func has_3d_tabs() -> bool:
	var tabs := get_secondary_tab_container()
	return tabs != null and tabs.get_tab_count() > 0


## Without tabs the 3D pane is only an empty dark area. The 2D pane gets the whole space.
func _show_3d_pane_with_tabs() -> void:
	if _mode == MODE.SPLIT and is_inside_tree() and not is_queued_for_deletion():
		_secondary_container.visible = has_3d_tabs() or not is_2d_pane_shown()


## With the 2D pane hidden nothing would be left to see.
func _on_last_3d_tab_closed() -> void:
	if not is_2d_pane_shown() and BV.UI != null:
		BV.UI.views.close_split_view()

## Its last 2D tab was closed: an empty pane would only take space from the 3D tabs.
func _on_last_2d_tab_closed() -> void:
	if has_3d_tabs():
		show_2d_pane(false)
	elif BV.UI != null:
		BV.UI.views.close_split_view()


## A 2D pane that comes back after its tabs were closed starts with the main circuit again.
func fill_empty_2d_pane() -> void:
	var tabs := _get_primary_child() as UITabContainer
	var root: BrainRegion = FeagiCore.feagi_local_cache.brain_regions.get_root_region() if FeagiCore.feagi_local_cache != null else null
	if _mode == MODE.SPLIT and tabs != null and tabs.get_tab_count() == 0 and root != null:
		tabs.spawn_CB_of_region(root)


## Gets the secondary tab container (for brain monitor tabs in split view)
func get_secondary_tab_container() -> UITabContainer:
	if _mode != MODE.SPLIT or _secondary_container.get_child_count() == 0:
		return null
	return _secondary_container.get_child(0) as UITabContainer

## Searches from the root [UIView] for a CB of the given region. If one is found, brings it to the top. Otherwise, creates one in the given [UITabContainer]
func show_or_create_CB_of_region(region: BrainRegion, UI_tab_to_create_in: UITabContainer) -> void:
	if GenomeClassifier.region_hides_interior(region):
		if BV.NOTIF != null:
			BV.NOTIF.add_notification(GenomeClassifier.INTEGRATED_CIRCUIT_INTERNALS_TOOLTIP)
		return
	get_root_UIView().show_2d_pane(true)
	var UI_tab: UITabContainer = get_root_UIView().return_UITabContainer_holding_CB_of_given_region(region)
	if UI_tab != null:
		UI_tab.bring_existing_region_CB_to_top(region)
		return
	## Region doesn't exist as a CB anywhere, create one
	UI_tab_to_create_in.spawn_CB_of_region(region)

## Searches from the root [UIView] for a BM of the given region. If one is found, brings it to the top. Otherwise, creates one in the given [UITabContainer].
func show_or_create_BM_of_region(region: BrainRegion, UI_tab_to_create_in: UITabContainer) -> UI_BrainMonitor_3DScene:
	if GenomeClassifier.region_hides_interior(region):
		if BV.NOTIF != null:
			BV.NOTIF.add_notification(GenomeClassifier.INTEGRATED_CIRCUIT_INTERNALS_TOOLTIP)
		return null
	var UI_tab: UITabContainer = get_root_UIView().return_UITabContainer_holding_BM_of_given_region(region)
	if UI_tab != null:
		UI_tab.bring_existing_region_BM_to_top(region)
		return UI_tab.return_BM_of_region(region)
	## Region doesn't exist as a BM anywhere, create one
	return UI_tab_to_create_in.show_BM_of_region(region)

## Closes all non-root [BrainRegion] views
func close_all_non_root_brain_region_views() -> void:
	var all_tab_containers: Array[UITabContainer] = get_recursive_UITabContainer_children()
	for tab_container in all_tab_containers:
		tab_container.close_all_nonroot_views()


## Closes Circuit Builder / Brain Monitor tabs whose region is not in the newly loaded genome.
func close_views_absent_from_genome() -> int:
	var closed: int = 0
	var all_tab_containers: Array[UITabContainer] = get_recursive_UITabContainer_children()
	for tab_container in all_tab_containers:
		closed += tab_container.close_views_absent_from_genome()
	return closed

func reset():
	for child in _primary_container.get_children():
		child.queue_free()
	for child in _secondary_container.get_children():
		child.queue_free()


#region Queries

## Searches recursively downwards all [UITabContainer]s for one that contains a CB of the given region and returns it. If none found returns null
func return_UITabContainer_holding_CB_of_given_region(region: BrainRegion) -> UITabContainer:
	var all_tab_containers: Array[UITabContainer] = get_recursive_UITabContainer_children()
	for tab_container in all_tab_containers:
		if tab_container.does_contain_CB_of_region(region):
			return tab_container
	return null

## Searches recursively downwards all [UITabContainer]s for one that contains a BM of the given region and returns it. If none found returns null
func return_UITabContainer_holding_BM_of_given_region(region: BrainRegion) -> UITabContainer:
	var all_tab_containers: Array[UITabContainer] = get_recursive_UITabContainer_children()
	for tab_container in all_tab_containers:
		if tab_container.does_contain_BM_of_region(region):
			return tab_container
	return null

## Gets the [UIView] holding this one, returns null if this is the root
func get_parent_UIView() -> UIView:
	if _is_root_view:
		return null # The root cannot have a parent by definition
	return (get_parent().get_parent().get_parent() as UIView) # self -> margin -> split -> UIView

## Searches upward and returns the root UIView
func get_root_UIView() -> UIView:
	if _is_root_view:
		return self
	return get_parent_UIView().get_root_UIView()

## Gets all the [UITabContainer]s from this UIView and the ones under it
func get_recursive_UITabContainer_children(appending_search: Array[UITabContainer] = []) -> Array[UITabContainer]:
	var output: Array[UITabContainer] = appending_search
	if _mode == MODE.TAB:
		var primary_child = _get_primary_child()
		if primary_child and primary_child is UITabContainer:
			output.append(primary_child as UITabContainer)
		return output
	# this is a split view, handle both primary and secondary containers
	var primary_child = _get_primary_child()
	if primary_child:
		if primary_child is UITabContainer:
			# Direct tab container, add it to output
			output.append(primary_child as UITabContainer)
		elif primary_child is UIView:
			# Nested UIView, recursively get its tab containers
			var nested_containers = (primary_child as UIView).get_recursive_UITabContainer_children()
			output.append_array(nested_containers)
	
	var secondary_child = _get_secondary_child()
	if secondary_child:
		if secondary_child is UITabContainer:
			output.append(secondary_child as UITabContainer)
		elif secondary_child is UIView:
			var nested_secondary = (secondary_child as UIView).get_recursive_UITabContainer_children()
			output.append_array(nested_secondary)
	
	return output

#endregion

func _get_primary_child() -> Control: # can be a [UITabContainer] or another [UIView]
	if _primary_container.get_child_count() == 0:
		return null
	return _primary_container.get_child(0)

func _get_secondary_child() -> Control: # can be a [UITabContainer] or another [UIView]
	if _secondary_container.get_child_count() == 0:
		return null
	return _secondary_container.get_child(0)
