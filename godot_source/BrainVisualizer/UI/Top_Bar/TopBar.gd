extends PanelContainer
class_name TopBar
## The menu bar: File, Edit, Add, View, Inspect and Help, then undo, redo and download, and the title of the brain.
## The menus show the shortcuts. [UIManager] and the 3D views handle the keys.

const CameraStandardView = preload("res://addons/UI_BrainMonitor/CameraStandardView.gd")
const ModulatorEffect = preload("res://BrainVisualizer/UI/Windows/CreateModulator/ModulatorEffect.gd")
const ICONS: String = "res://BrainVisualizer/UI/GenericResources/ButtonIcons/"
const NO_KEY: int = 0
const COMMAND: int = KEY_MASK_CMD_OR_CTRL
const SHIFT: int = KEY_MASK_SHIFT

## What the layout of the 3D view and the circuit tabs changes to.
signal request_UI_mode(mode: TempSplit.STATES)

var _only_in_circuit: Array[int] = [] ## rows of the Add menu
var _core_menu: PopupMenu ## the cores in the Add menu
var _menus: Dictionary = {} ## title -> PopupMenu
var _actions: Dictionary = {} ## PopupMenu -> Array of Callable, one for each row
var _file_buttons: Dictionary = {} ## "undo", "redo" and "save" -> Button
var _file_name: LineEdit
var _unsaved_mark: Label
var _changes: Button ## Changes in the genome's history that the user has not looked at
var _split_state: TempSplit.STATES = TempSplit.STATES.CB_CLOSED
var _split_before_builder: TempSplit.STATES = TempSplit.STATES.CB_CLOSED
var _has_brain: bool = false


func _init() -> void:
	theme_type_variation = &"WorkspaceBar"
	var row := HBoxContainer.new()
	row.name = "Row"
	add_child(row)
	for title: String in ["File", "Edit", "Add", "View", "Inspect", "Help"]:
		row.add_child(_make_menu(title))
	row.add_child(VSeparator.new())
	for action: String in ["undo", "redo", "save"]:
		var button := Button.new()
		button.name = action.capitalize() + "Button"
		button.theme_type_variation = &"FlatButton"
		button.focus_mode = Control.FOCUS_NONE
		button.expand_icon = true
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(button)
		_file_buttons[action] = button
	row.add_child(VSeparator.new())
	_file_name = LineEdit.new()
	_file_name.name = "FileName"
	_file_name.placeholder_text = "Untitled"
	_file_name.expand_to_text_length = true
	_file_name.select_all_on_focus = true
	_file_name.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_file_name.text_submitted.connect(func(_text: String) -> void: _file_name.release_focus())
	_file_name.focus_exited.connect(func() -> void:
		BV.UI.genome_saver.rename(_file_name.text)
		_show_file_name())
	_file_name.gui_input.connect(func(event: InputEvent) -> void:
		if event.is_action_pressed("ui_cancel"):
			_file_name.text = BV.UI.genome_saver.shown_title()
			_file_name.release_focus()
			_file_name.accept_event())
	row.add_child(_file_name)
	_unsaved_mark = Label.new()
	_unsaved_mark.name = "Unsaved"
	_unsaved_mark.text = "*"
	_unsaved_mark.tooltip_text = "Changes that are in no file yet"
	_unsaved_mark.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(_unsaved_mark)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(gap)
	_changes = Button.new()
	_changes.name = "Changes"
	_changes.theme_type_variation = &"FlatButton"
	_changes.focus_mode = Control.FOCUS_NONE
	_changes.visible = false
	row.add_child(_changes)


func _ready() -> void:
	var tooltips := CustomTopBarTooltipManager.new() # the quick menu shows its tooltips with this one
	tooltips.name = "CustomTooltipManager"
	add_child(tooltips)
	_fill_menus()
	_file_buttons["undo"].pressed.connect(func() -> void: BV.UI.undo.undo_or_redo(false))
	_file_buttons["redo"].pressed.connect(func() -> void: BV.UI.undo.undo_or_redo(true))
	_file_buttons["save"].pressed.connect(func() -> void: BV.UI.genome_saver.save())
	_changes.pressed.connect(func() -> void: BV.WM.spawn_genome_change_history())
	BV.UI.genome_history.changed.connect(_update_file_buttons)
	BV.UI.theming.theme_changed.connect(_theme_updated)
	_theme_updated(BV.UI.theming.loaded_theme)
	_update_file_buttons()
	var events: Node = get_node_or_null("/root/DesktopTeamEvents")
	if events != null:
		events.change_history_changed.connect(_show_changes)
		_show_changes()
	var poll := Timer.new() # the saver has no signal for its path or for unsaved changes
	poll.wait_time = 0.25
	poll.autostart = true
	poll.timeout.connect(_show_file_name)
	add_child(poll)
	toggle_buttons_interactability(false)


