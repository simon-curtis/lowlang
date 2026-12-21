# Region reuse

`Regions.lean` proves that memory a later region can take has no pointer into it. It also proves that a pointer a green thread holds leads to a live region or to memory that faults.

```
$ lean Regions.lean
```

The file uses no library outside Lean. It prints the axioms each theorem rests on.

| Theorem | Statement |
| --- | --- |
| `no_reuse_while_held` | In every reachable state, no location holds a pointer into a reusable region. |
| `read_is_live_or_faults` | A region that a green thread points into is live, or freed and not reusable. |
| `heap_store_needs_barrier` | A store into a new heap object with no barrier leads to a reusable region that a location still points into. |

## Model

A location is an object, on the heap or in a region, or a part of a green thread's stack. The state records which regions each location points into. A step opens a region, allocates, copies a word, loads, stores, marks a region, frees the innermost region, or collects.

| Step | Code |
| --- | --- |
| `store` | `rt_region_store`, `rt_region_memmove` |
| `storeFresh` | A store into an object the same block allocated |
| `mark` | `rt_region_expose`, and a mark that is not needed |
| `free` | `rt_region_keep` for each outside variable, then `rt_region_free` |
| `collect` | The return of a quarantined range to the pool |

## What the proof assumes

The proof is about the model, not the assembly. These facts connect them, and tests check them rather than Lean:

- Every store of a pointer to an object goes through one of the steps above. `keeps_pointer` in `compiler/amd64/barrier.low` decides which stores have a barrier.
- `lower_region` finds every variable declared outside a region that can hold a pointer into it when the block ends.
- The deep copy of the region's value holds no pointer into the region.
- Regions of one green thread close in the reverse of the order they open.
- The collector finds every pointer into a quarantined range.
- C code keeps no address in a region that is not pinned.
- A green thread cannot write to another's stack.
