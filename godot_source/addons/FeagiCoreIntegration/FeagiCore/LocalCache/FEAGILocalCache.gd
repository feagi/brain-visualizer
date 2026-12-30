extends RefCounted
class_name FEAGILocalCache

# Import the MappingRestrictionsAPI
const MappingRestrictionsAPI = preload("res://addons/FeagiCoreIntegration/FeagiCore/ConfigScripts/MappingRestrictions.gd")

#region main
signal cache_about_to_reload()
signal cache_cleared()
signal genome_cache_replaced()
signal mappings_reloaded()
signal cortical_areas_reloaded()
## Emitted just before [signal cortical_areas_reloaded] when a cortical ID was renamed; ID-keyed visuals need a full rebuild.
signal cortical_id_remapped()
signal brain_regions_reloaded()
signal morphologies_reloaded()
signal classifiers_reloaded()
signal amalgamation_pending(amalgamation_id: StringName, genome_title: StringName, dimensions: Vector3i) # is called any time a new amalgamation is pending
signal amalgamation_no_longer_pending(amalgamation_id: StringName) # may occur following confirmation OR deletion

var brain_regions: BrainRegionsCache
var cortical_areas: CorticalAreasCache
var morphologies: MorphologiesCache
var mapping_data: MappingsCache
## First-class genome classifiers keyed by classifier_id.
var classifiers: Dictionary = {}

func _init():
	cortical_areas = CorticalAreasCache.new()
	morphologies = MorphologiesCache.new()
	brain_regions = BrainRegionsCache.new()
	mapping_data = MappingsCache.new()
	
	# Connect to mapping update signals to automatically refresh brain region cache
	mapping_data.mapping_created.connect(_on_mapping_created)
	mapping_data.mapping_updated.connect(_on_mapping_updated)
	
	# Connect to brain region creation and modification signals
	brain_regions.region_added.connect(_on_brain_region_added)
	brain_regions.region_about_to_be_removed.connect(_on_brain_region_about_to_be_removed)

func _region_reload_debug_enabled() -> bool:
	var val := String(OS.get_environment("BV_REGION_RELOAD_DEBUG")).strip_edges().to_lower()
	return val == "1" or val == "true" or val == "yes" or val == "on"

## Given several summary datas from FEAGI, we can build the entire cache at once
func replace_whole_genome(cortical_area_summary: Dictionary, morphologies_summary: Dictionary, mapping_summary: Dictionary, regions_summary: Dictionary, io_area_records: Dictionary = {}) -> void:

	var _stack: Array = get_stack()
	var _caller: String = "unknown"
	if _stack.size() > 1 and _stack[1] is Dictionary and (_stack[1] as Dictionary).has("source"):
		_caller = String((_stack[1] as Dictionary)["source"])
	cache_about_to_reload.emit()
	clear_whole_genome()
	
	# Methdology:
	# Add Regions first, followed by establishing relations with child regions to parent regions
	# 	Given input data structure, we calculate a dict of corticalIDs mapped to a target region ID
	# Create cortical area objects, using the above dict to retrieve the parent region in an efficient manner
	# Create morphology objects
	# Create mapping objects
	# Create connection hint objects
	# Load mapping restrictions from server
	
	var cortical_area_IDs_mapped_to_parent_regions_IDs = brain_regions.FEAGI_load_all_regions_and_establish_relations_and_calculate_area_region_mapping(regions_summary) 
	cortical_areas.FEAGI_load_all_cortical_areas(cortical_area_summary, cortical_area_IDs_mapped_to_parent_regions_IDs)
	# Before anything reads which unit an input or output area belongs to
	if not io_area_records.is_empty():
		FeagiCore.requests.areas._cache_cortical_area_records(io_area_records)
	morphologies.update_morphology_cache_from_summary(morphologies_summary)
	morphologies.ensure_morphologies_referenced_in_mappings(mapping_summary, morphologies_summary)
	mapping_data.FEAGI_load_all_mappings(mapping_summary)
	brain_regions.FEAGI_load_all_partial_mapping_sets(regions_summary)
	
	# Connect to signals from all existing brain regions for future updates
	_connect_to_existing_brain_region_signals()
	
	# Load mapping restrictions from server (async call)
	_load_mapping_restrictions_async()
	refresh_classifiers_from_feagi()
	
	genome_cache_replaced.emit()

# Helper function to load mapping restrictions asynchronously
func _load_mapping_restrictions_async() -> void:
	var success = await MappingRestrictionsAPI.load_mapping_restrictions()
	if not success:
		push_warning("FEAGI CACHE: Failed to load mapping restrictions from server")

## Deletes the genome from cache (safely). Emits cache_cleared when done.
signal brain_differs() ## FEAGI has other areas, circuits or connections than BV read last, through BV or through something else
var is_replacing: bool = false ## Another brain is being read in while BV stays open. What arrives is not new, only newly opened.
var is_clearing: bool = false ## The old brain is being dropped for another one

func clear_whole_genome() -> void:
	var _stack: Array = get_stack()
	var _caller: String = "unknown"
	if _stack.size() > 1 and _stack[1] is Dictionary and (_stack[1] as Dictionary).has("source"):
		_caller = String((_stack[1] as Dictionary)["source"])
	
	_frozen_memory_area_ids = {}
	_frozen_mapping_pairs = {}
	mapping_data.FEAGI_delete_all_mappings()
	is_clearing = true # these areas are not being deleted
	cortical_areas.FEAGI_hard_wipe_available_cortical_areas()
	is_clearing = false
	
	# CRITICAL: Ensure brain regions are also completely cleared  
	brain_regions.FEAGI_clear_all_regions()
	
	morphologies.update_morphology_cache_from_summary({})
	clear_templates()
	for stale in classifiers.values():
		if stale is GenomeClassifier:
			(stale as GenomeClassifier).FEAGI_prepare_delete()
	classifiers.clear()
	_partial_summary_signatures.clear()
	_classifier_summary_hashes.clear()
	_mapping_summary_hash_valid = false
	
	# Clear mapping restrictions cache
	MappingRestrictionsAPI.clear_cache()
	
	cache_cleared.emit()
	

## Applies mass update of 2d locations to cortical areas. Only call from FEAGI
func FEAGI_mass_update_2D_positions(genome_objects_to_locations: Dictionary) -> void:
	var corticals: Dictionary = {}
	var regions: Dictionary = {}
	for genome_object: GenomeObject in genome_objects_to_locations.keys():
		if genome_object is AbstractCorticalArea:
			corticals[genome_object as AbstractCorticalArea] = genome_objects_to_locations[genome_object]
		if genome_object is BrainRegion:
			regions[genome_object as BrainRegion] = genome_objects_to_locations[genome_object]
	cortical_areas.FEAGI_mass_update_2D_positions(corticals)
	brain_regions.FEAGI_mass_update_2D_positions(regions)

## Deletes all mappings involving a cortical area before deleting the area itself
## FEAGI may have recreated the area (same ID, new object) while the caller awaited HTTP; the cached
## instance is then the one whose mappings must be cleared.
func FEAGI_delete_all_mappings_involving_area_and_area(deleting: AbstractCorticalArea) -> void:
	var cached: AbstractCorticalArea = cortical_areas.available_cortical_areas.get(deleting.cortical_ID)
	if cached == null:
		for cache_id in cortical_areas.available_cortical_areas.keys():
			if String(cache_id) == String(deleting.cortical_ID):
				cached = cortical_areas.available_cortical_areas[cache_id]
				break
	if cached != null and cached != deleting:
		push_warning("FEAGI CACHE: Delete requested through stale object for %s; using the cached instance" % deleting.cortical_ID)
		deleting = cached
	for recursive in deleting.recursive_mappings.keys():
		mapping_data.FEAGI_delete_mappings(deleting, deleting)
	for efferent in deleting.efferent_mappings.keys():
		mapping_data.FEAGI_delete_mappings(deleting, efferent)
	for afferent in deleting.afferent_mappings.keys():
		mapping_data.FEAGI_delete_mappings(afferent, deleting)
	cortical_areas.remove_cortical_area(deleting.cortical_ID)
	
	

#region Templates

signal templates_updated()

var IPU_templates: Dictionary:
	get: return _IPU_templates
var OPU_templates: Dictionary:
	get: return _OPU_templates

var _IPU_templates: Dictionary = {}
var _OPU_templates: Dictionary = {}

# TODO corticaltemplates (s) may be deletable

## Retrieved template updats from FEAGI
func update_templates_from_FEAGI(dict: Dictionary) -> void:
	
	# Handle nested structure: data might be under "types" key
	var template_data: Dictionary = dict
	if dict.has("types") and dict["types"] is Dictionary:
		template_data = dict["types"]
	
	# Safely access IPU devices
	if template_data.has("IPU") and template_data["IPU"] is Dictionary and template_data["IPU"].has("supported_devices"):
		var ipu_devices: Dictionary = template_data["IPU"]["supported_devices"]
		
		for ipu_ID: StringName in ipu_devices.keys():
			var ipu_device: Dictionary = ipu_devices[ipu_ID]
			var resolution: Array[int] = [] # Gotta love godot unable to infer types
			resolution.assign(ipu_device["resolution"])
			
			# Handle both old format (cortical_name) and new format (description)
			var cortical_name: String = ipu_device.get("cortical_name", ipu_device.get("description", "Unknown"))
			var enabled: bool = ipu_device.get("enabled", true)
			
			_IPU_templates[ipu_ID] = CorticalTemplate.new(
				ipu_ID,
				enabled,
				cortical_name,
				ipu_device["structure"],
				resolution,
				AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU,
				null,
				ipu_device.get("unit_default_topology", {})
			)
	else:
		push_warning("FEAGI LOCAL CACHE: IPU templates data not found or invalid in update dictionary")
	
	# Safely access OPU devices
	if template_data.has("OPU") and template_data["OPU"] is Dictionary and template_data["OPU"].has("supported_devices"):
		var opu_devices: Dictionary = template_data["OPU"]["supported_devices"]
		
		for opu_ID: StringName in opu_devices.keys():
			var opu_device: Dictionary = opu_devices[opu_ID]
			var resolution: Array[int] = [] # Gotta love godot unable to infer types
			resolution.assign(opu_device["resolution"])
			
			# Handle both old format (cortical_name) and new format (description)
			var cortical_name: String = opu_device.get("cortical_name", opu_device.get("description", "Unknown"))
			var enabled: bool = opu_device.get("enabled", true)
			
			_OPU_templates[opu_ID] = CorticalTemplate.new(
				opu_ID,
				enabled,
				cortical_name,
				opu_device["structure"],
				resolution,
				AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU,
				null,
				opu_device.get("unit_default_topology", {})
			)
	else:
		push_warning("FEAGI LOCAL CACHE: OPU templates data not found or invalid in update dictionary")
	
	templates_updated.emit()
	
	# Safely access name to ID mappings
	var ipu_mapping: Dictionary = {}
	var opu_mapping: Dictionary = {}
	
	if template_data.has("IPU") and template_data["IPU"] is Dictionary and template_data["IPU"].has("name_to_id_mapping"):
		ipu_mapping = template_data["IPU"]["name_to_id_mapping"]
	else:
		push_warning("FEAGI LOCAL CACHE: IPU name_to_id_mapping not found in update dictionary")
		
	if template_data.has("OPU") and template_data["OPU"] is Dictionary and template_data["OPU"].has("name_to_id_mapping"):
		opu_mapping = template_data["OPU"]["name_to_id_mapping"]
	else:
		push_warning("FEAGI LOCAL CACHE: OPU name_to_id_mapping not found in update dictionary")
	
	_set_IPU_OPU_to_capability_key_mappings(ipu_mapping, opu_mapping)
	
	templates_updated.emit()

