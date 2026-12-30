"""The feagi-bv launcher must find the app where the release puts it (see release.yml, "bin/")."""

import importlib.machinery
import sys
from pathlib import Path

import pytest

META = Path(__file__).resolve().parents[2] / "feagi-bv-platform" / "feagi-bv-meta"
sys.path.insert(0, str(META))
from feagi_bv import runtime  # noqa: E402

MAC = "Contents/MacOS/Brain Visualizer"
LAYOUTS = [
    ("Windows", "AMD64", "feagi_bv_windows", "BrainVisualizer-Remote.exe"),
    ("Windows", "AMD64", "feagi_bv_windows", "windows/BrainVisualizer.exe"),
    ("Linux", "x86_64", "feagi_bv_linux", "BrainVisualizer-Remote.x86_64"),
    ("Linux", "aarch64", "feagi_bv_linux_arm64", "BrainVisualizer-Remote.arm64"),
    ("Darwin", "arm64", "feagi_bv_macos_arm64", f"BrainVisualizer-Remote-arm64.app/{MAC}"),
    ("Darwin", "x86_64", "feagi_bv_macos_x86_64", f"BrainVisualizer-Remote-x86_64.app/{MAC}"),
]


def _install(monkeypatch, tmp_path, system, machine, package):
    """Pretend to be that computer with only that platform package installed."""
    init = tmp_path / package / "__init__.py"
    init.parent.mkdir()
    init.write_text("")
    monkeypatch.setattr(runtime.platform, "system", lambda: system)
    monkeypatch.setattr(runtime.platform, "machine", lambda: machine)
    monkeypatch.setattr(
        runtime.importlib.util,
        "find_spec",
        lambda name: importlib.machinery.ModuleSpec(name, None, origin=str(init)) if name == package else None,
    )
    return init.parent / "bin"


@pytest.mark.parametrize("system,machine,package,file", LAYOUTS)
def test_finds_the_released_app(monkeypatch, tmp_path, system, machine, package, file):
    app = _install(monkeypatch, tmp_path, system, machine, package) / file
    app.parent.mkdir(parents=True)
    app.write_text("")
    binary, folder = runtime._resolve_bv_binary()
    assert binary == app.resolve() and folder == app.resolve().parent


def test_says_so_when_the_app_is_missing(monkeypatch, tmp_path):
    _install(monkeypatch, tmp_path, "Windows", "AMD64", "feagi_bv_windows")
    with pytest.raises(runtime.BrainVisualizerLaunchError, match="not found"):
        runtime._resolve_bv_binary()
