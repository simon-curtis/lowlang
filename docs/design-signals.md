# Fine-grained reactivity for `std/ui` and Islands

Status: design. Nothing in this document is on `main`. The proof of concept is on branch `poc/ui-signals`, and section 12 holds its results.

Evidence in this document carries one of three labels:

- **[measured here]**: run on this repository at `b3e1d3fd4`, release build, headless, Intel i7-8700K, Linux. The programs are in section 10.
- **[reported]**: a figure published by the author of zgui, from a harness that is not published. It is one machine and one author.
- **[inferred]**: reasoning from source or documentation, with no measurement.

## 1. Summary and recommendation

`std/ui` already has the reactive graph that zgui argues for. `std/ui/reactive.low` holds `Signal`, `Memo`, `Effect`, an owner tree, `batch`, and Clean, Check and Dirty marks. What it does not have is a sink smaller than a window. The only UI reader of a signal is the frame (`begin_frame` in `std/ui/reactive.low`), and a frame runs the whole pipeline: `render`, the `Element` tree, the layout tree, the layout solve, hitboxes, a new `Scene`, and a full upload of the instance buffers.

The measured cost is in that pipeline, not in the graph. At 3,000 rows a one-label change takes 106 ms, and a write of an equal value takes 113 ms **[measured here]**. Of all cycles in that run, layout is 48%, the collector's mark loop is 23% and the `render` closure is 1.8%.

Recommendation: a hybrid, built in this order.

1. **Retain the pipeline under the current API.** Keep a tree of nodes between frames. Reconcile the `Element` tree that `render` returns against it by key. Lay out, shape, paint and upload only what the reconcile marked. No application changes. This is where the measured cost is, and it reverses the decision recorded on issues #32 and #33.
2. **Fix the graph before more things subscribe to it.** `set` skips an equal value. Edges unlink in constant time. The queue is a heap. Each input event is one batch. One signal with 10,000 effects takes 2.8 s to write today **[measured here]**.
3. **Make granularity a dial.** A subtree is one of three kinds: a `dynamic` region that rebuilds and reconciles when its reads change, a mounted component that runs once, or a bound property that updates one field of one node. A whole window under `ui.run` is one `dynamic` region, so every program that exists today keeps working.
4. **Add one general language feature: `lazy` parameters.** A builder that declares `s: lazy str` receives the argument expression as a `fn() -> str`. The component body then reads like today's `render` function, and every property is live. It is the one thing a host language cannot give Rust or JavaScript frameworks without a macro or a JSX compiler.

Do not adopt zgui's whole design. It carries a browser-style engine of more than 90 crates, mounts 3,000 rows in 371 ms against GPUI's 123 ms **[reported]**, and makes a read in a component body silently stale. The hybrid keeps the property that makes `std/ui` easy to write today: a subtree that is a plain function of state is always correct. A fine-grained binding is then chosen for its cost. The one new way to be wrong, a read while a component mounts, fails in a dev build (section 7).

