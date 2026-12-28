extends PanelContainer
class_name Explorer
## The left side of the workspace: the genome as a tree, with a search field on top. Connectivity rules are under Edit.
## Click selects, double-click goes there, right-click opens the quick menu.
## A name followed by three numbers finds a neuron: "MF_Mat 3 58 0".

const Catalog = preload("res://BrainVisualizer/UI/Windows/GlobalSearch/GlobalSearchCatalog.gd")
const ModulatorEffect = preload("res://BrainVisualizer/UI/Windows/CreateModulator/ModulatorEffect.gd")
const IOPlatesLib = preload("res://addons/UI_BrainMonitor/IOPlates.gd")
const LOOK_FOR_CHANGES_SEC: float = 0.75
const ICON_PX: int = 10
const MAX_NEURON_ROWS: int = 50

var search: LineEdit
var tree: Tree
var show_only: OptionButton

## A modulator. BV keeps no list of them, so the tree asks FEAGI.
class Modulator extends RefCounted:
	var id: String
	var definition: Dictionary

var _modulators: Dictionary = {} # id -> definition
var _reading_modulators: bool = false
var _signature: int = 0
var _items: Dictionary = {} # object -> TreeItem
var _reveal_when_listed: bool = false
var _open: Dictionary = {} # key of a row the user unfolded -> true
var _icons: Dictionary = {} # kind -> Texture2D
var _areas: AreaFilter = AreaFilter.new()
var _nothing: Label
var _neuron_rows: Array[TreeItem] = []
var _taking_over: bool = false # the tree is being changed by code, not by the user


func _init() -> void:
	name = "Explorer"
	theme_type_variation = &"WorkspacePanel"
	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 6)
	add_child(margin)
	var column := VBoxContainer.new()
	margin.add_child(column)
	search = LineEdit.new()
	search.name = "Search"
	search.placeholder_text = "Search"
	search.tooltip_text = "Search areas, circuits, modulators and classifiers (Ctrl+F)\nFor a neuron, add its position: name X Y Z"
	search.clear_button_enabled = true
	search.text_changed.connect(func(_text: String) -> void: _filter())
	search.text_submitted.connect(func(_text: String) -> void: _go_to_first_match())
	search.gui_input.connect(_on_search_key)
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := HBoxContainer.new()
	column.add_child(row)
	row.add_child(search)
	show_only = OptionButton.new()
	show_only.name = "ShowOnly"
	show_only.focus_mode = Control.FOCUS_NONE # Space fires neurons
	show_only.tooltip_text = "Which areas to list"
	show_only.fit_to_longest_item = false # or the panel sticks out from under a window that it gave way to
	show_only.clip_text = true
	show_only.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	show_only.size_flags_stretch_ratio = 0.8
	for option in AreaFilter.NAMES.size():
		show_only.add_item(AreaFilter.NAMES[option])
		show_only.set_item_tooltip(option, AreaFilter.TOOLTIPS[option])
	show_only.item_selected.connect(func(_index: int) -> void: _filter())
	row.add_child(show_only)
	_nothing = Label.new()
	_nothing.text = "No areas match"
	_nothing.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_nothing.add_theme_color_override("font_color", UIColors.TEXT_FAINT)
	_nothing.visible = false
	column.add_child(_nothing)
	tree = Tree.new()
	tree.gui_input.connect(_leave_home_to_view)
	tree.name = "Tree"
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree.hide_root = true
	tree.select_mode = Tree.SELECT_MULTI
	tree.allow_rmb_select = true
	tree.allow_search = false
	tree.multi_selected.connect(func(_item: TreeItem, _column: int, _selected: bool) -> void: _queue_selection())
	tree.item_collapsed.connect(_on_folded)
	tree.item_activated.connect(func() -> void: _go_to(tree.get_selected()))
	tree.item_mouse_selected.connect(_on_mouse_selected)
	column.add_child(tree)


func _ready() -> void:
	BV.UI.selection_system.highlighted_objects_changed.connect(func(_objects: Array[GenomeObject]) -> void: _queue_show_selection())
	var watch := Timer.new() # the cache has no single signal for "something was added, moved, renamed or removed"
	watch.wait_time = LOOK_FOR_CHANGES_SEC
	watch.autostart = true
	watch.timeout.connect(_rebuild_if_changed)
	add_child(watch)
	var live := Timer.new() # what fires changes all the time
	live.wait_time = AreaFilter.SAMPLE_SEC
	live.autostart = true
	live.timeout.connect(func() -> void:
		if _areas.sample(show_only.selected):
			_filter(true))
	add_child(live)
	FeagiCore.requests.modulators.modulators_changed.connect(read_modulators)
	search.focus_entered.connect(read_modulators) # another program may have added one
	tree.mouse_entered.connect(read_modulators)
	tree.set_drag_forwarding(_drag_rows, _can_drop_rows, _drop_rows)
	_rebuild_if_changed()


