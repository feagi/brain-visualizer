extends UIPart
class_name AreaNews
## Messages about areas and connection rules that came, changed or went.


const AREA_NEWS_DELAY_SEC: float = 0.4
const NEW_AREA_MS: int = 3000
var _area_news: Dictionary = {} ## What happened -> {area id: name}, until it is shown
var _area_added_at: Dictionary = {} ## Area id -> msec
var area_news_paused: bool = false ## While BV tidies up after FEAGI, which is not the user's doing
var _removed_objects: Array = []


## One message for everything that happens together. FEAGI follows each new area with an update, which is not news.
func _queue_area_news(what: StringName, area: AbstractCorticalArea) -> void:
	if what == &"addition":
		_area_added_at[area.cortical_ID] = Time.get_ticks_msec()
		if area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY and area.current_parent_region != null and area.current_parent_region.is_root_region() and not ui.undo.position_history_busy:
			ui._notification_system.add_notification("%s is in the list on the left. The main view does not draw memory areas." % area.friendly_name)
	if ui.undo.position_history_busy or area_news_paused: # "Undid ..." says it
		return
	if what == &"update" and ui._window_manager.has_open_edits_on_the_way(): # the properties panel already shows it
		return
	if what == &"update" and Time.get_ticks_msec() - int(_area_added_at.get(area.cortical_ID, -NEW_AREA_MS)) < NEW_AREA_MS:
		return
	if _area_news.is_empty():
		get_tree().create_timer(AREA_NEWS_DELAY_SEC).timeout.connect(_show_area_news)
	if what == &"removal": # what happened to it before is no longer news
		for earlier: Dictionary in _area_news.values():
			earlier.erase(area.cortical_ID)
	(_area_news.get_or_add(what, {}) as Dictionary)[area.cortical_ID] = area.friendly_name


func _show_area_news() -> void:
	var news := _area_news
	_area_news = {}
	for what in news:
		var names: Array = (news[what] as Dictionary).values()
		if names.is_empty():
			continue
		var verb: String = {&"addition": "Added", &"update": "Changed", &"removal": "Deleted"}[what]
		var what_it_is: String = names[0] if names.size() == 1 else "%d areas" % names.size()
		var classifier: String = _classifier_made_of(names)
		ui._notification_system.add_notification("%s %s." % [verb, what_it_is if classifier.is_empty() else "classifier " + classifier])


## A classifier comes and goes as several areas that all carry its name. Empty if [param names] are not one.
static func _classifier_made_of(names: Array) -> String:
	for area_name: Variant in names:
		if String(area_name).ends_with("_sample_mem"):
			var title := String(area_name).trim_suffix("_sample_mem")
			if names.size() > 1 and names.all(func(other: Variant) -> bool: return String(other).begins_with(title)):
				return title
	return ""


## Windows, tabs and moves that are about something deleted would otherwise stay open and act on nothing.
func on_genome_object_removed(object: GenomeObject) -> void:
	if _removed_objects.is_empty():
		_let_go_of_removed_objects.call_deferred()
	_removed_objects.append(object)


func _let_go_of_removed_objects() -> void:
	var gone := _removed_objects
	_removed_objects = []
	ui._selection_system.drop_removed(gone)
	for brain_monitor in ui.views.find_all_brain_monitors_in_scene_tree():
		brain_monitor.transforms.cancel_if_moving_any_of(gone)
	ui._window_manager.close_windows_about(gone)
	if ui._root_UI_view != null and gone.any(func(object: GenomeObject) -> bool: return object is BrainRegion):
		ui._root_UI_view.close_views_absent_from_genome()
		ui.views.collapse_split_if_region_tabs_empty()


## Brings areas the user just made into view, unless they are there already.
func show_new_areas(ids: Array) -> void:
	if ui.undo.position_history_busy:
		return
	await get_tree().create_timer(0.2).timeout
	var view := ui.views.get_active_brain_monitor()
	if view == null:
		return
	for id in ids:
		var area: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(StringName(id), null)
		var viz := view.get_cortical_area_visualization(String(id))
		if area == null or viz == null or view.framing.shows_area(viz):
			continue
		if view.is_inside_tree() and FeagiCore.feagi_local_cache.brain_regions.available_brain_regions.size() > 1 and view == ui.temp_root_bm:
			if area.current_parent_region != null and not area.current_parent_region.is_root_region():
				view.framing.focus_on_brain_region(area.current_parent_region) # one small area alone says nothing about where it is
			else:
				view.framing.focus_on_cortical_area(area)
		else:
			view.framing.frame_all()
		return


## To prevent spam, some signals are first validated to ensure they aren't being spammed

## Not while a brain is being opened, and not during undo, which has a message of its own.
func _tells_about_changes() -> bool:
	return FeagiCore.genome_load_state == FeagiCore.GENOME_LOAD_STATE.GENOME_READY and ui.genome_history.is_accepting() \
		and not FeagiCore.feagi_local_cache.is_replacing and not FeagiCore.feagi_local_cache.is_clearing


## Signal proxy for notifications, adds check to ensure genome is loaded (to avoid call spam when loading genome)
func proxy_notification_cortical_area_added(cortical_area: AbstractCorticalArea) -> void:
	if not _tells_about_changes():
		return
	_queue_area_news(&"addition", cortical_area)
	
	


## Signal proxy for notifications, adds check to ensure genome is loaded (to avoid call spam when loading genome)
## Also refreshes visualization when properties are updated
func proxy_notification_cortical_area_updated(cortical_area: AbstractCorticalArea) -> void:
	if FeagiCore.genome_load_state != FeagiCore.GENOME_LOAD_STATE.GENOME_READY:
		return
	if FeagiCore.feagi_local_cache.cortical_areas.suppress_update_notifications:
		return
	
	
	# CRITICAL FIX (similar to clone coordinate fix): Force-trigger dimension update signal
	# to refresh renderer even if dimensions haven't changed. This ensures visualization
	# stays in sync after property updates (e.g., firing threshold changes).
	# The renderer is connected to dimensions_3D_updated signal and will refresh all visuals.
	var current_dims = cortical_area.dimensions_3D
	cortical_area.dimensions_3D_updated.emit(current_dims)
	
	# Also refresh granularity-specific visuals
	cortical_area.BV_refresh_renderer_visuals()
	
	if _tells_about_changes():
		_queue_area_news(&"update", cortical_area)
	
	


## Signal proxy for notifications, adds check to ensure genome is loaded (to avoid call spam when loading genome)
func proxy_notification_cortical_area_removed(cortical_area: AbstractCorticalArea) -> void:
	if not _tells_about_changes():
		return
	_queue_area_news(&"removal", cortical_area)
	


## Signal proxy for notifications, adds check to ensure genome is loaded (to avoid call spam when loading genome)
func proxy_notification_morphology_added(morphology: BaseMorphology) -> void:
	if not _tells_about_changes():
		return
	ui._notification_system.add_notification("Added the rule %s." % morphology.name)


## Signal proxy for notifications, adds check to ensure genome is loaded (to avoid call spam when loading genome)
func proxy_notification_morphology_removed(morphology: BaseMorphology) -> void:
	if not _tells_about_changes():
		return
	ui._notification_system.add_notification("Removed the rule %s." % morphology.name)
