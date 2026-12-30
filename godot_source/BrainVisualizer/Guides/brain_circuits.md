# Brain Circuits

A circuit is a named group of areas and smaller circuits, like a folder. It keeps a large brain readable. It does not change how neurons work.

The top level is the **Main View**. It shows your circuits next to the inputs, outputs and core areas. New interconnect and memory areas go into a circuit.

## Create a Circuit

Choose **Add > Circuit**. An empty circuit appears in the circuit you are looking at, or in the main view, and is selected. Change its name and position in the properties panel, or press **F2** to rename it.

In the Circuit Builder you can also right-click empty space and choose **Create Circuit**.

**From areas you have**: select them, choose **Edit > Move to Circuit...** and then **Create Circuit**. They go into the new circuit.

**Add > Ready-Made Circuit...** has more to choose from:

- **Classifier (IC)**: see [Integrated Circuits](integrated_circuits.md)
- A link to published circuits. It opens in your browser

## Open a Circuit

- **In 3D**: double-click it in the 3D view or in the explorer
- **In 2D**: double-click it in the Circuit Builder

In its own tab you see only this circuit. What it is connected to outside stands under **External Connections**.

## Move Things Between Circuits

1. Select one or more areas or circuits
2. Choose **Edit > Move to Circuit...**
3. Choose the circuit and click **Move**

Connections stay as they are. Inputs, outputs and core areas cannot go into a circuit.

## Change, Copy or Delete a Circuit

Select it.

- The properties panel has **Circuit Name**, **Description**, **Parent Circuit**, **3D Position** and a list of what is inside. Click an entry to select it. **Open Circuit** opens its view. Click **Update** to keep changes
- The relocate button beside it moves it with everything in it
- **Ctrl+C** and **Ctrl+V**, or **Ctrl+D**, opens **Duplicate Circuit** and makes a copy. **External Wiring Mode** says which connections to the outside the copy gets: **All Items**, **System Areas Only** or **None**
- **Delete** asks about the contents. Leave **Also delete everything inside this circuit** off, and the areas move up to the parent circuit. If that is the main circuit, they come back in a circuit called **Recovered Areas** when you open the saved file, because FEAGI keeps no areas there. Turn it on, and they are deleted too. When you delete several circuits at once, what is inside always goes with them

**Ctrl+Z** brings a deleted circuit back, but not what was learned. If a deletion cannot be undone, the question says so.

## Good to Know

- Give circuits names that say what they do. The search finds them by name
- A connection between areas of two circuits is drawn between the two circuits in the main view. Turn on **Circuit Contents** in the status bar to see the areas themselves