func _process(_delta: float) -> void:
	_areas.watch(show_only.selected)


func focus_search() -> void:
	search.grab_focus()
	search.edit() # after Enter the field has the focus but takes no letters
	search.select_all()


## The row of an area, circuit, modulator or classifier. Null when it has none.
func item_of(object: Object) -> TreeItem:
	return _items.get(object, null) as TreeItem


#region Building

func read_modulators() -> void:
	if _reading_modulators or not FeagiCore.can_interact_with_feagi():
		return
	_reading_modulators = true
	var response: FeagiRequestOutput = await FeagiCore.requests.modulators.list_modulators()
	_reading_modulators = false
	if response == null or response.has_errored:
		return
	var all := response.decode_response_as_dict()
	var found := {}
	for id: Variant in all:
		if all[id] is Dictionary:
			found[str(id)] = all[id]
	if found != _modulators:
		_modulators = found
		_rebuild_if_changed()


func _rebuild_if_changed() -> void:
	var root := FeagiCore.feagi_local_cache.brain_regions.get_root_region()
	var seen: Array = []
	if root != null:
		_describe(root, seen)
		seen.append(_modulators)
	var now := hash(seen)
	if now == _signature:
		return
	_signature = now
	_build(root)
	read_modulators()


func _describe(region: BrainRegion, into: Array) -> void:
	into.append(region.region_ID)
	into.append(region.friendly_name)
	for area: AbstractCorticalArea in _areas_shown_in(region):
		into.append(area.get_instance_id())
		into.append(area.friendly_name)
		into.append(_is_put_away(area))
	for classifier: GenomeClassifier in region.contained_classifiers:
		into.append(classifier.get_instance_id())
		into.append(classifier.friendly_name)
	for child: BrainRegion in region.contained_regions:
		_describe(child, into)
	into.append(null)


func _build(root: BrainRegion) -> void:
	var scrolled := tree.get_scroll()
	_taking_over = true
	tree.clear()
	_items.clear()
	_neuron_rows.clear()
	var top := tree.create_item()
	if root != null:
		_add_contents(root, top)
		if not _modulators.is_empty():
			var group := _add_group("Modulators", top)
			var ids := _modulators.keys()
			ids.sort_custom(func(a: String, b: String) -> bool: return a.naturalnocasecmp_to(b) < 0)
			for id: String in ids:
				var modulator := Modulator.new()
				modulator.id = id
				modulator.definition = _modulators[id]
				var type := ModulatorEffect.list_type_label(str(modulator.definition.get("type", "")), float(modulator.definition.get("magnitude_percent", 0)))
				var row := _add_row(modulator, "%s (%s)" % [id, type], Catalog.KIND_MODULATOR, group)
				var trigger: AbstractCorticalArea = _unused_trigger(root, String(modulator.definition.get("driver_cortical_id", "")))
				if trigger != null:
					_add_row(trigger, String(trigger.friendly_name), Catalog.kind_for_cortical_type(trigger.cortical_type), row)
	_taking_over = false
	_filter()
	var unfold := _reveal_when_listed
	_show_selection(unfold)
	if scrolled.y > 0 and not unfold:
		tree.set_deferred("scroll_vertical", scrolled.y)


## An input or output that no agent owns is listed where it stands: in the circuit it is connected to.
static func _areas_shown_in(region: BrainRegion) -> Array[AbstractCorticalArea]:
	if region.is_root_region():
		return region.contained_cortical_areas.filter(func(area: AbstractCorticalArea) -> bool: return IOPlatesLib.circuit_of_area(area.cortical_ID) == &"")
	return region.contained_cortical_areas + IOPlatesLib.areas_standing_in(region.region_ID)


