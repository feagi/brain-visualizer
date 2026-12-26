extends HTTPRequest
class_name  APIRequestWorker
## GET/POST/PUT/DELETE worker for [FEAGIHTTOAPI]
## Upon initialization, will set itself up as per the given [APIRequestWorkerDefinition]
## If endpoint is unresponsive, will attempt again as per FEAGI settings


enum CALL_PROCESS_TYPE {
	SINGLE,
	POLLING # polling is cancer
}

signal worker_done() ## Emitted when a worker is done (including done polling but not retrying)
signal worker_retrieved_latest_poll(output_response: FeagiRequestOutput)  ## Emitted when a worker has recieved the data for its latest poll, but is still polling
signal retrying_connection(current_retry_attempt: int, max_number_retries: int, request_definition: APIRequestWorkerDefinition, self_ref: APIRequestWorker)
signal worker_recovered_from_retrying(self_ref: APIRequestWorker)
signal worker_failed_to_recover_from_retrying(self_ref: APIRequestWorker)

var _timer: Timer
var _outgoing_headers: PackedStringArray # headers to make requests with
var _request_definition: APIRequestWorkerDefinition
var _output_response: FeagiRequestOutput
var _number_retries_done: int = 0
var _was_killed: bool = false
static var last_answer_msec: int = 0 ## When FEAGI last answered anything

## Setup and execute the worker as per the request definition
func setup_and_run_from_definition(call_header: PackedStringArray, request_definition: APIRequestWorkerDefinition) -> void:
	
	#init
	_outgoing_headers = call_header
	_request_definition = request_definition
	timeout = request_definition.http_timeout
	if request_definition.content_type != "":
		_outgoing_headers = PackedStringArray(Array(call_header).filter(func(header: String) -> bool: return not header.to_lower().begins_with("content-type")))
		_outgoing_headers.append("Content-Type: " + request_definition.content_type)
	
	
	# Setup and run call
	match(request_definition.call_type):
		CALL_PROCESS_TYPE.SINGLE:
			# single call
			name = "single"
			_make_call_to_FEAGI(request_definition.full_address, request_definition.method, request_definition.data_to_send_to_FEAGI)
			
		CALL_PROCESS_TYPE.POLLING:
			# polling call
			name = "polling"
			_timer = $Timer
			_timer.wait_time = request_definition.seconds_between_polls
			_timer.start(request_definition.seconds_between_polls)
			_make_call_to_FEAGI(request_definition.full_address, request_definition.method, request_definition.data_to_send_to_FEAGI)

## Timer went off - time to poll
func _poll_call_from_timer() -> void:
	_make_call_to_FEAGI(_request_definition.full_address, _request_definition.method, _request_definition.data_to_send_to_FEAGI)

## Sends request to FEAGI, and returns the output by running destination_function when reply is recieved
## data is either a Dictionary or stringable Array, and is sent for POST, PUT, and DELETE requests
## This function is called externally by [SingleCallWorker]
func _make_call_to_FEAGI(requestAddress: StringName, method: HTTPClient.Method, data: Variant = null) -> void:
	if data is PackedByteArray:
		if request_raw(requestAddress, _outgoing_headers, method, data) != OK:
			_call_complete.call_deferred(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray())
		return
	var body: String = "" if method == HTTPClient.METHOD_GET else JSON.stringify(data)
	if request(requestAddress, _outgoing_headers, method, body) != OK:
		_call_complete.call_deferred(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray())

## Returns whatever the worker got from FEAGI (or didn't if timed out), then deletes the worker
func retrieve_output_and_close() -> FeagiRequestOutput:
	if _output_response == null:
		push_error("FEAGI NETWORK HTTP: Output retrieved before HTTP call was complete! Returning Empty Error Call. This will likely cause issues!")
		_output_response = FeagiRequestOutput.response_error_response([], _request_definition.call_type == CALL_PROCESS_TYPE.POLLING, 0)
	queue_free()
	return _output_response

## Returns the most recent output got from FEAGI (or didn't if timed out), but doesn't delete the worker. Best used for Polling
func retrieve_output_and_continue() -> FeagiRequestOutput:
	if _output_response == null:
		push_error("FEAGI NETWORK HTTP: Output retrieved before any HTTP call was complete! Returning Empty Error Call. This will likely cause issues!")
		return FeagiRequestOutput.response_error_response([], _request_definition.call_type == CALL_PROCESS_TYPE.POLLING, 0)
	return _output_response

## Kills the worker early
func kill_worker() -> void:
	if _was_killed:
		return
	_was_killed = true
	cancel_request()
	queue_free()
	if _output_response == null: # someone is still waiting for this call
		_output_response = FeagiRequestOutput.response_no_response(false)
		worker_done.emit()

