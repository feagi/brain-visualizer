extends RefCounted
class_name KeybindCatalog
## Keyboard and modifier shortcuts shown in the shortcuts window.
##
## The K key opens that window. Text fields keep the letter.


const KEY_SECTION := "section"
const KEY_KEYS := "keys"
const KEY_ACTION := "action"
const KEY_CONTEXT := "context"
## Fields for [method connection_inspector_target_index].
const SCENE_VISIBLE := "visible"
const SCENE_POINTER_INSIDE := "pointer_inside"
const SCENE_ACTIVE := "active"
const SCENE_COVERED := "covered"
const SCENE_AREA := "area"


## Index of the 3D scene backtick may toggle, or -1.
## A row needs [constant SCENE_VISIBLE], [constant SCENE_POINTER_INSIDE], and [constant SCENE_ACTIVE].
## [constant SCENE_COVERED] is the main scene sitting under an open split at the pointer.
## [constant SCENE_AREA] breaks ties by picking the smaller scene, which is the one in front.
static func connection_inspector_target_index(candidates: Array) -> int:
	var best := -1
	var best_area := INF
	for index in candidates.size():
		var row: Variant = candidates[index]
		if not (row is Dictionary):
			continue
		var candidate: Dictionary = row
		if not bool(candidate.get(SCENE_VISIBLE, false)):
			continue
		if not bool(candidate.get(SCENE_POINTER_INSIDE, false)):
			continue
		if not bool(candidate.get(SCENE_ACTIVE, false)):
			continue
		if bool(candidate.get(SCENE_COVERED, false)):
			continue
		var area := float(candidate.get(SCENE_AREA, INF))
		if best < 0 or area < best_area:
			best = index
			best_area = area
	return best


## Bare backtick, including the physical key so a non-US layout still toggles the inspector.
static func is_connection_inspector_shortcut(
	keycode: Key,
	physical_keycode: Key,
	with_command: bool,
	shift_pressed: bool,
	alt_pressed: bool,
	pressed: bool,
	echo: bool,
) -> bool:
	if not pressed or echo or with_command or shift_pressed or alt_pressed:
		return false
	return keycode == KEY_QUOTELEFT or physical_keycode == KEY_QUOTELEFT


## Bare K, including the physical key so a non-US layout still opens the window.
static func is_keybinds_shortcut(
	keycode: Key,
	physical_keycode: Key,
	with_command: bool,
	shift_pressed: bool,
	alt_pressed: bool,
	pressed: bool,
	echo: bool,
) -> bool:
	if not pressed or echo or with_command or shift_pressed or alt_pressed:
		return false
	return keycode == KEY_K or physical_keycode == KEY_K


## Bare 1, 2, or 3, including the keypad. 0 means this is not a split-layout shortcut.
## Ctrl/Cmd+1/2/3 stays available for framing a cortical area.
static func split_layout_digit(
	keycode: Key,
	physical_keycode: Key,
	with_command: bool,
	shift_pressed: bool,
	alt_pressed: bool,
	pressed: bool,
	echo: bool,
) -> int:
	if not pressed or echo or with_command or shift_pressed or alt_pressed:
		return 0
	if _is_digit_key(keycode, physical_keycode, KEY_1, KEY_KP_1):
		return 1
	if _is_digit_key(keycode, physical_keycode, KEY_2, KEY_KP_2):
		return 2
	if _is_digit_key(keycode, physical_keycode, KEY_3, KEY_KP_3):
		return 3
	return 0


## Ctrl/Cmd with +, - or 0: &"larger", &"smaller" or &"automatic", else &"".
## = counts as + because + is Shift and = on a US keyboard.
static func interface_size_shortcut(
	keycode: Key,
	physical_keycode: Key,
	with_command: bool,
	shift_pressed: bool,
	alt_pressed: bool,
	pressed: bool,
	echo: bool,
) -> StringName:
	if not pressed or echo or not with_command or alt_pressed:
		return &""
	if keycode in [KEY_PLUS, KEY_EQUAL, KEY_KP_ADD]:
		return &"larger"
	if shift_pressed:
		return &""
	if keycode in [KEY_MINUS, KEY_KP_SUBTRACT]:
		return &"smaller"
	if _is_digit_key(keycode, physical_keycode, KEY_0, KEY_KP_0):
		return &"automatic"
	return &""


## Layout for a split digit. 1 hides the split, 2 is side by side, 3 is stacked.
## Returns -1 when [param digit] is not 1, 2, or 3.
static func split_state_for_digit(digit: int) -> int:
	match digit:
		1:
			return TempSplit.STATES.CB_CLOSED
		2:
			return TempSplit.STATES.CB_HORIZONTAL
		3:
			return TempSplit.STATES.CB_VERTICAL
		_:
			return -1


static func _is_digit_key(keycode: Key, physical_keycode: Key, top_row: Key, keypad: Key) -> bool:
	return keycode == top_row or physical_keycode == top_row or keycode == keypad or physical_keycode == keypad


## A focused text field should receive K as a character.
static func focus_blocks_keybinds(focus_owner: Control) -> bool:
	return GenomeHistory.focus_blocks_history_shortcut(focus_owner)


