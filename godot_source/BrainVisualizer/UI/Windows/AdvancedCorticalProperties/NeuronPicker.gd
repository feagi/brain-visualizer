extends VBoxContainer
class_name NeuronPicker
## Pick a layer of a cortical area, then neurons in it. Works on the neuron selection of the 3D view in front, so the
## same neurons are white there and Space fires them.

const SINGLE_CELL: float = 24.0
const SECTION: PackedScene = preload("res://BrainVisualizer/UI/GenericElements/Collapsable/VerticalCollapsibleHiding.tscn")
const SECTION_NAME: StringName = &"Neurons"
const AXES: Array[String] = ["X", "Y", "Z"]
const MAX_AT_ONCE: int = 16384 ## More than this at once makes the 3D view stall

static var open_the_next: bool = false ## Someone needs neurons picked, so the section is open even if the user keeps it shut
static var _open: bool = true ## The section is rebuilt for every area, so it remembers this itself

var axis: int = Vector3i.AXIS_Z ## Layers are counted along this axis
var layer: int = 0
var grid: NeuronLayerGrid

var _area: AbstractCorticalArea
var _axis_buttons: Array[Button] = []
var _slider: HSlider
var _number: SpinBox
var _info: Label
var _all_layers: Button
var _details: NeuronDetails
var _slice: MeshInstance3D = null
var _isolated_in: UI_BrainMonitor_FiringField = null ## Shows only the picked layer of this area
var _layer_row: Control
var _height_grip: Control
var _footer: Control
var _in_use: bool = false ## The user picked a layer or a neuron here
var _hover: Vector2i = NeuronLayerGrid.NOWHERE


static func build(area: AbstractCorticalArea) -> VerticalCollapsibleHiding:
	var section := SECTION.instantiate() as VerticalCollapsibleHiding
	section.name = SECTION_NAME
	section.start_open = _open or open_the_next
	open_the_next = false
	section.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var title := section.get_node("VerticalCollapsible/HBoxContainer/Section_Title") as Label
	title.text = "Neurons"
	title.theme_type_variation = &"Label_Header"
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var picker := NeuronPicker.new()
	picker._area = area
	picker.axis = default_axis(area.dimensions_3D)
	section.get_node("VerticalCollapsible/PanelContainer/PutThingsHere").add_child(picker)
	section.toggled.connect(func(is_open: bool) -> void:
		if section.is_node_ready(): # the user did it
			_open = is_open
		picker._refresh())
	return section


## The side that shows the most neurons at once, so layers are counted along the shortest edge. Z where sides are equal, then Y.
static func default_axis(dimensions: Vector3i) -> int:
	var best := Vector3i.AXIS_Z
	for along: int in [Vector3i.AXIS_Y, Vector3i.AXIS_X]:
		if dimensions[along] < dimensions[best]:
			best = along
	return best


## Which axes run right and down in the grid. A single column is laid on its side.
static func grid_axes(along: int, dimensions: Vector3i) -> Vector2i:
	var axes := Vector2i(Vector3i.AXIS_X, Vector3i.AXIS_Y)
	if along == Vector3i.AXIS_Y:
		axes = Vector2i(Vector3i.AXIS_X, Vector3i.AXIS_Z)
	elif along == Vector3i.AXIS_X:
		axes = Vector2i(Vector3i.AXIS_Z, Vector3i.AXIS_Y)
	if dimensions[axes.x] == 1 and dimensions[axes.y] > 1:
		axes = Vector2i(axes.y, axes.x)
	return axes


## Rows count upwards, as in the 3D view.
static func to_neuron(cell: Vector2i, along: int, at: int, dimensions: Vector3i) -> Vector3i:
	var axes := grid_axes(along, dimensions)
	var neuron := Vector3i.ZERO
	neuron[along] = at
	neuron[axes.x] = cell.x
	neuron[axes.y] = dimensions[axes.y] - 1 - cell.y
	return neuron


static func to_cell(neuron: Vector3i, along: int, dimensions: Vector3i) -> Vector2i:
	var axes := grid_axes(along, dimensions)
	return Vector2i(neuron[axes.x], dimensions[axes.y] - 1 - neuron[axes.y])


