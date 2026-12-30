extends UIPart
class_name ManualFiring
## Firing the selected neurons with Space.


## What the user fired last with Space: "msec", and "neurons" as cortical id -> coordinates.
var fired_by_hand: Dictionary = {}
var _manual_stim_pending_workers: Dictionary = {}
var _manual_stim_timeouts: Dictionary = {}


# TEMP - > for sending activation firings to FEAGI
func send_activations_to_FEAGI(area_IDs_and_neuron_coordinates: Dictionary[StringName, Array]) -> void:
	# Sending neuron activations to FEAGI via HTTP POST
	
	# Verify we actually have neurons to fire
	if area_IDs_and_neuron_coordinates.is_empty():
		push_error("Manual stimulation: No cortical areas provided")
		return
	
	var total_neurons = 0
	for area_id in area_IDs_and_neuron_coordinates:
		var neuron_array = area_IDs_and_neuron_coordinates[area_id]
		total_neurons += neuron_array.size()
	
	if total_neurons == 0:
		push_error("Manual stimulation: No neurons selected")
		return
	
	# Continuous firing reuses this HTTP path once per burst. Skip while a prior
	# stimulation call is still in flight so workers cannot accumulate.
	if not _manual_stim_pending_workers.is_empty():
		return
	
	# Check if network components are available
	if not FeagiCore or not FeagiCore.network or not FeagiCore.network.http_API:
		push_error("Manual stimulation: Network not available")
		return
	
	# Check HTTP API health
	var api_health = FeagiCore.network.http_API.http_health
	match api_health:
		FeagiCore.network.http_API.HTTP_HEALTH.NO_CONNECTION:
			push_error("Manual stimulation: FEAGI not reachable")
			return
		FeagiCore.network.http_API.HTTP_HEALTH.ERROR:
			push_error("Manual stimulation: Connection error")
			return
	if not FeagiCore.network.supports_feature(FEAGINetworking.FEAGI_FEATURE.MANUAL_STIMULATION):
		ui._notification_system.add_notification("This FEAGI does not support manual stimulation.", NotificationSystemNotification.NOTIFICATION_TYPE.WARNING)
		return
	
	# Build the correct payload format for manual stimulation API
	var stimulation_payload: Dictionary = {}
	for area_ID in area_IDs_and_neuron_coordinates:
		var arr: Array[Array] = []
		for vector in area_IDs_and_neuron_coordinates[area_ID]:
			arr.append([vector.x, vector.y, vector.z])
		var area_id_string: String = str(area_ID)
		stimulation_payload[area_id_string] = arr
	
	var payload_to_send: Dictionary = {"stimulation_payload": stimulation_payload}
	fired_by_hand = {"msec": Time.get_ticks_msec(), "neurons": area_IDs_and_neuron_coordinates.duplicate(true)}
	
	# Send via HTTP POST to /v1/agent/manual_stimulation
	var FEAGI_request: APIRequestWorkerDefinition = APIRequestWorkerDefinition.define_single_POST_call(FeagiCore.network.http_API.address_list.POST_agent_manualStimulation, payload_to_send)
	var HTTP_FEAGI_request_worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(FEAGI_request)
	
	# Add timeout mechanism
	var worker_id: int = HTTP_FEAGI_request_worker.get_instance_id()
	_manual_stim_pending_workers[worker_id] = weakref(HTTP_FEAGI_request_worker)
	get_tree().create_timer(10.0).timeout.connect(_on_manual_stimulation_timeout.bind(worker_id))
	
	await HTTP_FEAGI_request_worker.worker_done
	_manual_stim_pending_workers.erase(worker_id)
	
	var timed_out: bool = _manual_stim_timeouts.has(worker_id)
	_manual_stim_timeouts.erase(worker_id)
	if timed_out:
		return
	
	var request_output: FeagiRequestOutput = HTTP_FEAGI_request_worker.retrieve_output_and_close()
	
	if not request_output.success:
		push_error("Manual stimulation failed: %s" % request_output.failed_requirement)


## Handles manual stimulation timeouts without capturing freed instances.
func _on_manual_stimulation_timeout(worker_id: int) -> void:
	if not _manual_stim_pending_workers.has(worker_id):
		return
	_manual_stim_timeouts[worker_id] = true
	push_error("Manual stimulation: Request timed out")
	var worker_ref = _manual_stim_pending_workers[worker_id]
	if worker_ref is WeakRef:
		var worker = (worker_ref as WeakRef).get_ref()
		if worker and is_instance_valid(worker):
			(worker as APIRequestWorker).kill_worker()