## Rows in display order. Each row is one shortcut.
static func entries() -> Array[Dictionary]:
	return [
		_row("App", "K", "Open or close this shortcuts window", "Anywhere except a text field"),
		_row("App", "Ctrl/Cmd + S", "Download the brain: a genome, or a Genome+ or connectome with what it learned", "Anywhere"),
		_row("App", "Ctrl/Cmd + N", "Start an empty project", "Anywhere"),
		_row("App", "Ctrl/Cmd + O", "Open a genome, Genome+ or connectome in place of the running brain", "Anywhere"),
		_row("App", "Shift + A", "Open the Add menu under the pointer", "Anywhere except a text field"),
		_row("App", "Ctrl/Cmd + Shift + R", "Make a new connectivity rule", "Anywhere except a text field"),
		_row("App", "Ctrl/Cmd + +", "Make the interface larger", "Anywhere"),
		_row("App", "Ctrl/Cmd + -", "Make the interface smaller", "Anywhere"),
		_row("App", "Ctrl/Cmd + 0", "Set the interface size back to automatic", "Anywhere"),
		_row("App", "Ctrl/Cmd + F", "Go to the search field above the explorer, or back", "Anywhere"),
		_row("App", "O", "Show or hide the explorer on the left", "Anywhere except a text field"),
		_row("App", "N", "Show or hide the properties on the right", "Anywhere except a text field"),
		_row("App", "Ctrl/Cmd + Z", "Undo the last genome change", "Anywhere except a text field"),
		_row("App", "Ctrl/Cmd + Y or Shift + Ctrl/Cmd + Z", "Redo", "Anywhere except a text field"),
		_row("App", "`", "Show or hide the connection inspector. Every mapping in that scene is drawn", "Pointer over the active 3D scene"),
		_row("App", "Escape", "Stop Inspector when that button is showing. Otherwise close the front window, or cancel a move, a box select, or the current selection", "Anywhere"),
		_row("App", "Enter", "Confirm the open dialog, or confirm a move or resize", "Dialogs and 3D views"),
		_row("App", "1", "Show only the main 3D scene. Split tabs stay ready to reopen", "Anywhere except a text field"),
		_row("App", "2", "Switch to a vertical split", "Anywhere except a text field"),
		_row("App", "3", "Switch to a horizontal split", "Anywhere except a text field"),
		_row("Selection", "Ctrl/Cmd + C", "Copy the selected neurons, area or circuit", "Anywhere except a text field"),
		_row("Selection", "Ctrl/Cmd + V", "Paste neurons into the area under the pointer, or add another copied area or circuit", "Anywhere except a text field"),
		_row("Selection", "Ctrl/Cmd + click", "Add or remove that cortical area from the selection", "3D view"),
		_row("Selection", "Ctrl/Cmd or Shift + click", "Add that node to the selection", "Circuit Builder"),
		_row("Selection", "Shift + click", "Select or clear neurons under the pointer", "3D view"),
		_row("Selection", "Click or drag", "Select neurons in the layer. Shift adds, the wheel zooms, Ctrl/Cmd + A takes the whole layer", "Neurons in the properties"),
		_row("Selection", "Shift", "Keep mapping lines and show the count on each line", "3D view. Click a count to open the mapping editor"),
		_row("Selection", "Shift + drag", "Box-select cortical areas", "3D view"),
		_row("Selection", "Shift + drag", "Box-select nodes", "Circuit Builder"),
		_row("Selection", "Ctrl/Cmd + Shift + click", "Open the floating inspect view for that area", "3D view"),
		_row("Selection", "Ctrl/Cmd + A", "Select everything in the circuit you see", "Anywhere except a text field"),
		_row("Selection", "S, then X, Y or Z, then 0", "Organize the selection: level on that axis, evenly spaced, no overlap", "With at least two areas selected"),
		_row("Selection", "Ctrl/Cmd + D", "Duplicate the selected area or circuit", "Anywhere except a text field"),
		_row("Selection", "F2", "Rename the selected area, circuit or classifier", "Anywhere except a text field"),
		_row("Selection", "Delete", "Clear the selected neurons. With none selected, delete the selected areas and circuits after asking", "Anywhere except a text field"),
		_row("Selection", "Space", "Fire the selected neurons", "3D view"),
		_row("Camera", "Left drag", "Pan the view", "Empty space in Circuit Builder and Circuit Schematic"),
		_row("Camera", "W or Up", "Move the camera forward", "Pointer over a 3D view"),
		_row("Camera", "S or Down", "Move the camera back", "Pointer over a 3D view"),
		_row("Camera", "A or Left", "Move the camera left", "Pointer over a 3D view"),
		_row("Camera", "D or Right", "Move the camera right", "Pointer over a 3D view"),
		_row("Camera", "Shift", "Move and zoom faster", "Pointer over a 3D view"),
		_row("Camera", "T", "Top view", "Pointer over a 3D view"),
		_row("Camera", "B", "Bottom view", "Pointer over a 3D view"),
		_row("Camera", "F", "Front view", "Pointer over a 3D view"),
		_row("Camera", "L", "Left view", "Pointer over a 3D view"),
		_row("Camera", "R", "Right view", "Pointer over a 3D view"),
		_row("Camera", "Home", "Frame the whole brain from the front", "Pointer over a 3D view"),
		_row("Camera", "Ctrl/Cmd + 1 + click", "Frame that area on the XY plane", "3D view"),
		_row("Camera", "Ctrl/Cmd + 2 + click", "Frame that area on the XZ plane", "3D view"),
		_row("Camera", "Ctrl/Cmd + 3 + click", "Frame that area on the YZ plane", "3D view"),
		_row("Camera", "Alt/Option + drag", "Orbit around the selection", "3D view"),
		_row("Camera", "Middle drag", "Orbit around the selection", "3D view"),
	]


static func _row(section: String, keys: String, action: String, context: String) -> Dictionary:
	return {
		KEY_SECTION: section,
		KEY_KEYS: keys,
		KEY_ACTION: action,
		KEY_CONTEXT: context,
	}
