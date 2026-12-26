extends ReadingWindow
class_name WindowGenomeChangeHistory
## Session table of genome changes from this member and teammates.
##
## Opens wide enough for Time, Who, Target, and Action on one line. The right
## edge, bottom edge, and corner drag to resize. Who is bold and colored. The
## cortical name is colored and uses the normal weight.

const WINDOW_NAME: StringName = "genome_change_history"
## Smallest size the user can drag to. Four columns still fit.
const MIN_WINDOW_SIZE: Vector2 = Vector2(560, 300)
## Size used on a normal display.
const OPENING_PREFERRED: Vector2 = Vector2(760, 460)
## Cap so a very large display does not open the list across the whole screen.
const OPENING_MAX: Vector2 = Vector2(1000, 700)
const OPENING_SHARE: Vector2 = Vector2(0.55, 0.62) ## Of the view
const _TIME_SAMPLE: String = "0000-00-00 00:00:00"
const _ACTION_WIDTH: float = 240.0
const _TARGET_WIDTH: float = 180.0
const _WHO_COLOR: Color = UIColors.LINK
const _TARGET_COLOR: Color = UIColors.WARNING

var _rows: VBoxContainer
var _header_time: Label
var _header_who: Label
var _scroll: ScrollContainer


func setup() -> void:
	_setup_base_window(WINDOW_NAME)
	_titlebar.title = "Change history"
	_apply_opening_size()
	call_deferred("_apply_opening_size")
	_add_resize_edges()
	_window_internals.add_child(_header_row())
	var rule := ColorRect.new()
	rule.color = UIColors.BORDER_FAINT
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_window_internals.add_child(rule)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_window_internals.add_child(_scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 8)
	_scroll.add_child(_rows)
	var events: Node = get_node_or_null("/root/DesktopTeamEvents")
	if events != null:
		events.change_history_changed.connect(_refresh)
		events.mark_change_history_seen()
	_refresh()


func _least_reading_size() -> Vector2:
	return MIN_WINDOW_SIZE


func _opening_size_in(room: Vector2) -> Vector2:
	return opening_window_size(room)


static func opening_window_size(room: Vector2) -> Vector2:
	return opening_size(room, OPENING_PREFERRED, OPENING_MAX, OPENING_SHARE)


func _exit_tree() -> void:
	var events: Node = get_node_or_null("/root/DesktopTeamEvents")
	if events != null and events.has_method("mark_history_window_closed"):
		events.mark_history_window_closed()


func _refresh() -> void:
	if _rows == null:
		return
	var events: Node = get_node_or_null("/root/DesktopTeamEvents")
	for child in _rows.get_children():
		child.queue_free()
	var history: Array = []
	var names_by_agent: Dictionary = {}
	if events != null:
		history = TeamBranchText.grouped_history(events.change_history)
		names_by_agent = events.member_names
	if history.is_empty():
		var empty := Label.new()
		empty.text = "No genome changes yet."
		empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_rows.add_child(empty)
		return
	var time_width := _time_column_width()
	var who_width := _who_column_width(history, names_by_agent)
	if _header_time != null:
		_header_time.custom_minimum_size.x = time_width
	if _header_who != null:
		_header_who.custom_minimum_size.x = who_width
	for index in range(history.size() - 1, -1, -1):
		var event: Dictionary = history[index]
		var shown := event.duplicate()
		shown["actor_display_name"] = TeamBranchText.actor_name(event, names_by_agent)
		var tips := _row_tooltips(event, str(shown["actor_display_name"]))
		if int(event.get("group_count", 0)) <= 1:
			shown["target_id"] = _target_text(event)
		_rows.add_child(_data_row(TeamBranchText.history_columns(shown), time_width, who_width, tips))


func _header_row() -> HBoxContainer:
	var row := _column_row()
	var header_color := UIColors.TEXT_FAINT
	_header_time = _plain_cell("Time", _time_column_width(), false, false, header_color)
	row.add_child(_header_time)
	_header_who = _plain_cell("Who", _measure_text("Who", true), false, false, header_color)
	row.add_child(_header_who)
	row.add_child(_plain_cell("Target", _TARGET_WIDTH * BV.UI.theming.loaded_theme_scale.x, true, false, header_color))
	row.add_child(_plain_cell("Action", _ACTION_WIDTH * BV.UI.theming.loaded_theme_scale.x, true, false, header_color))
	return row


func _data_row(columns: Dictionary, time_width: float, who_width: float, tips: Dictionary = {}) -> HBoxContainer:
	var row := _column_row()
	row.add_child(_plain_cell(str(columns.get("time", "")), time_width, false, false, UIColors.TEXT_DIM))
	row.add_child(_with_tooltip(_plain_cell(str(columns.get("who", "")), who_width, false, true, _WHO_COLOR), str(tips.get("who", ""))))
	row.add_child(_with_tooltip(_plain_cell(str(columns.get("target", "")), _TARGET_WIDTH * BV.UI.theming.loaded_theme_scale.x, true, false, _TARGET_COLOR), str(tips.get("target", ""))))
	row.add_child(_plain_cell(str(columns.get("action", "")), _ACTION_WIDTH * BV.UI.theming.loaded_theme_scale.x, true, false, UIColors.TEXT))
	return row