func clear_templates() -> void:
	_IPU_templates = {}
	_OPU_templates = {}
	templates_updated.emit()

#endregion


#region Health

signal burst_engine_changed(new_val: bool)
signal influxdb_availability_changed(new_val: bool)
signal neuron_count_max_changed(new_val: bool)
signal synapse_count_max_changed(new_val: int)
signal neuron_count_current_changed(new_val: bool)
signal synapse_count_current_changed(new_val: int)
signal genome_availability_changed(new_val: int)
signal genome_validity_changed(new_val: bool)
signal brain_readiness_changed(new_val: bool)
signal genome_loading_changed(new_val: bool)
signal genome_availability_or_brain_readiness_changed(available: bool, ready: bool)
signal simulation_timestep_changed(new_timestep: float)
signal genome_refresh_needed(feagi_session: int, genome_num: int, reason: String)
signal agent_reregistration_needed(reason: String)  # Emitted when FEAGI restarts and agent needs to re-register

var burst_engine: bool:
	get: return _burst_engine
	set(v): 
		if v != _burst_engine:
			_burst_engine = v
			burst_engine_changed.emit(v)
var influxdb_availability: bool:
	get: return _influxdb_availability
	set(v): 
		if v != _influxdb_availability:
			_influxdb_availability = v
			influxdb_availability_changed.emit(v)
var neuron_count_max: int:
	get: return _neuron_count_max
	set(v): 
		if v != _neuron_count_max:
			_neuron_count_max = v
			neuron_count_max_changed.emit(v)

## True when adding [param added] neurons would pass FEAGI's neuron capacity.
## FEAGI reports 0 when it does not know its capacity; nothing is refused then.
func would_exceed_neuron_capacity(added: int) -> bool:
	return _neuron_count_max > 0 and neuron_count_current + added > _neuron_count_max

var synapse_count_max: int:
	get: return _synapse_count_max
	set(v): 
		if v != _synapse_count_max:
			_synapse_count_max = v
			synapse_count_max_changed.emit(v)
var neuron_count_current: int:
	get: return _neuron_count_current
	set(v): 
		if v != _neuron_count_current:
			_neuron_count_current = v
			neuron_count_current_changed.emit(v)
var synapse_count_current: int:
	get: return _synapse_count_current
	set(v): 
		if v != _synapse_count_current:
			_synapse_count_current = v
			synapse_count_current_changed.emit(v)
var genome_availability: bool:
	get: return _genome_availability
	set(v): 
		if v != _genome_availability:
			_genome_availability = v
			genome_availability_changed.emit(v)
var genome_validity: bool:
	get: return _genome_validity
	set(v): 
		if v != _genome_validity:
			_genome_validity = v
			genome_validity_changed.emit(v)
var brain_readiness: bool:
	get: return _brain_readiness
	set(v): 
		if v != _brain_readiness:
			_brain_readiness = v
			brain_readiness_changed.emit(v)

## True when FEAGI health_check reports an active genome load/upload (Rust API genome_loading).
var genome_loading: bool:
	get: return _genome_loading
	set(v):
		if v != _genome_loading:
			_genome_loading = v
			genome_loading_changed.emit(v)

var genome_num: int:
	get: return _genome_num

var feagi_session: int:
	get: return _last_seen_feagi_session

var simulation_timestep: float:
	get: return _simulation_timestep
	set(v):
		if v != _simulation_timestep:
			_simulation_timestep = v
			simulation_timestep_changed.emit(v)

var _burst_engine: bool
var _influxdb_availability: bool
var _neuron_count_max: int = -1
var _synapse_count_max: int = -1
var _neuron_count_current: int = -1
var _synapse_count_current: int = -1
var _genome_availability: bool
var _genome_validity: bool
var _brain_readiness: bool
var _genome_loading: bool = false
var _genome_num: int = 0
var _simulation_timestep: float = 0.05  # Default 50ms

# Memory area stats from health check
var memory_area_stats: Dictionary = {}  # cortical_id -> {neuron_count, created_total, deleted_total, last_updated}
signal memory_area_stats_updated(stats: Dictionary)
signal feagi_session_changed(previous_session: int, current_session: int)

# Genome change detection tracking
var _previous_feagi_session: int = 0
var _previous_genome_num: int = 0
var _had_valid_session: bool = false  # Track if we ever had a valid session (to detect FEAGI restart)
var _last_genome_change_time: int = 0  # Time of last change detection
var _genome_change_cooldown_ms: int = 10000  # 10 second cooldown
var _last_seen_feagi_session: int = 0

# Hash change detection tracking (event-driven hashes from health_check)
var _previous_structure_hash: int = -1
var _previous_morphologies_hash: int = -1
var _previous_cortical_mappings_hash: int = -1
var _previous_classifiers_hash: int = -1
var _previous_agent_data_hash: int = 0
var _last_refresh_token: int = 0
var _refresh_again: Dictionary = {} # keys whose refresh failed, was killed or ended late; survives brain changes
const _HASH_REFRESH_METHODS: Dictionary = {
	&"structure_hash": &"_refresh_structure_from_feagi",
	&"morphologies_hash": &"refresh_morphologies_from_feagi",
	&"cortical_mappings_hash": &"refresh_mappings_from_feagi",
	&"classifiers_hash": &"refresh_classifiers_from_feagi",
	&"agent_data_hash": &"_refresh_agent_data_from_feagi",
}
const _GENOME_HASH_KEYS: Array[StringName] = [&"structure_hash", &"morphologies_hash",
	&"cortical_mappings_hash", &"classifiers_hash"]
var _hash_refresh_in_flight: Dictionary = {}
var _pending_hash_values: Dictionary = {}
var _active_hash_refresh_target: Dictionary = {}
var _hash_refresh_methods: Dictionary = {}
var _cortical_absence_streaks: Dictionary = {}
## Per-region signature of the raw summary inputs/outputs last established as partial mappings.
## A region whose signature is unchanged keeps its partial mappings (no clear + re-create, no 3D rebuild).
var _partial_summary_signatures: Dictionary = {}
var _classifier_summary_hashes: Dictionary = {}
var _mapping_summary_hash: int = 0
var _mapping_summary_hash_valid: bool = false
const HASH_REFRESH_ABSENCE_REMOVAL_THRESHOLD: int = 3

var _pending_amalgamation: StringName = ""

