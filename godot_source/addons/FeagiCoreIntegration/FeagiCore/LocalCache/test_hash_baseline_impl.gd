extends RefCounted
## Tests for the starting point of the health hashes: it is taken from the first health
## answer even while refreshes are held off, dropped with the brain or session it came from, and refreshes whose HTTP workers are killed are released.


class Pending extends RefCounted:
	signal completed(result: FeagiRequestOutput)


class Answer extends RefCounted:
	signal arrived(output: FeagiRequestOutput)


## Holds every morphology request until the test answers it.
class Morphologies extends MorphologyRequests:
	var calls: Array[Answer] = []
	func get_morphologies_summary() -> FeagiRequestOutput:
		var answer := Answer.new()
		calls.append(answer)
		return await answer.arrived


class Requests extends FEAGIRequests:
	var calls: Array[Answer]:
		get: return (morphologies as Morphologies).calls
	func _init() -> void:
		morphologies = Morphologies.new()


class Cache extends FEAGILocalCache:
	var pending := Pending.new()
	var real_queue: bool = false
	var worker: APIRequestWorker
	func _worker_refresh() -> FeagiRequestOutput:
		await worker.worker_done
		return FeagiRequestOutput.generic_success()
	func _fake_refresh() -> Pending:
		return pending
	var held: bool = true
	var queued: Array[StringName] = []
	func _should_process_hash_refreshes() -> bool:
		return not held
	func _queue_hash_refresh(hash_key: StringName, new_hash: int, refresh_method: StringName) -> void:
		queued.append(hash_key)
		if real_queue:
			super(hash_key, new_hash, refresh_method)


## What the cache keeps one starting point for. Circuits, areas and geometry share "structure_hash".
const KEYS: Array[StringName] = [&"structure_hash", &"morphologies_hash", &"cortical_mappings_hash", &"classifiers_hash"]
## The names those have in FEAGI's health answer.
const HEALTH_KEYS: Array[String] = ["brain_regions_hash", "cortical_areas_hash", "brain_geometry_hash",
	"morphologies_hash", "cortical_mappings_hash", "classifiers_hash"]


func run() -> int:
	var failures: int = 0
	failures += _test_change_during_hold_is_refreshed()
	failures += _test_unchanged_hash_queues_nothing()
	failures += _test_agent_hash_unchanged()
	for key: StringName in [&"structure_hash", &"agent_data_hash"]:
		failures += _test_refresh_after_killed_worker(key)
		failures += _test_change_during_drop_is_refreshed(key)
		failures += _test_late_end_of_released_refresh(key)
	failures += _test_new_session_or_genome_drops_starting_point()
	failures += _test_old_refresh_does_not_restore_starting_point()
	failures += _test_agent_refresh_still_writes_across_brain_change()
	failures += _test_old_refresh_with_pending_hash_is_dropped()
	failures += await _test_late_morphology_answer(false, false)
	failures += await _test_late_morphology_answer(false, true)
	failures += await _test_late_morphology_answer(true, false)
	failures += await _test_failed_repair_is_retried()
	failures += await _test_repair_killed_by_drop_is_repeated()
	if failures == 0:
		print("FEAGILocalCache hash starting point tests: PASS")
	else:
		push_error("FEAGILocalCache hash starting point tests: FAIL (%d)" % failures)
	return failures


func _health(value: int) -> Dictionary:
	var health: Dictionary = {}
	for key: String in HEALTH_KEYS:
		health[key] = value
	return health


## A health answer with [param value] under one of the cache's keys.
func _one(key: StringName, value: int) -> Dictionary:
	return {"cortical_areas_hash" if key == &"structure_hash" else String(key): value}


## What the cache stores for that answer.
func _stored(key: StringName, value: int) -> int:
	return hash([null, value, null]) if key == &"structure_hash" else value


func _expect(cache: Cache, expected: Array, what: String) -> int:
	if Array(cache.queued) == expected:
		return 0
	push_error("%s: expected %s, queued %s" % [what, expected, cache.queued])
	return 1


func _test_change_during_hold_is_refreshed() -> int:
	var cache := Cache.new()
	cache._process_hash_change_detection(_health(11))
	cache.held = false
	cache._process_hash_change_detection(_health(22))
	return _expect(cache, KEYS, "change during hold")


func _test_unchanged_hash_queues_nothing() -> int:
	var cache := Cache.new()
	cache._process_hash_change_detection(_health(11))
	cache.held = false
	cache._process_hash_change_detection(_health(11))
	return _expect(cache, [], "unchanged hash")


func _test_agent_hash_unchanged() -> int:
	var cache := Cache.new()
	cache._process_hash_change_detection({"agent_data_hash": 11})
	cache.held = false
	# First value seen after the hold, with no capabilities loaded, queues its own refresh.
	cache._process_hash_change_detection({"agent_data_hash": 22})
	return _expect(cache, [&"agent_data_hash"], "agent hash")


