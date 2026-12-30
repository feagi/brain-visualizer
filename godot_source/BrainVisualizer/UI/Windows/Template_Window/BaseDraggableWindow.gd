extends VBoxContainer
class_name BaseDraggableWindow
## Base Window Behaviors
#NOTE: Best to use this using the ExampleWindow.tscn to get the expected structure and settings

const MOUSE_BUTTONS_THAT_BRING_WINDOW_TO_TOP: Array = [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]

signal close_window_requested(self_window_name: StringName) ## Connected to WindowManager, which closes this window
signal close_window_requesed_no_arg() ## As above but passes no argument
signal bring_window_to_top_request(self_window_name: StringName)

@export var window_spawn_location: Vector2i = Vector2i(200,200)
@export var theme_scalar_nodes_to_not_include_or_search: Array[Node] = []

var _window_name: StringName # Internal name
var _titlebar: TitleBar
var _window_panel: PanelContainer
var _window_margin: MarginContainer
var _window_internals: VBoxContainer # the internals the most every window will be caring about
var _theme_custom_scaler: ScaleThemeApplier = ScaleThemeApplier.new()
## True after [method apply_condensed_chrome]. Title and close button stay hidden.
var _condensed_chrome: bool = false
var _condensed_dragging: bool = false
var _condensed_drag_offset: Vector2 = Vector2.ZERO
var _condensed_dismissed: bool = false
## Input values as last loaded or saved. Empty while [method track_unsaved_input] was never called.
var _saved_input: Array = []
var _unsaved_input_root: Node = null
var _discard_prompt: WindowConfigurablePopup = null
## The window that this one stands in for until it closes, for an editor of something in that window.
var stands_in_for: BaseDraggableWindow = null

func _ready() -> void:
	# Set References
	_titlebar = $TitleBar
	_window_panel = $WindowPanel
	_window_margin = $WindowPanel/WindowMargin
	_window_internals = $WindowPanel/WindowMargin/WindowInternals
	_theme_custom_scaler.setup(self, theme_scalar_nodes_to_not_include_or_search, BV.UI.theming.loaded_theme)
	BV.UI.theming.theme_changed.connect(_theme_updated)
	_theme_updated(BV.UI.theming.loaded_theme)
	# Allow global ESC handling
	set_process_unhandled_key_input(true)
	set_process_input(true)
	minimum_size_changed.connect(_drop_empty_strip, CONNECT_DEFERRED)
	resized.connect(_drop_empty_strip, CONNECT_DEFERRED)
	

func _gui_input(event: InputEvent) -> void:
	_bring_to_top_if_click(event)

func _unhandled_key_input(event: InputEvent) -> void:
	# Global ESC-to-close for all windows (works even when a child has focus)
	if event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		if key.keycode == KEY_ESCAPE or key.physical_keycode == KEY_ESCAPE:
			if not _is_in_front():
				return
			if BV != null and BV.UI != null and BV.UI.connection_inspector.stop_live_inspector_on_escape(key):
				get_viewport().set_input_as_handled()
				return
			request_close_window()

func _input(event: InputEvent) -> void:
	# Fallback: capture ESC even if a Control consumes GUI input
	if event is InputEventKey and event.pressed and not event.echo:
		var key := event as InputEventKey
		if key.keycode == KEY_ESCAPE or key.physical_keycode == KEY_ESCAPE:
			if _leaves_escape_to_question() or not _is_in_front():
				return
			if SelectionActions.cancel_line_up(): # S or S Z is typed: Escape ends that and leaves the window and the selection
				accept_event()
				return
			if _cancel_typing():
				accept_event()
				return
			if BV != null and BV.UI != null and BV.UI.cancel_drag_on_escape(): # the window stays
				accept_event()
				return
			# Live inspection is on: Escape stops it and leaves the window open. The Connections lines are not this window's, they stay.
			if BV != null and BV.UI != null and BV.UI.connection_inspector.stop_live_inspector_on_escape(key):
				accept_event()
				return
			if has_unsaved_changes():
				accept_event()
				request_close_window()
				return
			# Newest window receives Escape before the 3D view.
			if BV != null and BV.UI != null and _escape_clears_selection():
				BV.UI.dismiss_scene_selection_on_escape()
			accept_event()
			close_window()
			return
	_handle_condensed_chrome_input(event)