#region For the rest of BV

## [param pressable] is false until FEAGI has a brain to work on.
func toggle_buttons_interactability(pressable: bool) -> void:
	_has_brain = pressable
	_file_buttons["save"].disabled = not pressable
	if BV.UI != null and BV.UI.genome_history != null:
		_update_file_buttons() # the picture shows it too


func show_split_view_state(state: TempSplit.STATES) -> void:
	_split_state = state


func get_custom_tooltip_manager() -> Node:
	return $CustomTooltipManager


## Frames the area in the 3D view in front, or in the main view when that one does not have it.
func focus_menu_cortical_area(area: AbstractCorticalArea) -> void:
	if area == null:
		return
	var view := BV.UI.views.get_active_brain_monitor()
	if view == null or view.get_cortical_area_visualization(String(area.cortical_ID)) == null:
		view = BV.UI.temp_root_bm # the circuit in front does not have this area
	if view != null:
		view.framing.focus_on_cortical_area(area)
		view.preview_placement.flash_indicator_for_cortical_area(area)


## Frames a circuit in the main view.
func focus_menu_region(region: BrainRegion) -> void:
	var view := BV.UI.temp_root_bm
	if view != null and region != null:
		view.framing.focus_on_brain_region(region)
		view.preview_placement.flash_indicator_for_brain_region(region)


func menu(title: String) -> PopupMenu:
	return _menus[title]

#endregion

#region Menus

func _make_menu(title: String) -> MenuButton:
	var button := MenuButton.new()
	button.name = title
	button.text = title
	button.switch_on_hover = true
	button.focus_mode = Control.FOCUS_NONE
	button.flat = false
	button.theme_type_variation = &"MenuTitle"
	button.set_disable_shortcuts(true) # the keys shown in the menus are handled elsewhere
	_register(button.get_popup())
	_menus[title] = button.get_popup()
	return button


func _register(popup: PopupMenu) -> void:
	_actions[popup] = []
	popup.index_pressed.connect(func(index: int) -> void: (_actions[popup][index] as Callable).call())


func _add(popup: PopupMenu, title: String, action: Callable, key: int = NO_KEY) -> int:
	popup.add_item(title, -1, key as Key)
	_actions[popup].append(action)
	return popup.item_count - 1


func _add_check(popup: PopupMenu, title: String, action: Callable, key: int = NO_KEY) -> int:
	popup.add_check_item(title, -1, key as Key)
	_actions[popup].append(action)
	return popup.item_count - 1


func _add_line(popup: PopupMenu) -> void:
	popup.add_separator()
	_actions[popup].append(Callable())


func _add_submenu(popup: PopupMenu, title: String) -> PopupMenu:
	var inner := PopupMenu.new()
	_register(inner)
	popup.add_submenu_node_item(title, inner)
	_actions[popup].append(Callable())
	return inner