## Circuits first, then areas. In the root the areas are the robot's inputs and outputs and the core areas, each in a group.
func _add_contents(region: BrainRegion, parent: TreeItem) -> void:
	var circuits := region.contained_regions.duplicate()
	circuits.sort_custom(_by_name)
	for circuit: BrainRegion in circuits:
		_add_contents(circuit, _add_row(circuit, String(circuit.friendly_name), Catalog.KIND_CIRCUIT, parent, String(circuit.region_ID)))
	var classifiers := region.contained_classifiers.duplicate()
	classifiers.sort_custom(_by_name)
	for classifier: GenomeClassifier in classifiers:
		_add_row(classifier, String(classifier.friendly_name), Catalog.KIND_CLASSIFIER, parent)
	var areas := _areas_shown_in(region)
	if region.is_root_region(): # a trigger area that no circuit uses is listed under its modulator
		var triggers: Array = _modulators.values().map(func(definition: Variant) -> String: return String(definition.get("driver_cortical_id", "")) if definition is Dictionary else "")
		areas = areas.filter(func(area: AbstractCorticalArea) -> bool: return String(area.cortical_ID) not in triggers)
	areas.sort_custom(_by_name)
	var groups := {}
	if region.is_root_region():
		for group: Array in [["Inputs", Catalog.KIND_IPU], ["Outputs", Catalog.KIND_OPU], ["Core", Catalog.KIND_CORE]]:
			if areas.any(func(area: AbstractCorticalArea) -> bool: return Catalog.kind_for_cortical_type(area.cortical_type) == group[1]):
				groups[group[1]] = _add_group(group[0], parent)
	for area: AbstractCorticalArea in areas:
		var kind := Catalog.kind_for_cortical_type(area.cortical_type)
		_add_row(area, String(area.friendly_name), kind, groups.get(kind, parent))


func _unused_trigger(root: BrainRegion, cortical_id: String) -> AbstractCorticalArea:
	for area: AbstractCorticalArea in _areas_shown_in(root):
		if String(area.cortical_ID) == cortical_id:
			return area
	return null


func _add_group(title: String, parent: TreeItem) -> TreeItem:
	var item := tree.create_item(parent)
	item.set_text(0, title)
	item.set_selectable(0, false)
	item.set_custom_color(0, UIColors.TEXT_FAINT)
	item.set_meta(&"key", title)
	item.collapsed = not _open.has(title)
	return item


func _add_row(object: Object, title: String, kind: StringName, parent: TreeItem, key: String = "") -> TreeItem:
	var item := tree.create_item(parent)
	item.set_text(0, title)
	item.set_icon(0, _icon(kind))
	item.set_tooltip_text(0, "%s (%s)" % [title, Catalog.kind_title(kind)])
	item.set_metadata(0, object)
	item.set_meta(&"kind", kind)
	if not key.is_empty():
		item.set_meta(&"key", key)
		item.collapsed = not _open.has(key)
	_items[object] = item
	return item


static func _by_name(a: Object, b: Object) -> bool:
	return String(a.friendly_name).naturalnocasecmp_to(String(b.friendly_name)) < 0


## A filled square in the color of the kind. A circuit is a frame, because it holds things. Inputs and outputs are arrows into
## and out of a bar.
func _icon(kind: StringName) -> Texture2D:
	if not _icons.has(kind):
		var side := roundi(ICON_PX * BV.UI.theming.loaded_theme_scale.x)
		var image := Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
		if kind == Catalog.KIND_CIRCUIT:
			var line := maxi(1, side / 7)
			image.fill(UIColors.TEXT_DIM)
			image.fill_rect(Rect2i(line, line, side - 2 * line, side - 2 * line), UIColors.CLEAR)
		elif kind == Catalog.KIND_IPU or kind == Catalog.KIND_OPU:
			_draw_io_icon(image, kind == Catalog.KIND_IPU)
		else:
			var plain: bool = kind == Catalog.KIND_AREA or kind == Catalog.KIND_INTERCONNECT or kind == Catalog.KIND_CORE
			image.fill(UIColors.TEXT_FAINT if plain else Catalog.kind_chip_color(kind).lightened(0.2))
		_icons[kind] = ImageTexture.create_from_image(image)
	return _icons[kind]


