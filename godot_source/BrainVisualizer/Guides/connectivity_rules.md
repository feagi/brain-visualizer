# Connectivity Rules

A connectivity rule says which neurons of one area connect to which neurons of another. A rule can be used by many [mappings](mapping_connections.md).

## Choosing a Rule

| Rule | What it does |
|---|---|
| `Projector` | Joins each neuron to the one at the same place. If the areas differ in size, it stretches or shrinks the source over the destination |
| `All to All` | Joins every neuron to every neuron. For small areas only |
| `Transpose XY`, `Transpose XZ`, `Transpose YZ` | Like `Projector`, with two axes swapped |
| `First to Last`, `Last to First` | One synapse, from one corner of the source to the opposite corner of the destination |
| `Sweeper` | Joins each neuron to the next place along X, then Y, then Z |
| `Tile` | Repeats a small source across a larger destination |
| `Rotator Z` | Turns the source by another angle for each layer of the destination |
| `episodic_memory` | Feeds a memory area. BV chooses it for you |

For anything else, [make a rule](#make-a-rule). `[1, 0, 0]` as a vector joins each neuron to its neighbor one step along X. The pattern `[*, *, *] -> [0, 0, 0]` joins every neuron to the one at 0, 0, 0, and `[0, 0, 0] -> [*, *, *]` joins that one to every neuron.

![Projector](../UI/GenericResources/MorphologyIcons/projector.png)

![All to all](../UI/GenericResources/MorphologyIcons/all_to_all.png)

The second picture shows every neuron joined to every other. It makes source neurons times destination neurons synapses, so use it for small areas only: 1,000 to 1,000 is a million.

## Kinds of Rule

- **Vectors**: a list of steps. `[1, 0, 0]` joins each neuron to the one a step to the right. See [Vector Connectivity](vector_connectivity.md)
- **Patterns**: which places in the source connect to which places in the destination. `[*, *, *] -> [0, 0, 0]` joins all to one. See [Pattern Connectivity](pattern_connectivity.md)
- **Composite** and **Functions**: built in. You can use them, but not make your own. A composite rule repeats another rule from several places: it has a start, a list of offsets and the rule to repeat

## Look at Your Rules

Choose **Edit > Connectivity Rules...**. The list on the left has all rules, with a field to filter them. Click one to see its **Type**, its definition, and which connections use it.

## Make a Rule

1. Choose **Add > Connectivity Rule...** (**Ctrl+Shift+R**), or **Define New Connectivity Rule** in the rules window
2. Choose **Vectors** or **Patterns**
3. Type a name
4. Click **Add a vector** or **Add a pattern pair** for each row and fill it in. **Visual edit** lets you click on a grid instead. **Raw edit** takes the rule as text
5. Click **Add**

## Change or Delete a Rule

In the rules window, change the definition and click **Update**. To rename a rule, change its name and press **Enter**.

- If connections use the rule, BV asks first. All their synapses are made again, so **what they learned is lost**
- A rule that is in use cannot be deleted. The rule shows where
- The built-in rules cannot be renamed or deleted
- To try a variation without touching your connections, make a new rule