## Given a dict form feagi of health info, update cached health values
func update_health_from_FEAGI_dict(health: Dictionary) -> void:
	
	# FEAGI SESSION CHANGE: detect new FEAGI instances as early as possible
	if "feagi_session" in health:
		var feagi_session_value_only = health["feagi_session"]
		if feagi_session_value_only != null and (typeof(feagi_session_value_only) == TYPE_INT or typeof(feagi_session_value_only) == TYPE_FLOAT):
			var current_session_only = int(feagi_session_value_only)
			if current_session_only > 0 and _last_seen_feagi_session != current_session_only:
				var previous_session = _last_seen_feagi_session
				_last_seen_feagi_session = current_session_only
				if previous_session > 0:
					print("FEAGI CACHE: Session changed (old: %d -> new: %d) - requesting full reload" % [previous_session, current_session_only])
					feagi_session_changed.emit(previous_session, current_session_only)
	
	# GENOME CHANGE DETECTION: genome_num transitions require a full cache reload.
	# Partial WS status may omit feagi_session; use _last_seen_feagi_session from the last full health snapshot.
	if "feagi_session" in health:
		var feagi_session_value = health["feagi_session"]
		# CRITICAL: Detect FEAGI readiness (null → valid session) to trigger agent re-registration
		if feagi_session_value != null and (typeof(feagi_session_value) == TYPE_INT or typeof(feagi_session_value) == TYPE_FLOAT):
			var current_session = int(feagi_session_value)
			if current_session > 0:
				var was_previously_null_or_zero = (_previous_feagi_session == 0 and not _had_valid_session)
				if was_previously_null_or_zero:
					_had_valid_session = true
					if FeagiCore and FeagiCore.network:
						var conn_state = FeagiCore.network.connection_state
						var is_already_connected = (conn_state == FeagiCore.network.CONNECTION_STATE.HEALTHY or
								conn_state == FeagiCore.network.CONNECTION_STATE.RETRYING_HTTP or
								conn_state == FeagiCore.network.CONNECTION_STATE.RETRYING_STREAM)
						if is_already_connected:
							print("[AGENT-REG] FEAGI became ready (session: %d) while BV is connected - triggering re-registration" % current_session)
							agent_reregistration_needed.emit("FEAGI became ready (session: %d)" % current_session)

	if "genome_num" in health and health["genome_num"] != null:
		var current_genome_num: int = int(health["genome_num"])
		_genome_num = current_genome_num

		var current_session_from_health: int = 0
		if "feagi_session" in health and health["feagi_session"] != null:
			var fsv = health["feagi_session"]
			if typeof(fsv) == TYPE_INT or typeof(fsv) == TYPE_FLOAT:
				current_session_from_health = int(fsv)

		var effective_feagi_session: int = current_session_from_health if current_session_from_health > 0 else _last_seen_feagi_session

		var health_genome_available = health.get("genome_availability", false)
		var health_brain_ready = health.get("brain_readiness", false)
		var cache_is_empty = (cortical_areas.available_cortical_areas.size() == 0 and brain_regions.available_brain_regions.size() == 0)

		var session_changed: bool = false
		if current_session_from_health > 0:
			session_changed = ((_previous_feagi_session == 0 and current_session_from_health > 0) or
					(_previous_feagi_session != 0 and current_session_from_health != _previous_feagi_session))
			if session_changed and _previous_feagi_session != 0:
				print("[AGENT-REG] FEAGI session changed (old: %d → new: %d) - agent needs to re-register" % [_previous_feagi_session, current_session_from_health])
				agent_reregistration_needed.emit("FEAGI restarted (session: %d → %d)" % [_previous_feagi_session, current_session_from_health])

		var genome_changed: bool = (_previous_genome_num != 0 and current_genome_num != _previous_genome_num)

		var force_reload_needed: bool = (
			health_genome_available
			and health_brain_ready
			and cache_is_empty
			and current_genome_num > 0
		)
		var trigger_full_reload: bool = session_changed or genome_changed or force_reload_needed
		# Same condition under which _previous_genome_num advances, so this happens once per change.
		if session_changed or (genome_changed and effective_feagi_session > 0):
			_forget_first_hashes()

		if trigger_full_reload:
			var is_initial_startup: bool = (_previous_feagi_session == 0)
			var skip_emit: bool = false

			if not is_initial_startup and not genome_changed and not session_changed:
				var cooldown_now: int = Time.get_ticks_msec()
				if cooldown_now - _last_genome_change_time < _genome_change_cooldown_ms:
					var remaining_cooldown: float = (
						(_genome_change_cooldown_ms - (cooldown_now - _last_genome_change_time)) / 1000.0
					)
					print(
						"⚠️ FEAGI CACHE: Full reload in cooldown (%.1fs left) — deferring emit; hash sync still runs"
						% remaining_cooldown
					)
					skip_emit = true

			# Do not suppress a new genome_num while a reload is in flight — server may have moved on (e.g. external load).
			if not skip_emit and FeagiCore.genome_load_state == FeagiCore.GENOME_LOAD_STATE.GENOME_RELOADING:
				if not genome_changed and not (force_reload_needed and cache_is_empty):
					skip_emit = true

			if trigger_full_reload and not skip_emit and effective_feagi_session > 0:
				var reason: String = ""
				if session_changed:
					if is_initial_startup:
						reason = "Initial BV startup (session: %d)" % effective_feagi_session
					else:
						reason = "FEAGI restarted (session: %d → %d)" % [_previous_feagi_session, current_session_from_health]
				if force_reload_needed:
					if reason != "":
						reason += " & "
					if FeagiCore.genome_load_state == FeagiCore.GENOME_LOAD_STATE.GENOME_RELOADING:
						reason += "STUCK RELOAD - cache empty despite GENOME_RELOADING state"
					else:
						reason += "cache empty despite genome ready"
				if genome_changed:
					if reason != "":
						reason += " & "
					reason += "genome_num changed (%d -> %d)" % [_previous_genome_num, current_genome_num]

				var emit_time: int = Time.get_ticks_msec()
				_last_genome_change_time = emit_time
				_remember_hashes(health)
				genome_refresh_needed.emit(effective_feagi_session, current_genome_num, reason)

		if current_session_from_health > 0:
			_previous_feagi_session = current_session_from_health
		# If we saw a genome_num bump but had no session id yet, keep _previous_genome_num so the next full health can emit.
		if effective_feagi_session > 0 or not genome_changed:
			_previous_genome_num = current_genome_num

	_process_hash_change_detection(health)
	
	
	if "genome_availability" in health and "brain_readiness" in health:
		var genome_avail = health["genome_availability"]
		var brain_ready = health["brain_readiness"]
		if genome_avail != null and brain_ready != null:
			if bool(genome_avail) != _genome_availability or bool(brain_ready) != _brain_readiness:
				genome_availability_or_brain_readiness_changed.emit(bool(genome_avail), bool(brain_ready))
	
	if "burst_engine" in health: 
		var value = health["burst_engine"]
		if value != null:
			burst_engine = bool(value)
	if "influxdb_availability" in health: 
		var value = health["influxdb_availability"]
		if value != null:
			influxdb_availability = bool(value)
	if "neuron_count_max" in health: 
		var value = health["neuron_count_max"]
		if value != null:
			neuron_count_max = int(value)
	if "synapse_count_max" in health: 
		var value = health["synapse_count_max"]
		if value != null:
			synapse_count_max = int(value)
	if "neuron_count" in health: 
		var value = health["neuron_count"]
		if value != null:
			neuron_count_current = int(value)
	if "synapse_count" in health: 
		var value = health["synapse_count"]
		if value != null:
			synapse_count_current = int(value)
	if "genome_availability" in health: 
		var value = health["genome_availability"]
		if value != null:
			genome_availability = bool(value)
	if "genome_validity" in health: 
		var value = health["genome_validity"]
		if value != null:
			genome_validity = bool(value)
	if "brain_readiness" in health: 
		var value = health["brain_readiness"]
		if value != null:
			brain_readiness = bool(value)
	if "genome_loading" in health:
		var gl_val = health["genome_loading"]
		if gl_val != null:
			genome_loading = bool(gl_val)
	if "genome_num" in health: 
		var value = health["genome_num"]
		if value != null:
			genome_num = int(value)
	
	# Handle simulation_timestep or burst_frequency
	if "simulation_timestep" in health:
		var value = health["simulation_timestep"]
		if value != null:
			var new_timestep = float(value)
			if new_timestep != simulation_timestep:
				simulation_timestep = new_timestep
				simulation_timestep_changed.emit(simulation_timestep)
	elif "burst_frequency" in health:
		var value = health["burst_frequency"]
		if value != null:
			var frequency = float(value)
			if frequency > 0.0:
				# Convert frequency to timestep (1/frequency)
				var timestep = 1.0 / frequency
				if timestep != simulation_timestep:
					simulation_timestep = timestep
					simulation_timestep_changed.emit(simulation_timestep)
			# Silently ignore invalid burst_frequency (0.0) to avoid spam
	else:
		# Log when neither field is present (only once to avoid spam)
		if not has_meta("_logged_missing_timestep"):
			print("🔥 FEAGI CACHE: WARNING - Health check does not contain 'simulation_timestep' or 'burst_frequency'. Using default/cached value: %s seconds" % simulation_timestep)
			set_meta("_logged_missing_timestep", true)
	
	# Handle memory area stats
	if "memory_area_stats" in health:
		var new_memory_stats = health["memory_area_stats"]
		if new_memory_stats != null and new_memory_stats is Dictionary:
			memory_area_stats = new_memory_stats.duplicate()
			memory_area_stats_updated.emit(memory_area_stats)

	#TEMP amalgamation
	#TODO FEAGI really shouldnt be doing this here
	
	# Check if there's an active amalgamation in the health data
	var has_active_amalgamation = false
	if "amalgamation_pending" in health and health["amalgamation_pending"] != null:
		var dict: Dictionary = health["amalgamation_pending"]
		if "amalgamation_id" not in dict:
			push_error("FEAGI HEALTHCHECK: Pending amalgmation missing amalgamation_id")
			return
		if "genome_title" not in dict:
			push_error("FEAGI HEALTHCHECK: Pending amalgmation missing genome_title")
			return
		if "circuit_size" not in dict:
			push_error("FEAGI HEALTHCHECK: Pending amalgmation missing amalgamation_id")
			return

		var amal_ID: StringName = dict["amalgamation_id"]
		var amal_name: StringName = dict["genome_title"]
		var dimensions: Vector3i = FEAGIUtils.to_vector3i(dict["circuit_size"], "circuit_size")
		
		if _pending_amalgamation == amal_ID:
			# we already know about this amalgamation, ignore
			return
		if _pending_amalgamation == "":
			amalgamation_pending.emit(amal_ID, amal_name, dimensions)
			_pending_amalgamation = amal_ID
		
		has_active_amalgamation = true
	
	# If no active amalgamation but we were tracking one, it's complete
	if not has_active_amalgamation and _pending_amalgamation != "":
		# An amalgamation was pending, now its not (either due to confirmation OR deletion
		var completed_amalgamation_id = _pending_amalgamation
		_pending_amalgamation = ""
		amalgamation_no_longer_pending.emit(completed_amalgamation_id)
			
	

## Zero cached runtime counts after a memory reset, before the next health poll.
func note_memory_neurons_cleared(area_ids: Array[StringName]) -> void:
	var changed: bool = false
	for area_id in area_ids:
		if not memory_area_stats.has(area_id):
			continue
		var area_stats: Dictionary = memory_area_stats[area_id]
		if int(area_stats.get("neuron_count", 0)) == 0:
			continue
		area_stats["neuron_count"] = 0
		memory_area_stats[area_id] = area_stats
		changed = true
	if changed:
		memory_area_stats_updated.emit(memory_area_stats)


## Useful when communicaiton with feagi is lost, mark all cached health data as dead
func set_health_dead() -> void:
	burst_engine = false
	influxdb_availability = false
	neuron_count_max = 0
	synapse_count_max = 0
	neuron_count_current = 0
	synapse_count_current = 0
	genome_availability = false
	genome_validity = false
	brain_readiness = false
	genome_loading = false
	
#endregion

#region Other
signal plasticity_queue_depth_changed(new_val: int)
signal agent_capabilities_updated()
signal devices_read(names: Array) ## The connected robots, cameras and so on, each time they were read from FEAGI


var plasticity_queue_depth: int:
	get: return _plasticity_queue_depth

var configuration_jsons: Array[Dictionary]:
	get: return _configuration_jsons

var agent_capabilities_map: Dictionary:
	get: return _agent_capabilities_map


var agent_capabilities_schema_errors: Dictionary:
	get: return _agent_capabilities_schema_errors

var IPU_cortical_ID_to_capability_key: Dictionary:
	get: return _IPU_cortical_ID_to_capability_key

var OPU_cortical_ID_to_capability_key: Dictionary:
	get: return _OPU_cortical_ID_to_capability_key

var _plasticity_queue_depth: int = 3
var _configuration_jsons: Array[Dictionary] = []
var _agent_capabilities_map: Dictionary = {}
var _agent_capabilities_schema_errors: Dictionary = {}
var _OPU_cortical_ID_to_capability_key: Dictionary = {}
var _IPU_cortical_ID_to_capability_key: Dictionary = {}
const RegisteredUnitAreas = preload("res://addons/FeagiCoreIntegration/FeagiCore/LocalCache/RegisteredUnitAreas.gd")
## Lazily created [FeagiDataDeserializer] for deriving IO cortical IDs from cached device registrations.
var _bv_feagi_data_deserializer: Object = null
## True once FEAGI has said what every connected agent registered
var _agent_registrations_known: bool = false

func update_plasticity_queue_depth(new_depth: int) -> void:
	if new_depth == _plasticity_queue_depth:
		return
	_plasticity_queue_depth = new_depth
	plasticity_queue_depth_changed.emit(new_depth)

#region Learning frozen (runtime state of the running brain; not part of the genome or mapping rules)
## Emitted after [method update_learning_frozen] replaces the cached frozen sets.
signal learning_frozen_changed()

var _frozen_memory_area_ids: Dictionary = {} # String cortical ID -> true
var _frozen_mapping_pairs: Dictionary = {} # "src|dst" -> true

## Replaces both cached sets from the GET /v1/connectome/learning_frozen payload.
func update_learning_frozen(memory_area_ids: Array, mapping_pairs: Array) -> void:
	_frozen_memory_area_ids = {}
	for id in memory_area_ids:
		_frozen_memory_area_ids[String(id)] = true
	_frozen_mapping_pairs = {}
	for pair in mapping_pairs:
		if pair is Array and pair.size() == 2:
			_frozen_mapping_pairs[_learning_pair_key(String(pair[0]), String(pair[1]))] = true
	learning_frozen_changed.emit()