func _fill_menus() -> void:
	var file := menu("File")
	_add(file, "New Project", func() -> void: BV.UI.genome_saver.new_project(), COMMAND | KEY_N)
	_add(file, "Open...", func() -> void: BV.UI.genome_saver.open(), COMMAND | KEY_O)
	_add(file, "Open Example", func() -> void: BV.UI.genome_saver.open_example())
	var kept := _add_submenu(file, "Open Unsaved Project")
	var kept_item := file.item_count - 1
	_add(file, "Save", func() -> void: BV.UI.genome_saver.save(), COMMAND | KEY_S)
	_add(file, "Save As...", func() -> void: BV.UI.genome_saver.save(true), COMMAND | SHIFT | KEY_S)
	_add_line(file)
	_add(file, "Change History", func() -> void: BV.WM.spawn_genome_change_history())
	_add_line(file)
	_add(file, "Settings...", func() -> void: BV.WM.spawn_options())
	file.about_to_popup.connect(func() -> void:
		for item: int in [2, 4, 5]: # Open Example, Save, Save As
			file.set_item_disabled(item, not _has_brain)
		var projects := BV.UI.genome_saver.kept_projects()
		kept.clear()
		_actions[kept].clear()
		for project: Dictionary in projects:
			_add(kept, GenomeSaver.kept_name(project, Time.get_date_string_from_system()), func() -> void: BV.UI.genome_saver.open_kept(project))
		file.set_item_disabled(kept_item, projects.is_empty() or not _has_brain))
	_fill_edit(menu("Edit"))
	_fill_add(menu("Add"))
	_fill_view(menu("View"))
	_fill_inspect(menu("Inspect"))
	var help := menu("Help")
	_add(help, "User Guide", func() -> void: BV.WM.spawn_guide())
	for page: Array in [["Circuits", "brain_circuits.md", ""], ["Cortical Areas", "cortical_areas.md", ""],
			["Connectivity Rules", "connectivity_rules.md", ""], ["Modulators", "cortical_areas.md", "Modulators"]]:
		_add(help, page[0], func() -> void: BV.WM.spawn_guide_page(page[1], page[2]))
	_add_line(help)
	_add(help, "Keyboard Shortcuts", func() -> void: BV.WM.spawn_keybinds(), KEY_K)


func _fill_edit(edit: PopupMenu) -> void:
	_add(edit, "Undo", func() -> void: BV.UI.undo.undo_or_redo(false), COMMAND | KEY_Z)
	_add(edit, "Redo", func() -> void: BV.UI.undo.undo_or_redo(true), COMMAND | KEY_Y)
	_add_line(edit)
	_add(edit, "Copy", func() -> void: SelectionActions.copy(), COMMAND | KEY_C)
	_add(edit, "Paste", func() -> void: SelectionActions.paste(), COMMAND | KEY_V)
	_add_line(edit)
	_add(edit, "Find", func() -> void: BV.UI.open_search(), COMMAND | KEY_F)
	_add(edit, "Select All", SelectionActions.run.bind(&"select_all"), COMMAND | KEY_A)
	var on_selection: Array[int] = [
		_add(edit, "Duplicate", SelectionActions.run.bind(&"duplicate"), COMMAND | KEY_D),
		_add(edit, "Rename...", SelectionActions.run.bind(&"rename"), KEY_F2),
		_add(edit, "Delete...", SelectionActions.run.bind(&"delete"), KEY_DELETE),
	]
	var move := _add(edit, "Move to Circuit...", SelectionActions.move_to_circuit)
	edit.set_item_tooltip(move, "Put the selected areas and circuits inside another circuit. An input or output goes to the circuit it is connected to by itself.")
	_add_line(edit)
	var organize := _add_submenu(edit, "Organize Selection")
	var organize_row := edit.item_count - 1
	for axis in 3:
		_add(organize, "Level on %s   (S, %s, 0)" % ["XYZ"[axis], "XYZ"[axis]], func() -> void:
			SelectionActions.organize(BV.UI.selection_system.get_highlighted(), axis))
	var apply_compact := _add(edit, "Apply Compact Layout", SelectionActions.apply_compact_layout)
	var arrange := _add(edit, "Arrange Circuit Builder...", func() -> void: SelectionActions.builder_in_view().ask_to_arrange())
	edit.set_item_tooltip(arrange, "Put the boxes of the Circuit Builder on screen in order")
	edit.set_item_tooltip(apply_compact, "Save the positions that Compact shows in this view to the genome")
	_add_line(edit)
	_add(edit, "Connectivity Rules...", func() -> void: BV.WM.spawn_manager_morphology())
	var modulators := _add_submenu(edit, "Modulators")
	edit.about_to_popup.connect(func() -> void:
		var undo: GenomeEdit = BV.UI.genome_history.peek_undo()
		var redo: GenomeEdit = BV.UI.genome_history.peek_redo()
		edit.set_item_text(0, "Undo" if undo == null else ("Undo %s" if undo.can_undo() else "Skip %s (can't be undone)") % undo.label)
		edit.set_item_text(1, "Redo" if redo == null else "Redo %s" % redo.label)
		edit.set_item_disabled(0, undo == null)
		edit.set_item_disabled(1, redo == null)
		var selected := BV.UI.selection_system.get_highlighted().size()
		for row in on_selection:
			edit.set_item_disabled(row, selected == 0)
		edit.set_item_disabled(3, selected == 0 and not BV.UI.voxel_capture.can_copy_voxels_from_selection())
		edit.set_item_disabled(move, not SelectionActions.can_move_to_circuit(BV.UI.selection_system.get_highlighted()))
		edit.set_item_disabled(organize_row, selected < SelectionArrange.ALIGN_MINIMUM_COUNT)
		edit.set_item_disabled(arrange, SelectionActions.builder_in_view() == null)
		edit.set_item_disabled(apply_compact, SelectionActions.compact_moves().is_empty())
		_list_modulators(modulators))


