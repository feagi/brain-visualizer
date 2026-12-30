extends VBoxContainer
class_name MappingEditorLearnedCount
## How many synapses a memory area has learned toward another area, and the limit. Read only.

const FULL_NOTE: String = "Full: the synapses it has keep learning, but no new ones form."

var _count: Label
var _full_note: Label
var _pair_key: String = ""

func _init() -> void:
	name = "LearnedCount"
	visible = false
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	var label := Label.new()
	label.text = "Synapses"
	label.custom_minimum_size = Vector2(160, 0)
	row.add_child(label)
	_count = Label.new()
	row.add_child(_count)
	add_child(row)
	_full_note = Label.new()
	_full_note.text = FULL_NOTE
	add_child(_full_note)

## Reads the pair's numbers from FEAGI. Hidden if the pair has no learned synapses to count.
func show_pair(source: AbstractCorticalArea, destination: AbstractCorticalArea) -> void:
	visible = false
	if source == null or destination == null:
		_pair_key = ""
		return
	var key: String = "%s>%s" % [source.cortical_ID, destination.cortical_ID]
	_pair_key = key
	var out: FeagiRequestOutput = await FeagiCore.requests.areas.get_cortical_area(source.cortical_ID, false)
	if not is_instance_valid(self) or key != _pair_key or out == null or not out.success:
		return
	show_area(out.decode_response_as_dict(), String(destination.cortical_ID))

## Takes the numbers from a memory area's properties. Hidden if it has learned nothing toward the area.
func show_area(area: Dictionary, destination_id: String) -> void:
	visible = false
	var mappings: Variant = area.get("associative_mappings", null)
	if not mappings is Dictionary and area.get("properties", null) is Dictionary:
		mappings = area["properties"].get("associative_mappings", null)
	if not mappings is Dictionary or not mappings.get(destination_id, null) is Dictionary:
		return
	var learned: Dictionary = mappings[destination_id]
	show_numbers(float(learned.get("synapse_count", 0)), float(learned.get("synapse_limit", 0)))

func show_numbers(count: float, most: float) -> void:
	visible = true
	_count.text = count_text(int(count), int(most))
	_full_note.visible = count >= most

static func count_text(count: int, most: int) -> String:
	var text: String = "%s of at most %s" % [_grouped(count), _grouped(most)]
	return text + " (full)" if count >= most else text

## 12480 as "12,480".
static func _grouped(number: int) -> String:
	var digits: String = str(number)
	for at in range(digits.length() - 3, 0, -3):
		digits = digits.insert(at, ",")
	return digits
