extends RefCounted
class_name BuiltInRules
## What FEAGI's built-in rules do, from its own code. FEAGI sends no description, and those rules have no vectors or patterns to look at.

const NOT_IN_FEAGI: String = "FEAGI lists this rule but does not carry it out yet. A connection with it makes no synapses."

const TEXTS: Dictionary = {
	"all_to_all": "Connects every neuron of the source to every neuron of the destination.",
	"projector": "Copies the picture in the source onto the destination and stretches or shrinks it to fit.",
	"centered_projector": "Copies the source onto the middle of the destination at the same size. What does not fit is left out.",
	"transpose_xy": "Like projector, with X and Y swapped.",
	"transpose_yz": "Like projector, with Y and Z swapped.",
	"transpose_xz": "Like projector, with X and Z swapped.",
	"tile": "Repeats a small source across a larger destination. A source larger than the destination is folded onto it instead.",
	"first_to_last": "One synapse: from the first neuron of the source (0, 0, 0) to the last one of the destination.",
	"last_to_first": "One synapse: from the last neuron of the source to the first one of the destination (0, 0, 0).",
	"sweeper": "Each neuron connects to the next position: one further along X, at the end of a row to the next Y, then to the next Z. On an area connected to itself, activity moves through it step by step.",
	"randomizer": "Each neuron of the source connects to one neuron of the destination that is picked at random.",
	"rotator_z": "Each layer along Z of the destination gets the source turned by another angle, from -90 to +90 degrees.",
	"bitmask_encoder_x": "Reads the source along X as the digits of a binary number. Each digit reaches every X position of the destination whose number contains it.",
	"bitmask_encoder_y": "Reads the source along Y as the digits of a binary number. Each digit reaches every Y position of the destination whose number contains it.",
	"bitmask_encoder_z": "Reads the source along Z as the digits of a binary number. Each digit reaches every Z position of the destination whose number contains it.",
	"bitmask_decoder_x": "Turns the X position in the source into a binary number, with one X position of the destination for each digit.",
	"bitmask_decoder_y": "Turns the Y position in the source into a binary number, with one Y position of the destination for each digit.",
	"bitmask_decoder_z": "Turns the Z position in the source into a binary number, with one Z position of the destination for each digit.",
	"episodic_memory": "Connects an area to a memory area, which then remembers the patterns that fire in it.",
	"episodic_scan": "Lets a memory area look for a remembered pattern anywhere in the source.",
	"associative_memory": "Links memories that are active together, so that one brings back the other.",
	"sequential_memory": "Links the memories of one memory area in the order they were made. It connects a memory area to itself.",
	"memory_replay": "FEAGI makes this connection itself, from a memory area to the area that shows what it remembers.",
	"expander_x": NOT_IN_FEAGI,
	"reducer_x": NOT_IN_FEAGI,
	"lateral_pairs_x": NOT_IN_FEAGI,
}


static func text_for(rule_name: StringName) -> String:
	return TEXTS.get(key_of(rule_name), "")


## The name that BV knows a built-in rule by. FEAGI 3.0 calls it "Transpose XY", the one before "transpose_xy".
static func key_of(rule_name: StringName) -> String:
	return String(rule_name).to_lower().replace(" ", "_")