## After a click on the list, Home still shows the whole brain instead of the first line of the list.
func _leave_home_to_view(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or key.keycode != KEY_HOME or key.get_modifiers_mask() != 0:
		return
	var view: UI_BrainMonitor_3DScene = BV.UI.views.get_active_brain_monitor()
	if view != null:
		tree.accept_event()
		view.framing.on_user_camera_reset_requested()


static func _draw_io_icon(image: Image, is_input: bool) -> void:
	var color := UI_BrainMonitor_SceneStyle.INPUT_TEXT_COLOR if is_input else UI_BrainMonitor_SceneStyle.OUTPUT_TEXT_COLOR
	for x in image.get_width():
		for y in image.get_height():
			var at := (Vector2(x, y) + Vector2(0.5, 0.5)) / image.get_width()
			var bar: float = absf(at.x - (0.92 if is_input else 0.08)) - 0.07
			var on := at - Vector2(0.0 if is_input else 0.22, 0.5) # the arrow is 0.78 long
			var shaft: float = maxf(absf(on.y) - 0.07, maxf(-on.x, on.x - 0.60))
			var head: float = maxf(absf(on.y) - (0.74 - on.x) * 0.95, 0.38 - on.x)
			var ink: float = clampf(0.5 - minf(bar, minf(shaft, head)) * image.get_width(), 0.0, 1.0)
			image.set_pixel(x, y, Color(color, ink))

#endregion

#region Search

## [param live] is true when only the firing changed: rows the user folded meanwhile then stay folded.
func _filter(live: bool = false) -> void:
	var typed := search.text.strip_edges().to_lower()
	var neuron := split_neuron(typed)
	_taking_over = true
	for row in _neuron_rows:
		if is_instance_valid(row):
			row.free()
	_neuron_rows.clear()
	var any := false
	if tree.get_root() != null:
		for child in tree.get_root().get_children():
			any = _filter_row(child, typed, neuron, live) or any
	_nothing.visible = not any and (not typed.is_empty() or show_only.selected != AreaFilter.SHOW.ALL)
	_taking_over = false


## A core area nothing uses. Search finds it.
static func _is_put_away(area: AbstractCorticalArea) -> bool:
	return area != null and AbstractCorticalArea.is_reserved_system_core_area(area.cortical_ID) and not UI_BrainMonitor_CorePlates.is_shown(area)


## True when the row or anything in it matches.
func _filter_row(item: TreeItem, typed: String, neuron: Dictionary, live: bool) -> bool:
	var inside := false
	for child in item.get_children():
		inside = _filter_row(child, typed, neuron, live) or inside
	var all := show_only.selected == AreaFilter.SHOW.ALL
	var area := item.get_metadata(0) as AbstractCorticalArea
	var own := typed.is_empty() or _matches(item, typed)
	if not own and area != null and not neuron.is_empty() and _matches(item, neuron["name"]):
		own = Rect2i(0, 0, area.dimensions_3D.x, area.dimensions_3D.y).has_point(Vector2i(neuron["at"].x, neuron["at"].y)) and neuron["at"].z < area.dimensions_3D.z
		if own and _neuron_rows.size() < MAX_NEURON_ROWS and (all or _areas.passes(area, show_only.selected)):
			_add_neuron_row(item, area, neuron["at"])
			inside = true
	if typed.is_empty() and _is_put_away(area):
		own = false
	if not all:
		own = own and area != null and _areas.passes(area, show_only.selected)
	var was_shown := item.visible
	item.visible = own or inside
	if item.has_meta(&"key") and not (live and was_shown):
		item.collapsed = not _open.has(item.get_meta(&"key")) if typed.is_empty() and all else not inside
	return item.visible


## "mf_mat 3, 58, 0" -> {name: "mf_mat", at: (3, 58, 0)}. Empty when [param typed] does not end with three numbers.
static func split_neuron(typed: String) -> Dictionary:
	var pattern := RegEx.create_from_string("^(.+?)[\\s,(]+(\\d{1,6})[\\s,]+(\\d{1,6})[\\s,]+(\\d{1,6})\\)?$")
	var found := pattern.search(typed)
	if found == null:
		return {}
	return {"name": found.get_string(1), "at": Vector3i(found.get_string(2).to_int(), found.get_string(3).to_int(), found.get_string(4).to_int())}


func _add_neuron_row(parent: TreeItem, area: AbstractCorticalArea, at: Vector3i) -> void:
	var row := tree.create_item(parent)
	row.set_text(0, "Neuron %d, %d, %d" % [at.x, at.y, at.z])
	row.set_tooltip_text(0, "Neuron %d, %d, %d in %s" % [at.x, at.y, at.z, area.friendly_name])
	row.set_metadata(0, area)
	row.set_meta(&"neuron", at)
	parent.collapsed = false
	_neuron_rows.append(row)


## Selects the neuron in the view in front, if that draws the area.
static func _select_neuron(area: AbstractCorticalArea, at: Vector3i) -> void:
	for view: UI_BrainMonitor_3DScene in [BV.UI.views.get_active_brain_monitor(), BV.UI.temp_root_bm]:
		if view != null and view.get_cortical_area_visualization(String(area.cortical_ID)) != null:
			view.select_only_neurons(area.cortical_ID, [at] as Array[Vector3i])
			return


static func _matches(item: TreeItem, needle: String) -> bool:
	return item.has_meta(&"kind") and Catalog.matches_entry({Catalog.KEY_LABEL: item.get_text(0), Catalog.KEY_KIND: item.get_meta(&"kind")}, needle)


func _first_match() -> TreeItem:
	var needle := search.text.strip_edges().to_lower()
	var item := tree.get_root()
	while item != null and not needle.is_empty():
		item = item.get_next_visible()
		if item != null and (item.has_meta(&"neuron") or _matches(item, needle)):
			return item
	return null


func _go_to_first_match() -> void:
	_go_to(_first_match())


## False when nothing was typed.
func clear_search() -> bool:
	if search.text.is_empty():
		return false
	search.clear()
	_filter()
	search.release_focus()
	return true


func _on_search_key(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed:
		return
	if key.keycode == KEY_ESCAPE:
		clear_search()
		search.release_focus()
		search.accept_event()
	elif key.keycode == KEY_DOWN:
		tree.grab_focus()
		var hit := _first_match() # not the circuit around it, or the next command would be about that
		if hit != null:
			tree.deselect_all()
			tree.set_selected(hit, 0)
			tree.scroll_to_item(hit)
		search.accept_event()

#endregion

#region Selection

func _on_folded(item: TreeItem) -> void:
	if _taking_over or not search.text.strip_edges().is_empty() or not item.has_meta(&"key"):
		return
	if item.collapsed:
		_open.erase(item.get_meta(&"key"))
	else:
		_open[item.get_meta(&"key")] = true


## The tree reports every row by itself.
func _queue_selection() -> void:
	if not _taking_over and not has_meta(&"selection_queued"):
		set_meta(&"selection_queued", true)
		_select_in_scene.call_deferred()


func _selected_objects() -> Array[GenomeObject]:
	var out: Array[GenomeObject] = []
	var item := tree.get_next_selected(null)
	while item != null:
		if item.get_metadata(0) is AbstractCorticalArea or item.get_metadata(0) is BrainRegion:
			out.append(item.get_metadata(0))
		item = tree.get_next_selected(item)
	return out


## Dragging rows onto a circuit moves them into it. Undo brings them back.
func _drag_rows(at: Vector2) -> Variant:
	var row := tree.get_item_at_position(at)
	var objects := _selected_objects()
	if row == null or not row.get_metadata(0) in objects:
		return null
	var hint := Label.new()
	hint.text = objects[0].friendly_name if objects.size() == 1 else "%d objects" % objects.size()
	tree.set_drag_preview(hint)
	tree.drop_mode_flags = Tree.DROP_MODE_ON_ITEM
	return {"genome_objects": objects}


func _can_drop_rows(at: Vector2, data: Variant) -> bool:
	return data is Dictionary and data.has("genome_objects") and can_move_into(_circuit_at(at), data["genome_objects"])


func _drop_rows(at: Vector2, data: Variant) -> void:
	var circuit := _circuit_at(at)
	for object: GenomeObject in data["genome_objects"]:
		if object is AbstractCorticalArea and not object.can_exist_in_subregion:
			BV.NOTIF.add_notification("%s can't be put in a circuit. It is shown with the circuit it is connected to." % object.friendly_name)
			return
	if can_move_into(circuit, data["genome_objects"]):
		FeagiCore.requests.circuits.move_objects_to_region(circuit, data["genome_objects"])


func _circuit_at(at: Vector2) -> BrainRegion:
	var row := tree.get_item_at_position(at)
	return row.get_metadata(0) as BrainRegion if row != null and row.get_metadata(0) is BrainRegion else null


## Not into itself, not into a circuit inside it, and not where everything already is.
static func can_move_into(circuit: BrainRegion, objects: Array) -> bool:
	if circuit == null or objects.is_empty() or GenomeClassifier.of_circuit(circuit) is GenomeClassifier:
		return false
	var around: BrainRegion = circuit
	while around != null:
		if around in objects:
			return false
		around = around.current_parent_region
	return objects.any(func(object: GenomeObject) -> bool: return object.current_parent_region != circuit)


func selected_modulator() -> Modulator:
	var row := tree.get_next_selected(null)
	return row.get_metadata(0) as Modulator if row != null and row.get_metadata(0) is Modulator else null


func _select_in_scene() -> void:
	remove_meta(&"selection_queued")
	var selection: SelectionSystem = BV.UI.selection_system
	var objects := _selected_objects()
	if selection.has_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT) or selection.has_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT_NEURON):
		if not objects.is_empty():
			selection.select_objects(SelectionSystem.SOURCE_CONTEXT.FROM_OBJECT_SELECTION_WINDOW, objects)
		return
	var picked := tree.get_next_selected(null)
	if picked != null and picked.has_meta(&"neuron"):
		_select_neuron(picked.get_metadata(0), picked.get_meta(&"neuron"))
	_taking_over = true
	for object in selection.get_highlighted():
		if not object in objects:
			selection.remove_from_highlighted(object)
	selection.add_many_to_highlighted(objects)
	_taking_over = false