func _init() -> void:
	name = "NeuronPicker"
	var row := HBoxContainer.new()
	_layer_row = row
	add_child(row)
	var label := Label.new()
	label.text = "Layer"
	row.add_child(label)
	var group := ButtonGroup.new()
	for i in 3:
		var button := Button.new()
		button.text = AXES[i]
		button.name = "Axis%s" % AXES[i]
		button.tooltip_text = "Layers along the %s axis" % AXES[i]
		button.toggle_mode = true
		button.button_group = group
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(func() -> void: set_layer(i, layer if i == axis else 0))
		_axis_buttons.append(button)
		row.add_child(button)
	_slider = HSlider.new()
	_slider.name = "LayerSlider"
	_slider.focus_mode = Control.FOCUS_NONE
	_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_slider.value_changed.connect(func(value: float) -> void: set_layer(axis, int(value)))
	row.add_child(_slider)
	_number = SpinBox.new()
	_number.name = "LayerNumber"
	_number.value_changed.connect(func(value: float) -> void: set_layer(axis, int(value)))
	row.add_child(_number)
	grid = NeuronLayerGrid.new()
	grid.tooltip_text = "Click or drag to select neurons. Shift adds or removes. Scroll to zoom, the middle button moves.\nCtrl+A selects the whole layer. Space fires the selection, Ctrl+C copies it, Delete clears it."
	grid.picked.connect(_on_picked)
	grid.hovered.connect(func(cell: Vector2i) -> void:
		_hover = cell
		_show_info())
	grid.select_all_asked.connect(_on_select_layer)
	add_child(grid)
	var strip := Control.new()
	strip.name = "HeightGrip"
	_height_grip = strip
	strip.custom_minimum_size.y = 9.0
	strip.mouse_default_cursor_shape = Control.CURSOR_VSIZE
	strip.tooltip_text = "Drag to make the grid taller or shorter. Double-click for the automatic height."
	strip.gui_input.connect(_on_strip_input)
	strip.mouse_entered.connect(strip.queue_redraw)
	strip.mouse_exited.connect(strip.queue_redraw)
	strip.draw.connect(func() -> void:
		var middle := strip.size * 0.5
		for y: float in [-2.0, 2.0]:
			strip.draw_line(middle + Vector2(-14.0, y), middle + Vector2(14.0, y), UIColors.GRIP if strip.get_global_rect().has_point(strip.get_global_mouse_position()) else UIColors.BORDER, 1.0))
	add_child(strip)
	var footer := HBoxContainer.new()
	_footer = footer
	add_child(footer)
	_info = Label.new()
	_info.name = "Info"
	_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_info.clip_text = true
	_info.add_theme_color_override("font_color", UIColors.TEXT_DIM)
	footer.add_child(_info)
	_all_layers = Button.new()
	_all_layers.name = "AllLayers"
	_all_layers.text = "Show All Layers"
	_all_layers.tooltip_text = "The 3D view shows only this layer firing. Go back to the whole area."
	_all_layers.focus_mode = Control.FOCUS_NONE # Space fires neurons
	_all_layers.pressed.connect(show_all_layers)
	footer.add_child(_all_layers)


func _ready() -> void:
	_details = NeuronDetails.new(_area)
	add_child(_details)
	if BV.UI.temp_root_bm != null: # no 3D view, as in a test of this window
		BV.UI.temp_root_bm.cortical_area_selected_neurons_changed.connect(_on_selection_changed)
	_area.dimensions_3D_updated.connect(func(new: Vector3i) -> void:
		if not _in_use:
			axis = default_axis(new)
		_refresh())
	var follow := Timer.new() # the area may move, and another view may come to the front
	follow.wait_time = 0.5
	follow.autostart = true
	follow.timeout.connect(func() -> void:
		if is_visible_in_tree() or _in_use:
			_refresh())
	add_child(follow)
	_refresh()


func _exit_tree() -> void:
	_drop_slice()


func set_layer(along: int, at: int) -> void:
	if along == axis and at == layer and _in_use:
		return
	_in_use = true
	axis = along
	layer = at
	_refresh()


## The 3D view shows the whole area again. The grid keeps its layer, and the selection stays.
func show_all_layers() -> void:
	_in_use = false
	_refresh()


func _on_strip_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		grid.set_wanted_height((grid.size.y + event.relative.y) / BV.UI.theming.loaded_theme_scale.x)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.double_click:
		grid.set_wanted_height(0.0)


func selected() -> Array[Vector3i]:
	var view := _view()
	if view == null:
		var none: Array[Vector3i] = []
		return none
	return view.get_selected_neurons(_area.cortical_ID)


