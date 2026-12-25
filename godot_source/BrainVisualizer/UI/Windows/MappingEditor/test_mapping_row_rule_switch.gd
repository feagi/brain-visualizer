extends Node
## Learning in a mapping row when the user switches to and from associative_memory, which can't do without it.
## Run: godot --headless --path godot_source res://BrainVisualizer/UI/Windows/MappingEditor/test_mapping_row_rule_switch.tscn

const ROW_SCENE: PackedScene = preload("res://BrainVisualizer/UI/Windows/MappingEditor/MappingEditorRowGeneric.tscn")
const OFF: int = MappingEditorRowGeneric._MODE_OFF
const STDP: int = MappingEditorRowGeneric._MODE_STDP
const RSTDP: int = MappingEditorRowGeneric._MODE_RSTDP

var _failures: int = 0
var _associative: BaseMorphology = NullMorphology.new()
var _other: BaseMorphology = NullMorphology.new()


func _ready() -> void:
	await _add_main_window_stand_in()
	_run_tests()


## The row reads the theme and its scale from BV.UI, which finds the main window by its path.
func _add_main_window_stand_in() -> void:
	var bv_script := GDScript.new()
	bv_script.source_code = "extends BrainVisualizer\nfunc _ready() -> void:\n\tpass\n"
	bv_script.reload()
	var ui_script := GDScript.new()
	ui_script.source_code = "extends UIManager\nfunc _ready() -> void:\n\t_selection_system = SelectionSystem.new()\n"
	ui_script.reload()
	var bv_node := Node.new()
	bv_node.set_script(bv_script)
	bv_node.name = "BrainVisualizer"
	var ui_node := Node.new()
	ui_node.set_script(ui_script)
	ui_node.name = "UIManager"
	var version_label := Label.new() # UIManager sets its theme
	version_label.name = "VersionLabel"
	ui_node.add_child(version_label)
	bv_node.add_child(ui_node)
	get_tree().root.add_child.call_deferred(bv_node)
	await get_tree().process_frame
	await get_tree().process_frame


func _run_tests() -> void:
	_associative.name = &"associative_memory"
	_other.name = &"Projector"

	var row := await _spawn_row()
	_expect("a new row starts without learning", row, OFF)
	row._on_morphology_selected(_associative)
	_expect("associative_memory switches learning on", row, STDP)
	row._on_morphology_selected(_other)
	_expect("leaving it switches learning off again", row, OFF)
	row._on_morphology_selected(_associative)
	_expect("associative_memory a second time", row, STDP)
	row._on_morphology_selected(_other)
	_expect("leaving it a second time", row, OFF)

	row = await _spawn_row()
	_choose(row, STDP)
	row._on_morphology_selected(_associative)
	row._on_morphology_selected(_other)
	_expect("learning the user chose before stays", row, STDP)

	row = await _spawn_row()
	row._on_morphology_selected(_associative)
	_choose(row, RSTDP)
	row._on_morphology_selected(_other)
	_expect("learning the user chose on associative_memory stays", row, RSTDP)

	if _failures == 0:
		print("Mapping row rule switch tests: PASS")
		get_tree().quit(0)
	else:
		push_error("Mapping row rule switch tests: FAIL (%d)" % _failures)
		get_tree().quit(1)


func _spawn_row() -> MappingEditorRowGeneric:
	var row: MappingEditorRowGeneric = ROW_SCENE.instantiate()
	add_child(row)
	await get_tree().process_frame
	return row


## Picks a mode the way a click does.
func _choose(row: MappingEditorRowGeneric, mode: int) -> void:
	row._select_plasticity_mode(mode)
	row._plasticity_mode.item_selected.emit(row._plasticity_mode.selected)


func _expect(label: String, row: MappingEditorRowGeneric, mode: int) -> void:
	if row._get_selected_plasticity_mode() != mode:
		push_error("%s: expected mode %d, got %d" % [label, mode, row._get_selected_plasticity_mode()])
		_failures += 1