func _test_new_session_or_genome_drops_starting_point() -> int:
	var failures: int = 0
	for next: Array in [[2000, 1], [1000, 2]]:
		var cache := Cache.new()
		var first: Dictionary = _health(22)
		first.merge({"feagi_session": 1000, "genome_num": 1})
		cache.update_health_from_FEAGI_dict(first)
		var reloaded: Dictionary = _health(11)
		reloaded.merge({"feagi_session": next[0], "genome_num": next[1]})
		cache.update_health_from_FEAGI_dict(reloaded)
		cache.held = false
		cache._process_hash_change_detection(_health(22))
		failures += _expect(cache, KEYS, "session %d genome %d" % [next[0], next[1]])
	return failures


## Queues and starts a refresh, as the deferred call would.
func _run_refresh(cache: Cache, key: StringName, value: int, method: StringName) -> void:
	cache.real_queue = true
	cache._queue_hash_refresh(key, value, method)
	cache.real_queue = false
	cache._run_hash_refresh(key, method, cache._hash_refresh_in_flight[key])
	cache.queued.clear()


## Starts a refresh for hash_key that stays in flight until the returned cache's signal is emitted.
func _start_refresh(hash_key: StringName, value: int) -> Cache:
	var cache := Cache.new()
	_run_refresh(cache, hash_key, value, &"_fake_refresh")
	return cache


## A real worker is killed by the real drop path while a refresh awaits it; then reconnect.
func _test_refresh_after_killed_worker(key: StringName) -> int:
	var cache := Cache.new()
	var previous_cache: FEAGILocalCache = FeagiCore.feagi_local_cache
	FeagiCore.feagi_local_cache = cache
	var api := FEAGIHTTPAPI.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(api)
	api._http_health = FEAGIHTTPAPI.HTTP_HEALTH.CONNECTABLE
	# Port 9 (discard): nothing of FEAGI listens there.
	cache.worker = api.make_HTTP_call(APIRequestWorkerDefinition.define_single_GET_call("http://127.0.0.1:9/"))

	cache._process_hash_change_detection(_one(key, 11))
	cache.held = false
	_run_refresh(cache, key, 22, &"_worker_refresh")
	var old_token: int = cache._hash_refresh_in_flight[key]
	api._request_state_change(FEAGIHTTPAPI.HTTP_HEALTH.NO_CONNECTION)

	cache.real_queue = true
	cache._process_hash_change_detection(_one(key, 33))
	var token: int = cache._hash_refresh_in_flight.get(key, 0)
	FeagiCore.feagi_local_cache = previous_cache
	api.queue_free()
	if token == 0 or token == old_token:
		push_error("%s after killed worker: no new refresh (token %d, old %d)" % [key, token, old_token])
		return 1
	return 0


func _test_change_during_drop_is_refreshed(key: StringName) -> int:
	var cache := Cache.new()
	cache._process_hash_change_detection(_one(key, 11))
	cache.held = false
	cache._process_hash_change_detection(_one(key, 11))
	cache.release_hash_refreshes()
	cache.set_health_dead()
	# The agent hash queues on its first value; only what follows the drop counts.
	cache.queued.clear()
	cache._process_hash_change_detection(_one(key, 22))
	return _expect(cache, [key], "%s changed during drop" % key)


func _test_late_end_of_released_refresh(key: StringName) -> int:
	var cache: Cache = _start_refresh(key, 11)
	var old: Pending = cache.pending
	cache.release_hash_refreshes()
	cache.pending = Pending.new()
	_run_refresh(cache, key, 22, &"_fake_refresh")
	var token: int = cache._hash_refresh_in_flight[key]
	cache._pending_hash_values[key] = 33
	old.completed.emit(FeagiRequestOutput.generic_success())
	if cache._hash_refresh_in_flight.get(key, 0) != token or cache._pending_hash_values.get(key, 0) != 33 \
			or cache._active_hash_refresh_target.get(key, 0) != 22 or cache.get("_previous_" + key) != (0 if key == &"agent_data_hash" else -1) \
			or not cache._hash_refresh_methods.has(key):
		push_error("%s: late end of a released refresh touched the newer one" % key)
		return 1
	return 0


func _test_old_refresh_does_not_restore_starting_point() -> int:
	var cache: Cache = _start_refresh(&"structure_hash", 11)
	cache._forget_first_hashes()
	cache._process_hash_change_detection(_one(&"structure_hash", 22))
	cache.pending.completed.emit(FeagiRequestOutput.generic_success())
	cache.held = false
	cache._process_hash_change_detection(_one(&"structure_hash", 11))
	if cache._hash_refresh_in_flight.has(&"structure_hash"):
		push_error("old refresh: still marked in flight")
		return 1
	# Queued for the late end and for the change; both share one refresh.
	return _expect(cache, [&"structure_hash", &"structure_hash"], "old refresh after brain change")


