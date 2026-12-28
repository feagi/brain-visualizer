extends Node
class_name FEAGIVisualizationSink
## Single consumer of the FEAGI data stream, whatever transport delivered it (WebSocket, shared
## memory, zenoh). Transports hand raw packet bytes to [method ingest_packet]; this node routes
## them, keeps [member firing_store] up to date for the Brain Monitors, and hands decoded arrays to the firing
## recorder and the live inspector.

signal FEAGI_sent_direct_neural_points_bulk(cortical_ID: StringName, x_array: PackedInt32Array, y_array: PackedInt32Array, z_array: PackedInt32Array, p_array: PackedFloat32Array)
## The decoded arrays of each burst, only for areas registered in [member bulk_decode_registry]: {cortical_id: {x_array, y_array, z_array, p_array}}.
signal decoded_areas(areas: Dictionary)
signal FEAGI_sent_SVO_data(cortical_ID: StringName, SVO_data: PackedByteArray)
signal feagi_return_visual_data(SingleRawImage: PackedByteArray)

const MISSING_AREA_WARNING_INTERVAL: float = 10.0  # Only warn every 10 seconds per area
const _FRAME_ERROR_LOG_INTERVAL_MS: int = 5000
## A longer time between two frames is a break in the stream, not its rate
const _LONGEST_FRAME_INTERVAL_MS: int = 1000

# Opt-in Type 11 root-cause: set env BV_TYPE11_ROOTCAUSE=1
const _TYPE11_ROOTCAUSE_LOG_INTERVAL_MS: int = 2000

## What is firing now, for every area: a FeagiFiringStore, or a [FiringStoreScript] when the Rust extension does not have it (web).
## Each 3D scene draws from it.
var firing_store: RefCounted = null
## Fills in the bursts the live stream leaves out.
var history: FiringHistory = null
## Areas whose packets must also be decoded into arrays.
var bulk_decode_registry: Type11BulkDecodeRegistry = Type11BulkDecodeRegistry.new()
## Name of the decoder in use, or "none" when BV cannot decode this FEAGI's stream.
var frame_decoder_name: String:
	get: return _frame_decoder.get_format_name() if _frame_decoder != null else "none"
## Copies of cortical areas whose firing the 3D scenes draw.
var drawn_area_count: int:
	get: return firing_store.placed()
## Where the new feagi-core's areas have their bits, set by [FEAGINetworking]
var bit_visualization: FEAGIBitVisualization = null
## How long an area with an animation of its own stays lit after it fired, at least. The new feagi-core sends fewer
## frames than it bursts, so one burst is shorter than the time to the next frame, and those areas would flicker. 0 for
## streams with a frame per burst.
var activity_hold_seconds: float:
	get: return _activity_hold_seconds

var _activity_hold_seconds: float = 0.0
var _last_frame_ms: int = 0

# Decodes frames for the stream format in use; null when BV has no decoder for it.
var _frame_decoder: VisualizationFrameDecoder = null
# One-time warning when frames are dropped because no decoder can handle them (no silent drop)
var _decoder_missing_warned: bool = false
# Frames that arrived while the decoder was still loading (web WASM)
var _pending_frames: Array[PackedByteArray] = []

# Areas that react to firing with their own animation (power, memory...), and the registration they were read at.
var _reacting_areas: Array[AbstractCorticalArea] = []
var _reacting_generation: int = -1

# Missing cortical area handling
var _missing_cortical_areas: Dictionary = {}  # cortical_id -> {last_warning_time, fetch_attempted}
# Case-insensitive cortical area mapping cache
var _case_mapping_cache: Dictionary = {}  # lowercase_id -> actual_cached_id

var _last_frame_error_log_ms: int = -_FRAME_ERROR_LOG_INTERVAL_MS
var _type11_rootcause_last_log_ms: int = -_TYPE11_ROOTCAUSE_LOG_INTERVAL_MS
var _type11_rootcause: bool = is_type11_rootcause_enabled()