func _column_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 12)
	return row


func _plain_cell(text: String, min_width: float, expand: bool, bold: bool, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.clip_text = false
	label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if expand else TextServer.AUTOWRAP_OFF
	label.custom_minimum_size = Vector2(min_width, 0)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL if expand else Control.SIZE_SHRINK_BEGIN
	label.add_theme_color_override("font_color", color)
	if bold:
		var base := get_theme_font("font", "Label")
		if base != null:
			var heavy := FontVariation.new()
			heavy.base_font = base
			heavy.variation_embolden = 1.0
			label.add_theme_font_override("font", heavy)
	return label


func _time_column_width() -> float:
	return _measure_text(_TIME_SAMPLE, false)


## Who is one line. The column is as wide as the longest name so the text is not clipped.
func _who_column_width(history: Array, names_by_agent: Dictionary) -> float:
	var widest := _measure_text("Who", true)
	for event in history:
		if typeof(event) != TYPE_DICTIONARY:
			continue
		widest = maxf(widest, _measure_text(TeamBranchText.actor_name(event, names_by_agent), true))
	return widest


## Hover text: the account behind an unnamed teammate, and the areas in a folded move.
func _row_tooltips(event: Dictionary, who: String) -> Dictionary:
	var tips := {}
	var agent := str(event.get("agent_id", "")).strip_edges()
	if who == "A teammate" and agent != "":
		tips["who"] = "Teammate account %s. Their name shows once Neurorobotics Studio sends the team list." % agent
	var count := int(event.get("group_count", 0))
	if count > 1:
		var names := PackedStringArray(event.get("group_labels", PackedStringArray()))
		if names.is_empty():
			names = _names_for_ids(event.get("target_ids", []))
		tips["target"] = "%d layout moves in the same second, shown as one row:\n%s" % [count, ", ".join(names)]
	return tips


func _with_tooltip(label: Label, tip: String) -> Label:
	if tip != "":
		label.tooltip_text = tip
		label.mouse_filter = Control.MOUSE_FILTER_PASS
	return label


func _measure_text(text: String, bold: bool) -> float:
	var font := get_theme_font("font", "Label")
	var font_size := get_theme_font_size("font_size", "Label")
	if font == null or text.strip_edges() == "":
		return 48.0
	var measured := font
	if bold:
		var heavy := FontVariation.new()
		heavy.base_font = font
		heavy.variation_embolden = 1.0
		measured = heavy
	return measured.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 16.0


## Prefer a stored name. Otherwise use the live area or region name for each id.
func _target_text(event: Dictionary) -> String:
	var label := str(event.get("target_id", "")).strip_edges()
	var ids: Array = event.get("target_ids", [])
	if ids.is_empty() and TeamBranchText.looks_like_cortical_id(label):
		ids = [label]
	var resolved := _names_for_ids(ids)
	var operation := str(event.get("operation", ""))
	var is_link := operation == "update_cortical_mapping" or operation == "rekey_memory_twin_source"
	if is_link and resolved.size() >= 2:
		return "%s → %s" % [resolved[0], resolved[1]]
	if label != "" and not TeamBranchText.looks_like_cortical_id(label) and label != "a cortical area" and label != "a connection":
		return label
	if resolved.size() > 0:
		return ", ".join(resolved)
	if label != "":
		return label
	return "the genome"


func _names_for_ids(ids: Array) -> PackedStringArray:
	var names := PackedStringArray()
	var found_real := false
	for raw_id in ids:
		var cached := _cached_name(str(raw_id))
		if cached == "":
			names.append("a cortical area")
			continue
		names.append(cached)
		found_real = true
	if not found_real:
		return PackedStringArray()
	return names


func _cached_name(element_id: String) -> String:
	var core := get_node_or_null("/root/FeagiCore")
	if core == null:
		return ""
	var cache = core.get("feagi_local_cache")
	if cache == null:
		return ""
	var areas = cache.get("cortical_areas")
	if areas != null:
		var area_table = areas.get("available_cortical_areas")
		if typeof(area_table) == TYPE_DICTIONARY and element_id in area_table:
			var area_name := str(area_table[element_id].get("friendly_name")).strip_edges()
			if area_name != "" and area_name != "<null>":
				return area_name
	var regions = cache.get("brain_regions")
	if regions != null:
		var region_table = regions.get("available_brain_regions")
		if typeof(region_table) == TYPE_DICTIONARY and element_id in region_table:
			var region_name := str(region_table[element_id].get("friendly_name")).strip_edges()
			if region_name != "" and region_name != "<null>":
				return region_name
	return TeamBranchText.past_name(element_id)

