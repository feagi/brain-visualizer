# Quick Menu

Right-click an area, circuit or classifier in the 3D view or in the Circuit Builder, or an area or circuit in the explorer. A small row of buttons opens. Rest the pointer on a button to read its name.

It closes when you click elsewhere or press **Escape**. Drag its border to move it.

## One Area

| Button | What it does |
|---|---|
| View Cortical Area Properties | Opens the properties in a window of their own. It can be moved, and stays on its area when you select another. The button is there only while the panel is hidden |
| Quick Connect | Connects this area to others, see [Quick Connect](mapping_connections.md#quick-connect) |
| Map entire cortical area to a specific neuron block. | You pick the neurons on the receiving side |
| Map specific neuron block to an entire cortical area. | You pick the neurons on the sending side |
| Map a specific neuron block to another. | You pick the neurons on both sides |
| Add to a circuit... | Moves the area into another circuit |
| Clone Cortical Area... | Makes a copy, with its connections if you want |
| Relocate this cortical area | In 3D: arrows to drag. In 2D: the box follows the pointer until you click |
| Resize this cortical area | Handles to drag. 3D only |
| Open IPU/OPU configuration | For inputs and outputs of a connected robot or program |
| Reset this Cortical Area... | Empties the neurons. Connections, settings and learned weights stay. In a memory area the memories are lost, so it asks first |
| Reset learned weights (incoming mappings)... | Undoes learning on the connections coming in. It asks first |
| Delete this Cortical Area... | Deletes the area and its connections. It asks first |

While you move or resize in 3D, the tick or **Enter** accepts and the cross or **Escape** cancels. A click beside the arrows accepts too.

Buttons are missing or gray when they do not fit the area:

- The three buttons for neuron blocks do not work in the Circuit Builder or on memory areas
- Inputs, outputs and core areas cannot be put into a circuit or cloned
- Core areas, and areas that a connected robot or program owns, cannot be deleted

## Several Areas

Add to a circuit, relocate, reset, reset learned weights and delete work on all of them at once. There is one more button:

- **Arrange**: lines the areas up or spaces them evenly. It needs at least two areas of the same circuit and no core area. See [Navigation Basics](navigation.md)

Settings of several areas are changed in the properties panel.

## A Circuit

| Button | What it does |
|---|---|
| View Circuit Details | Name, description, parent and position |
| Open Circuit in 3D Tab | Its own 3D view |
| Open Circuit in 2D (Circuit Builder) | Its own 2D view |
| Add to a circuit... | Moves it into another circuit |
| Clone this circuit... | Makes a copy with everything in it |
| Relocate this circuit | Moves it with everything in it. Only in the 3D view |
| Delete this Circuit... | Asks whether to delete what is inside too |

Several circuits, or areas and circuits together, can only be moved, put into a circuit, or deleted. Moving them together works in the Circuit Builder.

## A Classifier

- **Classifier properties**: opens its editor
- **Relocate this classifier**
- **Reset sample and class memory...**: forgets what it learned
- **Delete this classifier...**

See [Integrated Circuits](integrated_circuits.md).

## Empty Space in the Circuit Builder

Right-click empty space for **Create Cortical Area**, **Create Circuit** and **Fit All**.
