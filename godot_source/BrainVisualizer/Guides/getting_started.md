# Getting Started

## Before You Start

BV needs a running FEAGI. When you open BV from Neurorobotics Studio, FEAGI is already there. The bottom right of the window says **Connected**, **Connecting** or **Disconnected**.

## The Window

- **Menu bar** at the top: File, Edit, Add, View, Inspect and Help. Beside it are undo and redo buttons and the name of the project
- **Explorer** on the left (**O**): every circuit and area, with a search field
- **Views** in the middle: the 3D view of the whole brain, and beside it tabs for single circuits
- **Properties** on the right (**N**): the settings of the selected area
- **Status bar** at the bottom: counts, neural step rate and switches for what the 3D view shows

Text too small or too large? Use **View > Interface Size**.

## See a Working Brain First

Choose **File > Open Example**. It opens a small brain and the page that explains it, [Drive Toward Light](example_drive_toward_light.md).

It replaces the brain that is running in FEAGI. If that brain has unsaved changes, BV asks first.

## Your First Brain

**1. Start a project.** Choose **File > New Project** (**Ctrl+N**). A new project has one empty circuit. Double-click it to open it.

**2. Add two areas.** Choose **Add > Interconnect Area** twice. In the panel on the right, name them `first` and `second` and give both the size 5 x 5 x 1.

**3. Connect them.** Right-click `first` and choose **Quick Connect**. Click `second`, pick the rule **Projector**, and click **Establish the Connection**. Each neuron of `first` now feeds the neuron at the same place in `second`.

**4. Make it fire.** Select `first`. In the **Neurons** section on the right, click a cell of the grid. Press **Space**. The neuron fires, and its signal reaches the neuron at the same place in `second` one step later.

**5. Download.** Press **Ctrl+S** and choose a kind of file.

If nothing fires in `second`, keep `first` firing with **Shift+Space** and rest the pointer on the neuron in `second`. The Neurons section then says why it stayed silent. Usually the signal is too weak. Raise **Post-Synaptic Potential (PSP)** of `first`, or lower **Firing Threshold** of `second`.

## Saving

**Ctrl+S**, or **File > Download...**, saves to a file. It asks which kind, then where:

- **Genome**: the design only: areas, circuits and connections. Nothing the brain has learned
- **Genome+**: the design, plus what the brain has learned
- **Connectome**: the design, what was learned, and every neuron and synapse as built. The largest file

BV does not notice learning as an unsaved change. Save a **Genome+** or **connectome** when you want to keep what the brain learned.

A `*` beside the project name means there are changes that are not in a file. Click the name to change it. The next download then suggests it as the new file name, and the old file stays.

BV keeps a copy of unsaved work. If FEAGI restarts, BV offers **Open again**.

## Connect a Robot or Sensor

A robot, simulator or sensor program connects to FEAGI, not to BV. Once it is connected, a message names it, and its inputs and outputs stand in the main view on a plate: under its name when the program gives FEAGI a permanent ID, otherwise on **Unused** until something is connected to them. Connect your circuits to them like to any other area.

In an empty project, **Connect a Robot or Sensor** in the middle of the view explains how to start one. To add an input or output by hand, see [Cortical Areas](cortical_areas.md).

## If Something Goes Wrong

- **No areas to be seen**: put the pointer over the 3D view and press **Home**
- **Disconnected**: FEAGI is not running or cannot be reached. **File > Settings...**, tab **Network**, shows the addresses BV uses
- **A wrong change**: **Ctrl+Z** takes it back
- **Interconnect Area** or **Memory Area** is gray: open a circuit first. These areas go inside one