## The view in front if it draws this area, else the main one.
func _view() -> UI_BrainMonitor_3DScene:
	for view: UI_BrainMonitor_3DScene in [BV.UI.views.get_active_brain_monitor(), BV.UI.temp_root_bm]:
		if view != null and view.get_cortical_area_visualization(String(_area.cortical_ID)) != null:
			return view
	return null


## How many are selected in other areas. Space fires those too.
func _selected_elsewhere() -> int:
	var count: int = 0
	var by_area: Dictionary = _view().repeated_firing._collect_selected_neuron_coordinates_by_area() if _view() != null else {}
	for id: Variant in by_area:
		if StringName(id) != _area.cortical_ID:
			count += by_area[id].size()
	return count


func _on_selection_changed(area: AbstractCorticalArea, neurons: Array[Vector3i]) -> void:
	if area != null and area.cortical_ID != _area.cortical_ID:
		_show_info.call_deferred()
	if area != null and area.cortical_ID == _area.cortical_ID:
		if neurons.size() == 1:
			layer = neurons[0][axis]
		_refresh()
		if neurons.size() == 1:
			grid.reveal(to_cell(neurons[0], axis, _area.dimensions_3D))


func _on_picked(cells: Rect2i, add: bool) -> void:
	if cells.get_area() > MAX_AT_ONCE:
		BV.NOTIF.add_notification("Select at most %d neurons at once." % MAX_AT_ONCE)
		return
	_in_use = true
	var chosen: Array[Vector3i] = []
	for y in range(cells.position.y, cells.end.y):
		for x in range(cells.position.x, cells.end.x):
			chosen.append(to_neuron(Vector2i(x, y), axis, layer, _area.dimensions_3D))
	if not add and not _picks_for_connection(): # clicks add up there
		if _view() != null:
			_view().select_only_neurons(_area.cortical_ID, chosen)
		_refresh()
		return
	var now := {}
	for neuron in selected():
		now[neuron] = true
	if chosen.size() == 1 and now.has(chosen[0]):
		now.erase(chosen[0])
	else:
		for neuron in chosen:
			now[neuron] = true
	var all: Array[Vector3i] = []
	all.assign(now.keys())
	_apply(all)


static func _picks_for_connection() -> bool:
	return BV.UI.selection_system.has_override_usecase(SelectionSystem.OVERRIDE_USECASE.QUICK_CONNECT_NEURON)


## True while the neurons of this area are one end of the connection being made. A whole area needs no picks.
func _is_asked_for() -> bool:
	var window: Variant = BV.WM.loaded_windows.get(WindowQuickConnectNeuron.WINDOW_NAME)
	return is_instance_valid(window) and (window as WindowQuickConnectNeuron).asks_for_neurons_of(_area)


func _on_select_layer() -> void:
	_on_picked(Rect2i(Vector2i.ZERO, grid.cells), false)


func _apply(neurons: Array[Vector3i]) -> void:
	if _view() != null:
		_view().set_selected_neurons(_area.cortical_ID, neurons)
	_refresh()


func _refresh() -> void:
	if not is_node_ready():
		return
	var dimensions: Vector3i = _area.dimensions_3D
	layer = clampi(layer, 0, dimensions[axis] - 1)
	_take_one_line(dimensions == Vector3i.ONE)
	for i in 3:
		_axis_buttons[i].set_pressed_no_signal(i == axis)
	for range_control: Range in [_slider, _number]:
		range_control.set_block_signals(true)
		range_control.max_value = dimensions[axis] - 1
		range_control.set_value_no_signal(layer)
		range_control.set_block_signals(false)
	for control: Control in [_slider, _number]:
		control.modulate.a = 1.0 if dimensions[axis] > 1 else 0.0 # keeps its room
	_slider.editable = dimensions[axis] > 1
	_number.editable = dimensions[axis] > 1
	var neurons := selected()
	var cells: Array[Vector2i] = []
	for neuron in neurons:
		if neuron[axis] == layer:
			cells.append(to_cell(neuron, axis, dimensions))
	var axes := grid_axes(axis, dimensions)
	grid.show_layer(Vector2i(dimensions[axes.x], dimensions[axes.y]), cells)
	grid.firing.show_layer(_area, axis, layer)
	_all_layers.visible = _in_use and dimensions[axis] > 1
	_show_info(neurons.size())
	_details.show_neuron(neurons[0] if neurons.size() == 1 else null)
	_show_slice(dimensions)