func _init() -> void:
	if ClassDB.class_exists("FeagiFiringStore") and OS.get_environment("BV_FIRING_STORE") != "script":
		firing_store = ClassDB.instantiate("FeagiFiringStore")
	else:
		firing_store = FiringStoreScript.new()
		if not OS.has_feature("web"):
			push_warning("[VIZ] Firing is drawn by the slower GDScript store: build/enable rust_extensions/feagi_data_deserializer.")


func _ready() -> void:
	set_process(false) # only runs while frames wait for a loading decoder
	history = FiringHistory.new(self)
	add_child(history)
	select_frame_decoder_for_protocol(FEAGINetworking.FEAGI_PROTOCOL.UNKNOWN)
	if FeagiCore.feagi_local_cache:
		FeagiCore.feagi_local_cache.genome_cache_replaced.connect(_on_genome_reloaded)
		FeagiCore.feagi_local_cache.cortical_areas_reloaded.connect(_on_genome_reloaded)


func _process(_delta: float) -> void:
	if _frame_decoder == null or not _frame_decoder.is_available():
		return
	var queued := _pending_frames
	_pending_frames = []
	set_process(false)
	for frame in queued:
		ingest_frame(frame)


## Route one FEAGI stream packet by its first byte: byte containers and Type 11 neuron data go to
## [method ingest_frame]; health JSON, raw images and legacy SVO go to their consumers. Every
## transport hands its binary packets here.
func ingest_packet(bytes: PackedByteArray) -> void:
	var structure_id = bytes[0] if bytes.size() > 0 else -1

	# SAFETY CHECK: Ensure we have data before processing
	if bytes.size() == 0:
		push_error("FEAGI: Cannot process empty byte array!")
		return

	# Current FeagiByteContainer versions (3, 4) wrap Type 11; the Rust/WASM decoders parse the container.
	if bytes[0] == 3 or bytes[0] == 4:
		ingest_frame(bytes)
		return

	# FEAGI Byte Container v2 (first byte == 2)
	# This is a wrapper format used by FEAGI (SHM/WS) that can contain one or more structures.
	# Format (from feagi-serialization::FeagiByteContainer):
	# - [0]   version (u8) == 2
	# - [1:3] increment_counter (u16 LE)
	# - [3]   struct_count (u8)
	# - then struct_count * u32 LE lengths
	# - then each structure payload (each payload begins with structure type, e.g., 1 or 11)
	if bytes[0] == 2:
		if bytes.size() < 4:
			push_error("FEAGI: Invalid ByteContainer v2 (too short)")
			return
		var struct_count := int(bytes[3])
		if struct_count <= 0:
			# Valid empty container
			return
		var lookup_len := 4 * struct_count
		var header_total := 4 + lookup_len
		if bytes.size() < header_total:
			push_error("FEAGI: Invalid ByteContainer v2 (header truncated)")
			return
		var data_off := header_total
		for i in range(struct_count):
			var len_off := 4 + i * 4
			var struct_len := int(bytes.decode_u32(len_off))
			if struct_len <= 0:
				continue
			if data_off + struct_len > bytes.size():
				push_error("FEAGI: Invalid ByteContainer v2 (structure out of bounds)")
				return
			var struct_bytes := bytes.slice(data_off, data_off + struct_len)
			ingest_packet(struct_bytes)
			data_off += struct_len
		return
	
	## respond as per type
	match(bytes[0]):
		1: # JSON wrapper (may be legacy status OR SHM JSON Type 11)
			bytes = bytes.slice(2)
			var text := bytes.get_string_from_ascii()
			# 🔍 TEMP DEBUG: Log JSON parsing (first 3)
			if not has_meta("_json_parse_count"):
				set_meta("_json_parse_count", 0)
			var json_count = get_meta("_json_parse_count")
			if json_count < 3:
				set_meta("_json_parse_count", json_count + 1)
			var dict_any: Variant = str_to_var(text)
			var dict: Dictionary = {}
			if typeof(dict_any) == TYPE_DICTIONARY:
				dict = dict_any
			else:
				var json_parsed = JSON.parse_string(text)
				if typeof(json_parsed) == TYPE_DICTIONARY:
					dict = json_parsed
				else:
					push_error("FEAGI: Unable to parse stream data (neither var nor json)!")
					return
			# 🔍 TEMP DEBUG: Log what keys we have
			# SHM JSON Type 11 passthrough
			if dict.has("type") and int(dict.get("type", -1)) == 11 and dict.has("areas") and typeof(dict["areas"]) == TYPE_DICTIONARY:
				var areas: Dictionary = dict["areas"]
				var decoded_areas: Dictionary = {}
				for cortical_id in areas.keys():
					var a = areas[cortical_id]
					if typeof(a) != TYPE_DICTIONARY:
						continue
					var x_arr := PackedInt32Array(a.get("x", []))
					decoded_areas[cortical_id] = {
						"x_array": x_arr,
						"y_array": PackedInt32Array(a.get("y", [])),
						"z_array": PackedInt32Array(a.get("z", [])),
						"p_array": PackedFloat32Array(a.get("p", [])),
					}
				apply_decoded_areas(decoded_areas)
				return
			if dict.has("status"):
				var dict_status = dict["status"]
				# 🔍 TEMP DEBUG: Log health data updates (first 5)
				if not has_meta("_health_update_count"):
					set_meta("_health_update_count", 0)
				var health_count = get_meta("_health_update_count")
				if health_count < 5:
					set_meta("_health_update_count", health_count + 1)
				FeagiCore.feagi_local_cache.update_health_from_FEAGI_dict(dict_status)
					
		7: # ActivatedNeuronLocation
			# ignore version for now
			push_warning("ActivatedNeuronLocation data type is deprecated!")
		8: # SingleRawImage
			# ignore version for now
			feagi_return_visual_data.emit(bytes)
		9: # multi structure
			# ignore version for now
			var number_contained_structures: int = bytes[2]
			var structure_start_index: int = 0 # cached
			var structure_length: int = 0 # cached
			var header_offset: int = 3 # cached, lets us know where to read from the subheader
			# 🔍 TEMP DEBUG: Log Type 9 processing (first 10)
			if not has_meta("_type9_log_count"):
				set_meta("_type9_log_count", 0)
			var type9_count = get_meta("_type9_log_count")
			if type9_count < 10:
				set_meta("_type9_log_count", type9_count + 1)
			for structure_index in range(number_contained_structures):
				structure_start_index = bytes.decode_u32(header_offset)        # Little Endian by default
				structure_length = bytes.decode_u32(header_offset + 4)        # Little Endian by default
				var structure_data = bytes.slice(structure_start_index, structure_start_index + structure_length)
				ingest_packet(structure_data)
				header_offset += 8
		10: # SVO neuron activations (legacy support)
			var cortical_ID: StringName = bytes.slice(2,8).get_string_from_ascii()
			var SVO_data: PackedByteArray = bytes.slice(8) # TODO this is not efficient at all
			FEAGI_sent_SVO_data.emit(cortical_ID, SVO_data)
			
			# TODO I dont like this
			var area: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(cortical_ID)
			if area:
				area.FEAGI_set_SVO_visualization_data(SVO_data)
		
		11: # Direct Neural Points (NEW - feagi-data-processing format with bulk arrays)
			ingest_frame(bytes)

		_: # Unknown
			print("   ❌ ROUTING: UNKNOWN structure type ", structure_id, " - ERROR!")
			push_error("Unknown data type %d recieved!" % bytes[0])


