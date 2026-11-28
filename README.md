# codescan

[![build](https://github.com/pmarreck/codescan/actions/workflows/build.yml/badge.svg?branch=yolo)](https://github.com/pmarreck/codescan/actions/workflows/build.yml)
[![Mechatron Prime CI](https://img.shields.io/endpoint?url=https%3A%2F%2Fthelio-nixos.tail66c90.ts.net%2Fbadges%2Fcodescan.json&style=for-the-badge)](https://thelio-nixos.tail66c90.ts.net/mechatron-prime/)

Semantic code search for local repositories.

- Zig CLI + HTTP API + MCP server
- Embedding providers: Ollama and OpenAI-compatible (oMLX, LiteLLM, vLLM);
  interactive setup recommends `jina-code-embeddings:1.5b`
- sqlite-vec vector storage
- Hybrid search (vector + lexical)
- Symbol extraction: Zig, C/C++, TypeScript/JavaScript, Rust, Elixir, Bash,
  Lua, Nix, Nim, Lean, Idris, Haskell, Go, Ruby, Erlang, OCaml, Swift,
  LLVM IR, Clojure, Assembly, Fish, Nushell, PowerShell, Tcl, Oil, F#,
  Elm, Gleam, Scheme, Racket, Common Lisp, Standard ML, WAT, and Roc
- LSP (references, rename): available where a language server is configured;
  run `codescan help lsp` for the current adapter list
- Markdown/text/log indexing with semantic chunking

## Install

### With Nix

```bash
# Run directly without installing
nix run github:pmarreck/codescan -- search "your query"

# Install to your profile
nix profile install github:pmarreck/codescan
```

### Pre-built binaries (no Nix required)

Pre-built binaries for Linux (x86_64, arm64), macOS (arm64), and Windows
(x86_64, arm64) are available as artifacts from the latest CI build:

**[Download from GitHub Actions](https://github.com/pmarreck/codescan/actions/workflows/build.yml?query=branch%3Ayolo+is%3Asuccess)**

1. Click the most recent successful run
2. Scroll to the **Artifacts** section at the bottom
3. Download the archive for your platform
4. Extract the complete package and run `bin/codescan` (`bin/codescan.exe` on Windows), keeping its product tree together

The flat command at the package root remains available for compatibility with
the current self-contained CLI. Windows packages contain ordinary copies, not
Nix-store links, and running them requires neither Nix nor Bash.

> Note: GitHub requires you to be signed in to download workflow artifacts.

CI publishes archives for all five declared targets using canonical platform
names (`linux-amd64`, `linux-arm64`, `macos-arm64`, `mswin-amd64`, and
`mswin-arm64`). Windows ZIPs are cross-built on Linux. A separate native workflow
extracts the complete ZIP into a path with spaces and checks its actual PE CPU
and direct command execution on matching Windows x64 and ARM64 hosts.

### Build from source

```bash
./build
```

Source builds require Nix. The flake pins and fetches every external grammar,
including its generated C parser/scanner inputs, before Zig enters the
sandboxed build. This is deliberate: there is one reproducible dependency
contract rather than an undocumented collection of host packages. Pre-built
binaries remain self-contained and do not require Nix at runtime.

The Tree-sitter Go parser comes from the hash-pinned
[v0.25.0 release](https://github.com/tree-sitter/tree-sitter-go/releases/tag/v0.25.0).
Source checks preserve the existing generated parser, metadata, and headers
byte for byte, and retain the upstream license before compilation.

The Tree-sitter Ruby parser and scanner likewise come from the hash-pinned
[v0.23.1 release](https://github.com/tree-sitter/tree-sitter-ruby/releases/tag/v0.23.1).
Eight source/license identities preserve the existing ABI-14 grammar byte for
byte, without a generator or Zig toolchain upgrade.

The Assembly parser is pinned to upstream
[revision 839741fe](https://github.com/RubixDev/tree-sitter-asm/tree/839741fef4dab5128952334624905c82b40c7133).
An explicit, no-fuzz patch retains the existing allocator declarations and
MSVC warning-stack handling. Seven source/license identities preserve the
previous source bytes and ABI 14 before compilation.

The LLVM parser comes from hash-pinned upstream
[revision 2914786a](https://github.com/benwilliamgraham/tree-sitter-llvm/tree/2914786ae6774d4c4e25a230f4afe16aa68fe1c1).
Seven source/license identities preserve the existing ABI-15 parser, metadata,
headers, optimization pragmas, and license byte for byte, without regeneration.

`./build --debug` selects the Nix debug package; `./build --test` prepares
compiled unit tests and fixture tools without publishing a CLI. `./build --all`
(or `--all-platforms` / `--all-plats`) builds the five declared release targets through Nix,
retains them under `.nix-out/<PF>/[<VARIANT>/]ReleaseFast`, and restores the
native CLI last. It replaces the former `build_all` script. Implementation scope
(`--all-impls` / `--all-implementations`) is independent; with Zig as the sole
implementation, it selects the same implementation as the default. Scope flags
are order-independent and repeatable. All-platform builds are ReleaseFast-only;
debug/test products are native-only. There is no direct compiler fallback.

Native release/debug builds also retain their complete Nix products under
`.nix-out/<PF>/[<VARIANT>/]<profile>` (`ReleaseFast` or `Debug`), so profiles and
foreign products coexist. Legacy `zig-out/bin/codescan` publication remains in
place for compatibility. Nix-host builds also publish direct relative command
links in `bin/<PF>/`, selecting the requested native profile or all five release
products. Foreign Windows links use `codescan.exe`; they are not portable
distribution copies. Unrecognized public commands are preserved and reported as
errors. Publication does not change PATH; that cutover remains separate.

Use `./run ARGS...` to build the current checkout's native release package and
execute that exact Nix output. It preserves your working directory, arguments,
stdin, and exit status without publishing a command or using a stale PATH binary.

`./test` prepares its exact CLI and test executables through Nix once, then
executes them in disposable project state. Linux uses a tested Bubblewrap
filesystem boundary with private HOME/XDG directories and a pinned tool PATH.
The host runner refuses unconfined execution on other platforms until an
equivalent boundary is qualified. Native Nix checks and release smoke tests
remain separate evidence. Live-provider tests report their exclusions explicitly.

macOS CI uses the `macos-15` ARM64 runner. Before packaging, it checks the
actual runner architecture, inspects the executable's ARM64 Mach-O header,
and runs `codescan --about`. These checks leave the pinned compiler and
dependencies unchanged.

### Optional Git integration

Codescan does not require Git and does not bundle it into the release binary.
When `git` is available and the selected root is a Git repository, Codescan
uses `git ls-files --cached --others --exclude-standard` to obtain the exact
tracked-plus-eligible-untracked file set. This both honors `.gitignore`
authoritatively and avoids traversing ignored dependency and build trees.
The working tree does not need to be clean, staged, or recently committed.

If Git is absent, the root is not a Git repository, or Git returns an error,
Codescan falls back to its native filesystem walker. Built-in and
`.codescan/config.ini` ignore rules still apply, but Git-specific ignore rules
cannot be interpreted exactly. Configure `always_include` when a deliberately
gitignored file should remain searchable.

### Extensionless scripts

Files with registered extensions such as `.sh`, `.bash`, `.lua`, and `.rb` use
their language plugin directly. Codescan also recognizes an extensionless file
as a script when all of these are true:

- it is a regular text file (NUL-containing binary files are rejected);
- at least one executable permission bit is set on platforms that provide
  executable bits; and
- its first line is a recognized shebang.

Recognized interpreters include:

- shell: `bash`, `sh`, `zsh`, `dash`, `ash`, `ksh`, `fish`, `nu`/`nushell`,
  `pwsh`/`powershell`, `tclsh`/`wish`, and `osh`/`ysh`;
- functional runtimes: `fsi`, `racket`/`raco`, Guile/Scheme variants,
  SBCL/CLISP/ECL, SML/PolyML, and Clojure/Babashka;
- existing script runtimes: Lua/LuaJIT, Ruby/IRB, Node/Node.js/Deno/Bun,
  Elixir/IEx, RunGHC/RunHaskell, Swift, Nim, Escript, OCaml, and
  Python/PyPy (including numeric versions such as `python3.13`).

Direct paths, `/usr/bin/env`, and `env -S` forms are supported. Discovery,
full indexing, incremental updates, and watcher-triggered reindexing share
this classifier.
The Bash extractor also emits a file-level module for top-level commands,
assignments, and control flow, so literals outside shell functions remain
searchable with their source-file provenance.

## Added language matrix

All grammar revisions below are immutable Nix fetches. Extensions are matched
before the executable/shebang fallback.

| Language | Extensions | Grammar/source revision | Structural extraction |
| --- | --- | --- | --- |
| Fish | `.fish` | `ram02z/tree-sitter-fish@f435b0b` | functions |
| Nushell | `.nu` | `nushell/tree-sitter-nu@d694570` | defs, externs, modules, aliases |
| PowerShell | `.ps1`, `.psm1`, `.psd1` | `wharflab/tree-sitter-powershell@afb492d` | functions, filters, classes, enums, methods |
| Tcl | `.tcl`, `.tm` | `tree-sitter-grammars/tree-sitter-tcl@8f11ac7` | procedures |
| Oil Shell | `.osh`, `.oil`, `.ysh` | vendored Tree-sitter Bash plus codescan's YSH definition scanner | Bash-compatible OSH functions and native YSH `proc`/`func` definitions |
| F# | `.fs`, `.fsi`, `.fsx` | `ionide/tree-sitter-fsharp@ac263e4` | values/functions, modules, namespaces, types, members |
| Elm | `.elm` | `elm-tooling/tree-sitter-elm@e1e8fea` | values/functions, modules, types |
| Gleam | `.gleam` | `gleam-lang/tree-sitter-gleam@cefbd68` | functions and types |
| Scheme | `.scm`, `.ss` | `6cdh/tree-sitter-scheme@c6cb7c7` | definition, syntax, record, library, and module forms |
| Racket | `.rkt`, `.rktd`, `.scrbl` | same pinned Scheme grammar | Racket definition, syntax, struct, and module forms |
| Common Lisp | `.lisp`, `.lsp`, `.cl`, `.asd` | `tree-sitter-grammars/tree-sitter-commonlisp@3232350` | functions, macros, methods, generics, classes, structs, types, variables, constants, packages |
| Standard ML | `.sml`, `.sig`, `.fun` | `MatthewFluet/tree-sitter-sml@fd4b495` | functions, values, datatypes, types, structures, signatures, functors |
| WebAssembly Text | `.wat`, `.wast` | `g-plane/tree-sitter-wat@e376947` | modules, functions, globals, memories, tables, types, and named WAST actions/assertions |
| Roc | `.roc` | `faldor20/tree-sitter-roc@2760de9` | functions, values, types, associated methods, and expectations |
| Python | `.py`, `.pyi` | `tree-sitter/tree-sitter-python@d326e4c` (v0.25.0) | functions, async functions, classes, methods, and nested definitions |

Python definitions retain multiline signatures and hierarchical names such as
`Client/fetch`. Decorators belong to the definition's source span, so replacing
a symbol removes its old decorators. Leading function/class docstrings supply
searchable documentation; adjacent `#` comments are a fallback.
Python source is parsed without executing it or requiring a Python installation.
Virtualenvs, Python caches, and `site-packages` are excluded by default.
Use `--lang python` to restrict search. Notebooks and compiled bytecode are
outside this source-file support.

Roc annotations belong to their definitions, including multiline annotations,
so symbol-directed replacement does not leave an old signature behind.
Adjacent `##` and `#` comments supply documentation. Destructuring bindings
do not receive individual named-symbol boundaries.

Roc signature queries match declared types without inference. For example,
`codescan search 'ceil : -> Dec'` finds `ceil` functions returning `Dec`,
with any parameter types. `Dec.ceil : -> Dec` restricts the associated name;
`ceil : Dec -> Dec` also checks the parameter types. Whitespace is ignored
between type tokens, while `->` and `=>` remain distinct. This searches
explicit Roc annotations, not inferred types or resolved type aliases.

Zig accepts the same form: `ceil : -> f64` finds declarations returning `f64`,
while `ceil : f64 -> f64` also checks the input types. Native signature queries
work too: `fn ceil(...) f64` leaves inputs unspecified, `fn ceil() f64` requires
zero inputs, and `fn ceil(value: f64) f64` checks the input type but not its name.
Qualified shared names such as `Math.ceil` restrict the indexed name path.
Nested type expressions, pointer/slice qualifiers, and error/optional returns
retain their token boundaries. ABI/alignment attributes and outer parameter names
are not type constraints. These are declared-type lookups without inference,
alias resolution, or generic unification. Nesting beyond 64 delimiters is
rejected, and existing language/path/kind filters still apply.

Rust also accepts `ceil : -> f64` and native `fn ceil(...) -> f64` queries.
Native `()` requires zero inputs; an omitted native return type means `()`.
Receivers count as inputs: `ceil : &Self, f64 -> f64` matches a method taking
`&self` and an `f64`, preserving `&mut` and written lifetimes. Outer parameter
names and function modifiers are ignored. Native generic bounds and `where` clauses,
when supplied, constrain their written tokens, for example
`fn identity<T: Copy>(...) -> T where T: Send`. Omitted bounds leave them open;
this does not prove traits, rename generic variables, or reorder predicates.
Parenthesize function-type inputs in the shared form so their arrows stay
inside the type: `decode : (fn(u8) -> u8) -> Result<u8, Error>`.
Use `--lang rust` to exclude matching declarations from other languages.

TypeScript accepts `ceil : -> number`, native `function ceil(...): number`,
and method-shaped `ceil(value: number): number` queries. Inputs omitted with
`...` remain open; native `()` requires zero declared inputs. Only written
return annotations match: a body returning a number without an annotation is
not inferred. Shared input types ignore parameter names and optional/rest
markers; native lists also constrain required, optional, and rest shape, with
defaulted inputs treated as optional. Explicit native generic bounds compare
written tokens. Nested generic/callback types and literal return types retain
their token boundaries; modifiers and outer parameter names are ignored.
This covers indexed function/method declarations, not an expanded extractor
for arrow-valued variables. Shared queries can match multiple languages with
the same written type names; distinctive Zig/Rust/TypeScript native forms stay
language-specific. Use `--lang` for one language rather than the shared match set.

Full indexing (`codescan init` and `codescan index`) prepares files in parallel,
using up to eight CPU workers by default. Incremental preparation in
`codescan update` and watcher events is still sequential.
`CODESCAN_INDEX_WORKERS=1` selects one preparation worker; values
from 1 through 64 override the default. Each worker holds at most one prepared
file ahead of the ordered writer. SQLite writes and embedding requests remain
serialized, so inference-server throughput can still limit total indexing speed.

A Linux x86_64 ReleaseFast comparison on 2026-10-11 used 128 Roc files with
64 annotated functions each (8,192 symbols, about 16 KB per file). The serial
baseline had the same Roc grammar and extractor. Both ran lexical-only initial
indexing, including process startup, discovery, and SQLite writes. Mean times
from three fresh processes after one warmup process were:

| CPU allocation | Serial wall | Parallel wall | Serial CPU | Parallel CPU |
| --- | ---: | ---: | ---: | ---: |
| 1 CPU | 1,480 ms | 1,546 ms | 1,460 ms | 1,525 ms |
| 12 CPUs, up to 8 workers | 1,472 ms | 789 ms | 1,459 ms | 1,939 ms |

Linux affinity constrained the allocations; wall time used `CLOCK_MONOTONIC`
and CPU time used `wait4` user plus system time across child threads. The
16/32/64/128-file sweep retained raw samples in external measurement history.
Complete symbol rows matched in both directions, and file metadata matched.
The work check rejected a fixture with a missing file. These are workload-specific
observations, not an approved historical performance gate or a semantic-index
speed claim.

WAT `;;` line comments and nested `(; ... ;)` block comments immediately
above a definition are attached to that symbol and embedded in the dedicated
comment channel. This is especially important for terse WAT: a comment-only
concept can retrieve its associated function, memory, or other named field
without displaying comments in every normal result.
WAST assertions and direct actions are additionally indexed under the export
name they invoke. Their complete balanced form is searchable, and an adjacent
WAT comment explains the behavior under test. This lets a behavioral query
retrieve names such as `help_fits_height` instead of unrelated prose elsewhere
in a repository.

Oil's OSH surface is intentionally parsed through the Bash grammar because
OSH is shell-compatible. Native YSH `proc` and `func` declarations receive
explicit structural spans; other YSH-only constructs are currently indexed as
searchable source but may not receive named-symbol boundaries.

Clojure and OCaml were already supported; their executable forms now include
Babashka/Clojure and OCaml shebangs. Scala remains outside codescan's
supported-language policy.

## Test

```bash
./test
```

## CLI/HTTP tests

```bash
nix develop -c ./tests/cli/test-cli
nix develop -c ./tests/http/test-http
```

## Integration test

```bash
# requires Ollama running with jina-code-embeddings:1.5b (or set OLLAMA_MODEL and OLLAMA_EMBEDDING_DIM)
nix develop -c ./tests/integration/test-integration
```

## CI (local, Linux only)

```bash
# requires act (https://github.com/nektos/act)
./scripts/ci-local
```

## Run (CLI)

```bash
# show or edit project config
codescan config
codescan config edit

# ReleaseFast builds are self-contained; no `nix develop` prefix needed to run.
# index
codescan index --root <path>

# update (full reindex)
codescan update --root <path>

# search
codescan search "hash functions" --root <path> --min-score 0.2
# all relevant results, only with interactive terminal input and output
codescan search "hash functions" --all
# Piped/redirected output and MCP remain bounded; request an explicit count.
codescan search "hash functions" --top 27 --json
# default verb is search
codescan "hash functions" --root <path>
# show doc comments in human output
codescan search "hash functions" --root <path> --show-comments
# comment-only search (doc comments only)
codescan search "hash functions" --root <path> --comments
# lexical identifier lookup matches camelCase and snake_case names/signatures
codescan search "parseHttpResponse" --mode lexical
codescan search "parse_http_response" --mode lexical
# include markdown/README when using default search scope
codescan search "design doc" --include-docs
# only markdown/README results
codescan search "design doc" --docs
# unified scope selector
codescan search "design doc" --scope docs
codescan search "hash functions" --scope comments
# restrict by extension/type/language
codescan search "checksum" --ext md,zig
codescan search "checksum" --type code,doc
codescan search "checksum" --lang zig

# filter by symbol kind (fn, struct, enum, const, var, test, mod, type, macro, ...)
codescan search "config" --kind struct
codescan search "init" --kind fn
codescan search "config" --kind const,var
# meta-kinds: declaration (const+var), definition (any defined symbol)
codescan search "config" --kind declaration
codescan search --kind definition --top 20

# browse mode: list symbols by kind without a text query
codescan search --kind fn --top 10
codescan search --kind struct

# filter by file path (glob) or exact file
codescan search "init" --path "src/storage*"
codescan search "hash" --file src/hash.zig

# regex search (PCRE2) with context lines
codescan search "pub fn \w+Init" --regex --context 5
codescan search "TODO|FIXME|HACK" --regex --top 20
codescan search "defer.*free" --regex --path "src/*.zig"
codescan search "fixme|todo" --regex -i  # case-insensitive
codescan search "computeHash" --regex --include-body  # show full symbol body containing match

# show uncommitted changes with hashlines (for safe editing from diff output)
codescan diff
codescan diff --staged

# index node_modules too
codescan index --include-node-modules

# show index and watcher status
codescan status
codescan status --json

# focused command help
codescan help search
codescan search --help

# stdin JSON request mode (auto-routed to CLI args, always emits JSON)
printf '{"action":"search","query":"checksum","mode":"lexical","db":".codescan/index.sqlite3"}\n' | codescan --json
```

If `--root` is omitted, `codescan` searches upward from the current directory for a `.codescan/`
directory and uses that as the root (otherwise it falls back to the current directory).

### Fresh searches and opt-in watchers

`codescan init` starts a background watcher after indexing succeeds and reports
its PID. Startup failures are reported on stderr without discarding the index.
If the embedding server is unavailable, initialization can still build a
lexical-only index, but the watcher cannot start until the server is available.

`codescan index` and `codescan update` never start a background process. Before
an indexed search, codescan checks for a live project watcher:

- with a watcher, search uses the continuously maintained index immediately;
- without one, search silently performs the same incremental reconciliation as
  `codescan update` (new, modified, deleted, interrupted, and model-mismatched
  data) before reading results;
- if reconciliation fails but an existing index is usable, search warns once
  and returns lexical results from that potentially stale index; with no usable
  index, search fails rather than presenting incomplete data as current.

The search mode controls the reconciliation work explicitly. Hybrid/vector
search waits for changed symbols to receive fresh embeddings before searching.
`--lexical-only` is an alias for `--mode lexical`; it and `--regex` reconcile
lexical data without contacting the embedding service. As elsewhere in the CLI,
later conflicting arguments win:

```bash
codescan search "transaction boundary" --lexical-only
codescan search 'BEGIN|COMMIT' --regex
codescan search "transaction boundary" --lexical-only --mode hybrid  # semantic
```

JSON, HTTP, and MCP search results report `freshness`, `update_seconds`,
`watcher_recommended`, and `watcher_help`. If an on-demand update takes more
than one second in an active Git repository (latest commit within seven days,
or more than two changed/untracked paths), human output recommends an explicit
watcher. Old repositories remain quiet during one-off archaeological searches.

Use `watch start` to enable a watcher for an existing index, or `watch stop`
to return to on-demand updates:

```bash
cd ~/Code/my-active-project
codescan watch start
codescan watch status

# Restart after changing .codescan/config.ini
codescan watch restart

# Return to on-demand updates
codescan watch stop
```

No Watchman installation is required. On macOS, codescan uses FSEvents. On
Linux it uses fanotify when available and permitted. Windows, unsupported
native backends, and native initialization failures fall back to polling with
the configured `--interval` (default 2000 ms). All platforms use the same
`codescan watch start|status|restart|stop` commands.

After each successful full, incremental, or single-file index commit, codescan
touches the empty file `.codescan/last_index_datetime`. Its filesystem mtime is
the canonical last-success timestamp used by watcher lifecycle tooling. Failed
or interrupted indexing leaves the previous timestamp unchanged.

Search defaults to all supported code languages and Dirtree annotations;
explicit filters or a configured primary language can narrow that scope.
Multi-word queries use OR semantics by default in lexical/hybrid search: results matching any term surface, with BM25 ranking results matching all terms higher.
`--include-docs` adds markdown/README; `--docs`/`--only-docs` restricts results to markdown/README only.
`--comments`/`--only-comments` restricts results to doc comments.
`--scope <code|docs|comments|all>` is a unified alias for common filter combinations.

Search scores rank hits for one query and configuration; they are not probabilities
and are not directly comparable across weighted-sum, RRF, lexical, and vector modes.
Each hit therefore also reports an evidence label:

- `strong`: substantial lexical evidence or a close vector match
- `corroborated`: weaker lexical and vector signals agree
- `weak`: only one weak signal is present

Codescan retains weak hits for recall. If every hit is weak—or weak top hits precede
stronger evidence—it prints a confidence note to stderr rather than suppressing
results. Lexical hits also report their matched indexed fields (`name`, `signature`,
`comment`, `body`, and/or `path`). An attached comment can legitimately make a
result relevant even when the comment itself is hidden; use `--show-comments` to
display it. JSON, HTTP, and MCP search output expose the same `confidence`,
`evidence`, and `lexical_sources` data for agents.

Single-identifier lookups include camelCase/snake_case alternatives in name,
signature, and frontmatter-description evidence. Comment, body, path, and
frontmatter-tag evidence retain literal-query matching.

### Dirtree path descriptions

Codescan indexes the `annotate=[...]` blocks in files named exactly
`.dirtree-state`, including nested state files. Normal discovery and ignore
rules apply. Plain searches can find these annotations alongside code without
including other documentation. Use `--lang dirtree` to search only annotations
or `--type code` to exclude them.

An annotation result's `name` is the described repository-relative path,
resolved from the directory containing the state file. Its `file_path` and
line range identify the annotation itself, and its `signature` shows the path
and description. The target is a navigation hint, not a verified file or a code
declaration. Annotations from different state files are indexed separately;
within one file the last entry for a path wins, and an empty description clears
it. Absolute paths, parent traversals, and unfinished blocks are skipped.

Run `codescan update` to add this metadata to an existing index. No full
reindex is needed.

### Markdown frontmatter

Markdown files beginning at byte zero with a complete `---` YAML fence receive
one dedicated `frontmatter` search symbol in addition to their normal heading
sections. Codescan currently recognizes the memory-oriented fields:

```yaml
---
description: "Git-backed Nix flakes exclude untracked inputs."
tags: [nix, flakes, untracked-files]
---
```

Standard block-list tags are also normalized:

```yaml
tags:
  - type/cheatsheet
  - area/dev-tools
```

The description and normalized tag values are embedded together as a compact
metadata-only chunk; `datetime` and other fields are not given semantic weight.
Empty or whitespace-only metadata is never sent to the embedding provider.
Frontmatter is removed from the ordinary Markdown section stream, so metadata
is neither duplicated into every heading nor confused with body prose.
Lexical description/tag hits receive a deliberate ranking boost over ordinary
Markdown body matches and report `frontmatter-description` or
`frontmatter-tags` provenance. An unfinished fence is treated as ordinary
Markdown so a partially written file remains searchable rather than silently
losing content. This applies to any Markdown file, including Peter's
`.frontmatter.md` convention; no general YAML parser or extra dependency is
required.

Index/update defaults to code + docs unless `--type`/`index_type` is set.
Built-in ignores: `.git/`, `.codescan/`, `.codescan-fixtures/`, `deps/`, `node_modules/` (opt-in), `.zig-cache/`, `zig-cache/`, `.zig-out/`, `zig-out/` (see PROJECT_STATE for full list).

Human output uses ANSI colors by default; set `NO_COLOR=1` to disable.
Interactive index/update shows a compact per-file progress counter on stderr (TTY only).
Pass `--no-progress` to suppress discovery and per-file progress; a later
`--progress` restores normal automatic TTY progress. Final summaries, delayed
model-loading notices, warnings, and errors remain visible.
Set `DEBUG=1` to emit verbose indexing progress to stderr.

## Run (HTTP)

```bash
codescan serve --root <path> --http-host 127.0.0.1 --http-port 8123
```

Endpoints:

| Endpoint | Method | Description |
|----------|--------|-------------|
| `/health` | GET | Health check |
| `/help` | GET | List all endpoints |
| `/search` | POST | Semantic code search (`/query` is an alias) |
| `/index` | POST | Index/reindex repository |
| `/symbols` | POST | List or find symbols (`/find-symbol` is an alias) |
| `/replace-symbol` | POST | Replace a symbol's body |
| `/insert-after` | POST | Insert code after a symbol |
| `/insert-before` | POST | Insert code before a symbol |
| `/replace-lines` | POST | Replace hashline-validated line range |
| `/insert-at` | POST | Insert after hashline-validated line |
| `/replace-content` | POST | Find/replace text or regex |
| `/references` | POST | Find references via LSP |
| `/rename` | POST | Rename symbol via LSP |
| `/status` | GET | Index and watcher status |

```bash
# examples
curl -s localhost:8123/symbols -d '{"file":"src/main.zig"}'
curl -s localhost:8123/symbols -d '{"file":"src/main.zig","pattern":"runSearch","include_body":true}'
curl -s localhost:8123/symbols -d '{"file":["src/main.zig","src/cli.zig"],"pattern":"parse"}'
curl -s localhost:8123/symbols -d '{"pattern":"init"}'
curl -s localhost:8123/replace-content -d '{"file":"src/lib.zig","needle":"old","body":"new","all":true}'
```

## Run (MCP)

codescan includes an [MCP](https://modelcontextprotocol.io/) server for direct LLM tool integration.
It communicates via JSON-RPC 2.0 over stdio (newline-delimited).

```bash
codescan mcp-serve --root <path>
```

### Claude Desktop / Claude Code configuration

Add to your MCP settings:

```json
{
  "mcpServers": {
    "codescan": {
      "command": "/path/to/codescan",
      "args": ["mcp-serve", "--root", "/path/to/your/project"]
    }
  }
}
```

### Codex CLI / Codex Desktop configuration

Use an absolute binary path so startup does not depend on `PATH`:

```bash
codex mcp remove codescan
codex mcp add codescan -- /path/to/codescan mcp-serve --root /path/to/your/project
codex mcp get codescan
```

If you prefer `command = "codescan"` in `~/.codex/config.toml`, ensure the app's
launch environment includes the directory that contains `codescan`.

### MCP troubleshooting

- `MCP startup failed: No such file or directory (os error 2)` usually means the MCP command could not be resolved.
- Fix: configure an absolute binary path (recommended), or fix `PATH` for the app launch environment.
- Verify with `codex mcp list` / `codex mcp get codescan`.

### Available MCP tools

| Tool | Description |
|------|-------------|
| `search` | Semantic code search (`query` is an alias). Params: `query`, `kind`, `path`, `file`, `lang`, `top` |
| `index` | Index/reindex repository |
| `symbols` | List or find symbols (optional `file`, `pattern`, `include_body`) |
| `replace_symbol` | Replace a symbol's body |
| `insert_after` | Insert code after a symbol |
| `insert_before` | Insert code before a symbol |
| `replace_lines` | Replace hashline-validated line range |
| `insert_at` | Insert after hashline-validated line |
| `replace_content` | Find/replace text or regex |
| `references` | Find references via LSP |
| `rename` | Rename symbol via LSP |
| `config` | Show configuration |
| `status` | Index and watcher status |
| `setup-model` | Show model installation instructions |

## Semantic Editing

codescan provides structural editing commands for AI agents and scripts.
All editing commands read replacement text from stdin.

### Hashlines

Every codescan command that outputs source lines annotates them with a 3-character
base-62 content-chain hash:

```
44:k7m|fn init(self: *Self) void {
45:r2p|    self.count = 0;
46:a9x|    self.buffer = undefined;
47:3bw|    self.ready = false;
48:npq|}
```

Each hash incorporates the previous line's hash, forming a chain. If any line above
changes, all subsequent hashes cascade — so a stale `line:hash` reference is always
detected. This lets AI agents and scripts target exact line ranges without the silent
corruption risk of bare line numbers.

### Content-based editing
```bash
echo 'new_name' | codescan replace-content 'old_name' --file src/lib.zig
echo 'v2'       | codescan replace-content 'v1' --file src/lib.zig --all
echo 'new impl' | codescan replace-content 'fn old\(.*?\)' --file src/lib.zig --regex
```

### Symbol-based editing

`codescan symbols [pattern] --depth N` limits child metadata, not name lookup.
Depth 0 still finds a deeply nested match; depth 1 includes its immediate
children. Without a pattern, depth starts at each file's top-level declarations.
Omitting the option preserves full unfiltered listings and match-only filtered
output. JSON and human output use the same limit. `--include-body` still returns
the complete matched source and unchanged hashes. MCP's `symbols` tool accepts
the corresponding nonnegative integer `depth` argument.

```bash
echo 'new body' | codescan replace-symbol MyStruct/init --file src/lib.zig
echo 'new code' | codescan insert-after MyStruct --file src/lib.zig
echo 'new code' | codescan insert-before MyStruct --file src/lib.zig
```

### Line-based editing (hashline-validated)
```bash
echo 'replacement' | codescan replace-lines --file src/lib.zig --from 45:r2p --to 47:3bw
echo 'new code'    | codescan insert-at 42:abc --file src/lib.zig
```

### LSP operations
```bash
codescan references MyFunc --file src/lib.zig
codescan rename MyFunc --file src/lib.zig --to newName [--dry-run]
```

## Config

Provider settings belong in the user-wide configuration:
`$XDG_CONFIG_HOME/codescan/config.ini`, or `~/.config/codescan/config.ini` when
`XDG_CONFIG_HOME` is unset (`USERPROFILE` supplies the home directory on Windows
when `HOME` is absent). For example:

```ini
embedding_url=http://inference.example:8000
embedding_api=openai
embedding_model=your-embedding-model
embedding_dim=1536
embedding_api_key=${EMBEDDING_API_KEY}
```

Precedence, lowest to highest: built-in defaults, user configuration,
environment, project configuration, explicit CLI flags. The environment variables
are `CODESCAN_EMBEDDING_URL`, `CODESCAN_EMBEDDING_MODEL`,
`CODESCAN_EMBEDDING_API` (`ollama` or `openai`), `CODESCAN_EMBEDDING_DIM`, and
`CODESCAN_EMBEDDING_API_KEY`. Legacy aliases `OLLAMA_URL`, `OLLAMA_MODEL`,
`OLLAMA_EMBEDDING_DIM`, and `CODESCAN_EMBEDDING_SERVER_API_KEY` remain accepted;
nonempty canonical variables take precedence over aliases. Explicit project
values override environment defaults, including credentials.

New project configs do not copy provider identity. `codescan init` saves
validated defaults in the user config unless the project already has explicit
provider overrides. An explicitly configured provider is not replaced with a
different host when unavailable. Restart existing MCP servers and watchers after
changing their environment or upgrading older servers. Current MCP servers reload
user and project configuration before each tool call; watchers retain their
startup settings and need restarting after configuration changes.

Create `<root>/.codescan/config.ini` for project-specific settings or intentional
provider overrides. Legacy `.codescan/config` files remain supported. Example:

```
# output=json|human
output=human

# search tuning
search_mode=hybrid
weight_vector=0.7
weight_lexical=0.3
min_score=0.0
max_file_size=2097152
include_docs=false
docs_only=false
comments_only=false
include_node_modules=false
primary_lang=zig
index_ext=zig,md
index_type=code,doc
search_ext=zig
search_type=code
search_lang=zig

# ignores
ignore=**/.git/**, **/.codescan/**
ignore.zig=**/.zig-cache/**,**/zig-out/**
```

Optional language-specific weight overrides live in `<root>/.codescan/weights.toml`:

```toml
[default]
weight_vector = 0.7
weight_lexical = 0.3
weight_symbol_kind = 0.0
weight_symbol_visibility = 0.0
weight_symbol_scope = 0.0
weight_symbol_arity = 0.0

[zig]
weight_vector = 0.55
weight_lexical = 0.45
weight_symbol_kind = 0.15
weight_symbol_visibility = 0.10
```

When both are present:
- explicit CLI/HTTP weights win
- otherwise `weights.toml` applies
- otherwise `.codescan/config` global `weight_*` applies

Metadata weights apply when the query includes metadata cues such as `function`, `public`, `top-level`, or `arity 2`.

## Model Setup

`codescan init` detects Ollama and recommends `jina-code-embeddings:1.5b`
(1536 dimensions, 32K context, code-specific training). If it is installed,
press Enter to select it. Otherwise, init links to the pooling-metadata setup
below and accepts the name of another installed embedding model.

Codescan sends a real embedding request before it saves shared provider defaults
or an explicit project override. A language or completion model that cannot
produce embeddings is rejected and the prompt continues. The old `bge-large`
value remains only as a backward-compatible fallback before interactive setup
has selected a model.

**Ollama caveat:** the upstream Jina GGUF currently lacks the `qwen2.pooling_type`
metadata Ollama uses to recognize embedding-only models. A raw `ollama pull` is
therefore classified as completion-only and `/api/embed` rejects it. See
[local Jina through Ollama](docs/jina-code-embeddings-ollama.md) for the verified
last-token-pooling import and acceptance check. Until the CLI help moves into the
i18n string registry, this README caveat supersedes its raw-pull instruction.

### Set up Jina locally through Ollama

This procedure keeps the multi-gigabyte conversion in RAM, verifies the official
Jina artifact, adds the required last-token pooling metadata without changing the
model tensors, and imports the result under the stable local name
`jina-code-embeddings:1.5b`.

The temporary Python invocation uses llama.cpp's official GGUF writer because
neither Ollama's Modelfile nor its compiled utilities can currently add missing
pooling metadata. It does not add Python to codescan or the host environment.

1. Confirm `/dev/shm` has at least 4 GB free, then download the official Q8 model
   into a RAM-backed workspace:

```sh
df -h /dev/shm
jina_work="$(mktemp -d /dev/shm/jina-ollama.XXXXXX)"

curl --fail --location --output "$jina_work/jina-q8.gguf" \
  'https://huggingface.co/jinaai/jina-code-embeddings-1.5b-GGUF/resolve/main/jina-code-embeddings-1.5b-Q8_0.gguf'

printf '%s  %s\n' \
  '3a09a8817b852b5a4faaa6ebb1a5590322746d2b570b578d0b7e3b6e849062aa' \
  "$jina_work/jina-q8.gguf" | sha256sum -c -
```

2. Copy the GGUF while adding `qwen2.pooling_type=3` (`LAST`, Jina's required
   EOS pooling strategy):

```sh
nix shell --impure \
  --expr 'let pkgs = import <nixpkgs> {}; in pkgs.python3.withPackages (ps: [ps.gguf])' \
  -c python3 - \
  "$jina_work/jina-q8.gguf" \
  "$jina_work/jina-q8-last-pooling.gguf" <<'PY'
import sys
import gguf
from gguf.scripts.gguf_new_metadata import (
    MetadataDetails,
    copy_with_new_metadata,
    get_field_data,
)

source, target = sys.argv[1:]
reader = gguf.GGUFReader(source, "r")
arch = get_field_data(reader, gguf.Keys.General.ARCHITECTURE)
key = gguf.Keys.LLM.POOLING_TYPE.format(arch=arch)
if reader.get_field(key) is not None:
    raise SystemExit(f"refusing to replace existing {key}")

writer = gguf.GGUFWriter(target, arch=arch, endianess=reader.endianess)
alignment = get_field_data(reader, gguf.Keys.General.ALIGNMENT)
if alignment is not None:
    writer.data_alignment = alignment

metadata = {
    key: MetadataDetails(gguf.GGUFValueType.UINT32, 3, "= last"),
}
copy_with_new_metadata(reader, writer, metadata, [])
PY

nix shell --impure \
  --expr 'let pkgs = import <nixpkgs> {}; in pkgs.python3.withPackages (ps: [ps.gguf])' \
  -c gguf-dump "$jina_work/jina-q8-last-pooling.gguf" --no-tensors \
  | rg 'qwen2\.pooling_type = 3'
```

3. Import the patched model and prove Ollama returns 1536-dimensional vectors:

```sh
printf '%s\n' \
  "FROM $jina_work/jina-q8-last-pooling.gguf" \
  'PARAMETER num_ctx 8192' > "$jina_work/Modelfile"

ollama create jina-code-embeddings:1.5b -f "$jina_work/Modelfile"
./test_jina
```

4. Configure each project and rebuild its old-model index:

```ini
embedding_api=ollama
embedding_url=http://127.0.0.1:11434
embedding_model=jina-code-embeddings:1.5b
embedding_dim=1536
```

```sh
codescan index --root /path/to/project
```

5. Release the RAM-backed conversion files after the model is safely imported:

```sh
truncate -s 0 \
  "$jina_work/jina-q8.gguf" \
  "$jina_work/jina-q8-last-pooling.gguf"
rm-safe -r "$jina_work"
```

Do not use this host's `/tmp` for the rewrite: it resides on the spinning ZFS
mirror. Do not edit Ollama's content-addressed model blobs in place.

### OpenAI-compatible providers (oMLX, LiteLLM, vLLM)

Set `embedding_api=openai` in the user configuration along with `embedding_url` and
`embedding_api_key`. Initialization probes the configured API and URL first,
then tries the default oMLX endpoint if needed. A detected server is accepted
only after an authenticated OpenAI-compatible embedding request succeeds;
the returned dimension is then saved. Recovery instructions follow the configured
API. See `codescan setup-model` for details.

For oMLX users wanting the jina model specifically, see [jina-code-embeddings on oMLX](docs/jina-code-embeddings-omlx.md) (requires interim patches until oMLX adds native Qwen2 embedding support).

## AI Agent Integration (Optional)

codescan can replace Claude Code's built-in Read, Edit, Grep, and Glob tools with safer,
hashline-validated alternatives. This is especially valuable for multi-agent workflows
where concurrent file access can cause stale edits.

### Why use codescan's tools instead of built-in ones?

- **Optimistic concurrency**: Every `read-file` returns a 3-character version hash
  (the hashline of the last line — a content-addressed checksum of the entire file).
  Pass it back to any write tool via `--version` — if the file changed since your read,
  the edit fails cleanly instead of silently corrupting.
- **Hashline validation**: Line-level edits use content-chain hashes that detect if
  the target lines have shifted since your last read.
- **Structured search**: `codescan search --kind fn` returns semantically relevant
  results instead of raw text matches, using fewer tokens.
- **Safe deletion**: `destroy-file` moves files to the system trash (with undo support)
  instead of permanent `rm`.

### Setup: Global Claude Code Hook

Add a `PreToolUse` hook to `~/.claude/settings.json` that nudges Claude toward codescan
tools in indexed projects:

```json
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Grep|Glob|Agent|Read",
        "hooks": [
          {
            "type": "command",
            "command": "~/.claude/hooks/codescan-redirect/redirect.sh",
            "timeout": 5,
            "statusMessage": "Checking codescan availability..."
          }
        ]
      }
    ]
  }
}
```

The hook checks if `.codescan/` exists in the project and injects a context reminder to
use codescan's tools instead. It's non-blocking — the built-in tool still runs, but the
model learns to prefer codescan over time.

Add to `~/.claude/CLAUDE.md`:

```markdown
## Code Navigation: Prefer codescan

At the start of every session, run `codescan status` to check if the project is indexed
and the watcher is running. A running watcher means the index stays up to date
automatically.

When a `.codescan/` directory exists:
- Use `codescan search` / `codescan symbols` instead of Grep/Glob
- Use `codescan read-file` instead of Read (returns version hash for safe edits)
- Use `codescan replace-content --version <hash>` instead of Edit
- Use `codescan create-file` instead of Write (for new files)
- Use `codescan destroy-file` instead of rm (moves to trash)
```

### Typical safe-edit workflow

```bash
# 1. Read a file — get version hash
codescan read-file src/foo.zig --json
# → {"file":"src/foo.zig","version":"k7m","total_lines":50,...}

# 2. Edit with version check — prevents stale edits
codescan replace-content src/foo.zig "old text" --version k7m <<< "new text"
# → Replaced 1 occurrence (line 10:abc)
# → version: x9a

# 3. If another agent edited the file between steps 1 and 2:
# → error: file modified since last read (expected version k7m, current p3q) — re-read and retry
```

## Troubleshooting

### Diagnosing watcher stops

Watcher schema initialization errors leave the existing database file in place; the
watcher does not automatically delete and recreate it. Startup failures are
recorded in `.codescan/watcher-error.log`. Use `codescan doctor` to inspect the
project state before choosing a repair or reindex.

Doctor verifies inference with a real embedding request using the configured
provider, model, credentials, and vector dimension. A responding server or model
listing alone does not pass this check. Its diagnostic request has a 10-second
deadline; a timeout reports inference as unverified, not a missing model. Normal
indexing can still wait for a cold model to load.

Doctor separately compares the index's stored embedding model and vector width
with effective settings. A mismatch fails even when SQLite integrity and the
server probe pass. This check is read-only and does not rebuild or relabel the
existing index.

On POSIX systems, stop and restart wait up to five seconds to confirm process
exit. If shutdown is still pending, the command reports it and does not erase
ownership, start a replacement, or force-kill the old watcher. Retiring watchers
only remove their own PID and readiness records.

The background watcher logs its lifecycle and error events to the system log. If your watcher appears to have stopped unexpectedly, inspect recent logs with:

    codescan log --since 1h

Pass `--all` to see activity across every codescan project. Under the hood this uses `log show` on macOS and `journalctl -t codescan` on Linux, so the OS handles rotation and compression automatically.

## Notes

- SQLite vector extension is statically linked (no runtime extension loading).
- On macOS, fully static userland binaries are not supported by the OS; `libSystem` remains dynamic.

## License

MIT. See `LICENSE`.