func is_memory_area_learning_frozen(cortical_id: StringName) -> bool:
	return _frozen_memory_area_ids.has(String(cortical_id))

func is_mapping_plasticity_frozen(src_id: StringName, dst_id: StringName) -> bool:
	return _frozen_mapping_pairs.has(_learning_pair_key(String(src_id), String(dst_id)))

func _learning_pair_key(src_id: String, dst_id: String) -> String:
	return src_id + "|" + dst_id

#endregion

func clear_configuration_jsons() -> void:
	_configuration_jsons = []

## Overwrites cached agent capability data (capabilities + device registrations).
func set_agent_capabilities_map(new_map: Dictionary) -> void:
	_agent_capabilities_map = new_map
	devices_read.emit(device_names(new_map))
	_agent_registrations_known = true
	agent_capabilities_updated.emit()


## Merges [code]device_registrations[/code] from [method FEAGIRequests.agents.supplement_agent_capabilities_device_registrations_from_http] (GET per agent) into the cached capabilities map.
func merge_device_registrations_for_agent(agent_id: String, device_registrations: Dictionary) -> void:
	var key := agent_id.strip_edges()
	if key.is_empty() or device_registrations.is_empty():
		return
	var entry: Variant = _agent_capabilities_map.get(key)
	if entry == null or not (entry is Dictionary):
		_agent_capabilities_map[key] = {
			"agent_name": key,
			"capabilities": {},
			"device_registrations": device_registrations,
		}
	else:
		(entry as Dictionary)["device_registrations"] = device_registrations

## Returns a cached [FeagiDataDeserializer] instance when the GDExtension class is available.
func _bv_get_feagi_data_deserializer() -> Object:
	if _bv_feagi_data_deserializer != null and is_instance_valid(_bv_feagi_data_deserializer):
		return _bv_feagi_data_deserializer
	if not ClassDB.class_exists("FeagiDataDeserializer"):
		return null
	_bv_feagi_data_deserializer = ClassDB.instantiate("FeagiDataDeserializer")
	return _bv_feagi_data_deserializer

## The area whose ID has the bytes of [param id], in whichever base64 form each is written. Null if there is none.
func _area_of_id(id: String) -> AbstractCorticalArea:
	var bytes: PackedByteArray = FEAGIUtils.id_to_bytes(id)
	for cortical_id: StringName in cortical_areas.available_cortical_areas:
		if FEAGIUtils.id_to_bytes(cortical_id) == bytes:
			return cortical_areas.available_cortical_areas[cortical_id]
	return null

## Whether a connected agent's device registrations need this area, so it must not be deleted.
## True also when that can't be told: the registrations or the area's record are not loaded.
func is_cortical_id_required_by_connected_agent_device_registration(cortical_id: StringName) -> bool:
	return connected_agent_need_of_cortical_id(cortical_id) != RegisteredUnitAreas.Need.FREE

## The same, telling a known need apart from one that can't be judged.
func connected_agent_need_of_cortical_id(cortical_id: StringName) -> RegisteredUnitAreas.Need:
	if not cortical_areas.available_cortical_areas.has(cortical_id):
		return RegisteredUnitAreas.Need.FREE
	var area: AbstractCorticalArea = cortical_areas.available_cortical_areas[cortical_id]
	if area.cortical_type != AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU and area.cortical_type != AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU:
		return RegisteredUnitAreas.Need.FREE
	if not _agent_registrations_known:
		return RegisteredUnitAreas.Need.UNKNOWN
	return RegisteredUnitAreas.need(
		_agent_capabilities_map,
		area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU,
		area.normalized_subtype(),
		area.unit_id)


## Names of all agents in [param agents] but Brain Visualizers.
static func device_names(agents: Dictionary) -> Array:
	var names: Array = []
	for id in agents:
		var called: String = str(agents[id].get("agent_name", "")) if agents[id] is Dictionary else ""
		if called != "" and not called.begins_with("brain-visualizer"):
			names.append(called)
	return names


## Name of the connected device whose registrations need [param cortical_id], or "" when none is known to.
func device_that_uses(cortical_id: StringName) -> String:
	if connected_agent_need_of_cortical_id(cortical_id) != RegisteredUnitAreas.Need.NEEDED:
		return ""
	var area: AbstractCorticalArea = cortical_areas.available_cortical_areas[cortical_id]
	for agent_key in _agent_capabilities_map.keys():
		var alone := {agent_key: _agent_capabilities_map[agent_key]}
		if RegisteredUnitAreas.need(alone, area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU, area.normalized_subtype(), area.unit_id) == RegisteredUnitAreas.Need.NEEDED:
			var called := str((_agent_capabilities_map[agent_key] as Dictionary).get("agent_name", "")).strip_edges()
			return called if called != "" else "A connected device"
	return ""

## [[device name, input area, size of its pictures]] for every camera whose pictures do not fit its area. FEAGI drops those without a word.
func cameras_that_do_not_fit() -> Array:
	var found: Array = []
	var resolver := _bv_get_feagi_data_deserializer()
	if resolver == null or not resolver.has_method("derive_io_cortical_ids_from_device_registrations_json"):
		return found
	for entry: Variant in _agent_capabilities_map.values():
		var registered: Variant = entry.get("device_registrations") if entry is Dictionary else null
		var inputs: Variant = registered.get("input_units_and_encoder_properties") if registered is Dictionary else null
		for unit: Variant in inputs.get("Vision", []) if inputs is Dictionary else []:
			var pixels := _picture_size(unit)
			if pixels == Vector2i.ZERO:
				continue
			var alone := {"input_units_and_encoder_properties": {"Vision": [unit]}, "output_units_and_decoder_properties": {}, "feedbacks": {"registered_feedbacks": []}}
			var ids: Dictionary = resolver.call("derive_io_cortical_ids_from_device_registrations_json", JSON.stringify(alone))
			for id: String in ids.get("cortical_ids", PackedStringArray()):
				var area: AbstractCorticalArea = _area_of_id(id)
				if area != null and Vector2i(area.dimensions_3D.x, area.dimensions_3D.y) != pixels:
					found.append([str(entry.get("agent_name", "A camera")), area, pixels])
	return found


## How many of the inputs and outputs that [param called] registered have no area, and how many it registered.
func areas_missing_for(called: String) -> Vector2i:
	var resolver := _bv_get_feagi_data_deserializer()
	var out := Vector2i.ZERO
	if resolver == null or not resolver.has_method("derive_io_cortical_ids_from_device_registrations_json"):
		return out
	for entry: Variant in _agent_capabilities_map.values():
		if entry is Dictionary and str(entry.get("agent_name", "")) == called and entry.get("device_registrations") is Dictionary:
			var ids: Dictionary = resolver.call("derive_io_cortical_ids_from_device_registrations_json", JSON.stringify(entry["device_registrations"]))
			for id: String in ids.get("cortical_ids", PackedStringArray()):
				out += Vector2i(0 if _area_of_id(id) != null else 1, 1)
	return out


## Width and height that a camera registered, or zero for several cameras in one area.
static func _picture_size(unit: Variant) -> Vector2i:
	if not (unit is Array and unit.size() == 2 and unit[0] is Dictionary and unit[1] is Dictionary) or unit[0].get("device_grouping", []).size() != 1:
		return Vector2i.ZERO
	var plane: Variant = unit[1].get("CartesianPlane")
	var size: Variant = plane.get("image_resolution") if plane is Dictionary else null
	return Vector2i(int(size.get("width", 0)), int(size.get("height", 0))) if size is Dictionary else Vector2i.ZERO


## Store schema validation errors for agent capabilities.
func set_agent_capabilities_schema_errors(errors: Dictionary) -> void:
	_agent_capabilities_schema_errors = errors

## Clears cached agent capability data.
func clear_agent_capabilities_map() -> void:
	_agent_capabilities_map = {}
	_agent_capabilities_schema_errors = {}
	_agent_registrations_known = false
	agent_capabilities_updated.emit()

## Add a configuration json to the cache. Dictionary should be the dictionary holding inputs / output keys
func append_configuration_json(configuration: Dictionary) -> void:
	_configuration_jsons.append(configuration)

## Build name_to_id_mapping from cortical areas in genome. Maps capability keys (motor, servo, etc.)
## to cortical IDs so get_custom_names can resolve joint/limb names from agent capabilities.
## Uses the unit kind on FEAGI's record of the area and maps to keys agents use in capabilities JSON.
func build_iopu_name_to_id_mapping_from_genome() -> Dictionary:
	var result := {"IPU": {}, "OPU": {}}
	var ipu_mapping: Dictionary = {}
	var opu_mapping: Dictionary = {}
	# OPU unit ref -> capability keys agents use (MuJoCo uses positional_servo/rotary_motor; others use motor/servo)
	# Each cortical_id is added to all listed keys so get_custom_names finds a match regardless of agent format
	const OPU_UNIT_REF_TO_CAPABILITY_KEYS: Dictionary = {
		"mot": ["motor", "rotary_motor"],
		"pse": ["servo", "positional_servo"],
		"gaz": ["gaze"],
		"mis": ["miscellaneous"],
		"ten": ["text_english_output"],
		"cnt": ["count_output"],
		"seg": ["object_segmentation"],
		"img": ["simple_vision_output"],
		"ifs": ["dynamic_image_processing"],
	}
	# IPU unit ref -> capability key agents use in input
	# The legacy `acc`/`gyr` (Accelerometer/Gyroscope) IPU unit refs are
	# intentionally absent: those cortical IDs are dropped during genome
	# migration. IMU sensors now live under the dedicated `rim` (RawIMU,
	# accel + gyro + magnetometer composite) and `sim` (SmartIMU,
	# orientation quaternion) unit refs, both of which advertise their own
	# capability keys (`raw_imu` / `smart_imu`).
	const IPU_UNIT_REF_TO_CAPABILITY_KEY: Dictionary = {
		"mot": "servo_motion",
		"pos": "servo_position",
		"inf": "infrared",
		"pro": "proximity",
		"bat": "battery",
		"cam": "camera",
		"mis": "miscellaneous",
		"gpi": "gpio_digital",
		"gpa": "gpio_analog",
		"pre": "pressure",
		"lid": "lidar",
		"hea": "audio",
		"rim": "raw_imu",
		"sim": "smart_imu",
	}
	for cortical_id in cortical_areas.available_cortical_areas:
		var area: AbstractCorticalArea = cortical_areas.available_cortical_areas[cortical_id]
		if area == null:
			continue
		# cortical_subtype is "i" or "o" and the unit ref
		var unit_ref: String = area.normalized_subtype().substr(1)
		if unit_ref.is_empty():
			continue
		if area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU:
			var keys: Array = OPU_UNIT_REF_TO_CAPABILITY_KEYS.get(unit_ref, [unit_ref]) as Array
			for key in keys:
				if not opu_mapping.has(key):
					opu_mapping[key] = []
				opu_mapping[key].append(cortical_id)
		elif area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU:
			var key: String = IPU_UNIT_REF_TO_CAPABILITY_KEY.get(unit_ref, unit_ref)
			if not ipu_mapping.has(key):
				ipu_mapping[key] = []
			ipu_mapping[key].append(cortical_id)
	result["IPU"] = ipu_mapping
	result["OPU"] = opu_mapping
	return result