func _list_modulators(into: PopupMenu) -> void:
	into.clear()
	_actions[into] = []
	into.add_item("Loading...")
	into.set_item_disabled(0, true)
	_actions[into].append(Callable())
	var found := {}
	if FeagiCore.can_interact_with_feagi():
		var response: FeagiRequestOutput = await FeagiCore.requests.modulators.list_modulators()
		if response != null and not response.has_errored:
			found = response.decode_response_as_dict()
	into.clear()
	_actions[into] = []
	var ids := found.keys()
	ids.sort_custom(func(a: Variant, b: Variant) -> bool: return str(a).naturalnocasecmp_to(str(b)) < 0)
	for id: Variant in ids:
		var body: Variant = found[id]
		if body is Dictionary:
			var kind: String = ModulatorEffect.list_type_label(str(body.get("type", "")), float(body.get("magnitude_percent", 0)))
			_add(into, "%s (%s)" % [id, kind], func() -> void: BV.WM.spawn_edit_modulator(str(id), body))
	if into.item_count == 0:
		into.add_item("No modulators")
		into.set_item_disabled(0, true)
		_actions[into].append(Callable())


## Into the circuit in view, like areas. The main view is the place when no circuit is open.
func _add_ready_made_circuit() -> void:
	var region: BrainRegion = SelectionActions.region_in_view()
	var in_circuit: bool = SelectionActions.holds_areas(region)
	BV.WM.spawn_select_region_template(region if in_circuit else null, not in_circuit)


func _fill_add(add: PopupMenu) -> void:
	_add(add, "Circuit", func() -> void: SelectionActions.add_circuit())
	_add(add, "Ready-Made Circuit...", _add_ready_made_circuit)
	_add(add, "Input Area...", _add_input_or_output.bind(AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU))
	_add(add, "Output Area...", _add_input_or_output.bind(AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU))
	_add_line(add)
	_only_in_circuit = [
		_add(add, "Interconnect Area", _add_area.bind(AbstractCorticalArea.CORTICAL_AREA_TYPE.CUSTOM)),
		_add(add, "Memory Area", _add_area.bind(AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY)),
	]
	_core_menu = _add_submenu(add, "Core Area")
	_core_menu.about_to_popup.connect(_list_core_areas.bind(_core_menu))
	_add(add, "Classifier", func() -> void: QuickAdd.classifier(SelectionActions.circuit_to_add_to()))
	_add_line(add)
	_add(add, "Connectivity Rule...", func() -> void: BV.WM.spawn_create_morphology(), COMMAND | SHIFT | KEY_R)
	_add(add, "Modulator...", func() -> void: BV.WM.spawn_create_modulator())
	for row in add.item_count:
		if ADD_ICONS.has(add.get_item_text(row)):
			add.set_item_icon(row, load(ADD_ICONS[add.get_item_text(row)]))
	add.about_to_popup.connect(_grey_what_cannot_be_added)


func _grey_what_cannot_be_added() -> void:
	var add := menu("Add")
	for row in add.item_count:
		add.set_item_icon_max_width(row, roundi(AddPanel.ICON_SIZE * BV.UI.theming.loaded_theme_scale.x))
		add.set_item_disabled(row, not _has_brain)
	var inside := SelectionActions.holds_areas(SelectionActions.circuit_to_add_to())
	for row in _only_in_circuit:
		add.set_item_disabled(row, not _has_brain or not inside)
		add.set_item_tooltip(row, "" if inside else "Select or open a circuit first. These areas go inside one.")


