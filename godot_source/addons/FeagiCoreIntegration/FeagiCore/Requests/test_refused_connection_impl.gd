extends RefCounted
## What BV says when FEAGI refuses a connection, for the replies of FEAGI 3.0 and of the one before.


func run() -> int:
	var failed := 0
	var scalar := "This version of FEAGI only supports a scalar of 1, 1, 1."
	var kept := "Your changes are still in this window."
	for case: Array in [
		['{"code":400,"message":"morphology_scalar must be [1, 1, 1]: the genome can\'t hold other scalars yet"}', ". " + scalar],
		['{"error":"UnsupportedMorphologyScalar"}', ". " + scalar],
		['{"code":400,"message":"plasticity_mode must not be rstdp: the genome can\'t hold reward gated learning yet"}', ". This version of FEAGI doesn't support R-STDP yet."],
		['{"code":400,"message":"modulators has a name that no modulator of the genome has"}', ". FEAGI doesn't have one of its modulators any more. Choose others."],
		['{"code":400,"message":"There is no such rule."}', ": There is no such rule. " + kept],
		['Bad gateway', ". " + kept],
		['', ". " + kept],
	]:
		var output := FeagiRequestOutput.response_error_response(String(case[0]).to_utf8_buffer(), false)
		var said: String = MappingRequests.describe_unsaved_connection(output)
		if said != "FEAGI didn't save this connection" + case[1]:
			failed += 1
			push_error("For %s BV says: %s" % [case[0], said])
	if MappingRequests.describe_unsaved_connection(FeagiRequestOutput.generic_success()) != "":
		failed += 1
		push_error("A saved connection needs no words")
	return failed