## given the name_to_ID_mapping for IPU/OPU from FEAGI, store it in cache for later use
func _set_IPU_OPU_to_capability_key_mappings(IPU_mappings: Dictionary, OPU_mappings: Dictionary) -> void:
	_IPU_cortical_ID_to_capability_key = {}
	_OPU_cortical_ID_to_capability_key = {}
	
	for IPU_ID: String in IPU_mappings.keys():
		var IPU_cortical_IDs: Array = IPU_mappings[IPU_ID]
		for IPU_cortical_ID in IPU_cortical_IDs:
			_IPU_cortical_ID_to_capability_key[IPU_cortical_ID] = IPU_ID
		
	for OPU_ID: String in OPU_mappings.keys():
		var OPU_cortical_IDs: Array = OPU_mappings[OPU_ID]
		for OPU_cortical_ID in OPU_cortical_IDs:
			_OPU_cortical_ID_to_capability_key[OPU_cortical_ID] = OPU_ID

## Remap a cortical ID across cache structures (used when FEAGI changes cortical ID).
func FEAGI_remap_cortical_id(old_id: StringName, new_id: StringName) -> void:
	if old_id == new_id:
		return
	cortical_areas.FEAGI_update_cortical_area_id(old_id, new_id)
	mapping_data.FEAGI_remap_cortical_id(old_id, new_id)
	if _IPU_cortical_ID_to_capability_key.has(old_id):
		_IPU_cortical_ID_to_capability_key[new_id] = _IPU_cortical_ID_to_capability_key[old_id]
		_IPU_cortical_ID_to_capability_key.erase(old_id)
	if _OPU_cortical_ID_to_capability_key.has(old_id):
		_OPU_cortical_ID_to_capability_key[new_id] = _OPU_cortical_ID_to_capability_key[old_id]
		_OPU_cortical_ID_to_capability_key.erase(old_id)
	FeagiCore.requests.changes.area_ids_changed.emit({String(old_id): String(new_id)})
	# Notify BV listeners so any ID-keyed caches/visuals refresh immediately after remap.
	cortical_id_remapped.emit()
	cortical_areas_reloaded.emit()
	mappings_reloaded.emit()
	

#endregion

#region Brain Region Cache Auto-Refresh

## Controls verbose cache logging in this module.
## Disabled by default to avoid console spam during high-frequency mapping/cache updates.
const _ENABLE_CACHE_INFO_LOGS: bool = false

func _cache_info(message: String) -> void:
	if not _ENABLE_CACHE_INFO_LOGS:
		return
	print(message)

## Called when a new mapping is created - refreshes brain region cache designations
func _on_mapping_created(mapping: InterCorticalMappingSet) -> void:
	_cache_info("FEAGI CACHE: Auto-refreshing brain region cache due to mapping creation: %s -> %s" % [mapping.source_cortical_area.cortical_ID, mapping.destination_cortical_area.cortical_ID])
	_refresh_brain_region_cache_for_mapping(mapping)

## Called when an existing mapping is updated - refreshes brain region cache designations  
func _on_mapping_updated(mapping: InterCorticalMappingSet) -> void:
	_cache_info("FEAGI CACHE: Auto-refreshing brain region cache due to mapping update: %s -> %s" % [mapping.source_cortical_area.cortical_ID, mapping.destination_cortical_area.cortical_ID])
	_refresh_brain_region_cache_for_mapping(mapping)

## Called when a new brain region is created - immediately refresh its cache and connect to its signals
func _on_brain_region_added(region: BrainRegion) -> void:
	_cache_info("FEAGI CACHE: Auto-refreshing cache for newly created brain region: %s" % region.region_ID)
	
	# Connect to this region's area addition/removal signals (may already be wired by
	# _connect_to_existing_brain_region_signals during the same refresh).
	if not region.cortical_area_added_to_region.is_connected(_on_cortical_area_added_to_region):
		region.cortical_area_added_to_region.connect(_on_cortical_area_added_to_region)
	if not region.cortical_area_removed_from_region.is_connected(_on_cortical_area_removed_from_region):
		region.cortical_area_removed_from_region.connect(_on_cortical_area_removed_from_region)
	
	# Only refresh if the region has cortical areas already
	# This avoids conflicts with FEAGI partial mapping loading
	if region.contained_cortical_areas.size() > 0:
		_refresh_single_brain_region_cache(region)

## Called when a brain region is about to be removed - disconnect from its signals
func _on_brain_region_about_to_be_removed(region: BrainRegion) -> void:
	_cache_info("FEAGI CACHE: Disconnecting signals for brain region about to be removed: %s" % region.region_ID)
	_partial_summary_signatures.erase(region.region_ID)
	
	# Disconnect from this region's signals
	if region.cortical_area_added_to_region.is_connected(_on_cortical_area_added_to_region):
		region.cortical_area_added_to_region.disconnect(_on_cortical_area_added_to_region)
	if region.cortical_area_removed_from_region.is_connected(_on_cortical_area_removed_from_region):
		region.cortical_area_removed_from_region.disconnect(_on_cortical_area_removed_from_region)

var _regions_to_refresh: Dictionary = {}

## Called when a cortical area is added to a brain region - refresh that region's cache
func _on_cortical_area_added_to_region(area: AbstractCorticalArea) -> void:
	# A partial mapping may point into a sub-region or at a re-created area: re-establish on the next summary.
	_partial_summary_signatures.clear()
	var region = area.current_parent_region
	if region:
		_cache_info("FEAGI CACHE: Auto-refreshing brain region cache due to area addition: %s added to %s" % [area.cortical_ID, region.region_ID])
		_queue_region_refresh(region)

## Called when a cortical area is removed from a brain region - refresh that region's cache  
func _on_cortical_area_removed_from_region(area: AbstractCorticalArea) -> void:
	_partial_summary_signatures.clear()
	# Note: We need to get the region from the signal context since the area might already be moved
	# For now, we'll refresh all regions that might be affected
	_cache_info("FEAGI CACHE: Auto-refreshing brain region caches due to area removal: %s" % area.cortical_ID)
	
	# Since the area might have been moved, refresh all regions to be safe
	# This is less efficient but ensures correctness
	for region_id in brain_regions.available_brain_regions.keys():
		_queue_region_refresh(brain_regions.available_brain_regions[region_id])


## Deleting a circuit moves hundreds of areas in one go: each circuit is refreshed once, after all of them.
func _queue_region_refresh(region: BrainRegion) -> void:
	if _regions_to_refresh.is_empty():
		_refresh_queued_regions.call_deferred()
	_regions_to_refresh[region] = true


func _refresh_queued_regions() -> void:
	var queued := _regions_to_refresh
	_regions_to_refresh = {}
	for region: BrainRegion in queued:
		if brain_regions.available_brain_regions.get(region.region_ID) == region:
			_refresh_single_brain_region_cache(region)

## Refreshes brain region input/output cache designations when cortical mappings change
func _refresh_brain_region_cache_for_mapping(mapping: InterCorticalMappingSet) -> void:
	# Get the regions that contain the source and destination areas
	var source_region: BrainRegion = mapping.source_cortical_area.current_parent_region
	var destination_region: BrainRegion = mapping.destination_cortical_area.current_parent_region
	
	# Refresh cache for both regions if they exist
	if source_region:
		_refresh_single_brain_region_cache(source_region)
	if destination_region and destination_region != source_region:
		_refresh_single_brain_region_cache(destination_region)

## Refreshes the partial mapping cache for a specific brain region
func _refresh_single_brain_region_cache(region: BrainRegion) -> void:
	_cache_info("FEAGI CACHE: Refreshing cache designations for brain region: %s" % region.region_ID)
	
	# Derive input/output designations from current cortical mappings and connections
	_update_brain_region_io_designations_from_local_mappings(region)

## Checks health hashes and triggers targeted cache refreshes
func _process_hash_change_detection(health: Dictionary) -> void:
	if not _should_process_hash_refreshes():
		_take_first_hashes(health)
		return
	
	# Ahead of the comparisons below, so that a change in this same answer shares the one refresh
	for hash_key: StringName in _refresh_again.keys():
		var repeated: Variant = _health_hash(health, hash_key)
		if repeated != null and not _hash_refresh_in_flight.has(hash_key):
			_refresh_again.erase(hash_key)
			_queue_hash_refresh(hash_key, int(repeated), _HASH_REFRESH_METHODS[hash_key])
	
	_previous_structure_hash = _check_hash_and_queue(
		&"structure_hash",
		_structure_hash_from(health),
		_previous_structure_hash,
		&"_refresh_structure_from_feagi"
	)
	_previous_morphologies_hash = _check_hash_and_queue(
		&"morphologies_hash",
		health.get("morphologies_hash", null),
		_previous_morphologies_hash,
		&"refresh_morphologies_from_feagi"
	)
	_previous_cortical_mappings_hash = _check_hash_and_queue(
		&"cortical_mappings_hash",
		health.get("cortical_mappings_hash", null),
		_previous_cortical_mappings_hash,
		&"refresh_mappings_from_feagi"
	)
	_previous_classifiers_hash = _check_hash_and_queue(
		&"classifiers_hash",
		health.get("classifiers_hash", null),
		_previous_classifiers_hash,
		&"refresh_classifiers_from_feagi"
	)
	_previous_agent_data_hash = _check_agent_hash_and_queue(
		health.get("agent_data_hash", null),
		_previous_agent_data_hash
	)

## The brain is about to be read in full. What changes after this health report, for example the areas of a robot
## that joins while the brain loads, has to be read as well, so this is what later reports are compared with.
func _remember_hashes(health: Dictionary) -> void:
	_previous_structure_hash = _hash_or(_structure_hash_from(health), _previous_structure_hash)
	_previous_morphologies_hash = _hash_or(health.get("morphologies_hash"), _previous_morphologies_hash)
	_previous_cortical_mappings_hash = _hash_or(health.get("cortical_mappings_hash"), _previous_cortical_mappings_hash)
	_previous_classifiers_hash = _hash_or(health.get("classifiers_hash"), _previous_classifiers_hash)


static func _hash_or(value: Variant, otherwise: int) -> int:
	return otherwise if value == null else int(value)


## Circuits, areas and their geometry are read with the same two calls, so a change to any of them is one refresh.
## Null while FEAGI reports none of them.
static func _structure_hash_from(health: Dictionary) -> Variant:
	var parts: Array = [health.get("brain_regions_hash"), health.get("cortical_areas_hash"), health.get("brain_geometry_hash")]
	if parts.all(func(part: Variant) -> bool: return part == null):
		return null
	return hash(parts)