## Escape while typing. Windows whose fields apply by themselves put the old value back and return true.
func _cancel_typing() -> bool:
	return false

## Escape is about the window in front. The windows get the key in another order than they are drawn in.
func _is_in_front() -> bool:
	if get_parent() == null or is_question():
		return true
	var siblings := get_parent().get_children()
	siblings.reverse()
	for other in siblings:
		if other == self:
			return true
		if other is BaseDraggableWindow and (other as BaseDraggableWindow).visible and not other.is_queued_for_deletion() \
				and not (other as BaseDraggableWindow).docked:
			return false
	return true


## An open question is answered first, whatever window gets the key first.
func _leaves_escape_to_question() -> bool:
	return not is_question() and BV != null and BV.WM != null and BV.WM.has_open_popup()


## The button of a question that the pointer should be next to when it opens.
func answer_button() -> Control:
	return null


func is_question() -> bool:
	return false


## Escape closes one window at a time. Only windows about the selection itself clear it too.
func _escape_clears_selection() -> bool:
	return false


func bring_window_to_top():
	bring_window_to_top_request.emit(_window_name)

## True when closing now would lose something the user entered. Windows with their own bookkeeping override this.
func has_unsaved_changes() -> bool:
	return _unsaved_input_root != null and _read_input_values(_unsaved_input_root) != _saved_input

## Remembers the input values under [param root] as saved. Call at the end of setup, and again after loading other values.
## Keep search boxes and pickers that only change the view outside [param root].
func track_unsaved_input(root: Node = _window_internals) -> void:
	_unsaved_input_root = root
	_saved_input = _read_input_values(root)

## Closes the window, asking first when that would lose edits. Used by Escape and the title bar button.
func request_close_window() -> void:
	if has_unsaved_changes():
		ask_to_discard_changes(close_window)
		return
	close_window()

## Asks whether to drop the edits and runs [param on_discard] if so. A newer request replaces an open question.
func ask_to_discard_changes(on_discard: Callable) -> void:
	if is_instance_valid(_discard_prompt) and not _discard_prompt.is_queued_for_deletion():
		_discard_prompt.close_window()
	_discard_prompt = BV.WM.spawn_popup(ConfigurablePopupDefinition.create_cancel_and_action_popup(
		"Discard Changes?",
		"%s has changes that were not applied." % String(_titlebar.title),
		on_discard,
		"Discard Changes",
		"Keep Editing"
	))
	_discard_prompt.tree_exited.connect(_on_discard_answered, CONNECT_DEFERRED)
	_discard_prompt.focus_button_with_text("Keep Editing")

func _on_discard_answered() -> void:
	if is_instance_valid(_discard_prompt) and not _discard_prompt.is_queued_for_deletion():
		return # a newer question took its place
	if is_inside_tree() and not is_queued_for_deletion() and has_unsaved_changes():
		_on_keep_editing()


## The changes stay, so what they are about should be what is selected.
func _on_keep_editing() -> void:
	pass


static func _read_input_values(node: Node) -> Array:
	var values: Array = []
	for child in node.get_children():
		if child.is_queued_for_deletion():
			continue
		if child is AbstractLineInput:
			if (child as AbstractLineInput).editable:
				values.append((child as AbstractLineInput)._get_current_text())
			continue
		if child is LineEdit:
			if (child as LineEdit).editable:
				values.append((child as LineEdit).text)
			continue
		if child is TextEdit:
			if (child as TextEdit).editable:
				values.append((child as TextEdit).text)
			continue
		if child is SpinBox:
			if (child as SpinBox).get_line_edit().has_focus(): # half typed. Without the focus its text may still be older than its value
				(child as SpinBox).apply()
			values.append((child as SpinBox).value)
			continue
		if child is OptionButton:
			values.append((child as OptionButton).selected)
			continue
		if child is CheckBox or child is CheckButton or child is ToggleButton:
			values.append((child as BaseButton).button_pressed)
		values.append_array(_read_input_values(child))
	return values

## Tells the window manager to close this window
func close_window():
	close_window_requested.emit(_window_name)
	close_window_requesed_no_arg.emit()