func _test_agent_refresh_still_writes_across_brain_change() -> int:
	var cache: Cache = _start_refresh(&"agent_data_hash", 11)
	cache._forget_first_hashes()
	cache.pending.completed.emit(FeagiRequestOutput.generic_success())
	if cache._previous_agent_data_hash == 11:
		return 0
	push_error("agent refresh across brain change: wrote %d" % cache._previous_agent_data_hash)
	return 1


func _test_old_refresh_with_pending_hash_is_dropped() -> int:
	var key: StringName = &"structure_hash"
	var cache: Cache = _start_refresh(key, 11)
	cache._pending_hash_values[key] = 12
	cache._forget_first_hashes()
	cache._process_hash_change_detection(_one(key, 22))
	cache.pending.completed.emit(FeagiRequestOutput.generic_success())
	if cache._previous_structure_hash != _stored(key, 22) or cache._hash_refresh_in_flight.has(key) \
			or cache._pending_hash_values.has(key) or cache._active_hash_refresh_target.has(key) \
			or cache._hash_refresh_methods.has(key):
		push_error("old refresh with pending hash: starting point %d or refresh still in flight" % cache._previous_structure_hash)
		return 1
	cache.held = false
	cache._process_hash_change_detection(_one(key, 12))
	# Queued for the late end and for the change; both share one refresh.
	return _expect(cache, [key, key], "pending hash from the old brain")


func _morphologies(morphology_name: String) -> Dictionary:
	return {morphology_name: {"type": "vectors", "class": "custom", "parameters": {"vectors": [[1, 0, 0]]}}}


func _answer(requests: Requests, index: int, morphology_name: String) -> void:
	var body: PackedByteArray = JSON.stringify(_morphologies(morphology_name)).to_utf8_buffer()
	requests.calls[index].arrived.emit(FeagiRequestOutput.response_success(body, false))


## One health answer, then a frame so that a queued refresh starts.
func _beat(cache: Cache, genome_num: int, value: Variant) -> void:
	var health: Dictionary = {"feagi_session": 1000, "genome_num": genome_num}
	if value != null:
		health["morphologies_hash"] = value
	cache.update_health_from_FEAGI_dict(health)
	await (Engine.get_main_loop() as SceneTree).process_frame


## The old brain's morphology answer arrives after genome 1 became 2 and was reloaded.
func _test_late_morphology_answer(during_hold: bool, newer_in_flight: bool) -> int:
	var what: String = "late answer (during hold %s, newer refresh in flight %s)" % [during_hold, newer_in_flight]
	var cache := Cache.new()
	var requests := Requests.new()
	var previous_cache: FEAGILocalCache = FeagiCore.feagi_local_cache
	var previous_requests: FEAGIRequests = FeagiCore.requests
	FeagiCore.feagi_local_cache = cache
	FeagiCore.requests = requests
	cache.real_queue = true
	cache.held = false
	await _beat(cache, 1, 11)
	await _beat(cache, 1, 12) # old brain's refresh starts
	cache.held = true
	await _beat(cache, 2, 22)
	cache.clear_whole_genome()
	cache.morphologies.update_morphology_cache_from_summary(_morphologies("new"))
	var problems: Array[String] = []
	var hash: int = 22
	if during_hold:
		_answer(requests, 0, "old")
		await _beat(cache, 2, hash)
		if requests.calls.size() != 1:
			problems.append("refreshed during the hold")
	cache.held = false
	if newer_in_flight:
		hash = 23
		await _beat(cache, 2, hash) # newer refresh starts
	if not during_hold:
		_answer(requests, 0, "old")
	if newer_in_flight:
		await _beat(cache, 2, hash)
		if requests.calls.size() != 2:
			problems.append("second refresh started beside the newer one")
		else:
			_answer(requests, 1, "new")
	var before: int = requests.calls.size()
	await _beat(cache, 2, null) # an answer without the hash keeps the mark
	if requests.calls.size() != before:
		problems.append("refreshed without a hash")
	await _beat(cache, 2, hash)
	if requests.calls.size() != before + 1:
		problems.append("expected one more refresh, got %d" % (requests.calls.size() - before))
	else:
		_answer(requests, before, "new")
	for i: int in 3:
		await _beat(cache, 2, hash)
	if requests.calls.size() != before + 1:
		problems.append("refresh repeated: %d requests" % requests.calls.size())
	var held_names: Array = cache.morphologies.available_morphologies.keys()
	if held_names != [&"new"]:
		problems.append("cache holds %s" % [held_names])
	FeagiCore.feagi_local_cache = previous_cache
	FeagiCore.requests = previous_requests
	if problems.is_empty():
		return 0
	push_error("%s: %s" % [what, ", ".join(problems)])
	return 1


