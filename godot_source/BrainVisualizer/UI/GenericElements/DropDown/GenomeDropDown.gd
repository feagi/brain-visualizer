@abstract
extends OptionButton
class_name GenomeDropDown
## A choose-list of things in the genome that follows what is added, renamed and deleted. See the classes that extend it.

var _listed: Array = []
var _default_width: float


@abstract func _name_of(item: Variant) -> String
## What stays the same when the genome is read again.
@abstract func _id_of(item: Variant) -> StringName
## Lists what is there and connects to the signals of the cache.
@abstract func _follow_cache() -> void
@abstract func _user_picked(item: Variant) -> void


func _ready() -> void:
	_default_width = custom_minimum_size.x
	_follow_cache()
	item_selected.connect(func(index: int) -> void: _user_picked(_listed[index]))
	BV.UI.theming.theme_changed.connect(_on_theme_change)
	_on_theme_change()


## Choose nothing.
func deselect_all() -> void:
	select(-1)


func _selected_item() -> Variant:
	return _listed[selected] if selected >= 0 and selected < _listed.size() else null


func _select_item(item: Variant) -> void:
	var index: int = _listed.find(item)
	if index == -1:
		push_warning("%s: cannot choose what is not in the list" % name)
		return
	select(index)


func _add(item: Variant) -> void:
	if item in _listed:
		return
	_listed.append(item)
	add_item(_name_of(item))
	get_popup().set_item_as_radio_checkable(item_count - 1, false) # no circle in front
	if item is GenomeObject:
		var renamed: Callable = _on_renamed.bind(item).unbind(1)
		if not (item as GenomeObject).friendly_name_updated.is_connected(renamed):
			(item as GenomeObject).friendly_name_updated.connect(renamed)


func _on_renamed(item: Variant) -> void:
	var index: int = _listed.find(item)
	if index != -1:
		set_item_text(index, _name_of(item))


func _remove(item: Variant) -> void:
	var index: int = _listed.find(item)
	if index != -1:
		_listed.remove_at(index)
		remove_item(index)


## Lists [param items] instead. With [param keep_choice] the same one stays chosen, or none when it is gone.
func _list(items: Array, keep_choice: bool) -> void:
	var chosen: Variant = _selected_item()
	var chosen_id: StringName = _id_of(chosen) if keep_choice and chosen != null else &""
	_listed = []
	clear()
	for item: Variant in items:
		_add(item)
	if chosen_id != &"":
		select(_listed.find_custom(func(item: Variant) -> bool: return _id_of(item) == chosen_id))


func _on_theme_change(_new_theme: Theme = null) -> void:
	custom_minimum_size.x = _default_width * BV.UI.theming.loaded_theme_scale.x