## Called by the window manager once the window is closed and forgotten.
func leave() -> void:
	queue_free()

## Primarily used by Window Manager to save position (plus other details
func export_window_details() -> Dictionary:
	return {
		"position": _floating_position if docked else position,
		"in_users_place": moved_by_user or in_users_place,
		"size": _chosen_size,
	}

## First time window is spawned, put some default data in [WindowManager]
func export_default_window_details() -> Dictionary:
	return {
		"position": window_spawn_location,
	}

## Primarily used by Window Manager to load position (plus other details)
func import_window_details(previous_data: Dictionary) -> void:
	position = previous_data["position"]
	in_users_place = previous_data.get("in_users_place", false)
	_floating_position = position
	var old_size: Vector2 = previous_data.get("size", Vector2.ZERO)
	if _chosen_size != Vector2.ZERO and old_size != Vector2.ZERO:
		_chosen_size = old_size
		size = old_size

## For windows about what is selected: they stand in the right panel, and are windows of their own only while that is hidden.
## Set it in _init.
var docks: bool = false
var docked: bool = false
var _floating_position: Vector2 = Vector2.ZERO


## Fills the right panel. False when that is hidden.
func _dock() -> bool:
	var was_docked := docked
	docked = BV.UI.workspace.is_shown(Workspace.SIDE.RIGHT)
	_titlebar.mouse_filter = Control.MOUSE_FILTER_IGNORE if docked else Control.MOUSE_FILTER_STOP
	_titlebar.enable_close_button = not docked
	_window_panel.theme_type_variation = &"WorkspacePanel" if docked else &""
	if not docked:
		if was_docked:
			_window_panel.size_flags_vertical = Control.SIZE_FILL
			position = _floating_position
		return false
	_fitting = true
	scale = Vector2.ONE
	custom_minimum_size = Vector2.ZERO
	_window_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if _window_margin.find_child("WindowInternalsScroll", true, false) == null:
		_make_content_scroll()
	var rect: Rect2 = BV.UI.workspace.dock_rect(Workspace.SIDE.RIGHT)
	var needed: float = maxf(get_combined_minimum_size().x, 1.0)
	if needed > rect.size.x + 1.0: # drawn smaller, so that every value and button is in view
		scale = Vector2.ONE * (rect.size.x / needed)
	position = rect.position
	size = rect.size / scale
	_fitting = false
	return true


## Whether the next click belongs on an area in the view, which this window must not cover.
func asks_for_areas() -> bool:
	return false


## The end that is known of the connection this window makes.
func area_to_connect() -> AbstractCorticalArea:
	return null


## Whether this window is about [param object].
func shows_object(_object: GenomeObject) -> bool:
	return false


## Called once the first layout is done.
func fit_into(room: Rect2) -> void:
	if docks and _dock():
		return
	_fitting = true # each new size reports back to the window manager, which would fit it again
	_room = room
	scale = Vector2.ONE
	if is_resizable():
		custom_minimum_size = Vector2.ZERO
	if _chosen_size != Vector2.ZERO: # it had less room before
		size = _wanted_size().min(room.size)
	if size.x > room.size.x:
		custom_minimum_size.x = minf(custom_minimum_size.x, room.size.x)
		size.x = room.size.x
	if size.y > room.size.y:
		custom_minimum_size.y = minf(custom_minimum_size.y, room.size.y)
	fit_height(room.size.y)
	if size.x > room.size.x: # a large interface in a small window: drawn smaller, so that every button can be reached
		scale = Vector2.ONE * (room.size.x / size.x)
		fit_height(room.size.y / scale.y)
	position = position.clamp(room.position, (room.end - size * scale).max(room.position))
	_fitting = false


func is_fitting() -> bool:
	return _fitting


## Text that wraps makes a window grow during its first layout, so it goes back to the size it needs. What is still too tall
## for [param room] scrolls.
func fit_height(room: float) -> void:
	_room_height = room
	if is_resizable() or squeezed_size != Vector2.ZERO: # it gave way to other windows
		room = minf(room, _wanted_size().y)
	size = Vector2(size.x, minf(_wanted_size().y, room))
	var scroll := _window_margin.find_child("WindowInternalsScroll", true, false) as ScrollContainer
	if scroll != null and is_resizable():
		return
	if scroll != null:
		var hidden_part: float = _window_internals.get_combined_minimum_size().y - scroll.get_combined_minimum_size().y
		size = Vector2(size.x, minf(get_combined_minimum_size().y + maxf(hidden_part, 0.0), room))
		return
	if get_combined_minimum_size().y <= room:
		return
	_make_content_scroll()
	custom_minimum_size.y = minf(custom_minimum_size.y, room)
	size = Vector2(size.x, room)