const ADD_ICONS: Dictionary = {
	"Input Area...": ICONS + "input.png",
	"Output Area...": ICONS + "output.png",
	"Interconnect Area": ICONS + "interconnected.png",
	"Memory Area": ICONS + "memory-game.png",
	"Core Area": "res://BrainVisualizer/UI/GenericResources/CorticalAreaIcons/knowns/_power.png",
	"Circuit": ICONS + "architecture.png",
	"Ready-Made Circuit...": ICONS + "architecture.png",
	"Classifier": ICONS + "classifier.png",
	"Connectivity Rule...": ICONS + "top_bar_connectivity_rules.png",
	"Modulator...": ICONS + "modulators.png",
}
var _add_panel: AddPanel = null


func is_add_menu_open() -> bool:
	return _add_panel != null and _add_panel.visible


## The Add menu as a small window at the pointer.
func show_add_menu() -> void:
	if not _has_brain:
		return
	if _add_panel == null:
		_add_panel = AddPanel.new()
		_add_panel.setup(menu("Add"), _core_menu, func(from: PopupMenu, row: int) -> void: (_actions[from][row] as Callable).call())
		add_child(_add_panel)
	if not _add_panel.visible:
		_grey_what_cannot_be_added()
		_add_panel.open_at(Vector2i(get_screen_transform() * (get_global_transform().affine_inverse() * get_global_mouse_position())))


const REMOVES_CORE_AREA: String = "Remove it from the main view"

## Every brain has these. Picking one shows it in the main view, from where it can be connected.
func _list_core_areas(into: PopupMenu) -> void:
	into.clear()
	_actions[into] = []
	var areas: Array = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values()
	areas.sort_custom(func(a: AbstractCorticalArea, b: AbstractCorticalArea) -> bool: return String(a.friendly_name).naturalnocasecmp_to(String(b.friendly_name)) < 0)
	for area: AbstractCorticalArea in areas:
		if AbstractCorticalArea.is_reserved_system_core_area(area.cortical_ID):
			var row := into.get_item_index(_add_check(into, String(area.friendly_name), add_core_area.bind(area)))
			into.set_item_checked(row, UI_BrainMonitor_CorePlates.is_shown(area))
			if UI_BrainMonitor_CorePlates.is_shown(area) and UI_BrainMonitor_CorePlates.can_hide(area):
				into.set_item_tooltip(row, REMOVES_CORE_AREA)


## Adds [param area] to the main view, or takes it away again when it is there and nothing is connected to it.
func add_core_area(area: AbstractCorticalArea) -> void:
	BV.UI.genome_saver.unsaved = true
	if UI_BrainMonitor_CorePlates.is_shown(area) and UI_BrainMonitor_CorePlates.can_hide(area):
		BV.UI.selection_system.clear_all_highlighted()
		UI_BrainMonitor_CorePlates.hide(area)
		return
	UI_BrainMonitor_CorePlates.add(area)
	BV.UI.selection_system.select_objects(SelectionSystem.SOURCE_CONTEXT.FROM_OBJECT_SELECTION_WINDOW, [area] as Array[GenomeObject])
	await get_tree().process_frame # it gets its place in the row
	BV.UI.views.focus_searched_object(area)


## FEAGI keeps inputs and outputs at the top level, so that every circuit can use them.
func _add_input_or_output(type: AbstractCorticalArea.CORTICAL_AREA_TYPE) -> void:
	say_where_inputs_go()
	BV.WM.spawn_create_cortical_with_type(type)


static func say_where_inputs_go() -> void:
	if SelectionActions.holds_areas(SelectionActions.region_in_view()):
		BV.NOTIF.add_notification("Inputs and outputs go in the main view, where every circuit can use them. Connect them to areas in this circuit.")


## New areas go into the circuit the user is looking at.
func _add_area(type: AbstractCorticalArea.CORTICAL_AREA_TYPE) -> void:
	QuickAdd.area(type, SelectionActions.circuit_to_add_to())


