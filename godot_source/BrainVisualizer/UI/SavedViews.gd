extends RefCounted
class_name SavedViews
## Which circuits stood open, how the window was split and where the cameras were, for every file. Kept on this computer, not in the genome.

const SECTION := "views"


## Call while the brain of [param path] is still open.
static func remember(path: String) -> void:
	var split := BV.UI.get_node_or_null("CB_Holder") as TempSplit
	var root_view: UIView = BV.UI.root_UI_view
	if path == "" or split == null or root_view == null:
		return
	var views := {"split": split.current_state, "share": split._share, "share_vertical": split._share_vertical,
		"builder_shown": root_view.is_2d_pane_shown(), "open_3d": [], "open_2d": [], "front_3d": "", "front_2d": "", "cameras": {}, "core": UI_BrainMonitor_CorePlates.added()}
	for tabs in root_view.get_recursive_UITabContainer_children():
		for tab in tabs.get_children():
			var kind := "3d" if tab is UI_BrainMonitor_3DScene else ("2d" if tab is CircuitBuilder else "")
			if kind == "" or tab.is_queued_for_deletion() or tab.representing_region == null:
				continue
			var id := String(tab.representing_region.region_ID)
			views["open_" + kind].append(id)
			if tabs.get_current_tab_control() == tab:
				views["front_" + kind] = id
			if kind == "3d":
				_remember_camera(tab, id, views["cameras"])
	_remember_camera(BV.UI.temp_root_bm, "main", views["cameras"])
	UserLayout.write(SECTION, _key(path), views)


## Returns false when nothing is known about [param path]. Circuits that are gone are left out.
static func restore(path: String) -> bool:
	var known: Variant = UserLayout.read(SECTION, _key(path), null) if path != "" else null
	var split := BV.UI.get_node_or_null("CB_Holder") as TempSplit
	if not (known is Dictionary) or split == null or BV.UI.root_UI_view == null:
		return false
	var views: Dictionary = known
	UI_BrainMonitor_CorePlates.restore(views.get("core", []))
	var circuits: Dictionary = FeagiCore.feagi_local_cache.brain_regions.available_brain_regions
	var opened := {}
	for kind: String in ["2d", "3d"]:
		var front := String(views["front_" + kind])
		var ids: Array = views["open_" + kind].duplicate()
		if front in ids:
			ids.append(front) # opening it once more brings it to the front
		for i in ids.size():
			var id: String = ids[i]
			var circuit: BrainRegion = circuits.get(StringName(id), null)
			if circuit == null:
				continue
			if i > 0:
				await BV.get_tree().process_frame # an open tab is only found once it knows its circuit
			if kind == "3d":
				opened[id] = BV.UI.views.open_circuit_in_3d(circuit)
			else:
				BV.UI.views.open_circuit_in_2d(circuit)
	var state: int = views["split"]
	split._share = views["share"]
	split._share_vertical = views["share_vertical"]
	BV.UI.root_UI_view.show_2d_pane(views["builder_shown"])
	if opened.is_empty() and not views["builder_shown"]:
		state = TempSplit.STATES.CB_CLOSED # what stood there is gone
	BV.UI.views.show_split(state)
	for wait in 30: # the views get their sizes and put everything in frame first
		await BV.get_tree().process_frame
	if views["cameras"].has("main"):
		_place_camera(BV.UI.temp_root_bm, views["cameras"]["main"])
	elif BV.UI.temp_root_bm != null: # everything was in frame. The camera still stands where the last brain was
		await BV.UI.temp_root_bm.framing.frame_all()
	for id: String in opened:
		_place_camera(opened[id], views["cameras"].get(id))
	return true


static func _key(path: String) -> String:
	return path.simplify_path().to_lower().md5_text()


static func _remember_camera(view: UI_BrainMonitor_3DScene, id: String, cameras: Dictionary) -> void:
	if view != null and view._pancake_cam != null and not view._pancake_cam.transform.is_equal_approx(view.framing.framed_as): # else everything is put in frame, which fits any window
		cameras[id] = view._pancake_cam.transform


static func _place_camera(view: Variant, place: Variant) -> void:
	if place is Transform3D and is_instance_valid(view) and view._pancake_cam != null:
		view._pancake_cam.transform = place
