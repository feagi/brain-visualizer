@abstract
extends RefCounted
class_name FEAGIRequestGroup
## What every subject of [FEAGIRequests] needs: asking FEAGI, and handling a refusal.


func _why_refused(output: FeagiRequestOutput) -> String:
	if output.has_timed_out:
		return "FEAGI didn't answer."
	var reason: String = output.decode_response_as_generic_error_code()[1]
	return "FEAGI gave no reason." if reason == "" or reason == "UNDECODABLE" else reason


## Check if network components are properly initialized
func _check_network_components_ready() -> FeagiRequestOutput:
	if !FeagiCore.network:
		push_error("FEAGI Requests: Network component is null!")
		return FeagiRequestOutput.requirement_fail("NETWORK_NULL")
	
	if !FeagiCore.network.http_API:
		push_error("FEAGI Requests: HTTP API component is null!")
		return FeagiRequestOutput.requirement_fail("HTTP_API_NULL")
	
	if !FeagiCore.network.http_API.address_list:
		push_error("FEAGI Requests: Address list is null!")
		return FeagiRequestOutput.requirement_fail("ADDRESS_LIST_NULL")
	
	return null  # null means all checks passed


## Used for error automated error handling of HTTP requests, outputs booleans to set up easy early returns
func _return_if_HTTP_failed_and_automatically_handle(output: FeagiRequestOutput, optional_input_for_debugging: APIRequestWorkerDefinition = null) -> bool:
	if output.has_timed_out:
		print("FEAGI REQUEST: ⏰ Request timed out")
		return true
	if output.has_errored:
		var error_details = output.decode_response_as_generic_error_code()
		print("FEAGI REQUEST: ❌ HTTP error - Code: %s, Message: %s" % [error_details[0], error_details[1]])
		if OS.is_debug_build() and optional_input_for_debugging != null:
			push_error("FEAGI Requests: Error at endpoint %s - %s: %s" % [optional_input_for_debugging.full_address, error_details[0], error_details[1]])
			
		
		return true
	return false


func _call_feagi(definition: APIRequestWorkerDefinition) -> FeagiRequestOutput:
	var worker: APIRequestWorker = FeagiCore.network.http_API.make_HTTP_call(definition)
	await worker.worker_done
	return worker.retrieve_output_and_close()


## FEAGI said yes, but without the id that BV needs.
func _unusable_answer(what: String) -> FeagiRequestOutput:
	push_error("FEAGI Requests: %s has no id in FEAGI's answer" % what)
	BV.NOTIF.add_notification("%s can't be shown: FEAGI's answer was not usable." % what, NotificationSystemNotification.NOTIFICATION_TYPE.ERROR)
	return FeagiRequestOutput.requirement_fail("UNUSABLE_ANSWER")


## For things that are replaced as a whole. An unreadable [param before] cannot be taken back.
func _report_whole(kind: StringName, id: StringName, label: String, before: Variant, after: Variant, created: bool = false) -> void:
	if before == null and not created:
		FeagiCore.requests.changes.report_permanent(label)
		return
	before = GenomeChangeLog.whole_numbers(before)
	after = GenomeChangeLog.whole_numbers(after)
	if not GenomeChangeLog.same_value(before, after):
		FeagiCore.requests.changes.report(label, {"kind": kind, "id": id, "before": before, "after": after})