## What [param health] says under one of the keys of [member _GENOME_HASH_KEYS], or null.
static func _health_hash(health: Dictionary, hash_key: StringName) -> Variant:
	return _structure_hash_from(health) if hash_key == &"structure_hash" else health.get(hash_key, null)

## Starting points are taken even while refreshes are held off: the first answer predates the area
## reads, so later additions differ from it. agent_data_hash handles its own first value.
func _take_first_hashes(health: Dictionary) -> void:
	for hash_key: StringName in _GENOME_HASH_KEYS:
		var property: String = "_previous_" + hash_key
		var value: Variant = _health_hash(health, hash_key)
		if get(property) < 0 and value != null:
			set(property, int(value))

## On a new session or genome number. A starting point from the old brain could equal the new one and
## hide a change, and a refresh still running for it must not write one back.
func _forget_first_hashes() -> void:
	for hash_key: StringName in _GENOME_HASH_KEYS:
		set("_previous_" + hash_key, -1)
		_release_hash_refresh(hash_key)

## For killed HTTP workers: they never finish, so their refreshes would stay in flight for good.
## Each is marked to run once more, as a repeat after a late or failed end has no hash difference
## left to bring it back. Starting points stay, so a change made while disconnected is still seen.
func release_hash_refreshes() -> void:
	for hash_key: StringName in _hash_refresh_in_flight.keys():
		_refresh_again[hash_key] = true
		_release_hash_refresh(hash_key)

## A released refresh that ends later no longer matches its token, so it touches no bookkeeping.
## It may still have applied its old data to the cache, so its key is then refreshed once more.
func _release_hash_refresh(hash_key: StringName) -> void:
	_hash_refresh_in_flight.erase(hash_key)
	_pending_hash_values.erase(hash_key)
	_active_hash_refresh_target.erase(hash_key)
	_hash_refresh_methods.erase(hash_key)

## Determines if hash-driven refreshes should run
func _should_process_hash_refreshes() -> bool:
	if not FeagiCore:
		return false
	if FeagiCore.genome_load_state != FeagiCore.GENOME_LOAD_STATE.GENOME_READY:
		return false
	if not FeagiCore.network or not FeagiCore.requests:
		return false
	if not FeagiCore.network.http_API:
		return false
	# Hash refresh requests are HTTP-based and do not depend on websocket stream state.
	# Keep hash processing active while HTTP is connectable to avoid dropping valid
	# refreshes during transient WS retry windows.
	if FeagiCore.network.http_API.http_health != FeagiCore.network.http_API.HTTP_HEALTH.CONNECTABLE:
		return false
	if not _genome_availability or not _brain_readiness:
		return false
	# Hold off diff-based refreshes while FEAGI is still settling from a genome change.
	# This avoids applying transient region/area snapshots that can remove valid areas.
	var millis_since_change: int = Time.get_ticks_msec() - _last_genome_change_time
	if _last_genome_change_time > 0 and millis_since_change < _genome_change_cooldown_ms:
		return false
	if cortical_areas.available_cortical_areas.size() == 0:
		return false
	# During a run of edits everything would be read again after each one. Read once, when the run ends.
	if FeagiCore.requests.genome.is_editing():
		return false
	return true

## Evaluates hash changes and schedules refresh when mismatch is detected
func _check_hash_and_queue(hash_key: StringName, current_value: Variant, previous_value: int, refresh_method: StringName) -> int:
	if current_value == null:
		return previous_value
	
	var current_hash: int = int(current_value)
	if previous_value < 0: # nothing seen yet. 0 is a brain with none of them, such as one without connections
		return current_hash
	
	if current_hash != previous_value:
		if hash_key == &"structure_hash" or hash_key == &"cortical_mappings_hash":
			brain_differs.emit()
		_queue_hash_refresh(hash_key, current_hash, refresh_method)
	
	return previous_value

## Evaluates agent hash changes and schedules refresh when needed
func _check_agent_hash_and_queue(current_value: Variant, previous_value: int) -> int:
	if current_value == null:
		return previous_value
	var current_hash: int = int(current_value)
	if previous_value == 0:
		if current_hash != 0 and agent_capabilities_map.is_empty():
			_queue_hash_refresh(&"agent_data_hash", current_hash, &"_refresh_agent_data_from_feagi")
		return current_hash
	if current_hash != previous_value:
		_queue_hash_refresh(&"agent_data_hash", current_hash, &"_refresh_agent_data_from_feagi")
	return previous_value

## Queue a hash refresh if one is not already running for the given key
func _queue_hash_refresh(hash_key: StringName, new_hash: int, refresh_method: StringName) -> void:
	if _hash_refresh_in_flight.has(hash_key):
		_pending_hash_values[hash_key] = new_hash
		return
	
	_last_refresh_token += 1
	_hash_refresh_in_flight[hash_key] = _last_refresh_token
	_pending_hash_values[hash_key] = new_hash
	_hash_refresh_methods[hash_key] = refresh_method
	call_deferred("_run_hash_refresh", hash_key, refresh_method, _last_refresh_token)

## Runs the refresh method and updates the hash when successful
func _run_hash_refresh(hash_key: StringName, refresh_method: StringName, token: int) -> void:
	if _hash_refresh_in_flight.get(hash_key, 0) != token:
		return
	_active_hash_refresh_target[hash_key] = int(_pending_hash_values.get(hash_key, 0))
	var call_result = call(refresh_method)
	if typeof(call_result) == TYPE_OBJECT and call_result.has_signal("completed"):
		call_result.completed.connect(_on_hash_refresh_completed.bind(hash_key, token), CONNECT_ONE_SHOT)
		return
	_finalize_hash_refresh(hash_key, call_result, token)

## Handles completion of async hash refresh calls
func _on_hash_refresh_completed(result: Variant, hash_key: StringName, token: int) -> void:
	_finalize_hash_refresh(hash_key, result, token)

## Applies refresh results and updates tracked hash values
func _finalize_hash_refresh(hash_key: StringName, result: Variant, token: int) -> void:
	if _hash_refresh_in_flight.get(hash_key, 0) != token:
		_refresh_again[hash_key] = true
		return
	if result is FeagiRequestOutput and result.success:
		var started_hash: int = int(_active_hash_refresh_target.get(hash_key, 0))
		var latest_hash: int = int(_pending_hash_values.get(hash_key, 0))
		if latest_hash != 0 and latest_hash != started_hash:
			var refresh_method: StringName = _hash_refresh_methods.get(hash_key, &"")
			_active_hash_refresh_target.erase(hash_key)
			if refresh_method != &"":
				call_deferred("_run_hash_refresh", hash_key, refresh_method, token)
				return
		_set_previous_hash_value(hash_key, latest_hash)
	else:
		# Retried on the next health answer, even if the hash no longer differs
		_refresh_again[hash_key] = true
	_hash_refresh_in_flight.erase(hash_key)
	_active_hash_refresh_target.erase(hash_key)
	_hash_refresh_methods.erase(hash_key)

## Applies the latest successful hash value to the tracked state
func _set_previous_hash_value(hash_key: StringName, value: int) -> void:
	match hash_key:
		&"structure_hash":
			_previous_structure_hash = value
		&"morphologies_hash":
			_previous_morphologies_hash = value
		&"cortical_mappings_hash":
			_previous_cortical_mappings_hash = value
		&"classifiers_hash":
			_previous_classifiers_hash = value
		&"agent_data_hash":
			_previous_agent_data_hash = value
		_:
			pass

## Refresh circuits and areas from FEAGI and tell listeners that circuits were reloaded.
func refresh_brain_regions_from_feagi() -> FeagiRequestOutput:
	return await _refresh_structure_from_feagi(true)

## Refresh cortical areas and their region membership from FEAGI after a server-side area mutation.
func refresh_cortical_areas_from_feagi() -> FeagiRequestOutput:
	return await _refresh_structure_from_feagi()

## Reads circuits, then area geometry, and applies what differs. Listeners only hear about real differences, so
## reading back the user's own edit does not rebuild the scene. [param announce_regions] reports circuits regardless.
func _refresh_structure_from_feagi(announce_regions: bool = false) -> FeagiRequestOutput:
	# Circuits go first, so each area's parent matches FEAGI before its geometry is applied.
	var regions_output: FeagiRequestOutput = await FeagiCore.requests.circuits.get_regions_summary()
	if regions_output.has_errored or not regions_output.success:
		return regions_output
	var regions_summary: Dictionary = regions_output.decode_response_as_dict()
	var has_root: bool = brain_regions.summary_has_root_region(regions_summary)
	var area_mapping: Dictionary = {}
	var prior_region_ids: Array = brain_regions.available_brain_regions.keys()
	var regions_before: Array = _regions_fingerprint()
	if has_root:
		area_mapping = brain_regions.FEAGI_apply_region_summary_diff(regions_summary)
		_connect_to_existing_brain_region_signals()
	else:
		push_warning("FEAGI CACHE: The circuit list has no root circuit; keeping the known circuits this time.")

	var asked_at: int = Time.get_ticks_usec()
	var cortical_output: FeagiRequestOutput = await FeagiCore.requests.areas.get_cortical_area_geometry()
	if cortical_output.has_errored or not cortical_output.success:
		return cortical_output
	var areas_changed: bool = _apply_cortical_area_refresh(cortical_output.decode_response_as_dict(), area_mapping, asked_at)
	if await _load_missing_units():
		areas_changed = true
	# Partial mappings refer to areas by ID, so they come after the areas.
	if has_root:
		_refresh_partial_mappings_from_summary(regions_summary)
	var regions_changed: bool = announce_regions or regions_before != _regions_fingerprint()
	if _region_reload_debug_enabled():
		print("[REGION-DBG][Cache] refresh regions_changed=%s areas_changed=%s regions=%d areas=%d" % [
			regions_changed, areas_changed, brain_regions.available_brain_regions.size(), cortical_areas.available_cortical_areas.size()])
	if regions_changed:
		brain_regions_reloaded.emit()
	if areas_changed or regions_changed:
		cortical_areas_reloaded.emit()
	if regions_changed:
		_emit_new_region_added_signals(prior_region_ids)
	return cortical_output

## Area geometry doesn't say which unit an input or output area belongs to. Reads the records of the areas that don't
## know theirs, and returns true if one learned it. A failed read is asked again at the next health answer. A record
## that has no unit isn't, as that would repeat forever.
func _load_missing_units() -> bool:
	var ids: Array[StringName] = []
	for area: AbstractCorticalArea in cortical_areas.available_cortical_areas.values():
		if area.cortical_type in [AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU, AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU] and area.unit_id < 0:
			ids.append(area.cortical_ID)
	if ids.is_empty():
		return false
	var token: int = _hash_refresh_in_flight.get(&"structure_hash", 0)
	var asked_at: int = Time.get_ticks_usec()
	var records: Dictionary = await FeagiCore.requests.areas.get_cortical_area_records(ids)
	# A refresh released while waiting: these records may be of a brain or session that is gone
	if token != 0 and _hash_refresh_in_flight.get(&"structure_hash", 0) != token:
		return false
	if records.is_empty(): # the read failed
		_refresh_again[&"structure_hash"] = true
		return false
	for id in records.keys():
		if not cortical_areas.available_cortical_areas.has(StringName(id)): # deleted while waiting
			records.erase(id)
	FeagiCore.requests.areas._cache_cortical_area_records(records, asked_at)
	for id: StringName in ids:
		if cortical_areas.available_cortical_areas.has(id) and cortical_areas.available_cortical_areas[id].unit_id >= 0:
			return true
	return false