func show_selection_again() -> void:
	_queue_show_selection()


func _queue_show_selection() -> void:
	if not _taking_over and not has_meta(&"show_queued"):
		set_meta(&"show_queued", true)
		(func() -> void:
			remove_meta(&"show_queued")
			_show_selection(true)).call_deferred()


## Marks what is selected elsewhere. [param reveal] unfolds and scrolls to a single object.
func _show_selection(reveal: bool) -> void:
	_taking_over = true
	tree.deselect_all()
	var objects := BV.UI.selection_system.get_highlighted()
	if reveal:
		_reveal_when_listed = objects.size() == 1 and item_of(objects[0]) == null # something new, selected before its row is made
	for object in objects:
		var item := item_of(object)
		if item == null or not _is_listed(item): # a click does not unselect a row that the search hides
			continue
		item.select(0)
		if reveal and objects.size() == 1 and item.visible:
			item.uncollapse_tree()
			var around := item.get_parent()
			while around != null: # stays unfolded when the list is made anew, after a rename for example
				if around.has_meta(&"key"):
					_open[around.get_meta(&"key")] = true
				around = around.get_parent()
			item.collapsed = object is BrainRegion and not _open.has(String((object as BrainRegion).region_ID))
			tree.scroll_to_item(item)
	_taking_over = false