## Decode and apply one visualization frame with the current decoder. For Type 11 that is a
## FeagiByteContainer (first byte 2, 3 or 4) or raw Type 11 bytes (first byte 11).
func ingest_frame(frame: PackedByteArray) -> void:
	if frame.is_empty():
		return
	if _frame_decoder == null or not _frame_decoder.is_available():
		if _frame_decoder != null and _frame_decoder.queue_until_available():
			_pending_frames.append(frame.duplicate())
			set_process(true)
			return
		if not _decoder_missing_warned:
			_decoder_missing_warned = true
			var why := "no decoder for this FEAGI's stream format" if _frame_decoder == null else "%s decoder is not available (build/enable rust_extensions/feagi_data_deserializer)" % _frame_decoder.get_format_name()
			push_warning("[VIZ] Neural activity is not being processed: %s." % why)
		return
	if _frame_decoder.supports_firing_store() and (_frame_decoder is BitFrameDecoder or firing_store.has_method("push_packet")):
		_ingest_into_firing_store(frame)
	else:
		_ingest_decoding_all_areas(frame)


## Use [param decoder] for every following frame (e.g. a zenoh-format decoder). Null drops frames with a warning.
func set_frame_decoder(decoder: VisualizationFrameDecoder) -> void:
	_frame_decoder = decoder
	_decoder_missing_warned = false
	_pending_frames.clear()
	_activity_hold_seconds = 0.0
	_last_frame_ms = 0
	set_process(false)
	print("[VIZ] Frame decoder: %s" % ("none" if decoder == null else decoder.get_format_name()))