## Reading twice is harmless. Anything that changes FEAGI is only sent again when it certainly never arrived.
func _may_send_again(result: HTTPRequest.Result) -> bool:
	if _request_definition.call_type == CALL_PROCESS_TYPE.POLLING or _request_definition.method == HTTPClient.METHOD_GET or _request_definition.only_reads:
		return true
	return _was_never_sent(result)

static func _was_never_sent(result: HTTPRequest.Result) -> bool:
	return result == HTTPRequest.RESULT_CANT_CONNECT or result == HTTPRequest.RESULT_CANT_RESOLVE

## Called when FEAGI returns data from call (or HTTP call timed out)
func _call_complete(result: HTTPRequest.Result, response_code: int, _incoming_headers: PackedStringArray, body: PackedByteArray):
	if _was_killed:
		return
	
	# NOTE: Instances of this object are handled soley by [FEAGIHTTPAPI], so we will allow freeing of this object by that as well! 
	
	# Unresponsive FEAGI 
	if response_code == 0:
		if not _may_send_again(result):
			push_warning("FEAGI NETWORK HTTP: No answer from %s within %d s. Not sending it again, because FEAGI may have acted on it." % [_request_definition.full_address, int(_request_definition.http_timeout)])
			_output_response = FeagiRequestOutput.response_no_response(false)
			worker_done.emit()
			return
		_number_retries_done += 1
		if _number_retries_done >= _request_definition.number_of_retries_allowed:
			push_warning("FEAGI NETWORK HTTP: FEAGI failed to respond more times than retries allowed! Signaling disconnection")
			if _request_definition.call_type == CALL_PROCESS_TYPE.POLLING and _timer != null:
				_timer.stop()
				_timer.paused = true
			cancel_request()
			_output_response = FeagiRequestOutput.response_no_response(_request_definition.call_type == CALL_PROCESS_TYPE.POLLING)
			_output_response.response_code = 0  # Ensure response_code is set
			worker_done.emit()
			# Critical: emit self so FEAGIHTTPAPI can correctly clear retry tracking and update HTTP health.
			worker_failed_to_recover_from_retrying.emit(self)
			return
		# One slow call says nothing about the connection. The health poll and refused connections do.
		if _request_definition.call_type == CALL_PROCESS_TYPE.POLLING or _was_never_sent(result):
			retrying_connection.emit(_number_retries_done + 1, _request_definition.number_of_retries_allowed, _request_definition, self)
		match(_request_definition.call_type):
			CALL_PROCESS_TYPE.SINGLE:
				# single call
				_make_call_to_FEAGI(_request_definition.full_address, _request_definition.method, _request_definition.data_to_send_to_FEAGI)
			CALL_PROCESS_TYPE.POLLING:
				# polling call
				_timer.paused = true # don't continue trying to do regular polling
				_make_call_to_FEAGI(_request_definition.full_address, _request_definition.method, _request_definition.data_to_send_to_FEAGI)
		return
	
	last_answer_msec = Time.get_ticks_msec()
	if _number_retries_done != 0:
		# We were retying, but not anymore
		worker_recovered_from_retrying.emit(self)
	_number_retries_done = 0
	
	# FEAGI responded with an error
	if response_code != 200:
		push_warning("FEAGI NETWORK HTTP: FEAGI responded from endpoint: %s with HTTP error code: %s" % [_request_definition.full_address, response_code])
		_output_response = FeagiRequestOutput.response_error_response(body, _request_definition.call_type == CALL_PROCESS_TYPE.POLLING, response_code)
		worker_done.emit()
		return
	
	# FEAGI responded with a success
	match(_request_definition.call_type):
		CALL_PROCESS_TYPE.SINGLE:
			# Single call, nothing else to do
			_output_response = FeagiRequestOutput.response_success(body, false, response_code)
			worker_done.emit()
			return
		CALL_PROCESS_TYPE.POLLING:
			# we are polling
			_timer.paused = false 
			var polling_response: BasePollingMethod.POLLING_CONFIRMATION = _request_definition.polling_completion_check.confirm_complete(response_code, body)
			match polling_response:
				BasePollingMethod.POLLING_CONFIRMATION.COMPLETE:
					# We are done polling!
					_output_response = FeagiRequestOutput.response_success(body, true, response_code)
					worker_done.emit()
					_timer.stop()
					return
				BasePollingMethod.POLLING_CONFIRMATION.INCOMPLETE:
					# not done polling, keep going!
					_output_response = FeagiRequestOutput.response_success(body, true, response_code)
					worker_retrieved_latest_poll.emit(_output_response)
					return
				BasePollingMethod.POLLING_CONFIRMATION.ERROR:
					#n This actually shouldnt be possible. Report error and close
					push_error("FEAGI NETWORK HTTP: Polling endpoint has failed! Halting!")
					_output_response = FeagiRequestOutput.response_error_response(body, _request_definition.call_type == CALL_PROCESS_TYPE.POLLING, response_code)
					worker_done.emit()
					_timer.stop()
					return
