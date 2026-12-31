# Low

Compiler for the Low language, written in Low. [docs/design.md](docs/design.md) is the language and compiler reference.

## Commands

```
$ export SOURCE_DATE_EPOCH=$(date +%s)
$ ./bootstrap.sh /tmp/low
$ /tmp/low build -c release compiler/low -o /tmp/low2
$ /tmp/low2 build -c release compiler/low -o /tmp/low3
$ /tmp/low build -c release compiler/lowtest -o /tmp/lowtest
$ ./test.sh /tmp/low2
$ /tmp/lowtest /tmp/low2 examples browser
$ /tmp/low2 run compiler/tests/check
$ /tmp/low2 test testdata/test/skip_quiet testdata/test/reads_file -v
$ /tmp/low2 test std/text
$ /tmp/low2 build -c release compiler/spockgen -o /tmp/spockgen
$ /tmp/spockgen check
$ /tmp/low2 doc std "hex digit"
$ /tmp/low2 doc std "u8 -> bool"
```

`bootstrap.sh` builds the compiler with the release in `bootstrap.txt` and writes the result to its first argument, `./low` by default. `low version` carries the commit and the build time, which is `SOURCE_DATE_EPOCH` when it is set, so a rebuilt compiler builds itself to the same bytes only under one `SOURCE_DATE_EPOCH`; `bootstrap.sh` sets it for all three stages unless it is already set, and with it exported `low2` and `low3` are identical. `lowtest <low binary> [run|race|checked|collect|verify|examples|fail|lint|test|windows|browser]... [-filter text]` checks any `low` binary against the sidecar files, using only its command line; `windows` runs only on a Windows host, with a `low.exe` and `lowtest.exe` built by `--target windows/amd64`. A `compiler/tests/<name>` program runs from the repository root. `low test <path>...` builds the `_test.low` files of each named module and runs every test in its own process; `std/...` tests every standard library module with a test file, using the standard library embedded in `low`, so rebuild `low` after editing `std/`. `low test` replays a passing result whose test program and recorded inputs are unchanged, and `--nocache` runs every test. `spockgen check` proves again that the functions in `proofs/safe` never panic, and needs `spock` and `z3`; after a change to `std/`, rebuild `low` and then `spockgen`, and when a proof breaks, `spockgen search <module>` finds new ones. Run `low ir` and `low asm` on a program to read its SSA and assembly. Before writing a helper, search the standard library for it: `low doc std <query>` prints one line for each public item that holds every word of the query, or for each function with the parameter types and result around a `->`, with the most widely imported modules first. `low doc std/text` prints one module.

`./test.sh <low binary> [fixtures|programs|std]...` is what the `tests` workflow runs: the `run`, `fail`, `lint` and `test` fixture suites, every `compiler/tests` program and `low test std/...`. With no suite named it runs all three, one after the other. The `memory` workflow runs `./test.sh <low binary> checked|collect|verify` each night, which are the `lowtest` suites of those names and run only when named. Three processes, one for each suite, take about 3 minutes on 12 CPUs. While working, run the one program or module you are changing. Before you push or say the tests pass, run `./test.sh` with a compiler built from the commit you push, merged with the current `origin/main`. A program in `compiler/tests` checks more than the module it is named after: `compiler` checks the docs of every public `std` item, `tablegen` checks generated files. In a pull request, name the suites you ran.

Sweeps, snapshots and test runs write gigabytes. Where `/tmp` is a `tmpfs` it is held in memory, so keep that work on disk and point temporary files there: `TMPDIR=<disk dir>`. Run sweeps with at most 8 jobs at once.

The repository is public, so its standard GitHub runners are free, Windows included. To test on real Windows, or to chase a failure that depends on the machine, push a throwaway `diag/<issue>` branch holding a workflow that runs `on: push` to that branch. Build the programs once on `ubuntu-latest` with `--target windows/amd64`, pass them on as an artifact, and run them in a matrix of `windows-2025` jobs. The jobs land on different processors, so print the `windows host:` details and each exit status. Delete the branch when you have the answer. `windows-2022` has no `vulkan-1.dll`, so programs that open a GPU device fail there.

Source at release N compiles with release N-1, so the compiler cannot use a language feature until the release after it ships. Each green `build` on `main` that changes `std/` or a module the `low` command imports, cuts a patch release (`.github/workflows/patch.yml`), and the `release` workflow commits `bootstrap.txt` to `main` with it.

## Language notes for compiler code

- Slice and map builtins are called as methods: `xs.push(v)`, `m.delete(k)`.
- Code that `low` itself is built from cannot use `+%`, `-%`, `*%` or `u8%(x)` while `bootstrap.txt` names a release without them. `compiler/wrapping` has the same operations as functions. `std/`, `testdata/`, `compiler/tests` and the tools beside the compiler use the operators.
- Low has no module-level variables. A table is a function that returns it, or a `match`.
- There is one function namespace per module, and `l.peek(0)` calls `peek(l, 0)`. Two functions with one name on different receivers need different names.
- State a function mutates is a struct built with `new` and passed as `*T`.
- An error is the enum `diag.Error`. A function that can fail returns `! diag.Error` and its callers use `?`. A compile error is `fail At(pos, "code", "message")`, and the checker records one that lets checking go on, or a warning, with `c.report(diag.error(...))` or `c.report(diag.warning(...))`. Lint rules report through `report(l, pos, "code", message)`. Every code is a string literal at its call and a row in `compiler/diag/codes.low` and `### Diagnostic codes` in `docs/design.md`; `compiler/tests/check` fails when a reported code has no row or a row's code is never reported.
- A variant set is an enum with one variant per case; a set of behaviours called through one value is a struct of function values.
- A map is keyed by a `str` or an integer built from the key's fields.
- Source text is a `str`. `s[a..b]` shares the bytes, so token and name text is sliced, never copied.
- Output must not depend on map hash order. Low maps iterate in insertion order, which is deterministic; sort keys where a defined order is needed.
- An absent pointer is `*T?`, and an absent tree value is `Expr?`. `*T[]?` is an optional slice, not a slice of optionals: parallel slices with holes become one slice of a struct with optional fields, as `ast.InterpPart` does.
- The type singletons live on `types.Universe`, which every stage receives. Compare them by kind (`is_void`, `is_never`) or through the universe (`u.i64`).
- A struct copy is `new(*p)`. `ast/clone.low` copies each node that way and then replaces its children.
- A local cannot share the name of a function it calls, and a function cannot be named after a keyword or a type.
- An enum converts to an integer only through `.index`, which needs `= n` on every variant.
- A `diag.Pos` is read through `pos_file`, `pos_line` and `pos_col` and built with `diag.pos_in` or `at_col`.
- `diag.quote` and `diag.quote_char` format a string with escapes and quotes. `lexer.quote` is the dump format.
- The compiler runs on a 1 MB green thread stack, so no pass recurses once per link of a left-deep binary chain or an `else if` chain. `ast.left_spine` and `ast.else_chain` list the links outermost first; a pass visits them in a loop with open and close steps (`ir.binary`, `ir.if_expr`, `check.binary`, `check.if_expr`), and the walkers, printers and clones iterate the same lists. The same holds for the SSA reader (`ir.read_recursive`) and the optimiser's dominator walk (`ir.visit`), which keep their own frames. `testdata/run/long_chains.low` and `testdata/fail/long_chain_error.low` hold chains of 20,000 terms.
- Assignments are statements: a `match` arm that assigns takes a `{ }` block.
- `"{{"` and `"}}"` are literal braces in a string.
