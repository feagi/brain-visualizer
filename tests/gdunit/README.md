# gdUnit4 tests

These suites start the whole app and use it with keys and mouse. The plain unit tests are run by `tests/run_godot_tests.py`.

1. Get [gdUnit4](https://github.com/godot-gdunit-labs/gdUnit4) 6.2.3 and copy its `addons/gdUnit4` into a **copy** of `godot_source`.
2. Copy this folder into that project as `tests_gdunit`.
3. Start a FEAGI with a brain in it that may be changed, and set `FEAGI_MODE=remote`, `FEAGI_API_URL`, `FEAGI_WS_HOST` and `FEAGI_WS_PORT`.
4. Run, with a screen (not `--headless`):

   `godot --path . -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests_gdunit -c`

An argument with random values has to be called `fuzzer...`. With another name gdUnit4 skips the test and still prints PASSED.
