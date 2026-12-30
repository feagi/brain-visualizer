extends VisualizationFrameDecoder
class_name Type11NativeFrameDecoder
## Type 11 / FeagiByteContainer frames decoded by the FeagiDataDeserializer GDExtension (desktop and web).

var _deserializer = null


func get_format_name() -> String:
	return "Type 11 (native)"


func is_available() -> bool:
	# Instantiated lazily: the GDExtension may finish registering after the sink is created.
	if _deserializer == null and ClassDB.class_exists("FeagiDataDeserializer"):
		_deserializer = ClassDB.instantiate("FeagiDataDeserializer")
		if _deserializer == null:
			push_error("🦀 CRITICAL: Failed to instantiate FEAGI Rust deserializer!")
	return _deserializer != null


func supports_firing_store() -> bool:
	return true


func push_to_firing_store(store: RefCounted, frame: PackedByteArray, now_ms: int) -> String:
	return store.push_packet(frame, now_ms)


func decode_areas(frame: PackedByteArray, cortical_ids: PackedStringArray = PackedStringArray()) -> Dictionary:
	if cortical_ids.is_empty():
		return _deserializer.decode_type_11_data(frame)
	return _deserializer.decode_type_11_data_filtered(frame, cortical_ids)
