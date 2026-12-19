extends SceneTree
## Starts a test (a script that extends SceneTree) once the autoloads exist. Godot compiles the --script it
## is given before that, so a test of anything that uses an autoload (BV, FeagiCore) could not load it.
## scripts/run_godot_tests.sh uses this. For one test, with any arguments of its own after "--":
##   BV_TEST=res://path/to/test_x.gd Godot --headless --path godot_source --script res://tests/run_test.gd
## The test isn't named after "--", as tests read their own arguments there: one of them is a file to write.


func _initialize() -> void:
	process_frame.connect(_start_test, CONNECT_ONE_SHOT)


func _start_test() -> void:
	var path: String = OS.get_environment("BV_TEST")
	var test: GDScript = load(path) if path != "" else null
	if test == null or not test.can_instantiate():
		push_error("run_test.gd: BV_TEST must be a test script that loads, is '%s'" % path)
		quit(1)
		return
	# The test becomes the script of this running SceneTree, as if it had been given to --script
	_become.bind(self, test).call_deferred()


static func _become(tree: SceneTree, test: GDScript) -> void:
	tree.set_script(test) # runs its _init
	if tree.has_method(&"_initialize"):
		tree.call(&"_initialize")
