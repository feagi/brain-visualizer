extends RefCounted
class_name APIRequestWorkerDefinition
## A set of instructions for [APIRequestWorker]

const DEF_SECONDS_BETWEEN_POLLS: float = 5.0
## Creating, changing and deleting can take FEAGI long on a large genome, and such a call is not sent twice.
const WRITE_TIMEOUT_SECONDS: float = 60.0
## For adding a whole circuit. FEAGI finishes it even when nobody waits, and then it could not be undone.
const CIRCUIT_TIMEOUT_SECONDS: float = 900.0

# Often Required
var full_address: StringName ## Full web address to call
var method: HTTPClient.Method ## HTTP method to use
var data_to_send_to_FEAGI: Variant = null## Data (to be JSONified) to send to FEAGI. Used in POST and PUT requests

# Often required for polling
var polling_completion_check: BasePollingMethod ## For polling calls, object used to check if we should stop polling

# Optional, and to be seperately set. Otherwise these defaults are used
var mid_poll_function: Callable = Callable() ## Same as follow_up_function, but optional and only applicable for polling calls, the function to run when a poll call was complete but the conditions to end polling have not been met
var seconds_between_polls: float = DEF_SECONDS_BETWEEN_POLLS ## Time (seconds) to wait between poll attempts
var content_type: String = "" ## Replaces the usual JSON header, for a body that is a [PackedByteArray]
var http_timeout: float = 10.0 ## How many seconds to wait before declaring a call as timed out and FEAGI unresponsive
var only_reads: bool = false ## A POST that changes nothing in FEAGI, so it may be sent again
var number_of_retries_allowed: int ## How many retryies are allowed before endpoint is considered dead. # NOTE: THis is set on init of this object from the [FeagiGeneralSettings] from FeagiCore
# Internal
var call_type: APIRequestWorker.CALL_PROCESS_TYPE ## Enum designating the type of call this is

## Simple constructor for a simple single GET request
static func define_single_GET_call( define_full_address: StringName) -> APIRequestWorkerDefinition:
		var output = APIRequestWorkerDefinition.new()
		output.full_address = define_full_address
		output.method = HTTPClient.Method.METHOD_GET
		output.call_type = APIRequestWorker.CALL_PROCESS_TYPE.SINGLE
		if FeagiCore.feagi_settings != null:
			output.number_of_retries_allowed = FeagiCore.feagi_settings.number_of_times_to_retry_HTTP_connections
		else:
			push_warning("FEAGI CORE: Unable to get feagi settings to set retry count!")
		return output

## Simple constructor for a simple single POST request(accepts either a jsonable dict or untyped array)
static func define_single_POST_call(define_full_address: StringName, data_to_send_to_FEAGI: Variant) -> APIRequestWorkerDefinition:
	return APIRequestWorkerDefinition.define_single_call(define_full_address, HTTPClient.METHOD_POST, data_to_send_to_FEAGI)

## Simple constructor for a simple single PUT request(accepts either a jsonable dict or untyped array)
static func define_single_PUT_call(define_full_address: StringName, data_to_send_to_FEAGI: Variant) -> APIRequestWorkerDefinition:
	return APIRequestWorkerDefinition.define_single_call(define_full_address, HTTPClient.METHOD_PUT, data_to_send_to_FEAGI)

## Simple constructor for a simple DELETE POST request(accepts either a jsonable dict or untyped array)
static func define_single_DELETE_call(define_full_address: StringName, data_to_send_to_FEAGI: Variant) -> APIRequestWorkerDefinition:
	return APIRequestWorkerDefinition.define_single_call(define_full_address, HTTPClient.METHOD_DELETE, data_to_send_to_FEAGI)

## Sends a file as the form field "file".
static func define_file_upload(define_full_address: StringName, file_name: String, contents: PackedByteArray) -> APIRequestWorkerDefinition:
	var boundary := "----BrainVisualizer%d" % Time.get_ticks_usec()
	var body := ("--%s\r\nContent-Disposition: form-data; name=\"file\"; filename=\"%s\"\r\nContent-Type: application/octet-stream\r\n\r\n" % [boundary, file_name.replace("\"", "_")]).to_utf8_buffer()
	body.append_array(contents)
	body.append_array(("\r\n--%s--\r\n" % boundary).to_utf8_buffer())
	var output := APIRequestWorkerDefinition.define_single_POST_call(define_full_address, body)
	output.content_type = "multipart/form-data; boundary=" + boundary
	return output

## In-depth constructor for single calls
static func define_single_call(define_full_address: StringName, define_method: HTTPClient.Method, define_data_to_send_to_FEAGI: Variant) -> APIRequestWorkerDefinition:
		var output = APIRequestWorkerDefinition.new()
		output.method = define_method
		output.full_address = define_full_address
		output.data_to_send_to_FEAGI = define_data_to_send_to_FEAGI
		if define_method != HTTPClient.METHOD_GET:
			output.http_timeout = WRITE_TIMEOUT_SECONDS
		output.call_type = APIRequestWorker.CALL_PROCESS_TYPE.SINGLE
		if FeagiCore.feagi_settings != null:
			output.number_of_retries_allowed = FeagiCore.feagi_settings.number_of_times_to_retry_HTTP_connections
		else:
			push_warning("FEAGI CORE: Unable to get feagi settings to set retry count!")
		return output

## Constructor for polling calls. Default 'define_polling_completion_check' is set to poll forever. Default 'define_mid_poll_function' is Callable() (Invalid, IE no mid poll function)
static func define_polling_call(
	define_full_address: StringName,
	define_method: HTTPClient.Method,
	define_data_to_send_to_FEAGI: Variant,
	define_seconds_beteen_polls: float = APIRequestWorkerDefinition.DEF_SECONDS_BETWEEN_POLLS,
	define_polling_completion_check: BasePollingMethod = PollingMethodNone.new(BasePollingMethod.POLLING_CONFIRMATION.INCOMPLETE),
	) -> APIRequestWorkerDefinition:
	
		var output = APIRequestWorkerDefinition.new()
		output.method = define_method
		output.full_address = define_full_address
		output.data_to_send_to_FEAGI = define_data_to_send_to_FEAGI
		output.polling_completion_check = define_polling_completion_check
		output.call_type = APIRequestWorker.CALL_PROCESS_TYPE.POLLING
		output.seconds_between_polls = define_seconds_beteen_polls
		if FeagiCore.feagi_settings != null:
			output.number_of_retries_allowed = FeagiCore.feagi_settings.number_of_times_to_retry_HTTP_connections
		else:
			push_warning("FEAGI CORE: Unable to get feagi settings to set retry count!")
		return output


## Asks if FEAGI is still there. Waits for as long as told and tries again once, whatever the general settings say.
static func define_health_check(address: StringName, seconds: float) -> APIRequestWorkerDefinition:
	var output := APIRequestWorkerDefinition.new()
	output.full_address = address
	output.method = HTTPClient.Method.METHOD_GET
	output.call_type = APIRequestWorker.CALL_PROCESS_TYPE.SINGLE
	output.data_to_send_to_FEAGI = null
	output.http_timeout = seconds
	output.number_of_retries_allowed = 1
	return output
