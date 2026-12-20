# codescan

[![build](https://github.com/pmarreck/codescan/actions/workflows/build.yml/badge.svg?branch=yolo)](https://github.com/pmarreck/codescan/actions/workflows/build.yml)
[![Mechatron Prime CI](https://img.shields.io/endpoint?url=https%3A%2F%2Fthelio-nixos.tail66c90.ts.net%2Fbadges%2Fcodescan.json&style=for-the-badge)](https://thelio-nixos.tail66c90.ts.net/mechatron-prime/)

<!-- demo:lead -->
Find code by what it does, even when you don’t know its name. Codescan combines semantic and keyword search across a local repository, shows the matching source lines, and guards edits against stale reads. Use it from the CLI, over HTTP, or through MCP.
<!-- /demo:lead -->

<!-- demo:example -->
In the sample shop, ask about delivery costs without knowing the function is called `postage_cents`:

```console
$ codescan search "how much does delivery cost" --mode vector --top 1
Showing 1 of 5 results (use --top 5 to see all)
1. shipping.py 1:b7n-4:zdp  def postage_cents(subtotal):
   score 0.511  vec 0.511  lex 0.000  evidence strong
```
<!-- /demo:example -->

[Try the interactive search example](https://pmarreck.github.io/codescan/README.html). Type a query such as `refundTotal` to run Codescan’s field scorer in your browser. The page also shows recorded CLI results so you can compare keyword and semantic search without running a model.

The [sample shop](https://github.com/pmarreck/codescan/tree/yolo/docs/demo/example) has seven Python functions. Keyword search for the same question finds `delivery_days`, which tells you when the package arrives, not what it costs.

## Quick start

Install with Nix or download a [prebuilt binary](#pre-built-binaries-no-nix-required). For semantic search, set up an [embedding provider](https://github.com/pmarreck/codescan/blob/yolo/docs/reference.md#model-setup) first. Codescan stores its index locally. Code and queries go to the provider you configure, so choose a local server to keep both on your machine.

<!-- demo:start -->
```bash
nix profile install github:pmarreck/codescan
cd path/to/your/repository
codescan init
codescan search "how much does delivery cost"
```
<!-- /demo:start -->

`init` builds the index and starts a watcher. Run `codescan status` to check it or `codescan watcher stop` to stop it. Without a model, use `codescan update --lexical-only` and `codescan search postage --lexical-only` for keyword search.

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

## Reference

- [Build from source](https://github.com/pmarreck/codescan/blob/yolo/docs/reference.md#build-from-source) and [run the tests](https://github.com/pmarreck/codescan/blob/yolo/docs/reference.md#test)
- [CLI commands](https://github.com/pmarreck/codescan/blob/yolo/docs/reference.md#run-cli), [watcher behavior](https://github.com/pmarreck/codescan/blob/yolo/docs/reference.md#fresh-searches-and-watchers) and [troubleshooting](https://github.com/pmarreck/codescan/blob/yolo/docs/reference.md#troubleshooting)
- [Language support](https://github.com/pmarreck/codescan/blob/yolo/docs/reference.md#added-language-matrix) and [Dirtree annotations](https://github.com/pmarreck/codescan/blob/yolo/docs/reference.md#dirtree-path-descriptions)
- [MCP setup](https://github.com/pmarreck/codescan/blob/yolo/docs/reference.md#run-mcp), [HTTP endpoints](https://github.com/pmarreck/codescan/blob/yolo/docs/reference.md#run-http) and [safe edits](https://github.com/pmarreck/codescan/blob/yolo/docs/reference.md#semantic-editing)
- [Configuration and provider precedence](https://github.com/pmarreck/codescan/blob/yolo/docs/reference.md#config)

## License

MIT. See [LICENSE](LICENSE).
