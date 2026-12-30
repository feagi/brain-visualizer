extends RefCounted
## Says whether a connected agent's [code]device_registrations[/code] need a cortical area.
## A registration names a unit by its kind and its number; FEAGI's record of an area says which unit
## the area belongs to (cortical_subtype and unit_id). Nothing is read from the cortical ID.
## Whenever the two can't be compared, the area counts as needed, and [enum Need] says so.

## Whether an area is needed. UNKNOWN: the two can't be compared, so it counts as needed.
enum Need { FREE, NEEDED, UNKNOWN }

const INPUT_SECTION: String = "input_units_and_encoder_properties"
const OUTPUT_SECTION: String = "output_units_and_decoder_properties"

## What a registration calls each kind of unit -> the cortical_subtype FEAGI gives its areas
const SENSOR_SUBTYPES: Dictionary = {
	"Infrared": "iinf", "Proximity": "ipro", "Shock": "ishk", "Battery": "ibat", "Servo": "isvm",
	"Force": "ifrc", "AnalogGPIO": "iagp", "DigitalGPIO": "idgp", "CountInput": "icnt",
	"RawIMU": "irim", "SmartIMU": "isim", "CartesianPosition": "icpo", "Vision": "iimg",
	"SegmentedVision": "isvi", "MiscData": "imis", "TextEnglishInput": "iten", "DepthMap": "idpt",
	"ObjectSegmentationInput": "iseg", "AudioInput": "iaud", "MidiInput": "imid",
}
const MOTOR_SUBTYPES: Dictionary = {
	"RotaryMotor": "omot", "PositionalServo": "opse", "Muscle": "omus", "Gaze": "ogaz",
	"CountOutput": "ocnt", "DynamicImageProcessing": "oifs", "SpatialPointer": "optr",
	"AngularPointer": "oang", "SimpleVisionOutput": "oimg", "MiscData": "omis",
	"TextEnglishOutput": "oten", "ObjectSegmentation": "oseg", "PoseEstimation": "opos",
	"AudioOutput": "oaud", "MidiOutput": "omid",
}

## [param agents] maps agent ID -> its entry in /v1/agent/capabilities/all. [param subtype] and
## [param unit_id] are the area's, empty and -1 when its record is not loaded.
static func is_required(agents: Dictionary, is_input: bool, subtype: String, unit_id: int) -> bool:
	return need(agents, is_input, subtype, unit_id) != Need.FREE

## NEEDED when any agent's registrations name the area's unit, even if others can't be read.
static func need(agents: Dictionary, is_input: bool, subtype: String, unit_id: int) -> Need:
	var section_name: String = INPUT_SECTION if is_input else OUTPUT_SECTION
	var subtypes: Dictionary = SENSOR_SUBTYPES if is_input else MOTOR_SUBTYPES
	var found: Need = Need.FREE
	for agent_id in agents:
		if str(agent_id).begins_with("bv_"):
			continue
		var entry: Variant = agents[agent_id]
		var registrations: Variant = (entry as Dictionary).get("device_registrations", null) if entry is Dictionary else null
		if not registrations is Dictionary:
			found = Need.UNKNOWN
			continue
		var section: Variant = (registrations as Dictionary).get(section_name, null)
		if section == null:
			continue
		if not section is Dictionary:
			found = Need.UNKNOWN
			continue
		for kind in section:
			match _kind_need(section[kind], str(subtypes.get(str(kind), "")), subtype, unit_id):
				Need.NEEDED:
					return Need.NEEDED
				Need.UNKNOWN:
					found = Need.UNKNOWN
	return found

static func _kind_need(units: Variant, kind_subtype: String, subtype: String, unit_id: int) -> Need:
	if not units is Array:
		return Need.UNKNOWN
	if (units as Array).is_empty():
		return Need.FREE
	if kind_subtype.is_empty() or subtype.is_empty() or unit_id < 0:
		return Need.UNKNOWN
	if kind_subtype != subtype:
		return Need.FREE
	var found: Need = Need.FREE
	for unit in units:
		# Each unit is [definition, coder settings]
		var number: Variant = null
		if unit is Array and not (unit as Array).is_empty() and unit[0] is Dictionary:
			number = (unit[0] as Dictionary).get("cortical_unit_index", null)
		if not (number is int or number is float):
			found = Need.UNKNOWN
		elif int(number) == unit_id:
			return Need.NEEDED
	return found
