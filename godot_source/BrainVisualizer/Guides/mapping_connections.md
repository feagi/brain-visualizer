# Mapping Connections

A mapping connects one area to another. It has a [connectivity rule](connectivity_rules.md), which says which neurons are joined, and settings such as strength and delay. A mapping has a direction: A to B is not B to A. Two areas can have several mappings.

## Quick Connect

The fastest way, in 3D or 2D.

1. Right-click the source area and choose **Quick Connect**
2. Click the destination. **Ctrl** and click adds more. The pencil opens a list with the areas of all circuits
3. Choose a rule. **Projector** joins neurons at the same place and is a good first choice
4. Open **Advanced** if you want to change the strength (**PSP multiplier**), **Inhibitory**, delay or learning. It goes for every destination you chose. **R-STDP** is only in the Mapping Editor. Memory areas and classifiers as destination have no **Advanced**
5. Click **Establish the Connection**

Into a memory area there is little to choose. From an interconnect area the rule is always **Episodic Memory**, and from other areas you choose between two.

**From or to certain neurons only**: the quick menu has three more buttons for neuron blocks, in 3D. Pick the neurons, or paste neurons you copied with **Ctrl+C**.

## In the Circuit Builder

Drag from the right side of one box to the left side of another. The Mapping Editor opens. Choose a rule and click **Set Mapping**.

## Mapping Editor

This window shows all mappings from one area to another. Open it for a connection that exists in one of these ways:

- In 3D, hold **Shift** over an area and click the number on a line
- In the Circuit Builder, click the number on a line
- In the properties panel, click the area under **Connections**

Each row under **Established Mappings** is one mapping. **Add First Mapping** or **+ Add mapping** adds a row.

| Column | What it does |
|---|---|
| **Rule** | The connectivity rule. The button beside it opens the rule |
| **Scalar (x, y, z)** | Has no effect at the moment. Leave it at 1 |
| **PSP ×** | The weight each new synapse starts with |
| **Delay** | How many bursts the signal takes, at least 1 |
| **Inhibitory** | The signal takes charge away instead of adding it |
| **Modulators** | Modulators that act on this mapping |
| **Plasticity** | **Off**, **STDP** or **R-STDP**, see below |

Apart from the **Learning** switch, nothing changes until you click **Set Mapping**. **Cancel** drops your changes. **Reset Weights** undoes learning on this connection.

A rule that joins every neuron with every other makes a very large number of synapses. With the rule `all_to_all`, BV shows the number and asks first.

**To delete a mapping**, remove its row and click **Set Mapping**. To delete all mappings between two areas, use the delete button under **Connections** in the properties panel. **Ctrl+Z** brings them back, but not what they learned.

## How Strong the Signal Is

A synapse delivers its **weight** times the **PSP** of the source area. If it is inhibitory, it takes that much away.

- **PSP** belongs to the source area and is set in its properties. Changing it works at once on every synapse that leaves the area
- **PSP ×** in the Mapping Editor is the weight a synapse starts with
- Learning changes the weight, never the PSP
- If either one is 0, nothing arrives

The neuron that receives it fires when its charge reaches its **Firing Threshold**. So if a signal arrives but nothing fires, raise the PSP or lower the threshold.

## Learning

With **Plasticity** on, a connection changes its weights by itself.

- **STDP**: neurons that fire together get a stronger connection. If only one of the two fires, the connection gets weaker, except between memories that are joined by an associative rule
- **R-STDP**: the same, but the change only counts when a reward or punishment comes. It needs at least one of **Reward** and **Punishment**. Each one is a modulator. The list has a **New...** entry. A reward strengthens the synapses whose two neurons fired together. If the receiving neuron stayed silent, the reward weakens them, down to 0. When that happened, use **Reset Weights** and make sure that the receiving area fires while you reward

The learning settings of a row:

- **Learning**: a switch to hold the weights as they are. It works at once, without **Set Mapping**, and lasts until the project is loaded again
- **Window**: how many bursts apart two neurons may fire and still count as together
- **Constant**: the size of one step
- **LTP ×** and **LTD ×**: make steps that strengthen or weaken larger or smaller. 0 turns that direction off
- **Eligibility Decay**: with R-STDP, how many bursts the connection remembers what was active. Make it longer when the reward comes late

A weight never goes below 0, so an excitatory connection cannot turn into an inhibitory one.

## If the Signal Does Not Arrive

1. Does the source fire? Pick a neuron in it and press **Space**
2. Is the direction right? Look at the arrow
3. Select the neuron that should fire. The panel says how much each source adds, and why it stays silent
4. Does the rule reach that neuron? A rule made of vectors or patterns only reaches places that exist in the destination
5. An inhibitory connection does nothing? Turn **MP Accumulation** off in the area that receives it
