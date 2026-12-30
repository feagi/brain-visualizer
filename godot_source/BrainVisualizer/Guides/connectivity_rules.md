# Connectivity Rules

A connectivity rule says which neurons of one area connect to which neurons of another. A rule can be used by many [mappings](mapping_connections.md).

## Choosing a Rule

| Rule | What it does |
|---|---|
| `block_to_block` | Joins each neuron to the one at the same place |
| `projector` | Stretches or shrinks the source area over the destination, for areas of different size |
| `all_to_0-0-0` | Joins every neuron to the neuron at 0, 0, 0 |
| `0-0-0_to_all` | Joins the neuron at 0, 0, 0 to every neuron |
| `all_to_all` | Joins every neuron to every neuron. For small areas only |
| `lateral_+x`, `lateral_-x` and so on | Joins each neuron to its neighbor one step along that axis |
| `transpose_xy`, `transpose_xz`, `transpose_yz` | Swaps two axes |
| `episodic_memory` | Feeds a memory area. BV chooses it for you |

![block_to_block](../UI/GenericResources/MorphologyIcons/block_to_block.png)

![lateral_+x](../UI/GenericResources/MorphologyIcons/lateral_+x.png)

![All to all](../UI/GenericResources/MorphologyIcons/all_to_all.png)

The third picture shows every neuron joined to every other. It makes source neurons times destination neurons synapses, so use it for small areas only: 1,000 to 1,000 is a million.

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
