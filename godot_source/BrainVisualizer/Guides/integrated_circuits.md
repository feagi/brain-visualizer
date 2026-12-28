# Integrated Circuits

An integrated circuit is a ready-made circuit that you set up in a window instead of wiring it yourself. In **Add Circuit** it is marked **(IC)**. There is one at the moment: the **Classifier**. Its inside is not shown in the views, so it does not open. The explorer lists the areas in it.

## What a Classifier Does

A classifier learns which **sample** belongs to which **class**, for example which picture belongs to which digit. You show it both together. Later you show only the sample, and it fires the class. It recognizes only a pattern it has seen before. One that differs in a few neurons counts as new.

It makes these areas by itself:

- **Sample memory** and **class memory** hold the patterns. A connection that learns joins them
- A **class output** for each class input you connect, with the same shape. This is where the answer fires
- The **error area** fires when the answer was wrong, or when more than one neuron of the same class output fired. Several class outputs with one neuron each are not an error
- The **correct area** fires when the answer was right. Both fire one burst after the answer

## Add a Classifier

1. Open the circuit it should go into
2. Choose **Add > Classifier**. It is there at once, and selected
3. Change its name and **3D Position** in the panel on the right, or drag the arrows in the 3D view

## Connect It

It needs at least one sample input and one class input. Use interconnect, memory, input or output areas.

1. Right-click the area with your sample and choose **Quick Connect**
2. Click the classifier
3. Choose **Classifier Sample** and confirm
4. Do the same with the area that holds the right answer, and choose **Classifier Class**

Several sample inputs together make one pattern. When you remove a class input, its class output goes too.

## Edit a Classifier

Right-click the classifier and choose **Classifier properties**. **Update** keeps your changes and closes the window. If a section fails, the window stays open and says which one. **Cancel** drops the changes.

**The main form**

- **Classifier Name**, **Parent Circuit** and **3D Position** can be changed
- **Classifier ID**, **Sample Inputs**, **Class Outputs**, **Error Area** and **Correct Area** can only be read
- **Sample Memory Neurons** and **Class Memory Neurons** count what it has learned. ST is short-term, LT is long-term

**Sample Memory Area** and **Class Memory Area** have the lifespan, long-term and depth settings of a memory area, see [Cortical Area Details](cortical_area_details.md). A new classifier forgets a pattern after a few bursts unless it sees it again. A higher **Initial Neuron Lifespan** makes it remember longer. **MP Learning** also keeps how strongly each neuron was charged, not only that it fired.

**Associative Memory Parameters** set how the connection between the two learns:

- **Plasticity Window**: how many bursts may lie between a sample and its class. Only used while reward learning is off
- **Plasticity Constant**: the size of one learning step
- **LTP Multiplier** and **LTD Multiplier**: make steps that strengthen or weaken larger or smaller
- **Synaptic Delay**: how many bursts a signal waits before it reaches class memory

**Reward Training**

- **Learn from right/wrong answers**: on, the classifier strengthens what led to a right answer and weakens what led to a wrong one
- **Reward** and **Punishment**: the modulators it learns from. The classifier has one of each, driven by its correct and error areas, and they are chosen for you

## Reset or Delete

Right-click the classifier.

- **Reset sample and class memory...** forgets all it learned. Connections stay
- **Delete this classifier...** deletes it with its memories, class outputs, error and correct areas, and its own two modulators. The areas you connected stay. This cannot be undone