func _make_content_scroll() -> void:
	var typing_in: Control = get_viewport().gui_get_focus_owner() # moving it to another parent takes the keyboard from it
	var scroll := ScrollContainer.new()
	scroll.name = "WindowInternalsScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	(_window_margin.get_parent() as Control).size_flags_vertical = Control.SIZE_EXPAND_FILL
	var footer: Control = _footer()
	if footer == null:
		_window_margin.add_child(scroll)
	else:
		var box := VBoxContainer.new()
		box.name = "WindowInternalsBox"
		_window_margin.add_child(box)
		box.add_child(scroll)
		footer.reparent(box)
	_window_internals.reparent(scroll)
	if typing_in != null and is_ancestor_of(typing_in):
		typing_in.grab_focus()
	_window_internals.minimum_size_changed.connect(_refit, CONNECT_DEFERRED)
	_window_internals.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_window_internals.size_flags_vertical = Control.SIZE_EXPAND_FILL


## What stays in view below the part that scrolls, like the button that finishes the work.
func _footer() -> Control:
	return null


## The size of a window that the user can drag larger. Zero: as large as its content.
var _chosen_size: Vector2 = Vector2.ZERO
var _room_height: float = INF
var _room: Rect2 = Rect2()
var _fitting: bool = false
var squeezed_size: Vector2 = Vector2.ZERO ## Smaller than chosen, while other windows need the room. Zero: not squeezed.
var _least_size: Vector2 = Vector2.ZERO ## Unscaled. Zero: the user cannot change the size.
var _size_scale: float = 1.0 ## The interface scale that [member _chosen_size] was made for
var _corner_grabbed_at: Vector2 = Vector2.INF ## From the pointer to the corner. INF: not held
## The user dragged it, so it may be anywhere. Until then it stays over the view.
var moved_by_user: bool = false
var in_users_place: bool = false ## It opened where the user had dragged it before
var needed_width: float = 0.0 ## To be drawn at full size

const CORNER: float = 14.0


## Lets the user drag the lower right corner. The window opens at [param opening], or smaller when the view has less room, and
## what does not fit scrolls. Both sizes are for an interface size of 100 %.
func make_resizable(opening: Vector2, least: Vector2) -> void:
	_least_size = least
	_size_scale = BV.UI.theming.loaded_theme_scale.x
	_chosen_size = opening * _size_scale
	custom_minimum_size = Vector2.ZERO
	size = _chosen_size
	_window_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var corner := Control.new()
	corner.name = "ResizeCorner"
	corner.custom_minimum_size = Vector2.ONE * CORNER
	corner.size_flags_horizontal = Control.SIZE_SHRINK_END
	corner.size_flags_vertical = Control.SIZE_SHRINK_END
	corner.mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE
	corner.gui_input.connect(_on_corner_input)
	corner.draw.connect(func() -> void:
		for from_corner: float in [4.0, 9.0]:
			corner.draw_line(Vector2(CORNER - from_corner - 2.0, CORNER - 2.0), Vector2(CORNER - 2.0, CORNER - from_corner - 2.0), UIColors.GRIP, 1.5))
	_window_panel.add_child(corner)


## How wide the view has to be for this window to be easy to read. The side panels give way for it.
func wanted_view_width() -> float:
	return get_combined_minimum_size().x


func is_resizable() -> bool:
	return _least_size != Vector2.ZERO


## The size it was opened with or the user gave it.
func chosen_size() -> Vector2:
	return _chosen_size.max(get_combined_minimum_size())


func least_size() -> Vector2:
	return (_least_size * BV.UI.theming.loaded_theme_scale.x).max(get_combined_minimum_size()).min(chosen_size())