## Pick the decoder for [param protocol] on this platform. Called by [FEAGINetworking] once it knows
## which FEAGI it talks to.
func select_frame_decoder_for_protocol(protocol: FEAGINetworking.FEAGI_PROTOCOL) -> void:
	match protocol:
		FEAGINetworking.FEAGI_PROTOCOL.ZENOH:
			set_frame_decoder(BitFrameDecoder.new(bit_visualization) if bit_visualization != null else null)
		_:
			# Choose by capability, checked now (not cached): the GDExtension accepts FeagiByteContainer v4.
			if ClassDB.class_exists("FeagiDataDeserializer"):
				if not (_frame_decoder is Type11NativeFrameDecoder):
					set_frame_decoder(Type11NativeFrameDecoder.new())
			elif not (_frame_decoder is Type11WasmFrameDecoder):
				push_error("[VIZ] FeagiDataDeserializer is missing; the WASM decoder handles only legacy raw Type 11 frames.")
				set_frame_decoder(Type11WasmFrameDecoder.new())


## Apply already-decoded areas ({cortical_id: {x_array, y_array, z_array, p_array}}) to every consumer.
## Used by decoders that produce arrays for all areas (web WASM, legacy SHM JSON).
func apply_decoded_areas(areas: Dictionary) -> void:
	firing_store.begin_burst(store_time_ms())
	_note_live_inspector_firing_frame(areas)
	decoded_areas.emit(areas)
	for cortical_id in areas.keys():
		var clean_id := _normalize_type11_cortical_key(cortical_id)
		# Death area is non-visualizable; power area is allowed (custom cone animation)
		if AbstractCorticalArea.is_death_area(clean_id):
			continue
		var area_data: Dictionary = areas[cortical_id]
		var x_array := PackedInt32Array(area_data.get("x_array", PackedInt32Array()))
		var y_array := PackedInt32Array(area_data.get("y_array", PackedInt32Array()))
		var z_array := PackedInt32Array(area_data.get("z_array", PackedInt32Array()))
		var p_array := PackedFloat32Array(area_data.get("p_array", PackedFloat32Array()))
		FEAGI_sent_direct_neural_points_bulk.emit(StringName(clean_id), x_array, y_array, z_array, p_array)
		var area: AbstractCorticalArea = _get_cortical_area_case_insensitive(clean_id)
		if area == null:
			_handle_missing_cortical_area(clean_id)
		else:
			firing_store.push_arrays(String(area.cortical_ID), x_array, y_array, z_array)
	_note_firing()
	_notify_reacting_areas()
	_type11_rootcause_log_frame(areas)


