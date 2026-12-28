# Cortical Area Details

Every setting of a cortical area is in the properties panel on the right. Select an area to see it. **N** shows or hides the panel.

## How Changes Work

There is no save button. A change goes to FEAGI when you press **Enter**, leave the field or flip a switch. Positions and sizes wait a moment, so that typing X, Y and Z is one change.

- **Escape** while typing puts the old value back
- **Ctrl+Z** takes a change back
- If FEAGI refuses a change, an **Apply Update** button appears, to try again
- **Unit Index** and the coding settings of a device ask first
- Click the title of a section to open or close it
- Some settings only show in **Advanced Mode**, under **File > Settings... > General**

**Several areas at once**: a change goes to all of them and is one undo step. Where they differ, the field shows * or **Multiple Selected**. Name, position, connections, **IO Preset**, **Device Count**, **Unit Index** and the coding can only be changed one area at a time.

**Core areas** can only be moved and connected. Brain Power also has a few signal settings.

## Neurons

This grid shows one layer of the area. Here you pick single neurons. Memory areas do not have it.

1. Choose the axis to cut along: **X**, **Y** or **Z**
2. Choose the layer with the slider, or type its number. The 3D view then shows only this layer firing
3. Click a neuron, or drag over several. **Shift** adds to what is picked. **Ctrl+A** with the pointer on the grid picks the whole layer
4. Press **Space** to fire them, **Ctrl+C** to copy them, **Delete** to drop them

**Show All Layers** goes back to seeing every layer fire.

The **wheel** zooms the grid, and dragging with the middle button moves it. Drag the strip under the grid to make it taller. Double-click the strip for the automatic height.

With one neuron picked, you read below the grid why it fired or stayed silent, its charge, its threshold and what feeds it. If the voxel holds several neurons, you see the one with the most inputs.

The picked neurons can be copied with **Ctrl+C**. Point at another area in a 3D view and press **Ctrl+V** to pick the same places there.

## Summary

- **Name**: change it here or with **F2**
- **Parent Circuit**: the circuit it is in. Click to move it into another
- **Type**: input, output, interconnect, memory or core
- **Learning**, only for memory areas: off means that no new memories are made. It works at once, and lasts until the project is loaded again. It is not saved with the project
- **Neuron Count**, **Incoming Synapse Count**, **Outgoing Synapse Count**: to read only
- **Dimension**, in the Neurons section where there is one: the size in voxels. More voxels means more neurons. For inputs and outputs it is **Dimensions Per Device** (**Segment dimensions** for the parts of a camera picture), and **Device Count** says how many
- **Position**: where it stands in 3D. It does not change how the area works
- **Voxel Neuron Density**: neurons per voxel, normally 1
- **Synaptic Attractivity**: the chance, in percent, that a synapse is really made when a rule asks for it. FEAGI does not let you change it at the moment
- **IO Preset**: whether other circuits may connect to this area. **Input** lets them connect into it, **Output** lets it connect out to them, **Input & output** does both, and **Interconnect** keeps it inside its circuit
- **Unit Index**: which unit of the same kind this is.
- **Visualization Voxel Granularity**: how coarse the area is drawn. 1 1 1 is normal. It does not change how it works

A new size makes the neurons and their synapses again, so what was learned there is lost.

The nine areas of segmented vision belong together. Changing the size or position of one adjusts the others. BV first checks that FEAGI has room for the neurons of all nine. If not, a warning says so and nothing changes.

## Connections

The title shows how many connections go in and out. Below it are three lists: **Recursive** (the area to itself), **Incoming** and **Outgoing**.

- Click a connection to edit it in the [Mapping Editor](mapping_connections.md#mapping-editor)
- The **+** makes a new one
- The delete button removes all mappings to or from that area

## Neural Coding

Only for inputs and outputs: how a value is turned into firing. **Coding Format** is the kind of value, **Coding Behavior** is **Absolute** (the value now) or **Incremental** (a change), and **Coding Type** is **Linear** or **Fractional**. See [Cortical Areas](cortical_areas.md).

The robot or program must use the same coding. The coding is part of the Cortical ID, so the ID changes with it. A device that is using the area can stop working.

## Neuron Firing Parameters

A neuron collects charge (its membrane potential) and fires when it has enough.

| Setting | What it does |
|---|---|
| **Firing Threshold** | The charge a neuron needs to fire. Lower means it fires more easily |
| **Firing Threshold Limit** | With more charge than this, the neuron does not fire. 0 means no limit |
| **Neuron Excitability** | The chance that a neuron fires once it has enough charge |
| **MP Accumulation** | On: a neuron adds up its input over several bursts until it fires, and input that comes to less than zero in a burst is ignored. Off: it starts from zero in every burst, and inhibition can lower it |
| **Leak Constant** | How much charge is lost at every burst, in percent. 0 keeps all, 100 forgets at once |
| **Leak Variability** | Meant to make the leak differ between neurons. Is stored, but has no effect at the moment |
| **Refractory Period** | How many bursts a neuron stays silent after it fired |
| **Consecutive Fire Count** | How many times a neuron may fire in a row before it has to rest. 0 means no limit |
| **Snooze Period** | How many extra bursts it rests after that |
| **Degeneracy Constant** | How much of its strength a neuron loses each time it fires. 0 means none. What is lost stays lost, also after setting it back to 0. **Reset Cortical Area** on this area restores it |
| **Firing Threshold Increment** | Makes the threshold higher along X, Y or Z. With a Z increment of 5, layer 3 needs 15 more than layer 0 |

## Post Synaptic Potential Parameters

How strong a signal this area sends. Each synapse delivers its weight times the PSP, and minus that if it inhibits.

| Setting | What it does |
|---|---|
| **Post-Synaptic Potential (PSP)** | The strength of all signals this area sends. A change works at once on every synapse going out |
| **PSP Uniformity** | On: every synapse gets the full strength. Off: the strength is shared among all synapses of a neuron, so more connections means a weaker signal on each |
| **MP Driven PSP** | On: a neuron sends its own charge as the strength, and the PSP field is not used |
| **PSP Max** | Is stored, but does not limit anything at the moment |

Learning changes the weights, never the PSP.

## Memory Tunables

Only for memory areas, in Advanced Mode.

A memory is made for one exact pattern. If a single neuron more or less fires, that is another pattern and gets its own memory.

| Setting | What it does |
|---|---|
| **Initial Neuron Lifespan** | How many bursts a new memory lives |
| **Lifespan Growth Rate** | How much longer it lives each time its pattern comes back |
| **Longterm Memory Threshold** | A memory that reaches this lifespan stays for good |
| **Temporal Depth** | How many bursts in a row make up one pattern. 1 looks at single moments, more learns sequences |
| **Max neurons** | The most memories the area may hold. 0 means no limit |
| **LTM eviction** | What happens when it is full: with **LRU** the memory not used for the longest time goes. With **None** nothing goes |
| **MP Encoding** | Whether the charge of the source neurons is part of the pattern, not only whether they fired. The two modes that look at change need a Temporal Depth of 2 or more |

## Modulators

Which modulators act on this area, and how strongly. See [Modulators](cortical_areas.md#modulators).

## Advanced

- **Cortical ID** and **Unit Code**: names FEAGI uses
- **Reset Cortical Area**: empties the neurons and, in a memory area, deletes the memories. Connections, settings and learned weights stay. It also restores strength lost through the **Degeneracy Constant**
- **Reset learned weights (incoming)**: undoes learning on the connections coming in
- **DELETE Cortical Area**: deletes it with its connections. **Ctrl+Z** brings it back with its connections, but not what was learned. Core areas cannot be deleted