## Makes room for other windows. [constant Vector2.ZERO] gives it its own size again.
func squeeze(to: Vector2) -> void:
	squeezed_size = to
	size = _wanted_size()
	fit_height(_room_height)


## The height it takes when nothing in it has to scroll.
func full_height() -> float:
	var scroll := _window_margin.find_child("WindowInternalsScroll", true, false) as ScrollContainer
	var hidden_part: float = _window_internals.get_combined_minimum_size().y - scroll.get_combined_minimum_size().y if scroll != null else 0.0
	return get_combined_minimum_size().y + maxf(hidden_part, 0.0)


## Makes a window without a size of its own lower than its content, which scrolls then. 0 gives it its full height again.
func shorten(to: float, room: float) -> void:
	squeezed_size = Vector2(size.x, to) if to > 0.0 else Vector2.ZERO
	fit_height(to if to > 0.0 else room)


func _wanted_size() -> Vector2:
	return squeezed_size if squeezed_size != Vector2.ZERO else _chosen_size


func _on_corner_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_corner_grabbed_at = position + size - (event as InputEventMouseButton).global_position if event.is_pressed() else Vector2.INF
	elif event is InputEventMouseMotion and _corner_grabbed_at != Vector2.INF:
		moved_by_user = true
		squeezed_size = Vector2.ZERO
		var most: Vector2 = BV.WM.window_room().end - position
		_chosen_size = ((event as InputEventMouseMotion).global_position + _corner_grabbed_at - position).min(most).max(_least_size * BV.UI.theming.loaded_theme_scale.x)
		size = _chosen_size
		fit_height(BV.WM.window_room().size.y)


## Its content became taller or shorter while the window scrolls.
func _refit() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	if docked:
		_dock()
	else:
		fit_height(_room_height)


## Content that became shorter leaves a strip below the window where nothing is drawn but that still takes the clicks meant
## for what is behind it.
func _drop_empty_strip() -> void:
	if not is_inside_tree() or is_queued_for_deletion() or _fitting:
		return
	if _window_panel == null or _window_panel.size_flags_vertical & Control.SIZE_EXPAND:
		return
	if size.y > get_combined_minimum_size().y:
		size = Vector2(size.x, 0)


func shrink_window() -> void:
	if docked:
		_dock()
		return
	size = _wanted_size() if is_resizable() else Vector2.ZERO
	if _room_height != INF:
		fit_height(_room_height)

## Call to initialize window
func _setup_base_window(window_name: StringName) -> void:
	_window_name = window_name
	if not _titlebar.button_ref.pressed.is_connected(request_close_window):
		_titlebar.button_ref.pressed.connect(request_close_window)
	_titlebar.setup_from_window(self)
	if not _titlebar.clicked.is_connected(bring_window_to_top):
		_titlebar.clicked.connect(bring_window_to_top)
	if docks:
		_dock()

func _bring_to_top_if_click(event: InputEvent):
	if !(event is InputEventMouseButton):
		return
	var mouse_event: InputEventMouseButton = event as InputEventMouseButton
	if !(mouse_event.button_index in MOUSE_BUTTONS_THAT_BRING_WINDOW_TO_TOP):
		return
	if !mouse_event.pressed:
		return
	bring_window_to_top()

func _theme_updated(new_theme: Theme) -> void:
	theme = new_theme
	call_deferred("_delay_shrink_window")

func _delay_shrink_window():
	if docked:
		_dock()
		return
	if is_resizable():
		_chosen_size *= BV.UI.theming.loaded_theme_scale.x / _size_scale
		squeezed_size = Vector2.ZERO
		_size_scale = BV.UI.theming.loaded_theme_scale.x
	size = _chosen_size if is_resizable() else Vector2.ZERO
	if _room.has_area(): # it was placed before, for another interface size
		fit_into.call_deferred(_room)


## Condensed chrome: no title, no close button, a border drag handle, and dismiss on an outside click.
## Call after [method _ready] (the title bar and panel nodes must exist). Other windows keep the title bar
## until they call this. Buttons inside the panel keep their own clicks. A click on the scene, outside
## this window and outside [method _condensed_keep_open_rects], closes the window and is not consumed,
## so the scene still receives that click.
func apply_condensed_chrome() -> void:
	if _titlebar == null or _window_panel == null or _window_margin == null:
		push_error("BaseDraggableWindow: apply_condensed_chrome requires the window to be ready")
		return
	_condensed_chrome = true
	_titlebar.visible = false
	_titlebar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prepare_condensed_drag_surface(_window_panel)
	_prepare_condensed_drag_surface(_window_margin)