## Register cortical areas whose firing must be decoded into arrays (firing recorder).
func bv_set_type11_bulk_dispatch_cortical_ids(cortical_ids: Array[StringName]) -> void:
	bulk_decode_registry.set_source_ids(Type11BulkDecodeRegistry.SOURCE_RECORDER, cortical_ids)


## Clear Type 11 bulk coordinate dispatch registration.
func bv_clear_type11_bulk_dispatch_cortical_ids() -> void:
	bulk_decode_registry.clear_source(Type11BulkDecodeRegistry.SOURCE_RECORDER)


## Decoders that cannot fill the firing store themselves (web WASM): every area goes through bulk arrays.
func _ingest_decoding_all_areas(frame: PackedByteArray) -> void:
	var decoded: Dictionary = _frame_decoder.decode_areas(frame)
	if decoded.get("success", false) != true:
		var err = decoded.get("error", "unknown")
		# Suppress noisy logs while WASM is still loading
		if err != "WASM not ready" and err != "WASM not initialized":
			print("   ❌ ERROR: %s decode failed: %s" % [_frame_decoder.get_format_name(), err])
		return
	apply_decoded_areas(decoded.areas)


## How long a neuron stays lit after it fired, at every burst rate. Never less than 334: a neuron can then go dark at most
## three times a second, the limit for flashing in the accessibility guidelines (WCAG 2.3.1). More often can cause seizures
## when a large area does it. The store keeps a firing for 50 ms of its own clock, so that clock runs slower.
const SHOWN_MS: float = 350.0
const CLOCK_SPEED: float = FiringStoreScript.MIN_SHOWN_MS / SHOWN_MS
var _clock_ms: float = 0.0
var _clock_read_ms: int = 0

const NEVER_FIRED: int = -1_000_000_000
const FIRED_NOTED_EVERY_MS: int = 50 ## Often enough for every use, and spares most of the looking up
var _last_fired_ms: Dictionary = {} # cortical id -> msec, of the areas someone asked about


## The time to give to [member firing_store]. Never give it another one: with the normal clock every firing is long over,
## in every view. Use [method draw_firing] to draw.
func store_time_ms() -> int:
	var now := Time.get_ticks_msec()
	_clock_ms += (now - _clock_read_ms) * CLOCK_SPEED
	_clock_read_ms = now
	return int(_clock_ms)


## Brings [param mesh] up to date with what is firing in [param view].
func draw_firing(view: int, mesh: MultiMesh) -> int:
	return firing_store.draw(view, mesh, store_time_ms(), FeagiCore.delay_between_bursts * 1000.0 * CLOCK_SPEED)


## When [param cortical_id] last fired, in [method Time.get_ticks_msec], or [constant NEVER_FIRED]. Ask this and not
## firing_now to know whether an area is active: that one speaks of the newest burst only, and at 400 bursts a second an
## area can fire many times between two looks without being part of a burst that was looked at.
## The first question about an area can only tell of the newest burst. From then on every burst is noted.
func last_fired_ms(cortical_id: StringName) -> int:
	if not _last_fired_ms.has(cortical_id):
		_last_fired_ms[cortical_id] = NEVER_FIRED
	if firing_store.firing_now(String(cortical_id)) > 0:
		_last_fired_ms[cortical_id] = Time.get_ticks_msec()
	return _last_fired_ms[cortical_id]


## Notes which of the areas that someone asks about are in the burst just taken in.
func _note_firing(firing: Array[StringName] = []) -> void:
	var now := Time.get_ticks_msec()
	for id: StringName in _last_fired_ms:
		if now - _last_fired_ms[id] >= FIRED_NOTED_EVERY_MS and (firing.has(id) or firing_store.firing_now(String(id)) > 0):
			_last_fired_ms[id] = now


## Shows what fired in bursts the live stream left out. See [FiringHistory].
func show_history(answers: Array[Dictionary]) -> void:
	firing_store.begin_burst(store_time_ms())
	for areas: Dictionary in answers:
		for id: String in areas:
			var fired: Dictionary = areas[id]
			firing_store.push_arrays(id, fired["x"], fired["y"], fired["z"])
			if _last_fired_ms.has(StringName(id)): # a memory area has no places, so the store does not know it fired
				_last_fired_ms[StringName(id)] = Time.get_ticks_msec()
			var area: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(StringName(id))
			if area != null and area.BV_reacts_to_firing():
				area.BV_notify_firing(fired["most"])