func _test_failed_repair_is_retried() -> int:
	var cache := Cache.new()
	var requests := Requests.new()
	var previous_cache: FEAGILocalCache = FeagiCore.feagi_local_cache
	var previous_requests: FEAGIRequests = FeagiCore.requests
	FeagiCore.feagi_local_cache = cache
	FeagiCore.requests = requests
	cache.real_queue = true
	cache.held = false
	await _beat(cache, 1, 11)
	await _beat(cache, 1, 12)
	cache.held = true
	await _beat(cache, 2, 22)
	cache.clear_whole_genome()
	cache.held = false
	_answer(requests, 0, "old")
	await _beat(cache, 2, 22) # repair starts
	var problems: Array[String] = []
	if requests.calls.size() != 2:
		problems.append("no repair: %d requests" % requests.calls.size())
	else:
		requests.calls[1].arrived.emit(FeagiRequestOutput.response_no_response(false))
		await _beat(cache, 2, 22)
		if requests.calls.size() != 3:
			problems.append("failed repair not retried")
		else:
			_answer(requests, 2, "new")
			for i: int in 3:
				await _beat(cache, 2, 22)
			if requests.calls.size() != 3:
				problems.append("refresh repeated: %d requests" % requests.calls.size())
			# An ordinary failure, its hash still differing: one refresh per answer, not two.
			await _beat(cache, 2, 23)
			requests.calls[3].arrived.emit(FeagiRequestOutput.response_no_response(false))
			await _beat(cache, 2, 23)
			await (Engine.get_main_loop() as SceneTree).process_frame
			if requests.calls.size() != 5:
				problems.append("ordinary failure: %d requests, expected 5" % requests.calls.size())
			else:
				_answer(requests, 4, "new")
				await _beat(cache, 2, 23)
				if requests.calls.size() != 5:
					problems.append("refreshed again after success")
	var held_names: Array = cache.morphologies.available_morphologies.keys()
	if held_names != [&"new"]:
		problems.append("cache holds %s" % [held_names])
	FeagiCore.feagi_local_cache = previous_cache
	FeagiCore.requests = previous_requests
	if problems.is_empty():
		return 0
	push_error("failed repair: %s" % ", ".join(problems))
	return 1


## The connection drops while the repair refresh runs; its worker is killed and never finishes.
func _test_repair_killed_by_drop_is_repeated() -> int:
	var cache := Cache.new()
	var requests := Requests.new()
	var previous_cache: FEAGILocalCache = FeagiCore.feagi_local_cache
	var previous_requests: FEAGIRequests = FeagiCore.requests
	FeagiCore.feagi_local_cache = cache
	FeagiCore.requests = requests
	var api := FEAGIHTTPAPI.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(api)
	api._http_health = FEAGIHTTPAPI.HTTP_HEALTH.CONNECTABLE
	cache.real_queue = true
	cache.held = false
	await _beat(cache, 1, 11)
	await _beat(cache, 1, 12)
	cache.held = true
	await _beat(cache, 2, 22)
	cache.clear_whole_genome()
	cache.held = false
	_answer(requests, 0, "old")
	await _beat(cache, 2, 22) # repair starts
	var problems: Array[String] = []
	if requests.calls.size() != 2:
		problems.append("no repair: %d requests" % requests.calls.size())
	else:
		# Port 9 (discard): nothing of FEAGI listens there.
		var worker: APIRequestWorker = api.make_HTTP_call(APIRequestWorkerDefinition.define_single_GET_call("http://127.0.0.1:9/"))
		api._request_state_change(FEAGIHTTPAPI.HTTP_HEALTH.NO_CONNECTION)
		if not worker.is_queued_for_deletion():
			problems.append("worker not killed")
		cache.held = true
		await _beat(cache, 2, 22)
		api._request_state_change(FEAGIHTTPAPI.HTTP_HEALTH.CONNECTABLE)
		cache.held = false
		await _beat(cache, 2, 22)
		if requests.calls.size() != 3:
			problems.append("expected one more refresh, got %d" % (requests.calls.size() - 2))
		else:
			_answer(requests, 2, "new")
		for i: int in 3:
			await _beat(cache, 2, 22)
		if requests.calls.size() > 3:
			problems.append("refresh repeated: %d requests" % requests.calls.size())
	var held_names: Array = cache.morphologies.available_morphologies.keys()
	if held_names != [&"new"]:
		problems.append("cache holds %s" % [held_names])
	FeagiCore.feagi_local_cache = previous_cache
	FeagiCore.requests = previous_requests
	api.queue_free()
	if problems.is_empty():
		return 0
	push_error("repair killed by drop: %s" % ", ".join(problems))
	return 1
