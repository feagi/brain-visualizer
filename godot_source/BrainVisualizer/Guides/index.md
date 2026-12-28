# Brain Visualizer User Guide

Brain Visualizer (BV) shows and edits a brain that is running in FEAGI. FEAGI does the computing. BV is where you build the brain, connect it and watch it fire.

## Core Concepts

- **Genome**: the design of a brain: its areas, circuits and connections
- **Cortical area**: a block of neurons. Inputs, outputs, memory areas and interconnect areas are all cortical areas
- **Circuit**: a named group of areas and smaller circuits
- **Mapping**: a connection from one area to another
- **Connectivity rule**: says which neuron of the first area connects to which neuron of the second
- **Modulator**: changes how neurons or connections behave while its trigger area fires
- **Burst**: one step of the brain. The neural step rate is the number of steps per second

More words are in the [Glossary](glossary.md).

Looking for something? Type a few words in the search field above and press **Enter**. The best section opens.

## Where to Start

1. [Getting Started](getting_started.md): the window, and your first brain
2. [Example: Drive Toward Light](example_drive_toward_light.md): a small finished brain
3. [Cortical Areas](cortical_areas.md) and [Mapping Connections](mapping_connections.md): the two things you build with

Press **K** outside a text field to see all keyboard shortcuts.

## All Pages

**Finding your way**

- [Navigation Basics](navigation.md): search, selecting, copying neurons, undo
- [Navigation Actions Reference](navigation_actions_reference.md): every key and mouse action in tables
- [Camera Controls](camera_controls.md)
- [Camera Animations](camera_animations.md)
- [Split View](split_view.md): several views at once
- [UI Controls](ui_controls.md): the menus, panels and settings
- [Quick Menu](quick_menu.md): the right-click menu

**Building**

- [Cortical Areas](cortical_areas.md): kinds of area, input and output templates, modulators
- [Cortical Area Details](cortical_area_details.md): every setting in the properties panel
- [Brain Circuits](brain_circuits.md)
- [Integrated Circuits](integrated_circuits.md): the classifier
- [Circuit Builder](circuit_builder.md): the 2D view
- [Mapping Connections](mapping_connections.md)
- [Connectivity Rules](connectivity_rules.md)
- [Pattern Connectivity](pattern_connectivity.md)
- [Vector Connectivity](vector_connectivity.md)

**Watching**

- [Brain Monitor](brain_monitor.md): the 3D view

## What BV Does Not Do

BV needs a running FEAGI. It does not find published brains, produce sensor data, or start a robot or simulator. [Neurorobotics Studio](https://brainsforrobots.com/nrs) does those things and runs BV as one of its parts.
