#!/usr/bin/env python3
"""Runs every test_*.gd of the Godot project, headless and several at a time.

    python3 tests/run_godot_tests.py [-k pattern] [-j jobs]

Godot is taken from GODOT, else from PATH, else from its usual place on macOS. Exit code 1 when a test fails.
A script that extends SceneTree runs through tests/run_test.gd, once the autoloads exist; one that extends Node runs
through the scene of the same name.
A test also fails when Godot reports a script error while it runs or when its script doesn't load, whatever the exit
code: GDScript has no exceptions, so a test function that hits an error just stops, which counts as 0 failures, and a
test whose script doesn't load would print PASS.
A test that fails is run once more alone: the ones that measure time can fail while others are running.
"""
import argparse
import os
import re
import shutil
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

PROJECT = Path(__file__).resolve().parent.parent / "godot_source"
TIMEOUT_S = 90
# Needs an optional extension that is not part of the normal build.
SKIP = {"test_feagi_embedded.gd"}
MACOS_GODOT = "/Applications/Godot 4.7.app/Contents/MacOS/Godot"
SCRIPT_ERROR = re.compile(r"^(?:SCRIPT ERROR|ERROR: Failed to load script)", re.M)


def run(godot, args, timeout, extra_env=None):
    env = dict(os.environ, **(extra_env or {}))
    env.setdefault("FEAGI_API_URL", "http://127.0.0.1:9")  # tests never talk to a real FEAGI
    env.setdefault("FEAGI_DESKTOP_EVENTS_WS_URL", "")
    try:
        done = subprocess.run([godot, "--headless", "--path", str(PROJECT), *args], env=env, timeout=timeout,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL)
        return done.returncode, done.stdout.decode("utf-8", "replace")
    except subprocess.TimeoutExpired as late:
        return "timeout", (late.stdout or b"").decode("utf-8", "replace")


def run_test(godot, test):
    """Runs one test. A script error turns an exit code of 0 into a failure."""
    _, args, env = test
    code, log = run(godot, args, TIMEOUT_S, env)
    if code == 0 and SCRIPT_ERROR.search(log):
        code = "script error"
    return code, log


def find_tests():
    """(resource path, Godot arguments, extra environment), and the scripts nothing can start."""
    tests, lost = [], []
    for path in sorted(PROJECT.rglob("test_*.gd")):
        if path.name in SKIP or path.name.endswith("_impl.gd"):
            continue
        res = "res://" + path.relative_to(PROJECT).as_posix()
        text = path.read_text(encoding="utf-8")
        if re.search(r"^extends SceneTree", text, re.M):
            tests.append((res, ["-s", "res://tests/run_test.gd"], {"BV_TEST": res}))
        elif re.search(r"^extends MainLoop", text, re.M):
            tests.append((res, ["-s", res], {}))
        elif path.with_suffix(".tscn").exists():
            tests.append((res, [res[:-3] + ".tscn"], {}))
        else:
            lost.append(res)
    return tests, lost


def main():
    options = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    options.add_argument("-k", default="", help="only tests whose path matches this regular expression")
    options.add_argument("-j", type=int, default=max(1, min(6, (os.cpu_count() or 2) // 2)))
    options = options.parse_args()
    godot = os.environ.get("GODOT") or shutil.which("godot")
    if not godot and os.access(MACOS_GODOT, os.X_OK):
        godot = MACOS_GODOT
    if not godot:
        sys.exit("Godot not found: set GODOT to its path.")

    started = time.time()
    # A second import at the same time empties the class list for every Godot that starts meanwhile.
    # The first import of a new checkout compiles scripts before the pictures and extension types they use exist, and
    # reports errors that are gone the next time. So errors only count when a second import finds them too.
    broken = []
    for _ in range(0 if os.environ.get("BV_ALREADY_IMPORTED") else 2):
        code, log = run(godot, ["--import"], 600)
        broken = re.findall(r"(?:Parse Error|SHADER ERROR).*(?:\n.*)?", log)
        if not broken and code == 0:
            break
    if broken:
        sys.exit("The project does not compile:\n" + "\n".join(broken))

    tests, lost = find_tests()
    tests = [t for t in tests if re.search(options.k, t[0])]
    with ThreadPoolExecutor(options.j) as pool:
        results = list(pool.map(lambda t: run_test(godot, t), tests))
    failed = []
    for test, (code, log) in zip(tests, results):
        res = test[0]
        if code == 0:
            print("ok    ", res)
            continue
        code, log = run_test(godot, test)
        print("ok (alone)" if code == 0 else f"FAILED ({code})", res)
        if code != 0:
            failed.append((res, log))
    for res, log in failed:
        errors = [line for line in log.splitlines() if re.search(r"ERROR|FAIL", line)]
        print(f"\n--- {res}\n" + "\n".join(errors[:12]))
    for res in lost:
        print(f"\nNo way to start {res}: extend SceneTree or add a scene of the same name.")
    print(f"\n{len(tests) - len(failed)} passed, {len(failed) + len(lost)} failed, {time.time() - started:.0f} s")
    sys.exit(1 if failed or lost else 0)


if __name__ == "__main__":
    main()
