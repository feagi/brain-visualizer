extends RefCounted
class_name SavedViews
## Where the camera of the main view stood, how the window is split and which core areas are shown, for every file. Kept on this
## computer, not in the genome. Circuits do not open again by themselves: a project opens on the main view alone.

const SECTION := "views"


## Call while the brain of [param path] is still open.
static func remember(path: String) -> void:
	var split := BV.UI.get_node_or_null("CB_Holder") as TempSplit
	if path == "" or split == null:
		return
	var views := {"share": split._share, "share_vertical": split._share_vertical, "cameras": {}, "core": UI_BrainMonitor_CorePlates.added()}
	_remember_camera(BV.UI.temp_root_bm, "main", views["cameras"])
	UserLayout.write(SECTION, _key(path), views)


## Returns false when nothing is known about [param path].
static func restore(path: String) -> bool:
	var known: Variant = UserLayout.read(SECTION, _key(path), null) if path != "" else null
	var split := BV.UI.get_node_or_null("CB_Holder") as TempSplit
	if not (known is Dictionary) or split == null:
		return false
	var views: Dictionary = known
	UI_BrainMonitor_CorePlates.restore(views.get("core", []))
	split._share = views["share"]
	split._share_vertical = views["share_vertical"]
	for wait in 30: # the view gets its size and puts everything in frame first
		await BV.get_tree().process_frame
	if views["cameras"].has("main"):
		_place_camera(BV.UI.temp_root_bm, views["cameras"]["main"])
	elif BV.UI.temp_root_bm != null: # everything was in frame. The camera still stands where the last brain was
		await BV.UI.temp_root_bm.framing.frame_all()
	return true


static func _key(path: String) -> String:
	return path.simplify_path().to_lower().md5_text()


static func _remember_camera(view: UI_BrainMonitor_3DScene, id: String, cameras: Dictionary) -> void:
	if view != null and view._pancake_cam != null and not view._pancake_cam.transform.is_equal_approx(view.framing.framed_as): # else everything is put in frame, which fits any window
		cameras[id] = view._pancake_cam.transform


static func _place_camera(view: Variant, place: Variant) -> void:
	if place is Transform3D and is_instance_valid(view) and view._pancake_cam != null:
		view._pancake_cam.transform = place
