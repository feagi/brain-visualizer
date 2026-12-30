# Pattern Connectivity

A pattern rule says which source neurons take part and where each one connects. Each row is a pair:

```
[src_x, src_y, src_z] -> [dst_x, dst_y, dst_z]
```

Coordinates count from 0. Several rows add up, and a connection that two rows ask for is made once.

## What You Can Write

**In the source or the destination**

| Write | Means |
|---|---|
| `*` | Every place on this axis |
| `5` | Only place 5 |
| `2..8` | Places 2 to 8, both included |

**In the destination**, counted from the source neuron

| Write | Means |
|---|---|
| `?` | The same place as the source |
| `!` | Every place except the source's |
| `?+` or `?-` | Every place above, or below, the source |
| `?+=` or `?-=` | The same, with the source's own place |
| `?+2` or `?-2` | The one place two above, or two below |
| `?-1:?+1` | From one below to one above |

`1-98` and `1:98` do not work. Write `1..98`. BV puts the old value back when it does not understand a row, and says so.

## Examples

| Rule | What it does |
|---|---|
| `[*, *, *] -> [?, ?, ?]` | Each neuron to the one at the same place |
| `[*, *, *] -> [0, 0, 0]` | All to one |
| `[0, 0, 0] -> [*, *, *]` | One to all |
| `[*, *, *] -> [?+1, ?, ?]` | Each to its right neighbor |
| `[*, *, *] -> [?-1:?+1, ?-1:?+1, ?]` | Each to a 3 x 3 patch around it |
| `[1..98, *, *] -> [?, ?, 0]` | X 1 to 98, any Y and Z, to layer Z 0 |
| `[*, *, *] -> [!, ?, ?]` | Each to all others in its row |
| `[*, *, *] -> [?+, ?, ?]` | Each to all neurons on its right |
| `[*, *, *] -> [?, ?-, ?]` | Each to all neurons below it |
| `[*, *, *] -> [?+1:?+5, ?, ?]` | Each to the next five on its right |
| `[*, *, 0] -> [?, ?, 1]` | Layer Z 0 to layer Z 1, place for place |
| `[0, *, *] -> [?+, *, *]` | Column X 0 to everything on its right |

## What to Watch Out For

- **Each axis is worked out by itself.** `[!, !, !]` does not mean "all but me". It reaches only neurons that differ on X and on Y and on Z
- **At the edge** there are fewer connections. A place outside the area is left out
- `8..2` matches nothing. The smaller number comes first

## Visual Edit

The eye button, **Visual edit**, shows a grid for the source and one for the destination. **Z <** and **>** go through the layers. If the source has many neurons, rest the pointer on one of them to see where it connects. **Save** keeps the row, **Cancel** drops it.

In the text form (**Raw edit**), write the marks in quotes: `[["1..98", "*", "*"], ["?", "?", 0]]`.

See also [Vector Connectivity](vector_connectivity.md) and [Connectivity Rules](connectivity_rules.md).
