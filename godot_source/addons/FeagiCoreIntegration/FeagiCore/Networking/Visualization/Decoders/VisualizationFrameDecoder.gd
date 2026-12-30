extends RefCounted
class_name VisualizationFrameDecoder
## Decodes one visualization frame for [FEAGIVisualizationSink]. One implementation per stream format
## (Type 11 byte containers, and the bits of the new feagi-core). The sink only talks to this
## interface, so the firing store, bulk-decode registry, recorder and live inspector work with
## any format.


## Human-readable format name for logs.
func get_format_name() -> String:
	return "none"


## Whether frames can be decoded right now.
func is_available() -> bool:
	return false


## Whether frames arriving before [method is_available] should be queued (e.g. a decoder still loading)
## rather than dropped.
func queue_until_available() -> bool:
	return false


## Whether [method push_to_firing_store] is implemented. Without it, every area goes through [method decode_areas].
func supports_firing_store() -> bool:
	return false


## Hand [param frame] to the firing store as one burst that arrived at [param now_ms]. Returns an error, empty when it worked.
func push_to_firing_store(_store: RefCounted, _frame: PackedByteArray, _now_ms: int) -> String:
	return "%s cannot fill the firing store" % get_format_name()


## Cortical IDs of the areas with a neuron firing in [param frame], for formats that know it without decoding. Empty
## otherwise: then the firing store's counts say which areas fire.
func get_firing_areas(_frame: PackedByteArray) -> Array[StringName]:
	return []


## Decode [param frame] into {success, error, areas: {cortical_id: {x_array, y_array, z_array, p_array}}},
## with cortical IDs as base64 strings. A non-empty [param cortical_ids] limits the result to those areas
## (case-insensitive); decoders may ignore it and return every area.
func decode_areas(_frame: PackedByteArray, _cortical_ids: PackedStringArray = PackedStringArray()) -> Dictionary:
	return {"success": false, "error": "%s cannot decode frames" % get_format_name()}