## A single neuron has no layers and needs no grid: its cell stands beside the text.
func _take_one_line(single: bool) -> void:
	if single == (grid.get_parent() == _footer):
		return
	_layer_row.visible = not single
	_height_grip.visible = not single
	grid.reparent(_footer if single else self, false)
	grid.custom_minimum_size.x = SINGLE_CELL * BV.UI.theming.loaded_theme_scale.x if single else 0.0
	grid.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN if single else Control.SIZE_EXPAND_FILL
	grid.get_parent().move_child(grid, 0 if single else _layer_row.get_index() + 1)


func _show_info(count: int = -1) -> void:
	if count < 0:
		count = selected().size()
	var where := ""
	if _view() == null:
		where = "Not in this view"
	elif _hover != NeuronLayerGrid.NOWHERE:
		var neuron := to_neuron(_hover, axis, layer, _area.dimensions_3D)
		where = "X %d   Y %d   Z %d" % [neuron.x, neuron.y, neuron.z]
	var elsewhere: int = _selected_elsewhere()
	var others: String = "" if elsewhere == 0 else ", %s in other areas" % StatusBar.with_commas(elsewhere)
	var picked: String = "%s selected%s" % [StatusBar.with_commas(count), others]
	if count == 0 and _picks_for_connection() and _is_asked_for():
		picked = "Click the neurons to connect"
	_info.text = picked + ("" if where.is_empty() else "      " + where)


## The layer as a cross-section through the area in the 3D view, with its selected neurons in white. It appears when the
## user picks a layer or a neuron, and never for an area with one layer. The area then fires only in that layer.
func _show_slice(dimensions: Vector3i) -> void:
	var view := _view()
	if view == null or not _in_use or dimensions[axis] <= 1 or not is_visible_in_tree():
		_drop_slice()
		return
	var viz := view.get_cortical_area_visualization(String(_area.cortical_ID))
	var axes := grid_axes(axis, dimensions)
	var box := viz.get_volume_world_aabb()
	var center_of := func(cell: Vector2i) -> Vector3: return viz.feagi_voxel_center_world_position(to_neuron(cell, axis, layer, dimensions))
	var first: Vector3 = center_of.call(Vector2i.ZERO)
	var right := Vector3.ZERO
	right[axes.x] = box.size[axes.x] / grid.cells.x
	var down := Vector3.ZERO
	down[axes.y] = box.size[axes.y] / grid.cells.y
	if grid.cells.x > 1:
		right = (center_of.call(Vector2i(grid.cells.x - 1, 0)) - first) / (grid.cells.x - 1)
	if grid.cells.y > 1:
		down = (center_of.call(Vector2i(0, grid.cells.y - 1)) - first) / (grid.cells.y - 1)
	if _slice == null or not is_instance_valid(_slice):
		_slice = MeshInstance3D.new()
		_slice.name = "PickedLayer"
		_slice.top_level = true
		_slice.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _slice.get_parent() != view.world_root():
		if _slice.get_parent() != null:
			_slice.get_parent().remove_child(_slice)
		view.world_root().add_child(_slice)
	_slice.mesh = _slice_mesh(first - (right + down) * 0.5, right * grid.cells.x, down * grid.cells.y, grid.selected_texture())
	if is_instance_valid(_isolated_in) and _isolated_in != view.firing_field:
		_isolated_in.show_all_layers()
	_isolated_in = view.firing_field
	var thick := box.size[axis] / dimensions[axis]
	var sheet := box.grow(0.01)
	sheet.position[axis] = first[axis] - thick * 0.49
	sheet.size[axis] = thick * 0.98
	_isolated_in.isolate(box.grow(0.01), sheet)


func _drop_slice() -> void:
	if is_instance_valid(_isolated_in):
		_isolated_in.show_all_layers()
	_isolated_in = null
	if _slice != null and is_instance_valid(_slice):
		_slice.queue_free()
	_slice = null


## A dark sheet, and on it the selected neurons. Both are drawn over the body of the area.
static func _slice_mesh(corner: Vector3, across: Vector3, down: Vector3, selected_neurons: Texture2D) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([corner, corner + across, corner + across + down, corner + down])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var mesh := ArrayMesh.new()
	for sheet in 2:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		material.no_depth_test = true
		material.render_priority = 10 + sheet
		if sheet == 0:
			material.albedo_color = Color(UIColors.FIELD, 0.8)
		else:
			material.albedo_texture = selected_neurons
			material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		mesh.surface_set_material(sheet, material)
	return mesh