## Keeps [member activity_hold_seconds] above the longest recent time between frames, as they come unevenly
func _note_frame_interval() -> void:
	var now_ms := Time.get_ticks_msec()
	var interval_ms := now_ms - _last_frame_ms
	_last_frame_ms = now_ms
	if interval_ms <= _LONGEST_FRAME_INTERVAL_MS:
		_activity_hold_seconds = maxf(interval_ms * 1.5 / 1000.0, _activity_hold_seconds * 0.95)


func _ingest_into_firing_store(frame: PackedByteArray) -> void:
	var now_ms := Time.get_ticks_msec()
	history.count_streamed()
	var error: String = _frame_decoder.push_to_firing_store(firing_store, frame, store_time_ms())
	if not error.is_empty():
		if now_ms - _last_frame_error_log_ms >= _FRAME_ERROR_LOG_INTERVAL_MS:
			_last_frame_error_log_ms = now_ms
			push_warning("[VIZ] A firing frame could not be read: %s" % error)
		return
	# A memory area's bits are not places in the area, so the store's counts can miss that it fired
	var firing: Array[StringName] = _frame_decoder.get_firing_areas(frame)
	if _frame_decoder is BitFrameDecoder:
		_note_frame_interval()
	_note_firing(firing)
	_notify_reacting_areas(firing)
	_dispatch_decoded_arrays(frame)
	if _type11_rootcause_due():
		var decoded: Dictionary = _frame_decoder.decode_areas(frame)
		_type11_rootcause_log_frame(decoded.areas if decoded.get("success", false) == true else {})


## Areas with an animation of their own: power, memory...
func reacting_areas() -> Array[AbstractCorticalArea]:
	if _reacting_generation != AbstractCorticalArea.bv_renderer_registration_generation:
		_reacting_generation = AbstractCorticalArea.bv_renderer_registration_generation
		_reacting_areas.clear()
		for area: AbstractCorticalArea in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.values():
			if area != null and area.BV_reacts_to_firing():
				_reacting_areas.append(area)
	return _reacting_areas


## Tell those that they fired in the burst just taken in.
func _notify_reacting_areas(firing: Array[StringName] = []) -> void:
	if FeagiCore.feagi_local_cache == null:
		return
	for area in reacting_areas():
		var fired: int = firing_store.firing_now(String(area.cortical_ID))
		if fired == 0 and firing.has(area.cortical_ID):
			fired = 1
		if fired > 0:
			area.BV_notify_firing(fired)


## Decode only the areas the firing recorder or the live inspector asked for.
func _dispatch_decoded_arrays(frame: PackedByteArray) -> void:
	var wanted := bulk_decode_registry.get_ids()
	if wanted.is_empty():
		return
	var decoded: Dictionary = _frame_decoder.decode_areas(frame, wanted)
	if decoded.get("success", false) != true:
		return
	var areas: Dictionary = decoded.areas
	_note_live_inspector_firing_frame(areas)
	decoded_areas.emit(areas)
	for cortical_id in areas.keys():
		var clean_id := _normalize_type11_cortical_key(cortical_id)
		if not bulk_decode_registry.source_has(Type11BulkDecodeRegistry.SOURCE_RECORDER, clean_id):
			continue
		var area_data: Dictionary = areas[cortical_id]
		var x_array: PackedInt32Array = area_data.get("x_array", PackedInt32Array())
		if x_array.is_empty() or _get_cortical_area_case_insensitive(clean_id) == null:
			continue
		FEAGI_sent_direct_neural_points_bulk.emit(StringName(clean_id), x_array, area_data.get("y_array", PackedInt32Array()), area_data.get("z_array", PackedInt32Array()), area_data.get("p_array", PackedFloat32Array()))


