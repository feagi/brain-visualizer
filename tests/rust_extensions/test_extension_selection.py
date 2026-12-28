"""Tests for which Godot extensions build.py builds."""

import importlib.util
from pathlib import Path

_BUILD_SCRIPT = (
    Path(__file__).resolve().parents[2] / "rust_extensions" / "build.py"
)
_SPEC = importlib.util.spec_from_file_location(
    "feagi_bv_rust_build", _BUILD_SCRIPT
)
assert _SPEC is not None and _SPEC.loader is not None
_BUILD = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(_BUILD)


def test_plain_build_leaves_out_on_request_extensions():
    """A build with no names builds every extension except the zenoh client."""
    built = {
        name
        for name in _BUILD.SUPPORTED_EXTENSIONS
        if _BUILD.is_extension_selected(name, set())
    }
    assert built == _BUILD.SUPPORTED_EXTENSIONS - {"feagi_zenoh_client"}


def test_named_extension_is_the_only_one_built():
    """Naming the zenoh client builds it and nothing else."""
    selected = _BUILD.parse_selected_extensions(
        ["--extension", "feagi_zenoh_client"]
    )
    built = {
        name
        for name in _BUILD.SUPPORTED_EXTENSIONS
        if _BUILD.is_extension_selected(name, selected)
    }
    assert built == {"feagi_zenoh_client"}
