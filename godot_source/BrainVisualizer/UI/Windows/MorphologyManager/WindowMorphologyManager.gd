extends BaseDraggableWindow
class_name WindowMorphologyManager

const WINDOW_NAME: StringName = "morphology_manager"
var _UI_morphology_overviews: UIMorphologyOverviews

func _ready() -> void:
	super()
	_UI_morphology_overviews = _window_internals.get_node("UIMorphologyOverviews")
	_UI_morphology_overviews.confirm_leaving_rule = _on_other_rule_picked
	_UI_morphology_overviews.rule_loaded.connect(_on_rule_loaded)
	_UI_morphology_overviews.rule_saved.connect(_on_rule_saved)

func setup(morphology: BaseMorphology = null) -> void:
	_setup_base_window(WINDOW_NAME)
	_UI_morphology_overviews.repopulate_morphology_list()
	if morphology != null:
		load_morphology(morphology)

## The change is made, so nothing is left to do here, nor in the connection the rule was opened from. One with edits stays.
func _on_rule_saved(names: Array[StringName]) -> void:
	var editor: Variant = BV.WM.loaded_windows.get(WindowMappingEditor.WINDOW_NAME)
	if is_instance_valid(editor) and (editor as WindowMappingEditor).uses_only_as_saved(names):
		(editor as WindowMappingEditor).close_window()
	close_window()

## Only the rule's own fields count, not the list filter beside them.
func _on_rule_loaded() -> void:
	track_unsaved_input(_UI_morphology_overviews.get_node("SelectedDetails"))

func _on_other_rule_picked(morphology: BaseMorphology) -> void:
	if not has_unsaved_changes():
		_UI_morphology_overviews.load_morphology(morphology)
		return
	ask_to_discard_changes(_UI_morphology_overviews.load_morphology.bind(morphology, true))
	_UI_morphology_overviews.mark_loaded_rule_in_list()

func load_morphology(morphology: BaseMorphology) -> void:
	_UI_morphology_overviews.load_morphology(morphology, true)