## True when a press at [param click_position] is outside the window and outside any extra rect that must stay open.
static func condensed_click_should_dismiss(window_rect: Rect2, click_position: Vector2, keep_open_rects: Array[Rect2] = []) -> bool:
	if window_rect.has_point(click_position):
		return false
	for keep_rect in keep_open_rects:
		if keep_rect.has_point(click_position):
			return false
	return true


## Keeps a grab-sized piece of the window on screen while dragging the border.
static func clamp_condensed_window_position(proposed: Vector2, window_size: Vector2, screen_size: Vector2, edge_buffer: float) -> Vector2:
	var buffer := maxf(edge_buffer, 0.0)
	var min_x := buffer - window_size.x
	var max_x := screen_size.x - buffer
	var min_y := buffer - window_size.y
	var max_y := screen_size.y - buffer
	if min_x > max_x:
		min_x = 0.0
		max_x = maxf(screen_size.x - window_size.x, 0.0)
	if min_y > max_y:
		min_y = 0.0
		max_y = maxf(screen_size.y - window_size.y, 0.0)
	return Vector2(clampf(proposed.x, min_x, max_x), clampf(proposed.y, min_y, max_y))


## Extra viewport rects that an outside click must not dismiss. Popups owned by the window override this.
func _condensed_keep_open_rects() -> Array[Rect2]:
	return []


## Subclasses override when outside-click dismiss should not use [method close_window] unchanged.
func _close_for_condensed_dismiss() -> void:
	close_window()


func _prepare_condensed_drag_surface(control: Control) -> void:
	if control == null:
		return
	control.mouse_filter = Control.MOUSE_FILTER_STOP
	control.mouse_default_cursor_shape = Control.CURSOR_MOVE
	if not control.gui_input.is_connected(_on_condensed_border_gui_input):
		control.gui_input.connect(_on_condensed_border_gui_input)


func _on_condensed_border_gui_input(event: InputEvent) -> void:
	if not _condensed_chrome or not (event is InputEventMouseButton):
		return
	var mouse_event := event as InputEventMouseButton
	if mouse_event.button_index != MOUSE_BUTTON_LEFT:
		return
	if mouse_event.pressed:
		_condensed_dragging = true
		_condensed_drag_offset = Vector2(position) - get_viewport().get_mouse_position()
		bring_window_to_top()
		return
	_finish_condensed_drag()


func _handle_condensed_chrome_input(event: InputEvent) -> void:
	if not _condensed_chrome:
		return
	if _condensed_dragging and event is InputEventMouseMotion:
		var proposed := _condensed_drag_offset + get_viewport().get_mouse_position()
		position = clamp_condensed_window_position(proposed, size, _condensed_screen_size(), _condensed_edge_buffer())
		return
	if not (event is InputEventMouseButton):
		return
	var mouse_event := event as InputEventMouseButton
	if _condensed_dragging:
		if not mouse_event.pressed:
			_finish_condensed_drag()
		return
	if not mouse_event.pressed:
		return
	if not (mouse_event.button_index in MOUSE_BUTTONS_THAT_BRING_WINDOW_TO_TOP):
		return
	if not condensed_click_should_dismiss(get_global_rect(), mouse_event.global_position, _condensed_keep_open_rects()):
		return
	_dismiss_condensed_window()


func _finish_condensed_drag() -> void:
	if not _condensed_dragging:
		return
	_condensed_dragging = false
	position = clamp_condensed_window_position(position, size, _condensed_screen_size(), _condensed_edge_buffer())


func _dismiss_condensed_window() -> void:
	if _condensed_dismissed:
		return
	_condensed_dismissed = true
	_close_for_condensed_dismiss()


func _condensed_edge_buffer() -> float:
	if _titlebar == null:
		return 0.0
	return float(_titlebar.screen_edge_buffer)


func _condensed_screen_size() -> Vector2:
	return BV.UI.theming.screen_size