func _fill_view(view: PopupMenu) -> void:
	_add(view, "Frame All", _in_view(func(scene: UI_BrainMonitor_3DScene) -> void: scene.framing.frame_all()), KEY_HOME)
	var frame_selected := _add(view, "Frame Selected", _frame_selected)
	var sides := {"Top": KEY_T, "Bottom": KEY_B, "Front": KEY_F, "Left": KEY_L, "Right": KEY_R}
	for side: String in sides:
		var id: int = CameraStandardView.VIEW[side.to_upper()]
		_add(view, side, _in_view(func(scene: UI_BrainMonitor_3DScene) -> void: scene.framing.apply_standard_view(id)), sides[side])
	_add_line(view)
	var layouts := {
		_add_check(view, "Main View Only", _set_split.bind(TempSplit.STATES.CB_CLOSED), KEY_1): TempSplit.STATES.CB_CLOSED,
		_add_check(view, "Vertical Split", _split_side_by_side, KEY_2): TempSplit.STATES.CB_HORIZONTAL, # side by side
		_add_check(view, "Horizontal Split", _set_split.bind(TempSplit.STATES.CB_VERTICAL), KEY_3): TempSplit.STATES.CB_VERTICAL, # stacked
		_add_check(view, "Circuit Builder Only", _show_only_circuit_builder): TempSplit.STATES.CB_FULL,
	}
	var builder := _add_check(view, "Show Circuit Builder", _switch_circuit_builder)
	_add_line(view)
	var explorer := _add_check(view, "Explorer", func() -> void: BV.UI.workspace.toggle(Workspace.SIDE.LEFT), KEY_O)
	var properties := _add_check(view, "Properties", func() -> void: BV.UI.workspace.toggle(Workspace.SIDE.RIGHT), KEY_N)
	_add_line(view)
	var names := _add_check(view, "All Area Names", func() -> void:
		UI_BrainMonitor_AreaNames.set_show_all(not UI_BrainMonitor_AreaNames.show_all()))
	_add(view, "Circuit Schematic", func() -> void: BV.UI.views.show_circuit_schematic())
	_add(view, "Camera Animations...", func() -> void: BV.WM.spawn_camera_animations())
	var sizes := _add_submenu(view, "Interface Size")
	var speeds := _add_submenu(view, "Scroll Speed")
	for speed_name: String in UI_BrainMonitor_PancakeCamera.SCROLL_SPEEDS:
		speeds.add_radio_check_item(speed_name)
		_actions[speeds].append(func() -> void: UI_BrainMonitor_PancakeCamera.set_scroll_speed(UI_BrainMonitor_PancakeCamera.SCROLL_SPEEDS[speed_name]))
	speeds.about_to_popup.connect(func() -> void:
		for row in speeds.item_count:
			speeds.set_item_checked(row, is_equal_approx(UI_BrainMonitor_PancakeCamera.SCROLL_SPEEDS.values()[row], UI_BrainMonitor_PancakeCamera.scroll_speed())))
	view.about_to_popup.connect(func() -> void:
		view.set_focused_item(-1) # after a new interface size, Godot starts on some entry in the middle
		for row: int in layouts:
			view.set_item_checked(row, layouts[row] == _split_state)
		view.set_item_disabled(frame_selected, BV.UI.selection_system.get_highlighted().is_empty())
		view.set_item_checked(builder, _split_state != TempSplit.STATES.CB_CLOSED and BV.UI.root_UI_view.is_2d_pane_shown())
		view.set_item_checked(names, UI_BrainMonitor_AreaNames.show_all())
		view.set_item_checked(explorer, BV.UI.workspace.is_shown(Workspace.SIDE.LEFT))
		view.set_item_checked(properties, BV.UI.workspace.is_shown(Workspace.SIDE.RIGHT))
		_list_sizes(sizes))


func _in_view(action: Callable) -> Callable:
	return func() -> void:
		if BV.UI.views.get_active_brain_monitor() != null:
			action.call(BV.UI.views.get_active_brain_monitor())


## Selected circuits are framed in the main view, areas in the view in front.
func _frame_selected() -> void:
	var selected := BV.UI.selection_system.get_highlighted()
	if selected.size() == 1 and selected[0] is BrainRegion and BV.UI.temp_root_bm != null and BV.UI.temp_root_bm.is_visible_in_tree():
		BV.UI.temp_root_bm.framing.apply_standard_view(BV.UI.temp_root_bm.framing.CameraStandardViewLib.VIEW.FRONT) # from where nothing stands before it
		return
	if not selected.is_empty():
		for view: UI_BrainMonitor_3DScene in [BV.UI.views.get_active_brain_monitor(), BV.UI.temp_root_bm]:
			if view != null and view.framing.frame_selected():
				return
	for object in BV.UI.selection_system.get_highlighted():
		if object is BrainRegion:
			focus_menu_region(object)
			return
		if object is AbstractCorticalArea:
			BV.UI.views.focus_searched_object(object)
			return