func _on_genome_reloaded() -> void:
	# Areas still missing after a reload may be fetched again.
	_missing_cortical_areas.clear()
	_case_mapping_cache.clear()
	_reacting_generation = -1


## Fire-time membrane potentials for the voxel under the live inspector cursor.
## The neuron array resets membrane potential to 0 when a neuron spikes; the visualization
## frame still carries the potential from the moment of firing.
func _note_live_inspector_firing_frame(areas: Dictionary) -> void:
	if BV == null or BV.UI == null:
		return
	BV.UI.inspectors.note_live_inspector_firing_frame(areas)


func _get_cortical_area_case_insensitive(cortical_id: StringName) -> AbstractCorticalArea:
	# First try exact match (most common case)
	var area: AbstractCorticalArea = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(cortical_id)
	if area:
		return area

	# Check case mapping cache
	var lowercase_id = cortical_id.to_lower()
	if lowercase_id in _case_mapping_cache:
		var cached_id = _case_mapping_cache[lowercase_id]
		area = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.get(cached_id)
		if area:
			return area
		# Cached mapping is stale, remove it
		_case_mapping_cache.erase(lowercase_id)

	# Do case-insensitive search and cache the result
	for cached_id in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.keys():
		if cached_id.to_lower() == lowercase_id:
			_case_mapping_cache[lowercase_id] = cached_id
			area = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas[cached_id]
			# Only log the first time we discover a case mismatch
			if cortical_id != cached_id:
				print("   🔄 Case mismatch detected: neuron data '%s' → cached area '%s' (cached for future lookups)" % [cortical_id, cached_id])
			return area

	return null


func _handle_missing_cortical_area(cortical_id: StringName) -> void:
	var clean_id := _normalize_type11_cortical_key(cortical_id)
	if AbstractCorticalArea.is_death_area(clean_id):
		# Death area cannot be visualized - silently ignore
		return

	# Skip handling missing areas during genome reload/processing to avoid spam
	var genome_state = FeagiCore.genome_load_state
	if genome_state == FeagiCore.GENOME_LOAD_STATE.GENOME_RELOADING or genome_state == FeagiCore.GENOME_LOAD_STATE.GENOME_PROCESSING:
		return

	# Also skip if cache is empty (genome hasn't loaded yet)
	var cache_size = FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.size()
	if cache_size == 0:
		return

	# If the cleaned ID is in cache, it's not actually missing - just had quotes
	if clean_id in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas:
		return

	var current_time = Time.get_time_dict_from_system()
	var current_timestamp = current_time.hour * 3600 + current_time.minute * 60 + current_time.second

	if clean_id not in _missing_cortical_areas:
		_missing_cortical_areas[clean_id] = {
			"last_warning_time": 0.0,
			"fetch_attempted": false
		}

	var area_info = _missing_cortical_areas[clean_id]
	var time_since_last_warning = current_timestamp - area_info.last_warning_time

	# Only show warning if enough time has passed
	if time_since_last_warning >= MISSING_AREA_WARNING_INTERVAL:
		print("   ⚠️  WARNING: Cortical area '", clean_id, "' not found in cache (will retry fetching) - cache size: ", cache_size)
		area_info.last_warning_time = current_timestamp

		# Attempt to fetch the missing cortical area from FEAGI (only once per area)
		if not area_info.fetch_attempted and FeagiCore.can_interact_with_feagi():
			area_info.fetch_attempted = true
			_fetch_missing_cortical_area_async(clean_id)


