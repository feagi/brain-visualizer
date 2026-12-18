extends RefCounted
## Frame-time ring for get_bv_render_stats: timestamped samples over a short window (about 2 s).
## Samples older than the window are dropped when read, so a hidden web tab (no frames) reports
## "no samples" instead of averaging old ones. Restarted on every inspector command so a reading
## reflects only the view that command produced.

const WINDOW_MSEC: int = 2000
## Room for 240 FPS over the window; the oldest sample goes first when full.
const MAX_SAMPLES: int = 600

var _times_msec: Array[float] = []
var _frame_msec: Array[float] = []
var _last_usec: int = -1


## Drops every sample. The next [method record_frame] only sets the reference time.
func restart() -> void:
	_times_msec.clear()
	_frame_msec.clear()
	_last_usec = -1


## One frame happened at [param now_usec] (engine ticks). The first call after a restart only
## starts the clock.
func record_frame(now_usec: int) -> void:
	if _last_usec >= 0:
		push_sample(float(now_usec) / 1000.0, float(now_usec - _last_usec) / 1000.0)
	_last_usec = now_usec


## Adds one sample: [param frame_msec] long, ending at [param at_msec].
func push_sample(at_msec: float, frame_msec: float) -> void:
	if _times_msec.size() >= MAX_SAMPLES:
		_times_msec.remove_at(0)
		_frame_msec.remove_at(0)
	_times_msec.append(at_msec)
	_frame_msec.append(frame_msec)


## Frame facts over the window ending at [param now_msec]. Average, worst and FPS are null when
## no sample falls inside the window.
func snapshot(now_msec: float) -> Dictionary:
	var oldest_allowed: float = now_msec - float(WINDOW_MSEC)
	var count: int = 0
	var total: float = 0.0
	var worst: float = 0.0
	var first_at: float = 0.0
	var last_at: float = 0.0
	for i in _times_msec.size():
		var at: float = _times_msec[i]
		if at < oldest_allowed:
			continue
		if count == 0:
			first_at = at
		last_at = at
		count += 1
		total += _frame_msec[i]
		worst = maxf(worst, _frame_msec[i])
	if count == 0:
		return {"samples": 0, "span_ms": 0, "frame_ms_avg": null, "frame_ms_worst": null, "fps": null}
	var average: float = total / float(count)
	return {
		"samples": count,
		"span_ms": int(round(last_at - first_at)),
		"frame_ms_avg": snappedf(average, 0.01),
		"frame_ms_worst": snappedf(worst, 0.01),
		"fps": snappedf(1000.0 / average, 0.1) if average > 0.0 else null,
	}