## Adds the builder of the circuit in view to the views that are open. Choosing it again takes only the builder away.
func _switch_circuit_builder() -> void:
	if _split_state != TempSplit.STATES.CB_CLOSED and BV.UI.root_UI_view.is_2d_pane_shown():
		if BV.UI.root_UI_view.has_3d_tabs():
			BV.UI.root_UI_view.show_2d_pane(false)
			if _split_state == TempSplit.STATES.CB_FULL:
				_set_split(_split_before_builder if _split_before_builder != TempSplit.STATES.CB_CLOSED else TempSplit.STATES.CB_HORIZONTAL)
		else:
			_set_split(TempSplit.STATES.CB_CLOSED)
		return
	_open_builder(_split_state if _split_state != TempSplit.STATES.CB_CLOSED else TempSplit.STATES.CB_HORIZONTAL)


func _show_only_circuit_builder() -> void:
	if _split_state != TempSplit.STATES.CB_FULL:
		_split_before_builder = _split_state
	_open_builder(TempSplit.STATES.CB_FULL)


func _open_builder(state: TempSplit.STATES) -> void:
	var circuit: BrainRegion = SelectionActions.region_in_view()
	var selected := BV.UI.selection_system.get_highlighted()
	if circuit != null and circuit.is_root_region() and selected.size() == 1 and selected[0] is BrainRegion and not GenomeClassifier.region_hides_interior(selected[0]):
		circuit = selected[0]
	_set_split(state)
	if circuit != null and not circuit.is_display_only:
		BV.UI.views.open_circuit_in_2d(circuit)


func _split_side_by_side() -> void:
	_set_split(TempSplit.STATES.CB_HORIZONTAL)
	if (BV.UI.get_node("CB_Holder") as TempSplit).vertical:
		BV.NOTIF.add_notification("The two views stand above each other until there is room for them side by side.")


func _set_split(state: TempSplit.STATES) -> void:
	_split_state = state
	request_UI_mode.emit(state)


func _list_sizes(into: PopupMenu) -> void:
	into.clear()
	_actions[into] = []
	into.set_item_checked(_add_check(into, "Automatic (%d%%)" % roundi(BV.UI.theming.get_automatic_scale() * 100), func() -> void: BV.UI.theming.use_automatic_scale()), BV.UI.theming.is_scale_automatic())
	for size_to_pick in BV.UI.theming.possible_UI_scales:
		var row := _add_check(into, "%d%%" % roundi(size_to_pick * 100), func() -> void:
			BV.UI.theming.request_user_theme_scale(size_to_pick, InterfaceTheming.THEME_COLORS.DARK))
		into.set_item_checked(row, not BV.UI.theming.is_scale_automatic() and is_equal_approx(size_to_pick, BV.UI.theming.loaded_theme_scale.x))


func _fill_inspect(inspect: PopupMenu) -> void:
	var connections := _add_check(inspect, "Connection Inspector", func() -> void: BV.UI.connection_inspector.set_connection_inspector(not _connections_shown()))
	inspect.about_to_popup.connect(func() -> void: inspect.set_item_checked(connections, _connections_shown()))
	_add_inspector(inspect, "Voxel Inspector", WindowVoxelInspector.WINDOW_NAME, NeuronInspectors.BRAIN_MONITOR_ACTIVITY_MODE.VOXEL_INSPECTOR, func() -> void: BV.WM.spawn_voxel_inspector())
	_add_inspector(inspect, "Memory Inspector", WindowMemoryInspector.WINDOW_NAME, NeuronInspectors.BRAIN_MONITOR_ACTIVITY_MODE.MEMORY_INSPECTOR, func() -> void: BV.WM.spawn_memory_inspector())
	_add_inspector(inspect, "Cortical Inspector", WindowCorticalInspector.WINDOW_NAME, NeuronInspectors.BRAIN_MONITOR_ACTIVITY_MODE.CORTICAL_INSPECTOR, func() -> void: BV.WM.spawn_cortical_inspector())
	_add_line(inspect)
	var capture := _add_check(inspect, "Voxel Selection Capture", func() -> void: BV.UI.voxel_capture.show_voxel_capture(not BV.UI.voxel_capture.voxel_capture_wanted))
	inspect.about_to_popup.connect(func() -> void: inspect.set_item_checked(capture, BV.UI.voxel_capture.voxel_capture_wanted))
	var recorder := _add_check(inspect, "Area Firing Recorder", func() -> void: BV.UI.firing_recorder.show_area_firing_recorder(not BV.UI.firing_recorder.area_firing_recorder_wanted))
	inspect.about_to_popup.connect(func() -> void: inspect.set_item_checked(recorder, BV.UI.firing_recorder.area_firing_recorder_wanted))