static func _is_listed(item: TreeItem) -> bool:
	while item != null:
		if not item.visible:
			return false
		item = item.get_parent()
	return true


func _on_mouse_selected(_at: Vector2, button: int) -> void:
	if button == MOUSE_BUTTON_LEFT and BV.UI.selection_system.is_picking_for_a_window():
		_queue_selection() # a click on the only target takes it back, and that row was selected already
	if button == MOUSE_BUTTON_RIGHT:
		(func() -> void:
			var objects := _selected_objects()
			var row := tree.get_next_selected(null)
			if objects.is_empty() and row != null and row.get_metadata(0) is GenomeClassifier:
				objects.append(row.get_metadata(0))
			if row != null and row.get_metadata(0) is Modulator:
				edit_modulator_row()
			if not objects.is_empty():
				BV.UI.selection_system.select_objects(SelectionSystem.SOURCE_CONTEXT.FROM_OBJECT_SELECTION_WINDOW, objects)).call_deferred()


## Returns false when no modulator is selected in the list.
func edit_modulator_row() -> bool:
	if selected_modulator() == null:
		return false
	_go_to(tree.get_next_selected(null))
	return true


func _go_to(item: TreeItem) -> void:
	if item == null:
		return
	var object: Variant = item.get_metadata(0)
	if object is GenomeObject:
		object = GenomeClassifier.of_circuit(object)
	if object is Modulator:
		BV.WM.spawn_edit_modulator(object.id, object.definition)
	elif object is GenomeClassifier:
		BV.WM.spawn_edit_classifier(object)
	elif object is BrainRegion:
		BV.UI.views.open_circuit_in_3d(object)
	elif object is AbstractCorticalArea:
		var neuron: Variant = item.get_meta(&"neuron") if item.has_meta(&"neuron") else null # the row may be gone when the view is ready
		await BV.UI.views.focus_searched_cortical_area(object)
		if neuron != null:
			BV.UI.selection_system.select_objects(SelectionSystem.SOURCE_CONTEXT.FROM_OBJECT_SELECTION_WINDOW, [object] as Array[GenomeObject])
			_select_neuron(object, neuron)
	elif item.has_meta(&"key"):
		item.collapsed = not item.collapsed

#endregion