func _fetch_missing_cortical_area_async(cortical_id: StringName) -> void:
	var clean_id := _normalize_type11_cortical_key(cortical_id)
	# Double-check if the area is actually missing before fetching
	if clean_id in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas:
		_missing_cortical_areas.erase(clean_id)
		return

	var result = await FeagiCore.requests.areas.get_cortical_area(clean_id, false)
	if not result.has_errored:
		# Verify it's actually in the cache now
		await get_tree().process_frame  # Wait one frame for any pending operations
		if clean_id in FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas:
			_missing_cortical_areas.erase(clean_id)
		else:
			push_error("   ❌ CRITICAL: '", clean_id, "' was fetched but is NOT in cache! Cache size: ", FeagiCore.feagi_local_cache.cortical_areas.available_cortical_areas.size())
			# Don't erase from tracking so it can be retried
	else:
		print("   ❌ Failed to fetch cortical area '", clean_id, "' from FEAGI - this may be expected if the area doesn't exist")
		# Don't retry immediately for areas that return 400 errors
		_missing_cortical_areas.erase(clean_id)


func _normalize_type11_cortical_key(key: Variant) -> String:
	# Strip quotes that Rust may add
	return String(key).strip_edges().replace("'", "").replace('"', "")


#region BV_TYPE11_ROOTCAUSE=1: what arrives compared with what is drawn

static func is_type11_rootcause_enabled() -> bool:
	return OS.get_environment("BV_TYPE11_ROOTCAUSE").strip_edges().to_lower() in ["1", "true", "yes"]


func _type11_rootcause_due() -> bool:
	return _type11_rootcause and Time.get_ticks_msec() - _type11_rootcause_last_log_ms >= _TYPE11_ROOTCAUSE_LOG_INTERVAL_MS


## Compares the cortical ids in one frame with the cache and with what the 3D scenes draw (throttled).
func _type11_rootcause_log_frame(areas: Dictionary) -> void:
	if not _type11_rootcause_due():
		return
	if _type11_rootcause_last_log_ms < 0:
		print("[TYPE11-ROOTCAUSE] Diagnostics ON (BV_TYPE11_ROOTCAUSE=1). Packet detail every %d ms." % _TYPE11_ROOTCAUSE_LOG_INTERVAL_MS)
	_type11_rootcause_last_log_ms = Time.get_ticks_msec()
	var drawn := _type11_rootcause_drawn_ids()
	var missing_cache: Array[String] = []
	var not_drawn: Array[String] = []
	var neurons := 0
	for key: Variant in areas:
		var id := _normalize_type11_cortical_key(key)
		neurons += (areas[key].get("x_array", PackedInt32Array()) as PackedInt32Array).size()
		var area := _get_cortical_area_case_insensitive(id)
		if area == null:
			missing_cache.append(id)
		elif not drawn.has(String(area.cortical_ID)):
			not_drawn.append(id)
	print("[TYPE11-ROOTCAUSE] frame: packet_cortical_ids=%d neurons=%d drawn_areas=%d drawn_copies=%d decoder=%s store=%s bulk_decode_ids=%s" % [
		areas.size(), neurons, drawn.size(), drawn_area_count, frame_decoder_name,
		"rust" if firing_store.has_method("push_packet") else "script", _type11_rootcause_sample(Array(bulk_decode_registry.get_ids()))])
	if not missing_cache.is_empty():
		print("[TYPE11-ROOTCAUSE] ids in packet but NO AbstractCorticalArea in BV cache (sample): %s" % _type11_rootcause_sample(missing_cache))
	if not not_drawn.is_empty():
		print("[TYPE11-ROOTCAUSE] ids in packet that no 3D scene draws (sample): %s" % _type11_rootcause_sample(not_drawn))


## Cortical id -> true for every area that has a place in a 3D scene.
func _type11_rootcause_drawn_ids() -> Dictionary:
	var ids := {}
	for anchor: UI_BrainMonitor_FiringAnchor in get_tree().get_nodes_in_group(UI_BrainMonitor_FiringAnchor.GROUP):
		ids[anchor.cortical_id] = true
	return ids


static func _type11_rootcause_sample(ids: Array, most: int = 8) -> String:
	return "[%s]%s" % [", ".join(ids.slice(0, most).map(func(id: Variant) -> String: return str(id))), ", ..." if ids.size() > most else ""]

#endregion