func _connections_shown() -> bool:
	var view := BV.UI.views.get_active_brain_monitor()
	return view != null and view.lines.is_connection_inspector_latched()


## Ticked while its window is open. Then the same row closes it.
func _add_inspector(inspect: PopupMenu, title: String, window: StringName, mode: NeuronInspectors.BRAIN_MONITOR_ACTIVITY_MODE, open: Callable) -> void:
	var row := _add_check(inspect, title, func() -> void:
		if BV.WM.loaded_windows.has(window):
			BV.WM.loaded_windows[window].close_window()
		else:
			_open_inspector(mode, open))
	inspect.about_to_popup.connect(func() -> void: inspect.set_item_checked(row, BV.WM.loaded_windows.has(window)))


func _open_inspector(mode: NeuronInspectors.BRAIN_MONITOR_ACTIVITY_MODE, open: Callable) -> void:
	if mode != NeuronInspectors.BRAIN_MONITOR_ACTIVITY_MODE.VOXEL_INSPECTOR:
		BV.UI.inspectors.clear_live_voxel_inspector()
	BV.UI.inspectors.brain_monitor_activity_mode = mode
	open.call()

#endregion

#region What is shown in the bar

func _theme_updated(new_theme: Theme) -> void:
	theme = new_theme
	var side := roundi(26 * BV.UI.theming.loaded_theme_scale.x)
	for button: Button in _file_buttons.values():
		button.custom_minimum_size = Vector2(side * 1.5, side)


func _update_file_buttons() -> void:
	var command := "Cmd" if OS.get_name() == "macOS" else "Ctrl"
	var undo: GenomeEdit = BV.UI.genome_history.peek_undo()
	var redo: GenomeEdit = BV.UI.genome_history.peek_redo()
	_file_buttons["undo"].disabled = undo == null
	_file_buttons["redo"].disabled = redo == null
	_file_buttons["undo"].tooltip_text = "Nothing to undo" if undo == null else ("Undo %s (%s+Z)" if undo.can_undo() else "Skip %s, which can't be undone (%s+Z)") % [undo.label, command]
	_file_buttons["redo"].tooltip_text = "Nothing to redo" if redo == null else "Redo %s (%s+Y)" % [redo.label, command]
	_file_buttons["save"].tooltip_text = "Download this brain to a file (%s+S)" % command
	for action: String in _file_buttons:
		var button: Button = _file_buttons[action]
		button.icon = load(ICONS + ("download" if action == "save" else action) + ("_D.png" if button.disabled else "_S.png"))


## The name of the file, with a star while there are changes that are not in it.
func _show_file_name() -> void:
	var saver: GenomeSaver = BV.UI.genome_saver
	_unsaved_mark.modulate.a = 1.0 if saver.unsaved else 0.0 # keeps its room
	_file_name.editable = _has_brain
	if _file_name.has_focus():
		return
	if _file_name.text != saver.shown_title():
		_file_name.text = saver.shown_title()
	_file_name.tooltip_text = "The title of this brain. Click to change it.\n" + ("Not in a file yet" if saver.path.is_empty() else saver.path)


## Yellow when somebody else made one of the changes.
func _show_changes() -> void:
	var events: Node = get_node("/root/DesktopTeamEvents")
	var count := int(events.unseen_change_count)
	_changes.visible = count > 0
	_changes.text = "%s new %s" % [TeamBranchText.change_count_chip(count), "change" if count == 1 else "changes"]
	_changes.tooltip_text = TeamBranchText.change_breakdown_tooltip(events.unseen_by_actor)
	var from_others := TeamBranchText.change_chip_is_yellow(int(events.unseen_other_count))
	_changes.add_theme_color_override("font_color", UIColors.SHARED if from_others else UIColors.TEXT)

#endregion