Three results stop the work: the proof of concept misses its numbers in section 12, a retained graph of 100,000 nodes lengthens collector pauses past a frame (issue #267), or hot reload cannot be kept (section 7).

## 2. GPUI's limits

`std/ui` follows GPUI closely, so GPUI's limits are its own. Section 4 gives the local form of each.

**A notify names an entity, not a field.** `cx.notify()` carries an entity id. Rust has no write barrier on `&mut`, so the framework cannot see which field changed, or whether any did. A write of an equal value costs the same as a real change unless the call site adds a guard. The blog reports that a hand-written guard takes an equal write from 7.9 ms to 0.9 µs **[reported]**.

**A drawn frame walks from the root.** `Window::draw` in `crates/gpui/src/window.rs` calls `draw_roots` on every drawn frame, which calls `request_layout`, `prepaint_as_root` and `paint` on the root element. `request_layout_view` in `view.rs` calls `render` unless the view has a cached style. Nothing in it checks whether the view is dirty. So the blog's reading holds for render calls: every view not behind `.cached()` renders again. The doc comment on `View::entity_id` says a notify "re-renders only this view's subtree", which describes cached views. Whether Taffy recomputes the whole tree on each frame was not determined from the source read.

**Caching is opt-in and has a layout price.** `.cached(style)` lays the view out from the given style, not from its contents, so it needs a definite size. Zed's own UI uses it rarely **[reported]**.

**Precision costs an entity per projection.** To update one label alone, the label needs its own entity, a `Render` impl, a subscription, a stored copy and an equality guard. List rows are closures, so a row view needs a keyed map of entities kept by hand.

**What GPUI retains that `std/ui` does not.** `LineLayoutCache` in `text_system/line_layout.rs` keeps shaped lines for one frame after their last use. `Scene::replay` copies a cached view's primitives from the last scene. `std/ui` has neither on Linux.

**Where GPUI's model is right.** Zed's editor is a custom element that paints its visible lines itself. Its window has "tens of nodes and a few thousand elements" **[reported]**. For a surface that is one large custom element, rebuild-per-frame is simple and fast enough. `text_area` in `std/ui` is the same case, and this proposal leaves it alone.

## 3. zgui's design

Sources: the blog post, the README, and the architecture pages for overview, reactive internals, layout engine, invalidation, the frame, paint and scene, renderer, text engine and platform layer. The `zgui-bench` scenario sources were not read.

**The graph is Leptos'.** zgui pins `reactive_graph` 0.2.14 and adds ownership, task and scheduling layers. Nodes are `Copy` keys into one process-wide slot map behind a lock. Writes mark subscribers Dirty or Check and run nothing. Effects pull at a flush. A memo that recomputes to an equal value stops propagation. `std/ui/reactive.low` uses the same three marks.

**There is no `batch`.** Each effect has a one-slot channel, so a thousand writes between two flushes cause one run. Flushes happen once per frame, between queued input events, and after geometry observation.

**Components run once.** A constant argument is written at build time. A closure argument becomes an effect that writes one property. A plain read in the body is read once and never updates: `Label::new(count.get())` is stale, `Label::derived(move || count.get())` is live. The docs say a read with no tracking context is diagnosed only in debug builds.

**The pipeline is the real work.** A document arena, a style cascade, a retained layout engine of its own (Cephal, not Taffy), fragments, per-fragment paint recordings and a renderer with a persistent target. Each node carries obligation bits such as `RELAYOUT`, `REPAINT`, `RESHAPE` and `REHIT`. A mark walks up the ancestors and stops at the first one that already has the bit. Each stage clears only its own bits.

**Damage is bounded.** `DamageSet` holds at most six rectangles or a "full" flag. More than half the window damaged becomes full. The renderer clears and redraws each rectangle under a scissor and keeps the other pixels. The whole target is then copied to the surface.

**Design decisions worth taking.**

- Obligation bits per node, one stage per bit.
- Damage from painted extent, capped at a few rectangles.
- Paint recordings keyed by a small equality struct of inputs.
- Batching by the runtime, so a handler never calls `batch`.
- Count bands in benchmarks: a hover must emit at most N primitives, with no tolerance. Counts are deterministic where times are not.

**Design decisions not worth taking.**

- A CSS cascade. `std/ui` styles are values, and a cascade adds a stage and a restyle pass.
- A layout engine with floats, grid and margin collapse. `std/ui/layout` is a flexbox engine with a per-node measure cache, and keeping that cache between frames is a small change.
- A stale-by-default body read. Section 6 makes it an error in dev builds.
- A process-wide arena behind a lock. The `std/ui` graph belongs to one green thread.

**Limits of the benchmark.** Section 10 lists them.

## 4. Where `std/ui` and Islands stand

`std/ui/islands` is a widget kit of stateless functions over `std/ui`. A widget takes a `Theme`, an id, a value and callbacks, and returns an `Element` (`checkbox` in `std/ui/islands/control.low`, `form_field` in `form_field.low`). The architecture question is about `std/ui`.

```
signal.set ──► generation += 1 ──► due(st) ──► frame(cx, render, size, scale)
                                                 │
   render()            a new Element tree        │  every element, every frame
   build()             a new layout.Tree         │
   layout.compute()    every cache emptied first │
   prepaint            hitboxes, a copy of each interactive Element
   paint               a new scene.Scene, text shaped again
   write_instances     every instance copied to the GPU buffer
   present             the target cleared and redrawn
```

**The graph** (`std/ui/reactive.low`, `std/ui/signal.low`).

- `set` has no equality test. It bumps `Shared.generation` and flushes at once unless a `batch` is open.
- The only sink in the UI is `frame_node_for`: one node per window, whose `notify` sets `st.dirty`. `set_tracked_frames` narrows which windows draw. It does not narrow what a window draws.
- `track` scans the observer's sources. `without_node` rebuilds a slice to remove one edge. `take_shallowest` scans the queue and rebuilds it for each effect it runs. `stale`, `up_to_date` and `end_node` recurse, on a 1 MB stack.
- A `Node` holds four slices and two function values. Every one is a pointer the collector marks.

**The frame** (`frame` in `std/ui/context.low`).

- `Element` is a value that embeds a whole `layout.Style` and `Visual`. `render` builds every element on every frame. `Laid` holds a second copy and each `Hitbox` a third.
- `layout.compute` calls `reset`, which empties every node's cache, and the tree is dropped after the frame. The cache serves one solve.
- `uitext.end_frame` clears `layouts` at the start of each frame. On Linux `lay_out_embedded` shapes again on every miss. Only the DirectWrite path keeps shaped paragraphs between frames.
- `scene.empty` starts a new scene. `write_instances` in `std/ui/gpu/draw.low` copies every instance. The pass clears the target.
- `refresh_hover` sets `st.dirty` whenever the set of hovered keys changes, whether or not any element has a hover style. A pointer crossing a row border draws a full frame.
- Accessibility rebuilds every `ElementInfo` and `atspi.Node` after each frame. `atspi.update` then diffs by key.
- `sheet_view` in `std/ui/islands/sheet_view.low` calls `frame.source.read` and builds one text element per visible cell on every frame.
- `fields` and `areas` in `State` gain an entry per id and no path removes one.

**What persists.** The glyph atlas and its tiles, keyed interaction state (`scroll`, `pressed`, `hovered`, `focus`, `fields`, `areas`), `ListState` heights, pipelines and buffers on the GPU.

**The standing decision.** Issues #32 "Incremental layout" and #33 "Incremental paint" are closed as not planned, with the reason that `render` builds the element tree every frame "so there is no retained tree to key, diff, or update incrementally". That reason holds only while nothing is retained. A retained tree can sit under a `render` function, which is what React does and what step 1 of the recommendation does. The decision was sound while windows held a few hundred elements. The table in section 10 shows where it stops being sound.

**What is right today and must survive.**

- A view is a plain function of signals. There is no lifecycle and no stale state. An agent can edit one without knowing anything else.
- Hot reload patches a function and the next frame shows it.
- Element identity is a key: `id` or the path of child indices.
- `text_area` and `canvas` paint themselves. They are immediate islands inside the tree.

## 5. The reactive runtime

### Three kinds of sink

```
                     signals and memos
                            │
        ┌───────────────────┼─────────────────────┐
        ▼                   ▼                     ▼
  dynamic region      mounted component      bound property
  rebuilds its        runs once, owns        one closure, one
  Element subtree     signals, effects       field of one node
  and reconciles      and children
        │                   │                     │
        └───────────────────┴─────────────────────┘
                            ▼
              retained node tree, obligation bits
```

- A **bound property** is an effect whose only job is to compute a value and write it to one field of one node. It is the finest sink.
- A **mounted component** is a function that runs once inside an owner scope. It creates signals, memos and effects and returns an `Element` whose properties are constants or bindings.
- A **dynamic region** is an effect that calls a `fn() -> Element`, then reconciles the result against the nodes it made last time. It is the coarse sink, and it is what `ui.run(app, render)` is at the root.

All three write to the same node tree, so they nest in any order. A dynamic region may hold mounted components, and a component may hold dynamic regions.

### Graph storage

The graph is one struct of pointer-free slices, indexed by `i32`. This is the main thing Low can do better than the frameworks it learns from **[inferred]**.

```low
struct Graph {
    mark: u8[]            // Clean, Check, Dirty, Disposed
    kind: u8[]            // Signal, Memo, Effect, Binding, Dynamic, Scope
    depth: i32[]
    generation: u32[]
    first_source: i32[]   // head of the node's source edges
    first_observer: i32[] // head of the node's observer edges
    owner: i32[]
    first_owned: i32[]
    next_owned: i32[]
    edges: Edge[]         // one pool for every edge
    free_nodes: i32[]
    free_edges: i32[]
    run: (fn())[]         // the only slice the collector marks
    queue: Heap           // by depth, then creation order
}

struct Edge {
    source: i32
    observer: i32
    next_source: i32
    prev_observer: i32
    next_observer: i32
}
```

- An edge sits in two linked lists, its observer's sources and its source's observers. Removing it is constant time. `without_node` goes away.
- A handle is `{ index: i32, generation: u32 }`. A handle to a disposed node fails its generation test, which gives a precise error.
- Only `run` holds pointers. Issue #267 measures collector pauses of 11 to 59 ms on a 60 MB heap of small pointer-holding objects, so the graph must not be such a heap. An object's header has a bit for "no pointers to scan" (`### Linking` in `docs/design.md`). That the backing array of an `Edge[]` or an `i32[]` carries the bit is **[inferred]**, and it is the first thing the proof of concept checks.
- A typed value stays in a `*Cell[T]`, which holds its node index. Generics are monomorphised, so `get` and `set` compile to direct loads and stores.
- A rerun that reads the same sources in the same order moves a cursor along the existing edges and allocates nothing. Edges past the cursor are unlinked at the end.

### Propagation

```
set(s, v)                         end of batch
  v == old?  ── yes ──► return      │
  store v                           ▼
  mark observers Dirty        pop the shallowest queued node
  mark theirs Check           Check: bring sources up to date, stop at the first that changed
  queue effects, bindings,    Dirty: run it
  dynamics                    Clean: skip it
  return                      repeat until the queue is empty
```

- **Writes mark, flushes run.** `set` stores the value and marks. A read after a write sees the new value, and a memo read after a write recomputes first, so application code never sees a mix of old and new.
- **The runtime batches what it dispatches.** Each input event, each posted closure, each timer and each frame runs inside a batch, and the flush comes when it returns. A handler that sets five signals runs each affected binding once and never calls `batch`.
- **A `set` outside any batch flushes before it returns,** as it does today. So `main`, a test and every `.out` file under `std/ui/examples` see effects in the same order, and `reactive_test.low` checks the same model.
- **Equal writes stop at the source.** `signal[T: Eq]` compares before it marks. Slices and function values do not meet `Eq`, so `signal_any[T]` marks on every write. A memo already compares. This breaks source: `signal` is unconstrained today, and 27 lines under `std/ui` name a signal of a slice, such as `ui.Signal[str[]]` in `std/ui/examples/text_area.low`. Each becomes `signal_any`, and the compile error names the line.
- **Order.** The queue is a binary heap on depth and then creation order: outer scopes before the scopes they made, as `runs_before` orders them today. A parent that reruns disposes its children before they can run against stale state.
- **No recursion.** Marking, pulling and disposal use explicit stacks, as `ir.read_recursive` and `paint_steps` do.
- **Cycles.** A memo that reads itself is caught by an in-progress mark and reported with the chain. Two effects that write each other's sources are bounded by a run budget for each flush. Past it the flush stops and reports both. A cycle through closures is not visible to a static pass.

### Threads

The graph belongs to the green thread that runs the windows. Other green threads reach it through `post`, as `spawn_into` does. That rule stays. A debug build records the owning green thread in the graph and fails a `get` or `set` from another.

## 6. The developer-facing API

Each example has the program as `std/ui` runs it today and the proposed form. `std/ui` is GPUI-style, so the first column is also the GPUI comparison. The current-API halves of 6.1 to 6.5, 6.7 and 6.8 compile and run against `b3e1d3fd4`. Section 6.6 and every proposed half do not compile. They use four additions, each marked where it first appears:

- `lazy` parameters, a language change (section 7).
- `ui.mount`, `ui.show`, `ui.each`, `ui.each_virtual`, `ui.dynamic`, `ui.resource`: library functions.

### 6.1 A counter with derived state

Today:

```low
fn counter(cx: ui.Context) -> fn() -> ui.Element {
    let count = ui.signal(cx, 0)
    let parity = ui.memo(cx, fn() -> str { if ui.get(count) % 2 == 0 { "even" } else { "odd" } })
    fn() -> ui.Element {
        ui.column(ui.div()).children() {
            ui.text("count {ui.get(count)}"),
            ui.text(ui.read(parity)),
            ui.text("add").id("add").on_click(fn(e: ui.ClickEvent) { ui.update(count, fn(n: i64) -> i64 { n + 1 }) }),
        }
    }
}
```

A click runs `render`, lays out three texts, and paints all three.

Proposed, with `lazy`:

```low
fn counter(cx: ui.Context) -> ui.Element {
    let count = ui.signal(cx, 0)
    let parity = ui.memo(cx, fn() -> str { if ui.get(count) % 2 == 0 { "even" } else { "odd" } })
    ui.column(ui.div()).children() {
        ui.text("count {ui.get(count)}"),
        ui.text(ui.read(parity)),
        ui.text("add").id("add").on_click(fn(e: ui.ClickEvent) { ui.update(count, fn(n: i64) -> i64 { n + 1 }) }),
    }
}
```

The body is the same with the inner closure removed. `text` declares `s: lazy str`, so each argument is a binding. A click reruns the first binding. The second reruns only when the parity flips. `"add"` is a constant and has no binding.

Proposed, with no language change:

```low
ui.text_of(fn() -> str { "count {ui.get(count)}" }),
ui.text_of(fn() -> str { ui.read(parity) }),
ui.text("add"),
```

This is zgui's shape: two spellings for each property, and the short one is stale. Section 7 argues that this is the reason to add `lazy`. The `_of` builders exist only on the proof-of-concept branch.

### 6.2 A form with reactive validation

Today:

```low
fn sign_up(cx: ui.Context) -> fn() -> ui.Element {
    let email = ui.signal(cx, "")
    let password = ui.signal(cx, "")
    let email_error = ui.memo(cx, fn() -> str { if text.contains(ui.get(email), "@") { "" } else { "enter an email address" } })
    let password_error = ui.memo(cx, fn() -> str { if ui.get(password).len >= 8 { "" } else { "use 8 characters or more" } })
    let valid = ui.memo(cx, fn() -> bool { ui.read(email_error) == "" && ui.read(password_error) == "" })
    fn() -> ui.Element {
        let submit = if ui.read(valid) { ui.rgb(0x2266ee) } else { ui.rgb(0x999999) }
        ui.column(ui.div()).gap(4.0).children() {
            ui.field(ui.get(email)).id("email").on_change(fn(v: str) { ui.set(email, v) }),
            ui.text(ui.read(email_error)),
            ui.field(ui.get(password)).id("password").on_change(fn(v: str) { ui.set(password, v) }),
            ui.text(ui.read(password_error)),
            ui.text("Create account").id("submit").background(submit),
        }
    }
}
```

Proposed:

```low
fn sign_up(cx: ui.Context) -> ui.Element {
    let email = ui.signal(cx, "")
    let password = ui.signal(cx, "")
    let email_error = ui.memo(cx, fn() -> str { if text.contains(ui.get(email), "@") { "" } else { "enter an email address" } })
    let password_error = ui.memo(cx, fn() -> str { if ui.get(password).len >= 8 { "" } else { "use 8 characters or more" } })
    let valid = ui.memo(cx, fn() -> bool { ui.read(email_error) == "" && ui.read(password_error) == "" })
    ui.column(ui.div()).gap(4.0).children() {
        ui.field(ui.get(email)).id("email").on_change(fn(v: str) { ui.set(email, v) }),
        ui.text(ui.read(email_error)),
        ui.field(ui.get(password)).id("password").on_change(fn(v: str) { ui.set(password, v) }),
        ui.text(ui.read(password_error)),
        ui.text("Create account").id("submit").background(if ui.read(valid) { ui.rgb(0x2266ee) } else { ui.rgb(0x999999) }),
    }
}
```

The validation is the same five lines in both. It has no dependency on `std/ui` beyond `Signal` and `Memo`, so it can live in a module with no elements. A keystroke in the email field reruns `email_error`. If the error text is unchanged, nothing else runs. The button repaints only when `valid` flips, and a colour change sets the repaint bit alone, with no layout.

The one edit is the `let submit` line. In a mounted component a `let` that reads a signal is read once, so the expression moves into the argument. A dev build fails on the old line with the message in section 7.

### 6.3 Conditional rendering

Today:

```low
fn details(cx: ui.Context) -> fn() -> ui.Element {
    let open = ui.signal(cx, false)
    fn() -> ui.Element {
        let head = ui.text("Details").id("head").on_click(fn(e: ui.ClickEvent) { ui.update(open, fn(o: bool) -> bool { !o }) })
        if ui.get(open) {
            ui.column(ui.div()).children() { head, ui.text("The body is built only while open.") }
        } else {
            ui.column(ui.div()).children() { head }
        }
    }
}
```

Proposed:

```low
fn details(cx: ui.Context) -> ui.Element {
    let open = ui.signal(cx, false)
    ui.column(ui.div()).children() {
        ui.text("Details").id("head").on_click(fn(e: ui.ClickEvent) { ui.update(open, fn(o: bool) -> bool { !o }) }),
        ui.show(ui.get(open), fn() -> ui.Element { ui.text("The body is built only while open.") }),
    }
}
```

`show(when: lazy bool, then: fn() -> Element)` compares the boolean, not the signals behind it. The branch mounts in a child scope when the value turns true and that scope is disposed when it turns false. A property that only needs to hide an element uses `visible`, which keeps the nodes and sets the repaint bit.

A region whose shape is a free function of state uses the coarse sink:

```low
ui.dynamic(fn() -> ui.Element { if ui.get(open) { expanded() } else { collapsed() } })
```

### 6.4 A keyed list that changes

Today:

```low
fn todos(cx: ui.Context) -> fn() -> ui.Element {
    let items = ui.signal(cx, [Todo { id: 1, title: "write", done: false }, Todo { id: 2, title: "measure", done: true }])
    fn() -> ui.Element {
        var rows: ui.Element[] = []
        for t in ui.get(items) {
            let mark = if t.done { "[x]" } else { "[ ]" }
            rows.push(ui.text("{mark} {t.title}").id("todo-{t.id}"))
        }
        ui.column(ui.div()).children(rows)
    }
}
```

Proposed:

```low
fn todos(cx: ui.Context) -> ui.Element {
    let items = ui.signal_any(cx, [Todo { id: 1, title: "write", done: false }, Todo { id: 2, title: "measure", done: true }])
    ui.column(ui.div()).children() {
        ui.each(ui.get(items), fn(t: Todo) -> i64 { t.id }, fn(t: fn() -> Todo) -> ui.Element {
            ui.text(line_of(t()))
        }),
    }
}
```

`line_of` returns the mark and the title as one `str`.

`each[T: Eq, K: Hash](items: lazy T[], key: fn(T) -> K, row: fn(fn() -> T) -> Element)`:

- A new key mounts a row in its own scope. A missing key disposes that scope. A kept key moves its nodes and runs nothing.
- The row receives an accessor, not a value. When the item under a kept key changes, the accessor's signal is written and only that row's bindings rerun. A row cannot capture a stale item, which is the keyed-list hazard in zgui and Solid.
- The diff skips the common prefix and suffix and maps the changed window by key, as Solid's `mapArray` does.
- Two equal keys fail with both indices.

A list that changes all at once is cheaper as a `dynamic` region. Section 11 gives the crossover.

### 6.5 A large virtualised grid

Today:

```low
fn grid(prices: ui.Signal[f64[]]) -> fn() -> ui.Element {
    let rows = fn(start: i64, end: i64) -> ui.Element[] {
        let all = ui.get(prices)
        var out: ui.Element[] = []
        for ix in start..end {
            out.push(ui.row(ui.div()).height(24.0).shrink(0.0).children() {
                ui.text("row {ix}"),
                ui.text("{all[ix]:f2}"),
            })
        }
        out
    }
    fn() -> ui.Element { ui.uniform_list("grid", ui.get(prices).len, rows).size_full() }
}
```

Every frame calls `rows` for the visible range and builds a layout tree for each row. A price tick in a row that is off screen draws a full frame.

Proposed:

```low
fn grid(prices: Prices) -> ui.Element {
    ui.each_virtual("grid", prices.count(), 24.0, fn(ix: fn() -> i64) -> ui.Element {
        ui.row(ui.div()).children() {
            ui.text("row {ix()}"),
            ui.text("{ui.get(prices.cell(ix())):f2}"),
        }
    }).size_full()
}
```

- `each_virtual` mounts one row scope for each visible row, plus overscan. Scrolling by less than a row translates the container and runs nothing.
- A row that scrolls out is recycled: its `ix` signal is written, and its two bindings rerun. No scope is created or disposed during a scroll.
- `Prices` holds one signal for each visible cell, made on demand by `cell(ix)`. A tick writes one signal. If the row is on screen, one binding runs and one text is shaped. If it is not, nothing is subscribed and nothing runs.
- `sheet_view` maps to this directly: `SheetSource.read` is called for a recycled row, not for a frame.

### 6.6 State shared by independent components

Business state is a struct of signals and memos with no `Element` in it:

```low
struct Cart {
    items: ui.Signal[Line[]]
    total: ui.Memo[i64]
}

fn cart(cx: ui.Context) -> Cart {
    let items = ui.signal_any(cx, [])
    Cart { items, total: ui.memo(cx, fn() -> i64 { sum(ui.get(items)) }) }
}

fn badge(c: Cart) -> ui.Element { ui.text("{ui.get(c.items).len}") }
fn summary(c: Cart) -> ui.Element { ui.text("total {ui.read(c.total)}") }
```

`badge` and `summary` are the same text in both models. Today both sit under one `render` and a cart change draws the whole window. Proposed, each is one binding: adding a line reruns `badge`, and reruns `summary` only if the total differs. Neither component names the other, and the cart module does not import the element builders. The state is passed as a value. Low has no module-level variables and the proposal adds no context lookup, so a component's inputs are its parameters.

Signals already cross windows (`docs/design-multiwindow.md`, "Signals across windows"). With bound properties the cost of a shared write is the bindings that read it, in whichever windows they are.

### 6.7 An asynchronous operation with cancellation

Today:

```low
fn search(cx: ui.Context) -> fn() -> ui.Element {
    let query = ui.signal(cx, "")
    let results = ui.signal(cx, "")
    var running = cancel.token()
    let look_up = fn(q: str) {
        cancel.cancel(running)
        running = cancel.token()
        let mine = running
        let last = ui.get(results)
        ui.set(query, q)
        let _ = ui.spawn_into(results, fn() -> str {
            if cancel.cancelled(mine) {
                return last
            }
            "results for {q}"
        })
    }
    fn() -> ui.Element {
        ui.column(ui.div()).children() {
            ui.field(ui.get(query)).id("query").on_change(look_up),
            ui.text(ui.get(results)),
        }
    }
}
```

The token is managed by hand, and a cancelled task still delivers a value. `ui.cancel(t)` only drops the result.

Proposed:

```low
fn search(cx: ui.Context) -> ui.Element {
    let query = ui.signal(cx, "")
    let results = ui.resource(cx, "", fn(stop: cancel.Token) -> str { find(ui.get(query), stop) })
    ui.column(ui.div()).children() {
        ui.field(ui.get(query)).id("query").on_change(fn(q: str) { ui.set(query, q) }),
        ui.text(if ui.pending(results) { "searching" } else { ui.value(results) }),
    }
}
```

`resource[T](cx, initial: T, work: fn(cancel.Token) -> T) -> Resource[T]`:

- The reads `work` makes before its first blocking call are its sources. They are tracked on the UI green thread, then `work` continues on a spawned one with a copy of what it read.
- When a source changes, the running token is cancelled and `work` starts again. A result from a cancelled run is dropped.
- When the owner scope is disposed, the token is cancelled. A closed panel stops its search.
- It is built on `std/cancel` and `post`, with no new concurrency primitive.

Splitting tracked reads from untracked work is the hard part. Solid 2.0 splits an effect into a compute half and an effect half for the same reason. The proof of concept does not include `resource`.

### 6.8 Panels that update independently

Today:

```low
fn panel(title: str, value: ui.Signal[i64]) -> ui.Element {
    ui.column(ui.div()).grow(1.0).children() {
        ui.text(title),
        ui.text("{ui.get(value)}"),
    }
}

fn dashboard(cpu: ui.Signal[i64], memory: ui.Signal[i64], network: ui.Signal[i64]) -> fn() -> ui.Element {
    fn() -> ui.Element {
        ui.row(ui.div()).size_full().children() {
            panel("cpu", cpu),
            panel("memory", memory),
            panel("network", network),
        }
    }
}
```

Proposed: the same `panel`, and `dashboard` without the inner closure. A `cpu` tick reruns one binding, shapes one text, lays out one panel's column and damages one rectangle. The blog's 60-panel case is this one: with a shared model, retention in GPUI made the frame 11% slower **[reported]**, because the unit of reuse was the view and every view read the model.

### What an Islands widget looks like

A widget keeps its signature and declares its changing inputs `lazy`:

```low
pub fn checkbox(t: Theme, name: str, label: str, on: lazy bool, clicked: fn()) -> ui.Element
```

Callers do not change. A widget that has not been ported works inside a region: `ui.dynamic(fn() -> ui.Element { islands.checkbox(t, "wrap", "Wrap", ui.get(wrap), toggle) })`. So the kit moves one widget at a time.

## 7. Compiler and language changes

### `lazy` parameters

A parameter declared `lazy T` has type `fn() -> T` in the callee. At a call, the argument expression is compiled as a closure and is not evaluated.

```low
pub fn text(s: lazy str) -> Element

ui.text("count {ui.get(count)}")
// compiles as
ui.text(fn() -> str { "count {ui.get(count)}" })
```

- It is a general feature, as Swift's `@autoclosure` and Scala's by-name parameters are. `log.debug(msg: lazy str)` skips building a string that is filtered out. An assertion skips building its message on success.
- **Constant arguments cost nothing.** When the argument is a literal, a `const` or an immutable local with no call in it, the compiler passes a constant closure with no environment, and `text` reads it once and makes no binding. This is the compile-time dependency analysis that is sound: an expression with no call cannot read a signal.
- **Everything else is tracked at run time.** A binding that reads no signal on its first run is dropped after it. So a call to a pure helper costs one closure at mount and nothing after.
- **Inside a dynamic region a lazy argument is evaluated at once.** A builder looks at the running observer. Under a mount scope it makes a binding. Under a dynamic region, which includes the `render` of `ui.run`, it calls the closure once, the read is tracked to the region, and no binding is made. Function values cannot be compared, so a reconcile could not keep a binding across two builds anyway. A `render` function therefore behaves as it does today when its builders take `lazy` parameters. A component mounted inside the region opens its own scope and gets bindings.
- **The cost to the language** is one keyword and a call site that does not show that evaluation is deferred. The language server can mark a lazy argument. The lint `lazy-effect` flags a lazy argument that assigns, sends or calls a function that fails.
- **Sequencing.** Source at release N compiles with release N-1, so the checker and back end land first and `std/ui` uses the keyword one release later. Every green build of `main` that changes `std/` cuts a release, so no `_of` builder reaches `main`: the compiler half lands before any bound property does.

A struct field cannot be `lazy`, so a builder struct such as `islands.Gutter` takes a `fn() -> T` field written out.

### Reads during mount

The hazard of run-once components is a read in the body:

```low
let submit = if ui.read(valid) { blue } else { grey }   // read once
ui.text("Create account").background(submit)            // never updates
```

A static rule cannot find this soundly. A helper that reads a signal is correct when a binding calls it and stale when a body calls it. The runtime knows exactly: `track` sees that the running observer is a mount scope. In a dev build that read panics:

```
signal read while mounting `sign_up`: the value is read once and the element never updates.
Move the read into a property argument, or wrap the region in ui.dynamic,
or read with ui.peek if once is what you mean.
```

A release build reads the value and tracks nothing. `ui.peek(s)` reads without tracking and without the check.

### Lints

Each is a rule in `low lint`, with a row in `compiler/diag/codes.low`:

| Code | Reports |
| --- | --- |
| `lazy-effect` | A lazy argument with a side effect. |
| `write-in-memo` | A `set` or `update` lexically inside a closure passed to `memo`. |
| `effect-copies` | An effect whose body only sets one signal from others. A memo says the same and cannot loop. |
| `unkeyed-each` | An `each` key function that returns its index or a constant. |

### Hot reload

Run-once breaks hot reload as `low dev` does it, and the fix is compiler and runtime work.

- A patched binding body runs only when one of its sources changes, so an edit shows nothing.
- A patched component body never runs again.
- A change to "a closure's captured variables" restarts the program. Adding one read to a lazy argument often adds a capture.

The protocol:

1. `compiler/native/patcher.low` already knows which functions a patch holds. It passes their `fn_table` indices to the program with the reload message.
2. Each scope records the `fn_table` index of the function that built it, and each binding the index of its closure.
3. The runtime reruns a binding whose closure is in the patch, and disposes and mounts again each scope whose builder is in the patch.
4. A changed capture set mounts the owning scope again. No frame of the old closure survives the dispose, so the restart rule can be dropped for closures made inside a scope.
5. State made inside a scope that is mounted again is lost. State passed in survives. `ui.state(cx, key, initial)` keeps a value by key across a mount, as the keyed state in `State` survives a frame today.

A window under `ui.run(app, render)` is one dynamic region, and a reload reruns it. That is today's behaviour.

The proof of concept ran this protocol by hand (section 12). The list of indices is not enough, and the protocol needs three more things from the patcher:

- **A notice on every host.** Windows posts `LowHotReload` after a patch. Linux posts nothing, so a patched binding whose sources are still keeps its old text.
- **An identity for a closure that does not depend on position.** A closure is named by its place in its function, as `panel..c1..c2`. Inserting a closure ahead of others renumbers them, and each live binding then runs another closure's body against its own environment. A recorded index names the wrong closure after such a patch.
- **A restart when capture names or their order change.** The restart rule compares layout. Two captures of one type that swap order pass it, and the patched body reads each from the other's slot. Step 4 cannot cover this case, because a closure made outside every scope survives a mount. The `render` closure made in `main` is one. Issue #514 is this fault in `low dev` with no UI code.

### What the compiler does not do

| Idea | Verdict |
| --- | --- |
| Static dependency lists for a closure | Not sound past the constant case. A branch or a call hides reads. Svelte 5 moved from this to run-time tracking. |
| Compiler-generated subscriptions | Covered by `lazy`. The subscription is the run-time edge. |
| Static cycle detection | Not feasible through closures. `write-in-memo` covers the lexical case and the run budget covers the rest. |
| Scope lifetimes through `using` | Not feasible. A droppable cannot be captured, stored in a slice or built with `new`, and a scope is all three. |
| A component keyword, or JSX-like syntax | Not needed. A component is a function and a tree is a trailing block. |
| Traits for properties | Not needed. A binding is a typed record, not a dynamic call. |
| Inlining a binding into its setter | Already there in release builds: a function-value parameter with one target is cloned and inlined (`### IR` in `docs/design.md`). |

## 8. Ownership and lifetimes

Low is garbage collected, so no design here frees memory. Disposal means three things: unlink edges, run cleanups, cancel tasks.

```
window scope
└─ counter                  mounted component
   ├─ memo parity
   ├─ binding text[0].content
   ├─ binding text[1].content
   └─ show                  region
      └─ branch scope       disposed when the condition turns false
         └─ binding text.content
```

- **Every node has an owner**, the scope that was running when it was made. `owned_node` in `std/ui/reactive.low` does this today. Mount, `show`, each row of `each`, and each run of `dynamic` open a scope.
- **Disposing a scope** disposes its owned nodes depth first, unlinks their edges, runs their cleanups in reverse order, cancels their tasks, and removes their retained nodes from the tree. Removing a retained node also drops its keyed state, which closes the growth of `fields` and `areas`.
- **Nothing is registered by hand.** There is no `Subscription` value to store and no `detach`. `on_cleanup` covers resources from outside, such as a socket.
- **A leak is a subscription that outlives its use**, not unreachable memory. The one way to make one is to create an effect where the owner is the window scope: in an event handler or a posted closure. A dev build counts nodes for each scope, and `serve_debug` reports a scope whose count grows without bound.
- **A handle to a disposed node** fails its generation test. Reading a disposed signal returns its last value. Writing one is a dev-build error.
- **Signals outlive scopes when they are passed in.** A `Cart` made in `main` is owned by the window scope and lives as long as the window.

## 9. Rendering and invalidation

A precise graph in front of a pipeline that walks everything gains nothing. Floem runs 5 effects in 0.01 ms for a label change and then spends about 14 ms in layout **[reported]**. `std/ui` at 3,000 rows spends 68% of the cycles inside `frame` in `layout.compute` **[measured here]**. So this section is most of the work, and most of it does not depend on signals.

### Four stages, four kinds of dirt

```
 reactive            layout              paint                present
 ─────────           ──────────          ─────────            ─────────
 bindings run   ──►  LAYOUT nodes   ──►  PAINT nodes     ──►  damage rects
 props written       relayout up to      re-record their      redrawn under
 bits set            a boundary          fragment             a scissor
                     TEXT nodes shape    damage grows         target kept
```

Each stage reads its own bits, does work for the marked nodes, clears its bits and may set the next stage's. No stage asks "did anything change" of the whole tree.

### The retained tree

Nodes live in slices indexed by `i32`, as the graph does:

```low
struct Nodes {
    parent: i32[]
    first_child: i32[]
    next_sibling: i32[]
    key: str[]
    bits: u16[]          // own obligations
    below: u16[]         // obligations somewhere in the subtree
    style: layout.Style[]
    visual: Visual[]
    content: str[]
    frame: geometry.Rect[]   // relative to the parent
    fragment: Fragment[]     // the recorded primitives
    scope: i32[]             // the graph scope that owns the node
}
```

`Element` stays as it is: a value that describes a subtree. Mounting an element creates nodes. Reconciling an element updates them. `Laid` and the per-frame copy in `Hitbox` go away, because the node holds what they held.

Setting a bit on a node sets the same bit in `below` on each ancestor and stops at the first ancestor that has it. A stage walks only where `below` leads.

### Property to obligation

| Property | Bits set |
| --- | --- |
| `background`, `text_color`, `border_color`, `opacity`, `shadow`, `visible` | `PAINT` |
| `width`, `height`, `padding`, `margin`, `gap`, `grow`, `basis` | `LAYOUT` |
| text content, `text_size`, `font_style` | `TEXT`, then `LAYOUT` only if the measured size changed, else `PAINT` |
| scroll offset | `MOVE`: the children's offset changes, nothing is laid out or recorded again |
| children added, removed or reordered | `LAYOUT` on the parent, `ORDER`, `HIT`, `ACCESS` |
| hover, pressed, focus state | `PAINT`, and only on a node that has a conditional for that state |
| `id`, role, label | `ACCESS` |

A reconcile compares the new `Style` and `Visual` with the node's and sets bits from the same table. So a dynamic region gets the same downstream precision as a binding. It only pays more to find out what changed.

### Layout

`std/ui/layout` already has what incremental layout needs: nodes addressed by index and a measure cache of up to nine entries on each (`Cache`, `cache_get`, `cache_store` in `layout.low`). The change is to keep it:

- The `layout.Tree` lives as long as the window. Nodes are added and removed with their retained nodes.
- `compute` does not call `reset`. A `LAYOUT` bit clears the cache of that node and of each ancestor, up to a boundary.
- **A boundary** is a node whose outer size does not depend on its content: a fixed width and height, a scroll container, or a node that came out the same size as before. Relayout stops there. In the benchmark's row, a label that changes width relays out the row's three children, the row comes out 24 pixels high and full width as before, and the column above is not visited.
- A clean subtree is one cache hit at its root.

Cost **[inferred]**: the dirty nodes, plus the children of each ancestor up to the boundary. In the worst case, a child that changes its parent's size all the way up, it is the sum of the sibling counts along the path. That is 3,000 cache hits for a row that changes height in a 3,000-row column, and it is still far below a full solve.

### Text

- A text node holds its `uitext.Layout` until its content, style or wrap width changes. `end_frame` does not clear layouts that a node holds.
- A shaping cache keyed by face, size and text persists between frames on every platform, with a least-recently-used bound. `Native.shaped` does this for DirectWrite. `lay_out_embedded` has no equivalent.
- A width change breaks lines again and does not shape again.
- A colour change sets `PAINT` and reuses the layout.

### Paint and the scene

Each node records its own primitives, in coordinates relative to itself, as a `Fragment`: a range in a per-window store of quads, shadows, sprites and paths. Three levels, each measured before the next is built:

1. **Replay.** A frame builds a `Scene` by walking the visible nodes and copying each fragment at its offset. Only `PAINT` nodes record again. The scene is still built for every due frame, but shaping and `paint_steps` are skipped for clean nodes. Cost is the visible nodes, not the application.
2. **Damage.** The union of the old and new painted bounds of each `PAINT` or `MOVE` node is a damage rectangle. At most six are kept. Past six, or past half the window, the frame is a full redraw. The scene holds only fragments that touch damage. The renderer draws into a persistent target (`std/ui/gpu/target.low` has offscreen targets) under a scissor for each rectangle, with the load operation set to keep the other pixels, then copies the target to the swapchain image.
3. **Persistent instances.** Fragments keep their place in the GPU instance buffers and a moved fragment changes one offset. Build this only if `write_instances` shows in a profile after level 2.

`place` in `std/ui/scene/scene.low` computes draw order by scanning a 64-pixel grid. With damage, the grid covers the damaged cells only.

### Hit testing and events

- A node keeps its hitbox. `HIT` updates it. `hit_test` walks the tree from the root by bounds, so its cost is depth times fan-out, not the number of hitboxes.
- Listeners are stored on the node at mount. Today each frame creates every listener closure again.
- `refresh_hover` finds the nodes whose hover state changed. Each one with a hover conditional, and each member of a `group` it leads, gets `PAINT`. A pointer crossing a plain row sets no bit and draws no frame.
- Bubbling walks `parent`. Key dispatch walks from the focused node. Neither changes shape.

### Accessibility

`ACCESS` marks a node whose role, label, value or bounds changed. `publish_after_frames` sends the marked nodes with their parents to `atspi.update`, which already diffs by key. `record_drawn` runs only while accessibility or automation is on.

### Animation

- A tween of one property, `ui.animate_to(node, prop, target, ms, curve)`, runs in the frame's animation step and writes the property directly. It sets `PAINT` or `LAYOUT` on one node and does not touch the graph.
- A custom animation reads `ui.frame_time(cx)`, a signal written once per animating frame. Only the bindings that read it run.
- A frame is due while a tween is live or `frame_time` has an observer. `step_animations` keeps its place in `frame`.

### Virtualisation

`each_virtual` in section 6.5 keeps row scopes for the visible range and recycles them by writing their index signal. A scroll within a row height sets `MOVE` on the container. A variable-height list keeps `ListState`'s heights and Fenwick sums as they are.

### Immediate islands

`text_area` and `canvas` stay immediate. Each is one node with a `paint` closure that the pipeline calls when the node has `PAINT`. A text area sets its own `PAINT` on input and scroll. Its caret, selection and wrap logic is not rewritten.

## 10. Performance

### Measured today

`std/ui` at `b3e1d3fd4`, release build, headless (no GPU work), i7-8700K. Each row is a `row` holding three `text` elements, inside one column. Every row is live: built, laid out and painted, with no virtual list. Best of 15 runs. **[measured here]**

| Rows | Elements | First frame | One label changes | Equal value written |
| --- | --- | --- | --- | --- |
| 100 | 403 | 3.5 ms | 2.5 ms | 2.5 ms |
| 1,000 | 4,003 | 35.8 ms | 30.7 ms | 31.1 ms |
| 3,000 | 12,003 | 117.3 ms | 106.2 ms | 113.0 ms |
| 10,000 | 40,003 | 423.5 ms | 408.3 ms | 426.9 ms |

- The cost is linear in elements, at about 9 µs for each, whatever changed.
- A write of an equal value costs a full frame.
- `low prof` on the 3,000-row case, as shares of all cycles in the run: `frame` 70.8% inclusive, `layout.compute` 48.4% inclusive, `rt_mark_loop` 22.9% self, `rt_memmove` 6.1%, the `render` closure 1.8%. The runtime as a whole is 41.5%. Layout is 68% of `frame`.
- At 31 µs for each row, the 16.7 ms budget of a 60 Hz frame is spent at about 550 rows.

The graph alone, same build **[measured here]**. The two right-hand columns are single runs:

| N | Mount N effects, one signal each | One write, one effect | One write to a signal N effects read | Dispose those N |
| --- | --- | --- | --- | --- |
| 100 | 0.02 ms | 0.11 µs | 0.09 ms | 0.05 ms |
| 1,000 | 0.16 ms | 0.15 µs | 7.7 ms | 4.6 ms |
| 3,000 | 0.45 ms | 0.15 µs | 349 ms | 150 ms |
| 10,000 | 4.7 ms | 0.20 µs | 2,818 ms | 1,440 ms |

- One signal with one effect is flat and fast. That is the case fine-grained UIs are made of.
- One signal with many readers is worse than quadratic. A theme colour read by every row is that case. `take_shallowest` and `without_node` are the likely cause **[inferred]**: both are linear for each effect, and neither was profiled.

### Expected after the change

All **[inferred]**. Section 12 holds what the proof of concept measured.

| Operation | Today | Retained pipeline, `render` kept | Bound properties |
| --- | --- | --- | --- |
| One label changes | every element | rebuild and compare the region, then one text, one row | one binding, one text, one row |
| Equal value written | every element | nothing | nothing |
| Hover over a plain row | every element | nothing | nothing |
| Hover over a styled row | every element | two fragments | two fragments |
| Keystroke in a field | every element | region compare, one field | one field |
| N signals written at once | every element | one region compare | N bindings, heap ordered |
| Insert one list row | every element | region compare, one mount | key diff of the changed window, one mount |
| Scroll a virtual list | visible rows built | visible rows compared | recycled rows only |
| Mount N elements | N | N, plus node setup | N, plus a closure and a graph node for each binding |
| Memory for each element | none kept | one node | one node, plus about 110 bytes for each binding |

The middle column is the important one. It gives most of the downstream saving with no API change, and it costs a compare that is linear in the region. The right column removes that compare.

### Limits of zgui's benchmarks

- The cross-framework numbers come from a harness that is not published. The adapters for other frameworks were written by zgui's author and not reviewed by their maintainers.
- One machine. The blog says zgui was tuned on this harness.
- Some cells failed their own correctness check, including Floem's label and keystroke edits.
- The repository's own benchmarks compare zgui with its own stored baselines. They run headless with a null renderer.
- No scenario was found that measures memory, allocation count, or mounting and disposing N components. The blog says only that retained frameworks use more memory.
- No published input-to-presentation number. A latency trace exists as an instrument.
- The stored baselines disagree between pages: the gallery is 1,851 boxes on one and 2,695 on another.
- Medians hide collector pauses, which in Low are the tail.
- zgui's own line is not flat: about 0.26 ms for each 1,000 rows **[reported]**.

### Benchmarks to build

A program `std/ui/bench` that runs each scenario headless and, with a flag, in a window. It runs against both pipelines while both exist.

| Scenario | Sizes | Notes |
| --- | --- | --- |
| One label changes | 100, 1,000, 3,000, 10,000, 100,000 | Rows of three texts, as above. |
| Equal value written | same | Must do nothing after the write. |
| Hover crosses a row | same | Plain rows and rows with a hover style. |
| Keystroke in a field | same | A field above the rows. |
| Bulk write | 1%, 10%, 100% of rows | Finds the crossover with a dynamic region. |
| Insert and remove a row | head, middle, tail | Keyed. |
| Shared state | 4, 60 panels | One model read by all, and one signal for each. |
| Scroll a virtual list | 10,000, 100,000, 1,000,000 rows | Sub-row and multi-row steps. |
| Mount and dispose | 100 to 100,000 | Time, memory before and after, and a second mount. |
| Theme switch | 3,000, 10,000 | One signal, every row reads it. The fan-out case. |
| Resize | 3,000 | Layout of everything, by design. |

Measured for each:

| Metric | How |
| --- | --- |
| CPU time for each stage | Timestamps around reactive, layout, text, paint and scene inside `frame`. |
| Counts | `ui.counters(cx)`: bindings run, memos computed, layout nodes visited, texts shaped, fragments recorded, primitives emitted, instance bytes written, draw calls. |
| Memory | Peak resident from `low abbench`, and live heap after a forced collection. |
| Allocations | `testing.allocations`, on branch `feat/testing-allocations`. |
| Collector pauses | Count and longest for each scenario. |
| GPU submit | Time in `draw_swapchain` on a real device. |
| Frame time | p50, p95, p99 and maximum over at least 1,000 frames. |
| Input to presentation | Event timestamp to presented timestamp. Wayland needs the presentation-time protocol. |

Rules:

- Counts are asserted as ceilings with no tolerance: an equal write runs zero bindings and visits zero layout nodes. They are deterministic, so they can run in `low test`.
- Times are compared with `low abbench`, which gives the paired ratio with a bootstrap interval.
- Every table states the machine, the commit and whether a GPU was present.
- A theory column and a measured column sit side by side, and a cell with no measurement says so.

## 11. Risks, limits and open questions

### Where signals lose

- **Mount cost.** Each binding is a closure, a graph node and an edge. zgui mounts 3,000 rows in 371 ms where GPUI takes 123 ms and Iced 56 ms **[reported]**. Opening a view is the operation users feel most. Constant arguments that make no binding are the main defence.
- **Bulk change.** Writing 10,000 signals runs 10,000 bindings through a heap. One `render` of 10,000 rows is a tight loop. Replacing a page, switching a theme, filtering a list down to a tenth: a dynamic region wins. The bulk scenario finds the percentage where it crosses.
- **Small windows.** At 100 rows today's frame is 2.5 ms. A settings dialog gains nothing and pays the mount cost.
- **Wide fan-out.** A signal that every row reads is a bulk change. Theme values are better as constants in a region that mounts again when the theme changes.
- **Resize.** Everything is laid out. No model avoids it.
- **Memory.** About 110 bytes for each binding **[inferred]**: a node, an edge, an environment and a binding record. 100,000 elements with two bindings each is about 22 MB, before the retained nodes. Immediate mode keeps none of it.
- **Collector pauses.** Issue #267 shows 11 to 59 ms pauses on a 60 MB heap of small objects that hold pointers. A retained tree and graph are long-lived heap. Pointer-free slices are the defence, and closure environments are the part that cannot be made pointer-free.

### Hazards for the developer

- **Reads during mount.** Section 7. Caught in dev builds, silent in release.
- **Over-granularity.** A signal for each field of each row is more nodes than a signal for each row. Guidance: one signal for each thing that changes on its own.
- **Effects that copy state.** An effect that sets a signal from other signals is a memo written badly, and two of them can loop. The `effect-copies` lint, and the run budget.
- **Order between effects.** Depth, then creation order. Code that depends on it is fragile. Effects are for the world outside the graph.
- **Debugging.** A stack trace at a binding shows the flush, not the write that caused it. In dev builds each node records the function that created it and each flush records which write marked which node. `serve_debug` answers "why did this node update".
- **Subscription leaks.** Section 8.
- **Invisible deferral.** `lazy` hides a closure at the call site.

### Agents and maintenance

Today a view is a function from state to elements. An agent can edit one with no knowledge of the frame. That is the best case for local reasoning, and the proposal must not fall far below it.

What an agent can do with no knowledge of the lifecycle:

- Add, remove or change a property, a child, a memo or a handler.
- Move a component between files or panels. Its inputs are its parameters.
- Change business state with no element code in view.

What still needs knowledge beyond the function being edited:

- A read in the body is read once. The dev-build panic names the function and the three fixes.
- A row of `each` receives an accessor. The type makes the wrong form fail to compile.
- Structure that depends on state needs `show`, `each` or `dynamic`. A plain `if` around a child compiles and is evaluated once. The same dev-build check catches it, because the condition reads a signal during mount.

Things neither a developer nor an agent has to maintain: subscriptions, dependency lists, equality guards, disposal, cache keys, notify calls.

Compared with zgui and Solid: one spelling for a property in place of two, a dev-build failure in place of a stale label, and no macro between the code and its meaning. Compared with today: the same code for most components, and one new class of mistake with a diagnostic.

### Open questions

- What part of the retained heap makes the 122 ms pause at 100,000 rows, and how far do smaller `Laid` and layout nodes bring it down?
- Does `lazy` belong in a language whose goal is "one way to declare"? The alternative is two builders for each property.
- Should a read during mount make the scope a dynamic region, in place of a panic? It is always correct, but a scope that creates signals and then runs again loses them.
- Is breaking `signal` to take `T: Eq` right, or should `signal` stay unconstrained and a second constructor compare?
- Is level 2 damage worth a persistent target on a compositor that already redraws the whole window?
- What names a closure across a patch, so that an inserted closure does not renumber the others (section 7)?
- `set_tracked_frames` has no job once a window draws only when a bit is set. Does anything depend on untracked frames drawing state kept outside signals?
- How does a `resource` read its sources on one green thread and do its work on another without copying large values?

## 12. Proof of concept

One branch, about two weeks, no public API change, nothing merged.

**Build.**

1. The benchmark program and counters of section 10, against today's pipeline. This is kept whatever the outcome.
2. A graph with pooled edges, a heap queue, equal-write skip and batched dispatch, behind the functions `std/ui/reactive.low` exports. `reactive_test.low` passes unchanged.
3. A retained node tree for `div` and `text` only, with reconcile by key under `ui.frame`.
4. A persistent `layout.Tree` with boundaries, and text layouts held by nodes.
5. Fragment replay, level 1. No damage and no GPU change.
6. `ui.text_of` and `ui.background_of` as the only bound properties, and `ui.mount`. They stay on the branch.
7. A `low dev` session on the mounted benchmark, with the remount protocol stubbed by hand, to learn what the patcher must pass.

**Measure.** The label, equal write, hover, bulk, mount and theme scenarios at 100 to 100,000 rows, in three modes: today, retained with `render`, retained with bindings.

**Continue if all hold at 3,000 rows:**

| Measure | Today | Target |
| --- | --- | --- |
| One label changes, retained with `render` | 106 ms | under 8 ms |
| One label changes, bound | 106 ms | under 1 ms |
| Equal value written | 113 ms | zero bindings, zero layout nodes |
| Mount, bound | 117 ms first frame | under 235 ms |
| Longest collector pause at 100,000 rows | not measured | under 8 ms |
| One write to a signal 10,000 bindings read | 2,818 ms | under 20 ms |

**Stop or narrow if:**

- The retained `render` mode meets its target and the bound mode adds little. Then build stages 0 to 3 of the roadmap and leave the rest.
- Mount cost or pauses miss. Then bindings are kept for hot paths only, by hand.
- The remount protocol needs more of the patcher than a list of indices.

### Results

Branch `poc/ui-signals` at `f5e5dfed5`, built on `7ddb4c861`. Release build, headless, no GPU, i7-8700K, Linux. Times are the best of 15 runs. The three modes are today's pipeline, retained with `render` (`ui.set_retained`), and retained with bindings (`ui.set_mounted`). The program is `std/ui/_bench`.

Against the targets:

| Measure | Target | Measured | Holds |
| --- | --- | --- | --- |
| One label changes, retained with `render` | under 8 ms | 7.6 ms | yes |
| One label changes, bound | under 1 ms | 0.34 ms | yes |
| Equal value written | zero bindings, zero layout nodes | zero layout nodes with `render`, no frame and zero bindings when bound | yes |
| Mount, bound | under 235 ms | 112 ms | yes |
| Longest collector pause at 100,000 rows | under 8 ms | 122 ms bound, 232 ms today | no |
| One write to a signal 10,000 bindings read | under 20 ms | 1.7 ms | yes |

At 3,000 rows:

| Scenario | Today | Retained with `render` | Bound |
| --- | --- | --- | --- |
| First frame | 106 ms | 110 ms | 112 ms |
| One label changes | 104 ms | 7.6 ms | 0.34 ms |
| Equal value written | 100 ms | 8.0 ms | no frame |
| One row's own label changes | 108 ms | 14.0 ms | 6.1 ms |
| Every row written at once | 92 ms | 81 ms | 62 ms |
| Hover over a plain row | a frame | no frame | no frame |
| Hover over a styled row | 104 ms | 15.7 ms | 9.3 ms |
| Longest collector pause | 9.0 ms | 5.0 ms | 4.2 ms |

At larger sizes:

| Measure | Today | Retained with `render` | Bound |
| --- | --- | --- | --- |
| One label changes, 100,000 rows | 3,907 ms | 269 ms | 13.7 ms |
| Longest collector pause, 10,000 rows | 27.1 ms | 17.4 ms | 18.8 ms |
| Longest collector pause, 100,000 rows | 232 ms | not measured on this commit | 122 ms |
| Live heap for each element, 10,000 rows | 3,824 bytes | 3,209 bytes | 3,348 bytes |

The graph alone, at 10,000 effects on one signal: one write takes 1.7 ms and disposing them takes 0.25 ms. `reactive_test.low` passes unchanged. On the branch base the same write took 864 ms as the best of 15 runs.

What the numbers say:

- The retained pipeline gives a 14 times saving on a label change with no API change. Bindings give another 22 times.
- Mounting costs 6% more than today's first frame. The mount cost that zgui reports does not appear at this size.
- The pause target at 100,000 rows misses by 15 times. The pause follows the size of the live heap **[inferred]**, and today's pipeline pauses for longer at the same size. The pause fits a 60 Hz frame up to about 10,000 rows.
- An element costs about 3.3 KB of live heap in every mode. `Laid` holds an `Element` of 848 bytes, and a layout node is 600 bytes. Neither is packed.
- The collector does not scan a slice of pointer-free structs, so the graph adds little to a pause.
- Hot reload meets the stop condition. Section 7 lists what the patcher must add.

Hot reload under `low dev`, with `std/ui/_hot` and a mount triggered by hand through `ui.remount`:

| Edit | Before the mount | After the mount |
| --- | --- | --- |
| A string in a binding whose signal changes | New text at the next change | Correct |
| A string in a binding whose signal is still | Old text | Correct |
| A static `text` in the component body | Old text | Correct |
| A binding added after the others | Not shown | Correct |
| A binding inserted ahead of the others | Wrong text in every binding | Wrong text in every binding that reads a passed-in signal |
| A closure gains a capture of another type | Restart | Restart |

A signal passed into the component kept its value across the mount. A signal made inside it took its first value again.

What the branch does not do:

- Reconcile is by position, with no keys.
- Only `div` and `text` are retained.
- The skip of `render` assumes one `render` function and no hover read inside it.
- A bound root element never updates.
- Nothing checks a read during mount.
- Marking and disposal in the graph recurse, and no budget stops a cycle.
- No GPU was present, so upload and submit are not measured.

## 13. Roadmap

Each stage ships alone and is useful alone. Each has an exit test from section 10.

| Stage | Work | Changes for applications | Exit test |
| --- | --- | --- | --- |
| 0 | `std/ui/bench`, `ui.counters`, stage timings. | None. | Tables of section 10 from one command. |
| 1 | Graph: pooled edges, heap queue, explicit stacks, `Eq` skip, batched dispatch. | `signal` takes `T: Eq`, and a signal of a slice or a function value is `signal_any`. An effect made due inside a handler runs when the handler returns. | Fan-out write at 10,000 under 20 ms. |
| 2 | Retained nodes, reconcile, persistent layout, held text layouts, shaping cache. Reopens #32. | None. | Label at 3,000 rows under 8 ms with `render`. Equal write does nothing. |
| 3 | Fragments, damage, persistent target, hover as node state, incremental accessibility. Reopens #33. | None. | Hover over a plain row draws no frame. One label damages one rectangle. |
| 4 | `lazy` in the parser, checker and back end, with the `lazy-effect` lint. Nothing in `std/` uses it. | A new keyword. | `testdata/run` and `testdata/fail` cases for `lazy` pass. |
| 5 | One release later: builders take `lazy` parameters. `mount`, `dynamic`, `show`, `each`, the mount-read check, the remount protocol in `low dev`. | New functions. A `render` function behaves as before. | Label at 3,000 rows under 1 ms. The examples of section 6 compile. Hot reload of a mounted component keeps passed-in state. |
| 6 | `each_virtual` with recycling, `sheet_view` on it, tweens, `resource`. | Islands widgets take `lazy` inputs, one widget at a time. | Scroll of 1,000,000 rows runs only recycled rows. A tick off screen runs nothing. |

Stages 0 to 3 are worth doing if the proposal stops there. They make the existing model several times cheaper and change no program. Stages 4 to 6 are the signal architecture proper, and the proof of concept decides them.

## Sources

- zortax, "A critique of GPUI", blog.zortax.de, and the zgui repository and architecture pages at zgui.zortax.de.
- GPUI: `crates/gpui/src/window.rs`, `view.rs`, `elements/uniform_list.rs`, `text_system/line_layout.rs` in `zed-industries/gpui`.
- Floem: README and docs.rs 0.2.0. Its reactive crate was not read.
- Solid 2.0: `packages/signals/src/map.ts`, `core/graph.ts`, and `documentation/solid-2.0`. Its scheduler bodies were not read, so this document uses `std/ui/reactive.low` wherever it describes Clean, Check and Dirty.
- This repository: `std/ui/reactive.low`, `signal.low`, `context.low`, `element.low`, `list.low`, `task.low`, `std/ui/layout/layout.low`, `std/ui/text/text.low`, `std/ui/scene/scene.low`, `std/ui/gpu/draw.low`, `std/ui/islands/sheet_view.low`, `docs/design.md` (`## Hot reload`, `### Elements`, `### Generics`, `### IR`), `docs/design-multiwindow.md`, issues #30, #32, #33 and #267.
