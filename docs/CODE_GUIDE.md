# Where things are in the code

One page to find your way. Paths are from `godot_source/`. Every script says what it does in its first `##` line.

## The three layers

| Layer | Folder | What it knows |
|---|---|---|
| FEAGI | `addons/FeagiCoreIntegration/FeagiCore/` | The connection, the requests, and BV's copy of the brain (the cache). Nothing about the screen. |
| 3D view | `addons/UI_BrainMonitor/` | Draws the cache in 3D, and handles the mouse in it. |
| Interface | `BrainVisualizer/UI/` | Menus, panels, windows, selection, undo and files. |

Global names: `FeagiCore` (the first layer) and `BV` (`BV.UI`, `BV.WM` for windows, `BV.NOTIF` for messages).

## How a change travels

1. A window or panel calls `FeagiCore.requests.<subject>.<function>()`, for example `requests.areas.update_cortical_area(...)`.
2. FEAGI answers, and the request writes the result into the cache (`FeagiCore.feagi_local_cache`).
3. The cached object sends a signal. Views, lists and panels listen to it and redraw.
4. The request also reports to `requests.changes`. That is what makes undo work.

So: never change what is on the screen directly after a request. Change the cache, and let everything follow.

## Requests (`FeagiCore/Requests/`)

One file for each subject: `areas`, `new_areas`, `circuits`, `ports`, `mappings`, `morphologies` (connectivity rules), `modulators`, `classifiers`, `neurons`, `learning`, `agents`, `imports`, `genome`.

## The 3D view

`UI_BrainMonitor_3DScene.gd` is one view: the main one, or a circuit's tab. Its work is split into parts (`SceneParts/`), used as `view.<part>.<function>()`:

| Part | What it does |
|---|---|
| `scene_pointer` | What the mouse is over, and what a click selects |
| `framing` | Where the camera stands |
| `scene_bounds` | How much room things take |
| `lines` | Connection lines |
| `io_plates` | Plates of inputs and outputs |
| `preview_placement` | Previews of what is about to be placed |
| `upkeep` | Keeps the scene the same as the brain |

Also here: `TransformSession` (moving and resizing), `CompactView` (closes large gaps, display only), `CircuitBoxes` and `CircuitInside` (circuits with their contents), `CorePlates`, `AreaNames`, `BrainRegion3D` (one circuit) and `CorticalArea` (one area).

## The interface

| Looking for | Look in |
|---|---|
| Side panels, status bar | `UI/Workspace/` |
| Menu bar, Add window | `UI/Top_Bar/` |
| A window | `UI/Windows/<its name>/`, opened by `WindowManager.gd` |
| Area properties | `UI/Windows/AdvancedCorticalProperties/Parts/`, one file for each section |
| Keyboard actions on a selection | `UI/SelectionActions.gd` |
| Undo and redo | `UI/History/` writes the values, `UI/Parts/UndoSteps.gd` runs the steps |
| Saving and opening files | `UI/GenomeSaver.gd` |
| The 2D view | `UI/CircuitBuilder/` |
| The rest of `BV.UI` | `UI/Parts/`, used as `BV.UI.<part>` |

## Traps

- **Loading a brain has two ways.** A new FEAGI session rebuilds the scene. Another file in the same session keeps it, so anything read once at the start must also listen to `genome_cache_replaced`.
- **`await` and old objects.** After an `await` a window, area or view may be gone. Check with `is_instance_valid`.
- **A position in FEAGI is not always where BV draws it** (Compact, plates, circuit boxes). Ask the view, not `coordinates_3D`, when you need the place on the screen.
- **The compiler does not notice a wrong name** on `FeagiCore`, `BV` or an untyped variable. Run the code and read the log.
- **Tests** are the `test_*.gd` files beside the code. `tests/run_godot_tests.py` runs them all.
