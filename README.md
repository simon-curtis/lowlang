<div align="center">

<img src="assets/icon.svg" width="96" height="96" alt="Low">

# Low

A compiled language with Go's speed and footprint, plus enums, typed errors and expression-oriented syntax.

[![build](https://github.com/simon-curtis/lowlang/actions/workflows/build.yml/badge.svg)](https://github.com/simon-curtis/lowlang/actions/workflows/build.yml)
[![release](https://img.shields.io/github/v/release/simon-curtis/lowlang?color=111111)](https://github.com/simon-curtis/lowlang/releases/latest)
[![license](https://img.shields.io/github/license/simon-curtis/lowlang?color=111111)](LICENSE)

[Website](https://low.simoncurtis.dev) · [Documentation](https://low.simoncurtis.dev/docs/) · [Standard library](https://low.simoncurtis.dev/packages/) · [Releases](https://github.com/simon-curtis/lowlang/releases)

</div>

```sh
curl -fsSL https://low.simoncurtis.dev/install.sh | sh
```

```powershell
irm https://low.simoncurtis.dev/install.ps1 | iex
```

```low
fn fib(n: i64) -> i64 {
    if n < 2 { n } else { fib(n - 1) + fib(n - 2) }
}

fn main() {
    print(fib(30))
}
```

[low.simoncurtis.dev](https://low.simoncurtis.dev) has the overview and documentation. [docs/design.md](docs/design.md) is the full reference: syntax, standard library and compiler. The roadmap is the GitHub issues labelled `roadmap`, shown on the site's [roadmap page](https://low.simoncurtis.dev/docs/roadmap.html).

[skills/low-style](skills/low-style/SKILL.md) is a skill for coding agents. It teaches them the language and how to find a standard library function with `low doc`.

```sh
npx skills add simon-curtis/lowlang
```

## Usage

`low` is written in Low. Building it from source needs a Linux host with `curl` and `sha256sum`: `./bootstrap.sh` builds the compiler with a published release and writes it to `./low`, or to the path given as its first argument. Compiling, linking and `low dev` need only the `low` binary.

```sh
./bootstrap.sh
./low run testdata/run/fib.low
./low build testdata/run/fib.low -o fib
./low build testdata/run/fib.low --target windows/amd64
./low asm testdata/run/fib.low
./low lint app.low
./low test app/ --run parse
./low doc std
./low doc std "u8 -> bool"
./low names app.low
./low mcp
./low dev app.low
./low run app/
./low protogen -I protos -o gen messages.proto
./low version
./low help build
```

- `low` runs on Linux and on Windows. The target defaults to the host; `--target linux/amd64` or `--target windows/amd64` selects one.
- `low --help` lists the commands and `low help <command>` or `low <command> --help` lists the options of one, with `-V` or `--version` printing the version. A short option is `-o path` or `-opath`, short switches group as `-vj4` does, and a long one is `--output path` or `--output=path`. `--` ends the options. A mistake on the command line exits with status 2. `docs/design.md` describes the syntax under its command table.
- A directory is a module. `import ui/text` loads `ui/text/` under the project root, marked by a `build.low` file that names the project's dependencies, the directory that holds its modules (`modules`) and the programs a bare `low build`, `low run` and `low install` take (`program` and `gui`, which links a program for Windows with the GUI subsystem) and the name of each one's executable (`executable`), and what its Windows executables carry: the icon (`icon`), the application manifest (`manifest`) and the version information (`version` and `file_info`). `docs/design.md` `### Projects` describes it.
- The standard library imports as `std/...`.
- `low test [path]...` builds the tests of each module, the `_test.low` files, and runs each test in its own process with a timeout, replaying a passing result whose test program and recorded inputs are unchanged unless `--nocache` is given; `app/...` names every module below `app/`. `docs/design.md` `### Modules` lists the options.
- `low mutate <path>...` changes one token of a module's source at a time, such as `<` to `<=` or `n` to `n+1`, rebuilds and runs its tests, and prints each change the tests miss and the module's score; `--count` and `--seed` pick a sample, `--min` fails a module below a score, `--floors` below its own line of a file and `--write-floors` writes that file from a run. `docs/design.md` `### low mutate` describes it.
- `low publish <source> <version>` adds a tagged version of the package at `https://<source>` to the package index that `LOW_INDEX` names, a git checkout of one file per package, after checking that its tree resolves and type-checks; `low yank <source> <version>` marks it yanked, so new resolutions skip it, and `--undo` restores it. `docs/design.md` `### Projects` describes the index.
- `low dev` runs the program and patches changed functions into it on every save, keeping its state.
- `low protogen -o dir file.proto...` generates a Low module for each `.proto` file and each file it imports with `std/protobuf/proto` and writes them under `dir`; `-I dir,...` lists the directories imports are resolved against, `.` by default, and `--module path` is the import path of the output directory when it is not the project root.
- On the Windows target the standard library calls Win32: files, processes, sockets, DNS, terminals and the environment work. Signals, file watches and pseudo-terminals fail with `Unsupported`; `docs/design.md` `## Compiler` lists the differences.
- The tests are Low programs: `compiler/lowtest` runs the fixtures and each `compiler/tests/<name>` runs with `low run`. `docs/design.md` `## Tests` says what they cover and which tools they use.

## Benchmarks

```sh
./low run compiler/bench
./low run compiler/bench -runs 10 -only fib,nbody
```

Each `bench/<name>/` holds one program as `main.low` and, for most, `main.ts`. The runner builds them with `low build -c release` and `bun build --compile`, and fails a language whose output differs. It reports build time, binary size, median and minimum wall time, CPU time and peak RSS, with wall time relative to the first language. `-low` names the compiler to build with; the `low` on `PATH` is the default.

| Benchmark | Exercises |
|---|---|
| fib | recursive calls |
| sieve | `u8[]` indexing |
| nbody | `f64` arithmetic on a slice of structs |
| mandelbrot | `f64` loops |
| binarytrees | allocation and collection |
| alloc | short-lived heap allocations against a stack-allocated control |
| allocpar | heap allocation from parallel green threads |
| gcpause | collector pauses over chains, buffers and pairs |
| maps | `i64` map insert, lookup, delete and iteration |
| strings | interpolation, `str` map keys, code point iteration |
| sort | generic quicksort with a closure comparator |
| hof | function values passed to higher-order functions |
| jsonpar | JSON parsing and tree walking |
| blur | two kernels over a 4K image, on the CPU through `std/parallel` and on every Vulkan device |
| channels | unbuffered ping-pong and a buffered worker pool |
| fork | `fork` against the sequential program, and the cost of a fork of two trivial branches |

`low abbench` compares two programs running the same command, such as two compilers building one project:

```sh
./low abbench -a low-a.exe -b low-b.exe --runs 15 --dir ../app --same out-{side}.exe -- {exe} build src/app -o out-{side}.exe
```

`{exe}` in the command becomes the `-a` or `-b` program and `{side}` becomes `a` or `b`. Options end at the command. `--same`, relative to `--dir`, deletes both files before the first run and fails unless both sides wrote identical files, checked after the `--warmup` runs and after the last timed run. The timed runs alternate `ab` and `ba`, and each run's process is measured on its own: wall time, CPU time, cycles, instructions and peak memory. On Windows the cycles come from `QueryProcessCycleTime`, the peak is private memory and instructions are not counted. On Linux the process starts stopped, `std/perf` counts the cycles and instructions of it and every process it starts, the CPU time and peak resident memory come from `waitid`, and a machine without hardware counters leaves cycles and instructions out. For each metric the report gives the median and spread of each side, the median of the paired `b/a` ratios and its 95% bootstrap interval; the verdict names a difference only when the interval excludes 1. `--affinity` restricts every run to a hexadecimal CPU mask.

`low prof` runs a program and reports where its cycles go:

```sh
./low prof --folded stacks.txt --callers rt_memmove -- ./low build ../app
./low prof --event faults -- ./low build ../app
```

The report starts with the run's wall time, CPU time, peak resident memory, page faults, context switches, cycles and instructions. Then it gives the sampled events by category (`runtime` for the assembly runtime, `prelude`, `std`, `program` and `system` for the kernel, shared libraries and programs without symbols), and the `--top` functions with the most events of their own and the most including callees. `--folded` writes each stack root first with its weight, the input of flame graph tools, and `--callers <function>` lists the call chains that reach one function, indented where they fork. Options end at the program, and every argument after it goes to the program.

On Linux the program starts stopped and the kernel samples it through `perf_event_open`, with every thread and process it starts, so `low prof low test std/ssh` covers the test programs as well. Each process is named from the symbol table of the file it executes, and a shared library from its dynamic symbols. `--event` picks what a sample stands for:

| event | a sample is taken | shows |
| --- | --- | --- |
| `cycles` (default), `instructions`, `cache-misses`, `branch-misses` | about every `--interval` milliseconds of CPU time | where the processor's work goes |
| `cpu-clock` | every `--interval` milliseconds of CPU time | the same on a machine without hardware counters, which `cycles` falls back to |
| `faults` | every 16th page fault | which code first touches new memory, so where a growing heap or region comes from |
| `switches` | every time a thread leaves its processor | where threads block or are preempted |

The call chain comes from the frame pointers, so a runtime routine that keeps no frame, such as `rt_memmove`, appears under its caller's caller. A caller address outside every mapped file is left out, so code that keeps another value in `rbp`, as the collector's marking threads and most C programs do, shows its own function with few or no callers, and `[unmapped]` is code that ran outside every mapped file. Memory that the collector reuses takes no page fault, so `faults` shows growth, not every allocation. Sampling needs `/proc/sys/kernel/perf_event_paranoid` at 2 or less, and at 1 or less the samples include the kernel, as `[kernel]`.

A Windows program is sampled by cycles and needs the map of `low build --map`:

```sh
./low build -c release compiler/low -o low-mapped.exe --map low.map
./low prof --map low.map --folded stacks.txt -- ./low-mapped.exe build ../app
```

Every `--interval` milliseconds it reads the state of the program's threads with `NtQuerySystemInformation`, suspends each thread that is running on a CPU, reads its instruction pointer and walks its `rbp` chain. A thread that is waiting is not sampled, so the work it did before it parked is not charged to the wait. Each sample stands for the time since the previous one, and the samples are scaled to the process's cycles from `QueryProcessCycleTime`. The query takes a few milliseconds, so a run gets a few hundred samples a second. A thread stopped outside the image, in Windows code, is attributed to the first return address into the image found on its stack and the frame record above it.

## Releases

The `patch` workflow runs after each green `build` on `main` and, when a commit since the last tag changes `std/` or a module the `low` command imports (`.github/scripts/shipped` lists the paths), calls the `release` workflow with the next patch version. Pushing a `v*` tag, for a minor or major version, runs it too. The `release` workflow builds `low` for `linux/amd64` and `windows/amd64` and publishes them as a GitHub release, `low-linux-amd64` and `low-windows-amd64.exe`. The workflow writes the tag into `compiler/low/version.txt` before it builds, so each binary prints the tag from `low version`; a build from source prints `dev`. `site/public/install.sh` and `site/public/install.ps1`, served by the website, download the latest release.

`bootstrap.txt` names the release that builds the compiler, `release v…`, and the SHA-256 of its Linux binary, `sha256 …`. `bootstrap.sh` downloads that release into `${XDG_CACHE_HOME:-$HOME/.cache}/lowlang/<release>/`, builds stage 1 with it, stage 2 with stage 1 and stage 3 with stage 2 under one `SOURCE_DATE_EPOCH`, the current time unless it is set, fails unless stages 2 and 3 are byte-identical, and keeps stage 2. `LOW_SEED=<path>` uses a local binary instead of downloading one, and still checks its hash unless `LOW_SEED_UNCHECKED=1`.

`packages/low-seed` is the same release as a nami package, and the `release` workflow moves it with `bootstrap.txt`.

The source at release N builds with release N-1, so the compiler uses a language feature only in the release after the one that adds it. Every green `build` on `main` that changes `std/` or a module the `low` command imports, cuts a patch release, and the `release` workflow commits `bootstrap.txt` to `main` with that release and the SHA-256 of its `low-linux-amd64`, so the compiler can use a feature once the patch release that carries it has moved `bootstrap.txt`.

## nami

[nami](https://namios.dev) installs `low` from this repository. `low-bin` is the latest release's `low-linux-amd64`, and `nami upgrade` moves it to newer ones; `low` builds the compiler from source in nami's sandbox with `bootstrap.sh`, starting from `packages/low-seed`, the release `bootstrap.txt` names.

```sh
nami install github:simon-curtis/lowlang#low-bin
nami install github:simon-curtis/lowlang#low
```

In a clone, `project.nami` has the tools `bootstrap.sh` and `test.sh` need: `nami shell` opens a shell with them, `nami run bootstrap` writes `./low` and `nami run test` builds it and runs every suite. `nami build ./packages/low` builds the checkout as it is, untracked files included.

## Change rules

`.githooks/changes <base> <head>` checks the commits from the merge base of `base` and `head` to `head`, and fails with one report per broken rule:

| Rule | A range breaks it when |
|---|---|
| `subject` | a commit's subject is not `<type>(<topics>): <description>` or `<type>: <description>` |
| `fixture` | a `feat` or `fix` commit changes `compiler/lexer`, `compiler/parser` or `compiler/check`, and nothing under `testdata/` or `compiler/tests/`, or a `_test.low` file, changes |
| `docs` | a `feat` commit changes `compiler/lexer`, `compiler/parser` or `compiler/check/builtins.low`, and `docs/design.md` does not change |
| `std-module` | a new `std/` module has no `examples/` program, no row in the `docs/design.md` module table or no category in `site/content/categories.txt` |
| `example-readme` | a new program under `docs/examples/` is not linked from the `README.md` in its folder |

A commit's type is the word before `(` or `:` in its subject. A `Waive: <rule>` trailer in any commit message of the range skips that rule. The `changes` workflow runs it on every pull request to `main`, from the pull request's base to its head. The `pre-push` hook in `.githooks/` runs it for each pushed branch from `<remote>/main`, or from the remote `main` when `main` itself is pushed, and blocks the push when it fails; `bootstrap.sh` sets `core.hooksPath` to `.githooks` unless the repository already sets one.

## Website

`site/` is a static site. `site/gen` is a Low program that writes the pages, and Vite+ bundles them with their styles and scripts into `site/dist`, which is what Cloudflare Pages serves. The `build` workflow bootstraps the compiler, builds it for Windows, runs the vector fixtures and builds the site on every push and pull request to `main`. The `tests` workflow runs on every push and pull request to `main`. Its `tests` job bootstraps the compiler and runs `test.sh`: the `run`, `fail`, `lint` and `test` fixture suites, every `compiler/tests` program and `low test std/...`. Its `mutate` job runs only when the workflow is started by hand. It bootstraps the compiler and runs `low mutate std/... --count 20 --seed 1 --floors mutation-floors.txt`, which fails when a module's tests stop passing or its score falls below its line of `mutation-floors.txt`. The floors were measured on a machine with `git`, `ssh-keygen`, `dbus-daemon` and `python3` installed; a test that skips without one of them kills no mutant, so a machine without them scores lower. The `examples` and `browser` fixture suites run on a developer's machine. The `fuzz` workflow runs `compiler/lowfuzz` for an hour every night, or for the `time` given to a manual run, uploads the findings as the `lowfuzz-findings` artifact and opens an issue labelled `fuzz` with them when it fails. The `site` workflow builds the site and deploys `site/dist` on every push to `main`, whether or not `build` passes. It also deploys when an issue is opened, edited, closed, reopened, deleted, labelled or unlabelled, so a roadmap change reaches the site.

```sh
cd site
npm install
npm run build
npm run dev
python3 ../assets/brand/build.py
npm install --prefix ../assets/brand/video
npm run render --prefix ../assets/brand/video
```

| Path | Holds |
|---|---|
| `site/gen/` | The generator, a Low module run with `low run site/gen` from the repository root. |
| `site/content/` | The hand-written bodies of the landing page, the lsh page, the playground page and `404.html`. |
| `site/src/` | The stylesheet (Tailwind, in `style.css`), the scripts, the worker that runs programs, the fonts and the inlined marks. |
| `site/public/` | Files copied to the site root unchanged: icons, the social image and video, the web manifest, `install.sh`, `install.ps1`, `_headers` and `_redirects`. |
| `site/index.html`, `lsh.html`, `404.html`, `docs/`, `packages/`, `playground/`, `search.json` | The generator's output, ignored by git. |
| `site/public/playground.wasm` | `compiler/playground` built for `browser/wasm32`, ignored by git. |
| `site/dist/` | The bundled site, ignored by git. |

`npm run build` runs the `site` task in `site/vite.config.ts`: `low run -c release site/gen` and `low build -c release compiler/playground --target browser/wasm32 -o site/public/playground.wasm`, then `node check/highlight.mjs`, then `vp build`. The check colours every generated snippet outside a signature with `site/src/highlight.js` and fails when a class differs from the generator's, `m` aside, since the generator takes modules from the checker. Both `low` commands run the `low` on `PATH`, which is built from this tree (`low build compiler/low`) because the bootstrap release has no WebAssembly back end. `npm run dev` generates once, builds the playground module and serves the pages, reloading styles and scripts as they change. `vp build` bundles every generated page and gives each stylesheet, script, font and the search index a content-hashed name under `assets/`; `site/public/_headers` lets browsers cache `assets/` without revalidating.

The generator:

- runs `low doc std --json` once for the standard library and `low doc index --json` once for the package index, and `low names` and `low build --target browser/wasm32` once per Low snippet, several at a time. `low names` type-checks the snippet and prints every name in it with its hover text, its doc comment, its definition and the first name that refers to the same definition, so the generator needs no language server;
- renders `site/content/index.html`, `lsh.html` and `404.html` into `site/index.html`, `site/lsh.html` and `site/404.html`, wrapping each in the head, masthead, footer and scripts from `site/gen/layout.low`; the head's `og:url` and canonical link give each page the address Cloudflare Pages serves it at, without `index.html` or `.html`, since Pages redirects those; the footer links the commit `git rev-parse HEAD` names, so a deployed page shows the commit it was built from; `site/gen/pages.low` lists each page's title and description, and `{{origin}}` and `{{repository}}` in the content expand to the URLs in `site/gen/config.low`, `{{words}}` to the playground's word list attributes from `site/gen/highlight.low`, and `{{linux_size}}` and `{{windows_size}}` to the sizes in megabytes, to one decimal place, of the `low-linux-amd64` and `low-windows-amd64.exe` assets of the repository's latest release, which `site/gen/release.low` reads from the GitHub REST API as the roadmap is read and which fail the build when either asset is missing; the landing page links each asset's download with that size above the install commands; `{{examples}}` expands to the programs under `docs/examples/`, found recursively in path order and grouped by folder: each group is an `<h3>` with the title and first paragraph of the folder's `README.md`, then one collapsible entry per program with its highlighted source and a link to the file on GitHub, and a table row in the README that links the program's file name supplies the entry's description; every program is type-checked with the other snippets, with an empty file standing in for each `embed("...")` path;
- renders `docs/design.md` and `editors/README.md` into `site/docs/` with `std/markdown`, describing each page with the complete sentences of its first paragraph that fit in 200 characters, or with its title when that paragraph ends on a colon with no complete sentence before it, and linking each code span that names a heading, such as `### Strings`, to that heading, and each one that names a standard library module to its page in `site/packages/`; a heading on the same page wins, and the build fails when the span names no heading or several; a page with two or more `h2` headings lists them beside its text on a wide screen;
- renders `site/docs/roadmap.html`, the last docs page, from the issues of the repository in `site/gen/config.low` that carry the `roadmap` label (state open or closed, in ascending number order) and each issue's sub-issues, recursively, in sub-issue order. It fetches them from the GitHub REST API with `std/http`, sends `Authorization: Bearer $GITHUB_TOKEN` when `GITHUB_TOKEN` is set and makes anonymous requests otherwise, and fails the build on a network error or a response that is not 2xx. Anonymous requests share GitHub's low rate limit, so set `GITHUB_TOKEN` for repeated builds. Each issue becomes a list item that links its title to the issue, renders its body as markdown and marks a closed issue `Done`. An issue closed as not planned is left out, with its sub-issues;
- renders the standard library into `site/packages/`, one page per module, with each module's summary from the table in `docs/design.md`, its section of `docs/modules.md` and its examples, each with its expected output, above its types;
- renders every version of every package in the package index (`LOW_INDEX`, `low doc index --json`) into `site/packages/<source>/`: `index.html` lists the versions, newest first, marks a yanked version and names the newest version that is not yanked as the default; `<tag>/index.html` is a version's page, with its commit, hash, a note when it is yanked and its modules; `<tag>/<source with / as ->.html` is one module's page, built as a standard library module page is, from the version's tree in the module cache. A package's snippets are highlighted but not type-checked, and its signatures link the other modules of the version, the standard library and the modules of the version in `deps` of each package its `build.low` requires. Each item and example of a package at `github.com` links its file, at the version's commit and below the version's `dir`, as a standard library item links its file on `main`. `site/packages/index.html` lists the packages after the standard library modules, and `search.json` has one entry for each package and for each module of its default version, none for a version that is not the default. An unset, absent or empty index adds nothing, so the site builds without one. The `site-build` action, which the `site` workflow and the `site` job of `build` share, clones the public repository that the repository variable `LOW_INDEX_REPOSITORY` names as `owner/name` and exports `LOW_INDEX` and `LOW_CACHE` for the build; with the variable unset it builds without packages. It runs `low test site/gen` first, which checks the page generation against modules written in the test, without the network;
- highlights every Low snippet, including the examples in std doc comments and `examples` directories, with hover text and references from `low names`, and links each name to its definition: a declaration in the same snippet, an item in `site/packages/`, or the builtin's entry in the `## Builtins` chapter of `docs/design.md`;
- writes `site/public/packages/<module with / as ->.md` for every standard library module, cut from the Markdown that `low doc std` prints, and `index.md`, which lists the modules with their descriptions. `site/public/_worker.js` runs on the paths in `site/public/_routes.json`, which are the package pages. It answers a `GET` or `HEAD` with the Markdown file of the page when the `Accept` header does not name `text/html` and the user agent is not a crawler or a link preview, so `curl https://low.simoncurtis.dev/packages/std-sql-sqlite` prints Markdown and a browser gets the HTML page. A path that ends in `.md` is Markdown for every client, and a page without a Markdown file, such as an indexed package's, is HTML for every client;
- writes `site/search.json` as it renders: one entry per page with its title, section, description and opening text, and one per item on it. A docs or overview item is an `h2` to `h4` heading with its anchor and the text up to the next heading; a package item is a type, method, constant, function or example from `low doc std --json`, with its kind, a name qualified by the module or receiver (`msgpack.encode`, `Stream.read_all`), its signature and its doc text.

Every page carries a search palette, opened from the masthead's `Search` button, Ctrl K, ⌘ K or `/`. `site/src/search.js` fetches the index in the background when the pointer or focus reaches the button, or when the palette opens, and groups matches by page. Every query word must match. A word matched whole or at its start counts more than one matched inside a word, and a match in a name or title counts more than one in a description, a signature or the text, which counts more the more often it occurs. A name that equals or starts with the query ranks above the rest, and a page ranks by its own score or its best item, whichever is higher.

Every page opens in the dark theme, the `on-ink` palette of `site/src/style.css`, whatever the reader's system prefers. The masthead's theme button switches to the `on-paper` palette and back. `site/src/theme.js` sets `data-theme="light"` on `<html>`, keeps the choice in `localStorage` under `theme`, follows a change made in another tab and sets `theme-color` to the page's colour. A script inline in each page's head applies a stored choice before the stylesheet loads, so a page never paints in the other theme first. Code blocks and the playground stay on ink in both themes, and the `light` variant in `style.css` styles what differs in the light theme.

The landing page and `404.html` open with the brand mark at the size of the window: `.monogram` in `site/src/style.css` draws its upright down the left edge and its foot, which holds the install commands, across the bottom, in the opposite palette to the page. `--post` is the width of the upright and `--gap` the cut between the two, and every page starts its text at their sum, with section names and sidebars in the column under the upright. The footer is the foot alone. Text and headings are IBM Plex Sans, and colour appears only in code.

`build.py` regenerates the icons, social images and web manifest in `site/public/` and the mark in `site/src/` from the brand mark. It needs `rsvg-convert`, `magick`, `fc-match` and `woff2_decompress`, and sets text in the IBM Plex Sans from `site/src/fonts/`.

`assets/brand/video/` renders `site/public/og-video.mp4`, the 16.2-second 1200×630 video that the landing page plays in its "Inside the compiler" section through `site/src/film.js`, which plays it while it is on screen and shows the controls instead when the reader prefers reduced motion. Every page but `404.html` names it in `og:video` with `og:type` `video.other`, which Discord needs before it plays a linked video, and `og-image.png` is the still for platforms that do not play it; X shows the still, since its player card needs an approved domain. `render.mjs` compiles `hello.low` with `low` and hands the scene its source, `low ir` output, `fn_main` from `low asm`, the binary's size and its first 48 bytes. `scene.js` is a three.js scene that follows a spark through the compiler's stages on that program: the source is typed out as code, its tokens are outlined, become the nodes of the syntax tree, named as `compiler/ast` names them, take their types, fold into the SSA, give way to the assembly, and the ELF header's bytes become cubes that build the mark from `site/src/mark.svg`, beside which the name, the headline from `site/content/index.html` and the address from `site/gen/config.low` come in. The ink, paper and `on-ink` syntax colours come from `site/src/style.css` and the fonts from `site/src/fonts/`. Each frame is a function of its time alone. `render.mjs` serves the repository on loopback, opens the scene in headless Chromium with SwiftShader, draws each frame at twice the size and pipes it to `ffmpeg`, which scales it down and encodes H.264 tagged BT.709 with the index at the front. It uses the `low` that `LOW` names or the one on `PATH`, finds `chromium`, `chromium-browser`, `google-chrome-stable` or `google-chrome` on `PATH` unless `CHROMIUM` names a browser, and needs `ffmpeg`. `--draft` renders at the target size and 15 frames a second, `--crf` sets the quality (26 by default), `--still 1.5,6` writes those moments as PNG files instead of a video, and a path argument names the output file, which `--still` requires.

### Running in the browser

A snippet that has a `main` (declared, or made from its loose statements), embeds no file and builds for `browser/wasm32` is runnable: the generator wraps its block in `<div class="runnable" data-program="...">`, with the assembled program text, hidden lines included, in the attribute. A page with such a block loads `site/src/run.js`, which adds a Run button, a Stop button and an output pane to each. The generator prints the runnable count, and the counts of snippets without a `main` or with embedded files and of snippets the browser build rejects, such as those that import an operating system module.

`site/src/run.js` fetches and compiles `playground.wasm` on the first Run, with `WebAssembly.compileStreaming`, and keeps the compiled module. Each Run starts a module Web Worker, `site/src/run-worker.js`, and posts it the module and the program. The worker runs the module with `run` from `compiler/wasm/host.mjs`, giving it the program on standard input, collects the WebAssembly module it writes to standard output and runs that with no standard input. Output of both stages, standard output and standard error in arrival order, goes back to the page, which shows it in the pane with standard error styled apart and a note for a non-zero exit status. Stop terminates the worker. Programs that use green threads need `WebAssembly.Suspending`, which Chrome and Edge have and Firefox has from 153; without it the run reports the panic `host.mjs` prints.

`/playground/` is a page of `site/content/playground/index.html` with a `<textarea>` editor, Run, Stop, a Share button and the same pane. `site/src/editor.js` handles the editing: Tab and Shift Tab indent and outdent the line or selected lines by four spaces, Escape lets the next Tab leave the editor, Enter keeps the line's indent and opens a block after `{`, `(` or `[`, and Backspace in leading spaces removes one level. Edits go through `execCommand("insertText")` and `execCommand("delete")`, so one undo reverts each, and the editor leaves an IME composition alone, indenting after an Enter that ends one. On a touch screen (`pointer: coarse`) the editor text is 16px so iOS does not zoom and the resize grip is gone; brackets and quotes pair, a typed closer steps over a closer the editor inserted, Backspace between such a pair removes both, and curly quotes from the keyboard become straight ones. `site/src/keys.js` shows a key bar while the editor has focus: a scrolling strip of Tab, the paired symbols, up, down, Undo, left, right and the other symbols a phone keyboard hides, then Run and Hide keyboard at the right. Holding an arrow repeats it, up and down keep the column across short lines, every move and Undo scrolls the caret into view, and the bar's Run is disabled while a program runs. The bar sits on the keyboard through `visualViewport`, placed once per frame and scaled back to size under pinch zoom, keeps focus in the editor, pads the page by the height the keyboard and the bar cover and shrinks the editor to the space above the bar, following the caret only when it was in view, and fills the space below itself so a translucent browser bar over the keyboard shows no page text. Ctrl or ⌘ Enter runs. Run scrolls the output into view, and each `main.low:line:column` in a compile error is a button that puts the caret there, the column counted in bytes as the compiler reports it. `site/src/program.js` keeps the program: an unlinked program is saved to `localStorage` as it is edited, at once when the page is hidden, and restored on the next visit. Share writes the program to the URL fragment as base64url of its `deflate-raw` compression (`CompressionStream`), opens the share sheet on a touch screen and copies the address elsewhere, and from then on the program is linked. An address with a fragment restores the program from it and leaves the saved one untouched, even when it opens in the middle of an edit. Edits to a linked program rewrite the fragment, so a reload keeps them, and a copy in `sessionStorage` keyed by the fragment covers leaving the page before the rewrite finishes.

`site/src/highlight.js` colours the playground program as `site/gen/highlight.low` colours snippets, with the same tokens, word rules and classes, from the keyword, contextual keyword, type and constant lists the generator writes into the page in place of `{{words}}`. It repaints a layer under the textarea on every edit and every restored program, and moves it with the textarea's scroll. The textarea paints above the layer, and its own text turns transparent only once the layer has painted; in forced colours the layer is hidden and the textarea text shows.

### Checked snippets

`low names` checks each Low snippet as a program: every `low` fence in the docs and in a std doc comment, and every `data-lang="low"` block in `site/content/`. Declarations and loose statements stay at the top level, where the statements form `main` as `### Top-level statements` describes; in a snippet that declares `fn main` the statements go inside `fn snippet()`. `///` lines stay with the declaration below them. A `...` standing for elided code checks as a diverging loop. A std example that does not import its own module checks with that import added. The build lists every snippet that fails to check and then fails. It fails when a prefix in `site/content/categories.txt` names no module, and when a std module has no category.

HTML comments directly above a `low` fence in `docs/design.md` or `editors/README.md` supply context readers do not see. Blocks in `site/content/` do not read them.

- `<!-- prelude` holds Low code placed before the snippet. If its last line opens a function, such as `fn main() ! ParseError {`, that line wraps the statements instead of `fn main()`.
- `<!-- prelude path/file.low` writes a file beside the snippet, for imported modules or embedded assets.

## License

[MIT](LICENSE)
