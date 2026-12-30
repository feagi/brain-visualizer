extends RefCounted
## When a cortical area's 3D title is drawn.
## Every area, including invariant cores, is a candidate for a name at all times; the screen layout picks which names fit.
## Real pointer hover, the bottom-line context area and selection always keep their name (see [method name_is_always]).


## True when the title stays on screen with no pointer over the area.
static func always_visible() -> bool:
	return false


## True when the 3D area title is a candidate for the screen layout. Every area in the view is one,
## whatever the pointer, the keyboard or the Connection Inspector latch do. The layout decides which names fit.
static func should_show() -> bool:
	return true


## A name is never hidden (ALWAYS priority) only for real pointer hover, the bottom-line context area or a selected area.
## The hover flag the Connection Inspector latch sets on every area is not real hover and must not be passed here.
static func name_is_always(really_hovered: bool, is_bottom_line_context: bool, is_selected: bool) -> bool:
	return really_hovered or is_bottom_line_context or is_selected


## In a circuit's own view its areas are named wherever a name fits. In the view of the whole brain, a name appears only for
## a reason: the area is hovered, selected or on the bottom line, it is connected to one of those, or a focus arrow points
## at it. Every other area is counted in its group label ("12 input areas").
static func name_has_reason(in_own_circuit_view: bool, is_always: bool, is_connected_to_focus: bool, focus_arrow_holds: bool) -> bool:
	return in_own_circuit_view or is_always or is_connected_to_focus or focus_arrow_holds


## Which areas must re-run their title visibility writer after the mouse-context area changed.
## Returns { "ids": Array (only these cortical ids) }.
static func refresh_targets(prev_context_id: StringName, context_id: StringName) -> Dictionary:
	var ids: Array = []
	if prev_context_id != context_id:
		if prev_context_id != &"":
			ids.append(prev_context_id)
		if context_id != &"":
			ids.append(context_id)
	return {"ids": ids}


## Fade lengths. Strong ease-out (quint, close to cubic-bezier(0.23, 1, 0.32, 1)); the exit is a little faster than the entrance.
const FADE_IN_SEC: float = 0.15
const FADE_OUT_SEC: float = 0.12
const _META_TARGET: StringName = &"_name_fade_target"
const _META_TWEEN: StringName = &"_name_fade_tween"


## Fades [param label] in or out. Called by the cortical area, the single writer of title visibility.
## Show: visible becomes true, then alpha rises to 1. Hide: alpha falls to 0, then visible becomes false.
## A reversal mid-fade continues from the current alpha. The tween is bound to the label, so a freed label cannot error.
static func fade_label(label: Label3D, shown: bool) -> void:
	if label == null or not is_instance_valid(label):
		return
	var target: bool = bool(label.get_meta(_META_TARGET, label.visible))
	var old: Variant = label.get_meta(_META_TWEEN) if label.has_meta(_META_TWEEN) else null
	var old_tween: Tween = old as Tween if old is Tween else null
	var running: bool = old_tween != null and old_tween.is_valid() and old_tween.is_running()
	if target == shown and (running or label.visible == shown):
		return
	if old_tween != null and old_tween.is_valid():
		old_tween.kill()
	label.set_meta(_META_TARGET, shown)
	if not label.is_inside_tree():
		label.visible = shown
		_set_alpha(label, 1.0)
		return
	if shown:
		var start_alpha: float = label.modulate.a if label.visible else 0.0
		_set_alpha(label, start_alpha)
		label.visible = true
		var tween := label.create_tween()
		label.set_meta(_META_TWEEN, tween)
		tween.tween_property(label, "modulate:a", 1.0, FADE_IN_SEC).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
		tween.parallel().tween_property(label, "outline_modulate:a", 1.0, FADE_IN_SEC).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
		return
	if not label.visible:
		_set_alpha(label, 1.0)
		return
	var out := label.create_tween()
	label.set_meta(_META_TWEEN, out)
	out.tween_property(label, "modulate:a", 0.0, FADE_OUT_SEC).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	out.parallel().tween_property(label, "outline_modulate:a", 0.0, FADE_OUT_SEC).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
	out.tween_callback(func() -> void:
		if is_instance_valid(label):
			label.visible = false)


static func _set_alpha(label: Label3D, alpha: float) -> void:
	label.modulate.a = alpha
	label.outline_modulate.a = alpha