## Everything about circuits that a view draws, for telling a real change from an echo.
func _regions_fingerprint() -> Array:
	var rows: Array = []
	for region: BrainRegion in brain_regions.available_brain_regions.values():
		rows.append([
			region.region_ID, region.friendly_name, region.coordinates_2D, region.coordinates_3D,
			region.current_parent_region.region_ID if region.current_parent_region != null else &"",
			region.contained_cortical_areas.map(func(area: AbstractCorticalArea) -> StringName: return area.cortical_ID),
			region.contained_regions.size(),
		])
	return rows

## Public method to refresh morphology catalog from FEAGI (e.g. after morphology rename).
func refresh_morphologies_from_feagi() -> FeagiRequestOutput:
	var morphologies_output: FeagiRequestOutput = await FeagiCore.requests.morphologies.get_morphologies_summary()
	if morphologies_output.has_errored or not morphologies_output.success:
		return morphologies_output
	
	morphologies.update_morphology_cache_from_summary(morphologies_output.decode_response_as_dict())
	morphologies_reloaded.emit()
	return morphologies_output

func refresh_classifiers_from_feagi() -> FeagiRequestOutput:
	var classifiers_output: FeagiRequestOutput = await FeagiCore.requests.classifiers.get_classifiers()
	if classifiers_output.has_errored or not classifiers_output.success:
		return classifiers_output
	var next_classifiers: Dictionary = {}
	var classifiers_changed: bool = false
	var next_hashes: Dictionary = {}
	var decoded: Variant = classifiers_output.decode_response_as_array()
	if decoded is Array:
		for item in decoded:
			if not item is Dictionary:
				continue
			var classifier_id: StringName = StringName(str(item.get("classifier_id", "")).strip_edges())
			if classifier_id == &"":
				continue
			var parent_id: StringName = StringName(str(item.get("parent_region_id", "")).strip_edges())
			var parent_region: BrainRegion = brain_regions.available_brain_regions.get(parent_id, null)
			var existing: Variant = classifiers.get(classifier_id, null)
			var record_hash: int = (item as Dictionary).hash()
			next_hashes[classifier_id] = record_hash
			if not (existing is GenomeClassifier) or int(_classifier_summary_hashes.get(classifier_id, 0)) != record_hash:
				classifiers_changed = true
			if existing is GenomeClassifier:
				var existing_classifier: GenomeClassifier = existing as GenomeClassifier
				existing_classifier.apply_feagi_dict(item)
				if parent_region != null and existing_classifier.current_parent_region != parent_region:
					existing_classifier.FEAGI_change_parent_brain_region(parent_region)
				next_classifiers[classifier_id] = existing_classifier
			else:
				next_classifiers[classifier_id] = GenomeClassifier.from_feagi_dict(item, parent_region)
	for stale_id in classifiers.keys():
		if next_classifiers.has(stale_id):
			continue
		classifiers_changed = true
		var stale: Variant = classifiers[stale_id]
		if stale is GenomeClassifier:
			(stale as GenomeClassifier).FEAGI_prepare_delete()
	classifiers = next_classifiers
	_classifier_summary_hashes = next_hashes
	if classifiers_changed:
		classifiers_reloaded.emit()
	return classifiers_output


## Classifier that owns this area as an internal or stamp, if any.
func get_classifier_owning_area(area_id: StringName) -> GenomeClassifier:
	return GenomeClassifier.find_owner_of_area(area_id, classifiers)


## Visual CB/BM endpoint: hidden internals and the stamp resolve to the classifier object.
func resolve_visual_connectable(genome_object: GenomeObject) -> GenomeObject:
	return GenomeClassifier.resolve_visual_connectable(genome_object, classifiers)

## Public method to refresh cortical mappings from FEAGI (e.g. after morphology rename).
func refresh_mappings_from_feagi() -> FeagiRequestOutput:
	var mappings_output: FeagiRequestOutput = await FeagiCore.requests.mappings.get_mapping_summary()
	if mappings_output.has_errored or not mappings_output.success:
		return mappings_output
	
	var mapping_summary: Dictionary = mappings_output.decode_response_as_dict()
	# Mappings depend on areas, but hash refreshes run independently; a mapping created with its areas can arrive first.
	if not mapping_data.get_unresolved_cortical_ids(mapping_summary).is_empty():
		var areas_output: FeagiRequestOutput = await refresh_cortical_areas_from_feagi()
		if areas_output.has_errored or not areas_output.success:
			return areas_output
	mapping_data.FEAGI_apply_mapping_summary_diff(mapping_summary)
	var mapping_hash: int = mapping_summary.hash()
	var mappings_changed: bool = not _mapping_summary_hash_valid or mapping_hash != _mapping_summary_hash
	_mapping_summary_hash = mapping_hash
	_mapping_summary_hash_valid = true
	if mappings_changed:
		mappings_reloaded.emit()
	return mappings_output

## Refresh agent capabilities from FEAGI
func _refresh_agent_data_from_feagi() -> FeagiRequestOutput:
	var agent_output: FeagiRequestOutput = await FeagiCore.requests.agents.refresh_agent_capabilities_cache(true)
	if agent_output.has_errored or not agent_output.success:
		return agent_output
	return agent_output

## True if geometry summary includes this cortical id (HTTP JSON keys may be String vs Godot StringName).
func _area_geometry_summary_contains_id(area_summary_data: Dictionary, cortical_id: Variant) -> bool:
	if area_summary_data.is_empty():
		return false
	if area_summary_data.has(cortical_id):
		return true
	var token := String(cortical_id).strip_edges()
	if token.is_empty():
		return false
	if area_summary_data.has(token):
		return true
	var as_name := StringName(token)
	if area_summary_data.has(as_name):
		return true
	for k in area_summary_data.keys():
		if String(k) == token:
			return true
	return false


## Update cortical areas cache using summary data without wiping the entire genome
## Returns true when any area was added, removed or its FEAGI summary differs from the last one applied.
func _apply_cortical_area_refresh(area_summary_data: Dictionary, area_ID_to_region_ID_mapping: Dictionary, asked_at: int) -> bool:
	var any_change: bool = false
	var previous_suppress_state = cortical_areas.suppress_update_notifications
	cortical_areas.suppress_update_notifications = true
	var existing_ids: Array = cortical_areas.available_cortical_areas.keys()
	for existing_id in existing_ids:
		if _area_geometry_summary_contains_id(area_summary_data, existing_id):
			_cortical_absence_streaks.erase(existing_id)
			continue
		# Invariant FEAGI core areas (power / death / fatigue, or cortical_type CORE) are often omitted
		# from hash-driven cortical summaries while still existing in the runtime connectome. Do not apply
		# absence-based removal or Brain Monitor / Type 11 lose stable IDs after refresh.
		var cached_area: AbstractCorticalArea = cortical_areas.available_cortical_areas.get(existing_id)
		if cached_area != null and AbstractCorticalArea.is_feagi_invariant_core_area(cached_area):
			_cortical_absence_streaks.erase(existing_id)
			continue
		var miss_count: int = int(_cortical_absence_streaks.get(existing_id, 0)) + 1
		_cortical_absence_streaks[existing_id] = miss_count
		# Hash refresh payloads can be briefly inconsistent during FEAGI transitions.
		# Require repeated absence before deleting local areas to avoid dropping valid
		# areas (e.g., auto-created IPU/OPU or core areas) on a transient snapshot.
		if miss_count >= HASH_REFRESH_ABSENCE_REMOVAL_THRESHOLD:
			FEAGI_delete_all_mappings_involving_area_and_area(cortical_areas.available_cortical_areas[existing_id]) # its connections too, or the areas at their other ends keep listing them
			_cortical_absence_streaks.erase(existing_id)
			any_change = true
	
	for cortical_area_ID in area_summary_data.keys():
		var area_JSON_summary: Dictionary = area_summary_data[cortical_area_ID]
		_cortical_absence_streaks.erase(cortical_area_ID)
		var resolved_id: Variant = cortical_area_ID
		if not (cortical_area_ID in cortical_areas.available_cortical_areas):
			var tid := String(cortical_area_ID).strip_edges()
			for ck in cortical_areas.available_cortical_areas.keys():
				if String(ck) == tid:
					resolved_id = ck
					break
		if resolved_id in cortical_areas.available_cortical_areas:
			# Ensure update targets the cache dictionary key (String vs StringName skew from HTTP).
			area_JSON_summary["cortical_id"] = resolved_id
			var area: AbstractCorticalArea = cortical_areas.available_cortical_areas[resolved_id]
			var before: Array = _area_fingerprint(area)
			cortical_areas.FEAGI_update_cortical_area_from_dict(area_JSON_summary, asked_at)
			any_change = any_change or before != _area_fingerprint(area)
		else:
			var parent_region = _resolve_parent_region_for_area(area_JSON_summary, cortical_area_ID, area_ID_to_region_ID_mapping)
			if parent_region == null:
				push_error("CORE CACHE: Unable to resolve parent region for new cortical area %s" % cortical_area_ID)
				continue
			cortical_areas.FEAGI_add_cortical_area_from_dict(area_JSON_summary, parent_region, cortical_area_ID)
			any_change = true
	cortical_areas.suppress_update_notifications = previous_suppress_state
	return any_change

## The user deleted [param areas], and FEAGI deletes their memory twins with them: the next reading without them counts.
func expect_gone(areas: Array[AbstractCorticalArea]) -> void:
	for id in FEAGI_may_delete_with(areas):
		if cortical_areas.available_cortical_areas.has(id):
			_cortical_absence_streaks[id] = HASH_REFRESH_ABSENCE_REMOVAL_THRESHOLD


## [param areas] and all that a memory area among them, or after them, leads to. Its twins are there.
static func FEAGI_may_delete_with(areas: Array[AbstractCorticalArea]) -> Array[StringName]:
	var ids: Array[StringName] = []
	for area in areas:
		ids.append(area.cortical_ID)
		for memory: AbstractCorticalArea in [area] + area.efferent_mappings.keys():
			if memory.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.MEMORY:
				ids.append_array(memory.efferent_mappings.keys().map(func(target: AbstractCorticalArea) -> StringName: return target.cortical_ID))
	return ids


## What a view draws of an area. Everything else about it reaches listeners through the area's own signals.
func _area_fingerprint(area: AbstractCorticalArea) -> Array:
	return [area.friendly_name, area.coordinates_2D, area.coordinates_3D, area.dimensions_3D, area.visualization_voxel_granularity]

