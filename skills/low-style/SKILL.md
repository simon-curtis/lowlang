---
name: low-style
description: Low (lowlang) language. Use when writing, reviewing or debugging `.low` files or a `build.low` project, or running the `low` CLI. Carries the std-first lookup that finds a standard library function before you write a helper.
---

# Low

Low is a compiled language, and `low` is its compiler. The compiler holds a standard library of about 270 modules and 8,000 public functions. Your training holds almost none of the language or the library. So ask the compiler.

Read [`LANGUAGE.md`](LANGUAGE.md) before you write your first Low in a session. It shows the syntax in one checked program. It also lists the rules that differ from Go and Rust.

## Std-first

A helper you write is a **reinvention** until `low doc` says std lacks it. This covers helpers over numbers, `str`, bytes, slices, maps, paths and time.

It covers inline code too. Query first when an expression does one of these:

- classifies a character
- parses or formats a value
- pads, trims, splits or joins text
- searches or sorts
- changes case
- encodes or decodes
- works on bits

1. **Query before you write it.** A query prints one line for each match. The general modules come first.

   ```
   low doc std hex digit           words: the name, declaration or doc comment holds every word
   low doc std 'u8 -> bool'        types: the parameter types and the result
   low doc std/text trim           the same, inside one module
   low doc std/text                one whole module
   low context std/text.hex_digit  one function: full doc comment, source and what it calls
   ```

2. **Treat a miss as one miss.** `nothing public in std matches` means that wording missed. Std names are short and plain: `space`, not `is_whitespace`, and `lines`, not `split_lines`. Try a word query, then a synonym, then a type query. The helper is yours to write when all three miss.

3. **Call what you found.** Add `import std/text`. Then call `text.hex_digit(byte)` or `byte.hex_digit()`. Read the summary line for the edge cases. Many functions return `-1`, `none` or an error where you'd guess something else.

4. **Finish with no new warnings.** Run `low lint <file.low|dir>` on the code you wrote or changed. You're done when your lines have no warning. Leave the warnings on lines you didn't change. A `use-std` warning names the std function that a function body repeats. That rule only sees whole functions built from comparisons. So step 1 does the real work, and lint catches a few that you miss.

Most reinventions repeat a function from one of these modules:

- `std/text` for `str` and bytes
- `std/slices` and `std/maps`
- `std/math` and `std/bits`
- `std/builder` and `std/unicode`
- `std/path` and `std/filepath`
- `std/file`, `std/os` and `std/time`
- `std/container/*`

## The compiler loop

`low --help` lists the commands. `low help <command>` lists the options of one. You'll use these the most:

- `low run <file.low|dir>` compiles and runs a program.
- `low test <dir>` runs the `_test.low` files of a module.
- `low lint <file.low|dir>` type-checks the code and applies every lint rule.
- `low fix <file.low>` applies the safe fixes to that file. Name the file you changed, because a bare `low fix` changes the whole directory.
- `low explain <code>` explains the code in brackets that ends a diagnostic, such as `[unused-local]`.
- `low context <module.name>` prints what an edit to one definition needs.
- `low refs <module.name>` prints every use of a definition.

The full language reference is at <https://low.simoncurtis.dev/docs/>. The `lowlang` repository has its own `AGENTS.md`. Follow it for compiler code.