## Resolve parent region for a cortical area using API data or fallback mapping
func _resolve_parent_region_for_area(area_JSON_summary: Dictionary, cortical_area_ID: StringName, area_ID_to_region_ID_mapping: Dictionary) -> BrainRegion:
	var parent_region_id: StringName = ""
	if "parent_region_id" in area_JSON_summary and area_JSON_summary["parent_region_id"] != null:
		parent_region_id = area_JSON_summary["parent_region_id"]
	elif cortical_area_ID in area_ID_to_region_ID_mapping:
		parent_region_id = area_ID_to_region_ID_mapping[cortical_area_ID]
	elif AbstractCorticalArea.summary_may_join_root(area_JSON_summary):
		var root_region = brain_regions.get_root_region()
		if root_region == null:
			return null
		parent_region_id = root_region.region_ID
	else:
		push_error("CORE CACHE: Area %s has no parent region and cannot join root" % cortical_area_ID)
		return null

	if not brain_regions.available_brain_regions.has(parent_region_id):
		return null
	return brain_regions.available_brain_regions[parent_region_id]

## Updates brain region input/output designations based on current local mapping cache
func _update_brain_region_io_designations_from_local_mappings(region: BrainRegion) -> void:
	# DON'T clear existing partial mappings - they might be from FEAGI and still valid
	# Only add synthetic mappings for areas that don't already have partial mappings
	
	# Analyze current cortical mappings to determine input/output designations
	var input_areas: Array[AbstractCorticalArea] = []
	var output_areas: Array[AbstractCorticalArea] = []
	
	# Method 1: Analyze connection chain links for this region
	for input_link in region.input_open_chain_links:
		if input_link.destination and input_link.destination is AbstractCorticalArea:
			var dest_area = input_link.destination as AbstractCorticalArea
			if dest_area in region.contained_cortical_areas and not input_areas.has(dest_area):
				input_areas.append(dest_area)
	
	for output_link in region.output_open_chain_links:
		if output_link.source and output_link.source is AbstractCorticalArea:
			var source_area = output_link.source as AbstractCorticalArea
			if source_area in region.contained_cortical_areas and not output_areas.has(source_area):
				output_areas.append(source_area)
	
	# Method 2: Analyze cortical mappings that cross region boundaries
	for contained_area in region.contained_cortical_areas:
		# Check if this area receives inputs from outside the region (making it an input area)
		for afferent_id in contained_area.afferent_mappings.keys():
			var afferent_area = cortical_areas.available_cortical_areas.get(afferent_id)
			if afferent_area and afferent_area.current_parent_region != region:
				if not input_areas.has(contained_area):
					input_areas.append(contained_area)
		
		# Check if this area sends outputs outside the region (making it an output area)  
		for efferent_id in contained_area.efferent_mappings.keys():
			var efferent_area = cortical_areas.available_cortical_areas.get(efferent_id)
			if efferent_area and efferent_area.current_parent_region != region:
				if not output_areas.has(contained_area):
					output_areas.append(contained_area)
	
	# Method 3: Use cortical area types as fallback hints
	for contained_area in region.contained_cortical_areas:
		if contained_area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.IPU:
			if not input_areas.has(contained_area):
				input_areas.append(contained_area)
		elif contained_area.cortical_type == AbstractCorticalArea.CORTICAL_AREA_TYPE.OPU:
			if not output_areas.has(contained_area):
				output_areas.append(contained_area)
	
	# Only create synthetic partial mappings for areas that don't already have them
	var areas_with_existing_mappings: Array[AbstractCorticalArea] = []
	for existing_mapping in region.partial_mappings:
		if existing_mapping.internal_target_cortical_area not in areas_with_existing_mappings:
			areas_with_existing_mappings.append(existing_mapping.internal_target_cortical_area)
	
	# Filter out areas that already have partial mappings
	var new_input_areas: Array[AbstractCorticalArea] = []
	var new_output_areas: Array[AbstractCorticalArea] = []
	
	for input_area in input_areas:
		if input_area not in areas_with_existing_mappings:
			new_input_areas.append(input_area)
	
	for output_area in output_areas:
		if output_area not in areas_with_existing_mappings:
			new_output_areas.append(output_area)
	
	# Only create synthetic mappings for truly new areas
	if new_input_areas.size() > 0 or new_output_areas.size() > 0:
		_create_synthetic_partial_mappings_for_region(region, new_input_areas, new_output_areas)
		_cache_info("FEAGI CACHE: Added synthetic I/O designations - Region: %s, New Inputs: %d, New Outputs: %d" % [region.region_ID, new_input_areas.size(), new_output_areas.size()])
	else:
		# Suppressed (default) to reduce log spam for no-op refreshes.
		_cache_info("FEAGI CACHE: No new I/O designations needed - Region: %s already has adequate mappings" % region.region_ID)

## Creates synthetic partial mappings for a brain region based on analyzed input/output areas
func _create_synthetic_partial_mappings_for_region(region: BrainRegion, input_areas: Array[AbstractCorticalArea], output_areas: Array[AbstractCorticalArea]) -> void:
	# Create input partial mappings
	for input_area in input_areas:
		var synthetic_input_mapping = _create_synthetic_partial_mapping(input_area, region, true)
		if synthetic_input_mapping:
			region._partial_mappings.append(synthetic_input_mapping)
			region.partial_mappings_inputted.emit(synthetic_input_mapping)
	
	# Create output partial mappings
	for output_area in output_areas:
		var synthetic_output_mapping = _create_synthetic_partial_mapping(output_area, region, false)
		if synthetic_output_mapping:
			region._partial_mappings.append(synthetic_output_mapping)
			region.partial_mappings_inputted.emit(synthetic_output_mapping)

## Creates a synthetic partial mapping for an area within a region
func _create_synthetic_partial_mapping(area: AbstractCorticalArea, region: BrainRegion, is_input: bool) -> PartialMappingSet:
	# Create a minimal synthetic mapping based on the area's current state
	var synthetic_mappings: Array[SingleMappingDefinition] = []
	
	# Try to get a suitable morphology, fallback to episodic_memory morphology, then to null
	var morphology: BaseMorphology = morphologies.try_get_morphology_object(&"episodic_memory")
	if morphology == null:
		# If episodic_memory morphology doesn't exist, try to get any available morphology
		if morphologies.available_morphologies.size() > 0:
			var first_key = morphologies.available_morphologies.keys()[0]
			morphology = morphologies.available_morphologies[first_key]
	
	# Create a default mapping with the found morphology (can be null)
	var default_mapping = SingleMappingDefinition.create_default_mapping(morphology)
	synthetic_mappings.append(default_mapping)
	
	# Create a descriptive label
	var direction_label = "INPUT" if is_input else "OUTPUT"
	var label = "%s_%s_AUTO_REFRESH" % [direction_label, area.cortical_ID]
	
	return PartialMappingSet.new(is_input, synthetic_mappings, area, region, label)

## Clears existing partial mappings from a brain region
func _clear_region_partial_mappings(region: BrainRegion) -> void:
	# Create a copy to avoid modification during iteration
	var mappings_to_remove = region.partial_mappings.duplicate()
	
	for mapping in mappings_to_remove:
		# Trigger the removal signal and cleanup
		mapping.FEAGI_deleted_mapping_set()

## Rebuild IO partial mappings from a fresh `regions_members`-style summary (e.g. after designated IO preset change).
func refresh_partial_mappings_from_regions_summary_dict(region_summary_data: Dictionary) -> void:
	_refresh_partial_mappings_from_summary(region_summary_data, true)

## Forget the stored partial-mapping signature of a region (its partials were changed outside the summary refresh).
func invalidate_partial_mapping_signature(region_id: StringName) -> void:
	_partial_summary_signatures.erase(region_id)

## Rebuild partial mappings from region summary data (clears existing mappings first).
func _refresh_partial_mappings_from_summary(region_summary_data: Dictionary, force: bool = false) -> void:
	var region_count: int = 0
	var input_count: int = 0
	var output_count: int = 0
	var skipped_regions: int = 0
	var debug_regions := _region_reload_debug_enabled()
	for region_id in region_summary_data.keys():
		if not brain_regions.available_brain_regions.has(region_id):
			continue
		region_count += 1
		var region: BrainRegion = brain_regions.available_brain_regions[region_id]
		var region_dict: Dictionary = region_summary_data[region_id]
		var signature: int = [region_dict.get("inputs", []), region_dict.get("outputs", [])].hash()
		if not force and _partial_summary_signatures.get(region_id, null) == signature:
			skipped_regions += 1
			continue # Same hints as last time: keep the existing partial mappings
		_partial_summary_signatures.erase(region_id)
		_clear_region_partial_mappings(region)
		PartialMappingSet.skipped_missing_area_count = 0
		if region_dict.has("inputs"):
			var inputs: Array = []
			inputs.assign(region_dict["inputs"])
			input_count += inputs.size()
			region.FEAGI_establish_partial_mappings_from_JSONs(inputs, true)
		if region_dict.has("outputs"):
			var outputs: Array = []
			outputs.assign(region_dict["outputs"])
			output_count += outputs.size()
			region.FEAGI_establish_partial_mappings_from_JSONs(outputs, false)
		if PartialMappingSet.skipped_missing_area_count == 0:
			_partial_summary_signatures[region_id] = signature # Only trust it when every hint was established
		if debug_regions:
			print("[REGION-DBG][Cache] partials region_id=%s inputs=%d outputs=%d total_partials_now=%d" % [
				String(region_id),
				int((region_dict.get("inputs", []) as Array).size()),
				int((region_dict.get("outputs", []) as Array).size()),
				region.partial_mappings.size(),
			])

## Emit region_added for any regions that were introduced during refresh.
func _emit_new_region_added_signals(previous_region_ids: Array) -> void:
	for region_id in brain_regions.available_brain_regions.keys():
		if region_id in previous_region_ids:
			continue
		var region: BrainRegion = brain_regions.available_brain_regions[region_id]
		brain_regions.emit_region_added_signal(region)

## Connects to signals from all existing brain regions (called during genome load)
func _connect_to_existing_brain_region_signals() -> void:
	_cache_info("FEAGI CACHE: Connecting to signals from %d existing brain regions" % brain_regions.available_brain_regions.size())
	
	for region_id in brain_regions.available_brain_regions.keys():
		var region = brain_regions.available_brain_regions[region_id]
		
		# Connect to area addition/removal signals if not already connected
		if not region.cortical_area_added_to_region.is_connected(_on_cortical_area_added_to_region):
			region.cortical_area_added_to_region.connect(_on_cortical_area_added_to_region)
		if not region.cortical_area_removed_from_region.is_connected(_on_cortical_area_removed_from_region):
			region.cortical_area_removed_from_region.connect(_on_cortical_area_removed_from_region)
		
		# Don't immediately refresh during genome load - let FEAGI partial mappings load first
		# _refresh_single_brain_region_cache(region)

#endregion
