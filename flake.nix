{
	description = "codescan";

	inputs = {
		nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
		flake-utils.url = "github:numtide/flake-utils";
		profiling.url = "github:pmarreck/performance_profiling/ecf713b81a74a51f76719bf9debc44fe23a0b331";
	};

	outputs = { self, nixpkgs, flake-utils, profiling }:
		flake-utils.lib.eachSystem [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" ] (system:
			let
				pkgs = import nixpkgs { inherit system; };
				# Zig 0.16 omits the Windows AFD read-reset mapping. Keep the
				# compiler unchanged and patch only this declared library copy.
				# Remove when the pinned library recognizes resets natively.
				# Upstream reproducer: https://gist.github.com/marler8997/5ab75f9e90f68edef1cecaa1d1979060
				zigStdlib = pkgs.runCommand "codescan-zig-0.16-stdlib-read-reset" {
					nativeBuildInputs = [ pkgs.patch pkgs.diffutils ];
				} ''
					printf '%s  %s\n' eb7bbb4ddf590ec3d0d2a1ee5c3845ef4984d9e440965a3e7c920cd0c906df94 \
						${pkgs.zig_0_16}/lib/zig/std/Io/Threaded.zig | sha256sum -c - || exit "$?"
					cp -R ${pkgs.zig_0_16}/lib/zig "$out" || exit "$?"
					chmod u+w "$out/std/Io" "$out/std/Io/Threaded.zig" || exit "$?"
					patch --batch --fuzz=0 --forward -p1 -d "$out" \
						-i ${./patches/zig-0.16-windows-read-reset.patch} > patch-report || exit "$?"
					cat patch-report
					if grep -E 'offset|fuzz' patch-report; then exit 1; fi
					if diff -qr ${pkgs.zig_0_16}/lib/zig "$out" > changed-files; then
						echo 'Expected exactly one changed Zig library file' >&2; exit 1
					else
						diff_status=$?
						[ "$diff_status" -eq 1 ] || exit "$diff_status"
					fi
					printf 'Files %s and %s differ\n' ${pkgs.zig_0_16}/lib/zig/std/Io/Threaded.zig \
						"$out/std/Io/Threaded.zig" > expected-files
					cmp expected-files changed-files || exit "$?"
				'';
				profilingPackage = profiling.packages.${system}.default.overrideAttrs (old: {
					patches = (old.patches or []) ++ [ ./patches/profiler-latency-debounce-fixture.patch ];
				});
				runtimeTools = (with pkgs; [ bash coreutils diffutils findutils git gnugrep gnused gawk gnutar gzip zip unzip jq ripgrep sqlite curl file nix expect ]) ++ [ profilingPackage ];
				nativePF = { x86_64-linux = "linux-amd64"; aarch64-linux = "linux-arm64"; aarch64-darwin = "macos-arm64"; }.${system};
				nativeZigTarget = { x86_64-linux = "x86_64-linux-musl"; aarch64-linux = "aarch64-linux-musl"; aarch64-darwin = "aarch64-macos"; }.${system};
				compiledSource = root: pkgs.lib.fileset.toSource {
					inherit root;
					fileset = pkgs.lib.fileset.difference
						(pkgs.lib.fileset.unions [ (root + "/src") (root + "/deps") (root + "/build.zig") (root + "/build.zig.zon") ])
						(pkgs.lib.fileset.unions [
							(pkgs.lib.fileset.maybeMissing (root + "/deps/tree-sitter-c/src"))
							(pkgs.lib.fileset.maybeMissing (root + "/deps/tree-sitter-bash/src"))
							(pkgs.lib.fileset.maybeMissing (root + "/deps/tree-sitter-lua/src"))
							(pkgs.lib.fileset.maybeMissing (root + "/deps/tree-sitter-go/src"))
							(pkgs.lib.fileset.maybeMissing (root + "/deps/tree-sitter-ruby/src"))
							(pkgs.lib.fileset.maybeMissing (root + "/deps/tree-sitter-asm/src"))
							(pkgs.lib.fileset.maybeMissing (root + "/deps/tree-sitter-llvm/src"))
							(pkgs.lib.fileset.maybeMissing (root + "/deps/tree-sitter-nix/src"))
							(pkgs.lib.fileset.maybeMissing (root + "/deps/tree-sitter-clojure/src"))
							(pkgs.lib.fileset.maybeMissing (root + "/deps/tree-sitter-erlang/src"))
							(pkgs.lib.fileset.maybeMissing (root + "/deps/tree-sitter-ocaml/src"))
							(pkgs.lib.fileset.maybeMissing (root + "/deps/tree-sitter-ocaml/common"))
							(pkgs.lib.fileset.maybeMissing (root + "/deps/tree-sitter-lean/src"))
							(pkgs.lib.fileset.maybeMissing (root + "/deps/tree-sitter-nim/src"))
							(pkgs.lib.fileset.maybeMissing (root + "/deps/tree-sitter-swift/src"))
						]);
				};
				projectSource = compiledSource ./.;
				cancellationSource = pkgs.lib.fileset.toSource {
					root = ./src;
					fileset = pkgs.lib.fileset.unions [ ./src/embedding_http.zig ./src/io_singleton.zig ];
				};
				mkCancellationTests = { pf, target, stdlib ? zigStdlib, suffix ? "" }: pkgs.stdenv.mkDerivation {
					pname = "codescan-cancellation-${pf}${suffix}";
					version = "0.1.0";
					src = cancellationSource;
					nativeBuildInputs = [ pkgs.zig_0_16 pkgs.patch ];
					dontConfigure = true;
					dontInstall = true;
					dontFixup = true;
					buildPhase = ''
						cp ${./tests/cancellation-build.zig} build.zig || exit "$?"
						export ZIG_LIB_DIR="${stdlib}"
						cp "$ZIG_LIB_DIR/compiler/test_runner.zig" test_runner.zig || exit "$?"
						chmod u+w test_runner.zig || exit "$?"
						patch --batch --fuzz=0 --forward -p1 \
							-i ${./patches/zig-0.16-cancellation-runner.patch} || exit "$?"
						export ZIG_GLOBAL_CACHE_DIR="$TMPDIR/zig-global"
						export ZIG_LOCAL_CACHE_DIR="$TMPDIR/zig-local"
						zig build -j"$NIX_BUILD_CORES" -Dtarget=${target} -Doptimize=ReleaseSafe --prefix "$out" --color off
					'';
				};
				mkWindowsTestGit = arch:
					let
						asset = {
							amd64 = { suffix = "64-bit"; hash = "sha256-4794NR/nd/ukfd7llQCC+KmLsPAmBP3Huj7iy2j/qHc="; };
							arm64 = { suffix = "arm64"; hash = "sha256-cPdkn3gIjB2x0vNXHKRqBNW+8G5OnVbY7X+YKejGxNs="; };
						}.${arch};
					in pkgs.runCommand "codescan-test-git-mswin-${arch}-2.56.0.4" {
						nativeBuildInputs = [ pkgs.unzip ];
						archive = pkgs.fetchurl {
							url = "https://github.com/git-for-windows/git/releases/download/v2.56.0.windows.4/MinGit-2.56.0.4-${asset.suffix}.zip";
							inherit (asset) hash;
						};
					} ''
						mkdir -p "$out" || exit "$?"
						unzip -q "$archive" -d "$out" || exit "$?"
						test -f "$out/cmd/git.exe" || exit "$?"
					'';
				sqlite-amalgamation = pkgs.fetchzip {
					url = "https://www.sqlite.org/2024/sqlite-amalgamation-3450300.zip";
					sha256 = "sha256-F50oTmmcPIl0AZJbsWAR3tbNAPV3pQLf+CNITzhmXfI=";
					stripRoot = true;
				};

				# Pre-fetch Zig build.zig.zon dependencies for sandboxed builds
				sqlite-vec-src = pkgs.applyPatches {
					name = "sqlite-vec-callback-safe-source";
					src = pkgs.fetchgit {
						url = "https://github.com/pmarreck/sqlite-vec.git";
						rev = "c9d3630f56637276829d9ab0c54b1116c6d3e2ef";
						hash = "sha256-9MBuzlHICNc0U4TIEEPd0gWAftxllXcU8bhilcaAh+k=";
					};
					patches = [ ./patches/sqlite-vec-cleanup-callbacks.patch ];
				};
				pcre2-src = pkgs.fetchgit {
					url = "https://github.com/pmarreck/pcre2.git";
					rev = "873ecf6466a0ddf62facfffbd387213249db20bb";
					hash = "sha256-a37QL33zCTth7qMBtzwjBkUNjmku6kRa0rrz7oSAOxA=";
					fetchSubmodules = true;
				};

				grammarSource = owner: repo: rev: hash: pkgs.fetchFromGitHub {
					inherit owner repo rev hash;
				};
				grammar-c = grammarSource "tree-sitter" "tree-sitter-c"
					"7fa1be1b694b6e763686793d97da01f36a0e5c12"
					"sha256-gmzbdwvrKSo6C1fqTJFGxy8x0+T+vUTswm7F5sojzKc=";
				grammar-lean = grammarSource "Julian" "tree-sitter-lean"
					"efe6b87145608d12f5996bd7f0cf6095a0e82261"
					"sha256-MF+LRzhDw3V/l/h11ZTyWCUCm3b+g0oyOdaCZMVlJc4=";
				grammar-bash = pkgs.runCommand "codescan-bash-source" {
					source = grammarSource "tree-sitter" "tree-sitter-bash"
						"a06c2e4415e9bc0346c6b86d401879ffb44058f7"
						"sha256-ONQ1Ljk3aRWjElSWD2crCFZraZoRj3b3/VELz1789GE=";
				} ''
					cd "$source" || exit "$?"
					sha256sum -c ${./deps/tree-sitter-bash/SOURCE_SHA256} || exit "$?"
					cmp LICENSE ${./deps/tree-sitter-bash/LICENSE} || exit "$?"
					mkdir -p "$out" || exit "$?"
					cp -R src LICENSE "$out/" || exit "$?"
				'';
				grammar-lua = pkgs.runCommand "codescan-lua-source" {
					source = grammarSource "tree-sitter-grammars" "tree-sitter-lua"
						"e40f5b6e6df9c2d1d6d664ff5d346a75d71ee6b2"
						"sha256-tBD2Z+t0YafUeeV7xsFS9Cwe6dR9WewYh2yL/GcIfFw=";
				} ''
					cd "$source" || exit "$?"
					sha256sum -c ${./deps/tree-sitter-lua/SOURCE_SHA256} || exit "$?"
					cmp LICENSE.md ${./deps/tree-sitter-lua/LICENSE.md} || exit "$?"
					mkdir -p "$out" || exit "$?"
					cp -R src LICENSE.md "$out/" || exit "$?"
					'';
				# Release v0.25.0 (1547678a9da59885853f5f5cc8a99cc203fa2e2c)
				# includes the unchanged generated ABI-15 parser and its license.
				grammar-go = pkgs.runCommand "codescan-go-source-0.25.0" {
					source = pkgs.fetchzip {
						url = "https://github.com/tree-sitter/tree-sitter-go/releases/download/v0.25.0/tree-sitter-go.tar.gz";
						hash = "sha256-y7bTET8ypPczPnMVlCaiZuswcA7vFrDOc2jlbfVk5Sk=";
					};
				} ''
					cd "$source" || exit "$?"
					sha256sum -c ${./deps/tree-sitter-go/SOURCE_SHA256} || exit "$?"
					cmp LICENSE ${./deps/tree-sitter-go/LICENSE} || exit "$?"
					mkdir -p "$out" || exit "$?"
					cp -R src LICENSE "$out/" || exit "$?"
				'';
				# Release v0.23.1 (71bd32fb7607035768799732addba884a37a6210)
				# preserves the vendored ABI-14 parser, scanner, and headers.
				grammar-ruby = pkgs.runCommand "codescan-ruby-source-0.23.1" {
					source = pkgs.fetchzip {
						url = "https://github.com/tree-sitter/tree-sitter-ruby/releases/download/v0.23.1/tree-sitter-ruby.tar.xz";
						hash = "sha256-iu3MVJl0Qr/Ba+aOttmEzMiVY6EouGi5wGOx5ofROzA=";
					};
				} ''
					cd "$source" || exit "$?"
					sha256sum -c ${./deps/tree-sitter-ruby/SOURCE_SHA256} || exit "$?"
					cmp LICENSE ${./deps/tree-sitter-ruby/LICENSE} || exit "$?"
					mkdir -p "$out" || exit "$?"
					cp -R src LICENSE "$out/" || exit "$?"
				'';
				# Preserve the ABI-15 parser and local scanner include layout;
				# backport upstream 3b2e14e0's iterative nested-comment scanner.
				grammar-ocaml = pkgs.runCommand "codescan-ocaml-source" {
					source = grammarSource "tree-sitter" "tree-sitter-ocaml"
						"3ef7c00b29e41e3a0c1d18e82ea37c64d72b93fc"
						"sha256-8u1jtUFMjykVG6aCDzqcb4vFCY401CZ2o+JPGMadg6o=";
					nativeBuildInputs = [ pkgs.patch ];
				} ''
					mkdir -p "$out/src/tree_sitter" "$out/common" || exit "$?"
					for path in parser.c scanner.c grammar.json node-types.json tree_sitter/parser.h tree_sitter/alloc.h tree_sitter/array.h; do
						cp "$source/grammars/ocaml/src/$path" "$out/src/$path" || exit "$?"
					done
					cp "$source/common/scanner.h" "$out/common/scanner.h" || exit "$?"
					cp "$source/LICENSE" "$out/" || exit "$?"
					chmod u+w "$out/src/scanner.c" "$out/common/scanner.h" || exit "$?"
					cd "$out" || exit "$?"
					patch --batch --fuzz=0 --forward -p1 < ${./deps/tree-sitter-ocaml/scanner-include.patch} > "$TMPDIR/ocaml-scanner-include.log" 2>&1 || {
						cat "$TMPDIR/ocaml-scanner-include.log" >&2
						exit 1
					}
					cat "$TMPDIR/ocaml-scanner-include.log"
					if grep -E 'offset|fuzz' "$TMPDIR/ocaml-scanner-include.log"; then exit 1; fi
					patch --batch --fuzz=0 --forward -p1 < ${./deps/tree-sitter-ocaml/nested-comments.patch} > "$TMPDIR/ocaml-nested-comments.log" 2>&1 || {
						cat "$TMPDIR/ocaml-nested-comments.log" >&2
						exit 1
					}
					cat "$TMPDIR/ocaml-nested-comments.log"
					if grep -E 'offset|fuzz' "$TMPDIR/ocaml-nested-comments.log"; then exit 1; fi
					cp "$out/common/scanner.h" "$out/src/ocaml_scanner.h" || exit "$?"
					sha256sum -c ${./deps/tree-sitter-ocaml/SOURCE_SHA256} || exit "$?"
					cmp LICENSE ${./deps/tree-sitter-ocaml/LICENSE} || exit "$?"
				'';
				# Preserve the exact ABI-14 Erlang parser, scanner, and headers.
				grammar-erlang = pkgs.runCommand "codescan-erlang-source" {
					source = grammarSource "WhatsApp" "tree-sitter-erlang"
						"81989eb3b1f067367a8b655263c41081f34be7d9"
						"sha256-xFlbKDPttbyQ0w8Ko38Hvq3sKWZGL4WjmC4TaXV0A80=";
				} ''
					cd "$source" || exit "$?"
					sha256sum -c ${./deps/tree-sitter-erlang/SOURCE_SHA256} || exit "$?"
					cmp LICENSE ${./deps/tree-sitter-erlang/LICENSE} || exit "$?"
					mkdir -p "$out" || exit "$?"
					cp -R src LICENSE "$out/" || exit "$?"
				'';
				# Upstream reproduces all four generated ABI-14 files. Preserve the
				# two existing support headers as explicit, unchanged local inputs.
				grammar-clojure = pkgs.runCommand "codescan-clojure-source" {
					source = grammarSource "clj-commons" "tree-sitter-clojure"
						"e43eff80d17cf34852dcd92ca5e6986d23a7040f"
						"sha256-jokekIuuQLx5UtuPs4XAI+euispeFCwSQByVKVelrC4=";
				} ''
					mkdir -p "$out/src/tree_sitter" || exit "$?"
					for path in parser.c grammar.json node-types.json tree_sitter/parser.h; do
						cp "$source/src/$path" "$out/src/$path" || exit "$?"
					done
					cp "$source/COPYING.txt" "$out/" || exit "$?"
					cp ${./deps/tree-sitter-clojure/src/tree_sitter/alloc.h} "$out/src/tree_sitter/alloc.h" || exit "$?"
					cp ${./deps/tree-sitter-clojure/src/tree_sitter/array.h} "$out/src/tree_sitter/array.h" || exit "$?"
					cd "$out" || exit "$?"
					sha256sum -c ${./deps/tree-sitter-clojure/SOURCE_SHA256} || exit "$?"
					cmp COPYING.txt ${./deps/tree-sitter-clojure/COPYING.txt} || exit "$?"
				'';
				# Preserve the unchanged ABI-13 parser, scanner, metadata, and license.
				grammar-nix = pkgs.runCommand "codescan-nix-source" {
					source = grammarSource "nix-community" "tree-sitter-nix"
						"bae4c4fb39a4cc87a838817c5e2da7effac75183"
						"sha256-WEom2qqfPifLlwO6U3batP4y1Rhq47a5bxDJW/g+ESQ=";
				} ''
					cd "$source" || exit "$?"
					sha256sum -c ${./deps/tree-sitter-nix/SOURCE_SHA256} || exit "$?"
					cmp LICENSE ${./deps/tree-sitter-nix/LICENSE} || exit "$?"
					mkdir -p "$out" || exit "$?"
					cp -R src LICENSE "$out/" || exit "$?"
				'';
				# Preserve the existing generated ABI-15 parser and upstream pragmas.
				grammar-llvm = pkgs.runCommand "codescan-llvm-source" {
					source = grammarSource "benwilliamgraham" "tree-sitter-llvm"
						"2914786ae6774d4c4e25a230f4afe16aa68fe1c1"
						"sha256-jBSotMFsBUcgQrWH5p8EiywG00+v9QqePcUTI6ZqAkw=";
				} ''
					cd "$source" || exit "$?"
					sha256sum -c ${./deps/tree-sitter-llvm/SOURCE_SHA256} || exit "$?"
					cmp LICENSE ${./deps/tree-sitter-llvm/LICENSE} || exit "$?"
					mkdir -p "$out" || exit "$?"
					cp -R src LICENSE "$out/" || exit "$?"
				'';
				# Keep the existing ABI-14 parser and both local header adjustments.
				grammar-asm = pkgs.runCommand "codescan-asm-source" {
					source = pkgs.applyPatches {
						name = "codescan-asm-patched-source";
						src = grammarSource "RubixDev" "tree-sitter-asm"
							"839741fef4dab5128952334624905c82b40c7133"
							"sha256-AbMSSt3tTjyPe7ksNjBxxsqvdoKmIKymqzisUWrSTT0=";
						patches = [ ./patches/asm-header-compatibility.patch ];
						patchFlags = [ "-p1" "--fuzz=0" ];
					};
				} ''
					cd "$source" || exit "$?"
					sha256sum -c ${./deps/tree-sitter-asm/SOURCE_SHA256} || exit "$?"
					cmp LICENSE ${./deps/tree-sitter-asm/LICENSE} || exit "$?"
					mkdir -p "$out" || exit "$?"
					cp -R src LICENSE "$out/" || exit "$?"
				'';
				grammar-nim = pkgs.applyPatches {
					name = "codescan-nim-source";
					src = grammarSource "alaviss" "tree-sitter-nim"
						"9b4ede21a6ca866d29263f6b66c070961bc622b4"
						"sha256-3BHcQrLNcXe1RMkV7ECCMzzEukgTlARH3+DDo2M5b0w=";
					patches = [ ./patches/tree-sitter-nim-empty-deserialize.patch ];
				};
				grammar-fish = grammarSource "ram02z" "tree-sitter-fish"
					"f435b0bd772578c70e5d158b85267bb886316f88"
					"sha256-9an4YAz2QKC3yAJ5/tOfmqOJViGATz7+NhKuZpr4oC4=";
				# These native generator assets reproduce the existing ABI-15 source.
				# Updating this tool intentionally requires revalidating SOURCE_SHA256.
				swiftGeneratorAsset = {
					x86_64-linux = { name = "linux-x64"; hash = "sha256-wuDlmnAKniDDBNRndjMjuJuDWh5eNcCOc+31fblzs90="; };
					aarch64-linux = { name = "linux-arm64"; hash = "sha256-N/9IZASXm/HnoTgR0G9EvyuZ3quLc6hncseptIo/u7s="; };
					aarch64-darwin = { name = "macos-arm64"; hash = "sha256-lu2yuue4qxZsFw1qtWroDMAtVqerPxkbct+IMXCb3EY="; };
				}.${system};
				swiftGenerator = pkgs.stdenvNoCC.mkDerivation {
					pname = "codescan-swift-generator";
					version = "0.26.4";
					src = pkgs.fetchurl {
						url = "https://github.com/tree-sitter/tree-sitter/releases/download/v0.26.4/tree-sitter-${swiftGeneratorAsset.name}.gz";
						hash = swiftGeneratorAsset.hash;
					};
					strictDeps = true;
					nativeBuildInputs = [ pkgs.gzip pkgs.file ] ++ pkgs.lib.optional pkgs.stdenv.isLinux pkgs.autoPatchelfHook;
					buildInputs = pkgs.lib.optionals pkgs.stdenv.isLinux [ pkgs.glibc pkgs.stdenv.cc.cc.lib ];
					dontUnpack = true;
					dontConfigure = true;
					dontBuild = true;
					dontStrip = true;
					installPhase = ''
						mkdir -p "$out/bin" || exit "$?"
						gzip -dc "$src" > "$out/bin/tree-sitter" || exit "$?"
						chmod +x "$out/bin/tree-sitter" || exit "$?"
					'';
					doInstallCheck = true;
					installCheckPhase = ''
						file --brief "$out/bin/tree-sitter" || exit "$?"
						[ "$("$out/bin/tree-sitter" --version)" = 'tree-sitter 0.26.4' ] || exit 1
					'';
				};
				grammar-swift = pkgs.runCommand "codescan-swift-source-0.7.1" {
					source = pkgs.applyPatches {
						name = "codescan-swift-patched-source";
						src = pkgs.fetchzip {
							url = "https://registry.npmjs.org/tree-sitter-swift/-/tree-sitter-swift-0.7.1.tgz";
							hash = "sha256-pyCOUT30u2t/1lzFPT4In/EHWbNmQS15ZP+LGJahxPE=";
						};
						# Retain these until the selected upstream scanner supplies both
						# unsigned 64-bit shifts; the source oracle must still match.
						patches = [ ./patches/swift-scanner-unsigned-shifts.patch ];
						patchFlags = [ "-p1" "--fuzz=0" ];
					};
					nativeBuildInputs = [ swiftGenerator pkgs.nodejs ];
				} ''
					umask 077
					export HOME="$TMPDIR/home" XDG_CONFIG_HOME="$TMPDIR/config" XDG_CACHE_HOME="$TMPDIR/cache"
					export XDG_DATA_HOME="$TMPDIR/data" XDG_STATE_HOME="$TMPDIR/state" XDG_RUNTIME_DIR="$TMPDIR/runtime"
					export RAYON_NUM_THREADS="$NIX_BUILD_CORES"
					mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_RUNTIME_DIR" || exit "$?"
					cp -R "$source" work || exit "$?"
					chmod -R u+w work || exit "$?"
					cd work || exit "$?"
					if tree-sitter generate --abi 15 > "$TMPDIR/generation.log" 2>&1; then :; else
						status=$?
						cat "$TMPDIR/generation.log" >&2
						exit "$status"
					fi
					umask 022
					mkdir -p "$out/src/tree_sitter" || exit "$?"
					for path in parser.c scanner.c grammar.json node-types.json tree_sitter/parser.h tree_sitter/alloc.h tree_sitter/array.h; do
						cp "src/$path" "$out/src/$path" || exit "$?"
					done
					cp "$source/LICENSE" "$out/LICENSE" || exit "$?"
					cmp "$out/LICENSE" ${./deps/tree-sitter-swift/LICENSE} || exit "$?"
					cd "$out" || exit "$?"
					sha256sum -c ${./deps/tree-sitter-swift/SOURCE_SHA256} || exit "$?"
				'';
				grammar-nu = grammarSource "nushell" "tree-sitter-nu"
					"d694570aa26b53d0d642460a0430e8aa07dcbea0"
					"sha256-eWHAcV8bPCnL9y4PtPn6cJRylGQ2KMxCUoUGwDVigkg=";
				grammar-powershell = grammarSource "wharflab" "tree-sitter-powershell"
					"afb492d0d25f33636bbba89ab70cb4d160d8669a"
					"sha256-WVaLD53tLpUJq204qioVtrLmW/7HxvymNjhXxEmbJ+Y=";
				grammar-tcl = grammarSource "tree-sitter-grammars" "tree-sitter-tcl"
					"8f11ac7206a54ed11210491cee1e0657e2962c47"
					"sha256-JrGSHGolf7OhInxotXslw1QXxJscl+bXCxZPYJeBfTY=";
				grammar-fsharp = grammarSource "ionide" "tree-sitter-fsharp"
					"ac263e4baf76f407315ef71995cf778711548152"
					"sha256-xzWdwyHJnjKDBLgWqzuc0a27BlpQfN2ZWQ/hKpDyLV8=";
				grammar-elm = grammarSource "elm-tooling" "tree-sitter-elm"
					"e1e8fea161a1e66f3997855d316be2a43e4e956f"
					"sha256-6Vnn8lGCwuQlQFmmSXPF+JKwRIR9+YI8ybmm5oZBzfA=";
				grammar-gleam = grammarSource "gleam-lang" "tree-sitter-gleam"
					"cefbd6863983b4df3214b7934bde5e9ca63d5b7f"
					"sha256-j5FFZ/2HsCfMuJpDHJZ2pfYaFU6Rc3BjUrSeOi/89ZM=";
				grammar-scheme = grammarSource "6cdh" "tree-sitter-scheme"
					"c6cb7c7d7a04b3f5d999c28e2e9c0c31b2d50ece"
					"sha256-aFonUd15PJkQmz5lDJthtd1rU+8OXNknHDlgqH2s+OA=";
				grammar-commonlisp = grammarSource "tree-sitter-grammars" "tree-sitter-commonlisp"
					"32323509b3d9fe96607d151c2da2c9009eb13a2f"
					"sha256-cNGxZXoxhnXGo4yhMHDSjF/j43JNXg1ClpqN2xJgLQU=";
				grammar-sml = grammarSource "MatthewFluet" "tree-sitter-sml"
					"fd4b4955bb998262840ab8119885b3edf20ea75a"
					"sha256-umtQq0oIg6KAbj7eFZOLVWjTvCPy99MSB6Q9jr5vIsE=";
				grammar-wat = grammarSource "g-plane" "tree-sitter-wat"
					"e3769473b2d90643d8af500b5cfc2f25a674888a"
					"sha256-m0x3u1Uw/0ONxqiac5OvieyDYcYxkwvGbLrJOsTVoLg=";
				grammar-roc = grammarSource "faldor20" "tree-sitter-roc"
					"2760de95b87004ed537151f2467377a6ddafdef0"
					"sha256-+J7PRYVD4J4mGJIvZnmSKuwGG/vdNkVPuEmCTq8mtwI=";
				grammar-python = grammarSource "tree-sitter" "tree-sitter-python"
					"d326e4cad262cf681656e130960e49dfc04c03ea"
					"sha256-F5XH21PjPpbwYylgKdwD3MZ5o0amDt4xf/e5UikPcxY=";

				# One immutable root keeps build.zig independent of Nix's individual
				# store paths while preserving exact source provenance in this flake.
				grammarSources = pkgs.linkFarm "codescan-tree-sitter-grammars" [
					{ name = "c"; path = "${grammar-c}/src"; }
					{ name = "bash"; path = "${grammar-bash}/src"; }
					{ name = "lua"; path = "${grammar-lua}/src"; }
					{ name = "go"; path = "${grammar-go}/src"; }
					{ name = "ruby"; path = "${grammar-ruby}/src"; }
					{ name = "asm"; path = "${grammar-asm}/src"; }
					{ name = "llvm"; path = "${grammar-llvm}/src"; }
					{ name = "nix"; path = "${grammar-nix}/src"; }
					{ name = "clojure"; path = "${grammar-clojure}/src"; }
					{ name = "erlang"; path = "${grammar-erlang}/src"; }
					{ name = "ocaml"; path = "${grammar-ocaml}/src"; }
					{ name = "lean"; path = "${grammar-lean}/src"; }
					{ name = "nim"; path = "${grammar-nim}/src"; }
					{ name = "swift"; path = "${grammar-swift}/src"; }
					{ name = "fish"; path = "${grammar-fish}/src"; }
					{ name = "nu"; path = "${grammar-nu}/src"; }
					{ name = "powershell"; path = "${grammar-powershell}/src"; }
					{ name = "tcl"; path = "${grammar-tcl}/src"; }
					{ name = "fsharp"; path = grammar-fsharp; }
					{ name = "elm"; path = "${grammar-elm}/src"; }
					{ name = "gleam"; path = "${grammar-gleam}/src"; }
					{ name = "scheme"; path = "${grammar-scheme}/src"; }
					{ name = "commonlisp"; path = "${grammar-commonlisp}/src"; }
					{ name = "sml"; path = "${grammar-sml}/src"; }
					{ name = "wat"; path = "${grammar-wat}/src"; }
					{ name = "roc"; path = "${grammar-roc}/src"; }
					{ name = "python"; path = "${grammar-python}/src"; }
				];

				# Create a directory matching Zig's package cache layout
				# so we can pass it via --system to avoid network fetches
				zigPkgCache = pkgs.linkFarm "zig-pkg-cache" [
					{
						name = "sqlite_vec-0.1.7-alpha.2-4Cdt0CTyBADFzDhhNOTSAUplRsfH1qs-DqwP6FwrZ641";
						path = sqlite-vec-src;
					}
					{
						name = "pcre2-10.47.0-S7QTbvnVMgDsA1ipkKNj5kVoEda9wcIuZYUpdrTuDaCh";
						path = pcre2-src;
					}
				];
				mkTestBinaries = pname: target: pkgs.stdenv.mkDerivation {
					inherit pname;
					version = "0.1.0";
					src = projectSource;
					nativeBuildInputs = [ pkgs.zig_0_16 ];
					dontConfigure = true;
					dontInstall = true;
					dontFixup = true;
					buildPhase = ''
						export ZIG_LIB_DIR="${zigStdlib}"
						export SQLITE_VEC_SQLITE_AMALGAMATION_DIR="${sqlite-amalgamation}"
						export CODESCAN_GRAMMAR_ROOT="${grammarSources}"
						export ZIG_GLOBAL_CACHE_DIR="$TMPDIR/zig-cache"
						export ZIG_LOCAL_CACHE_DIR="$TMPDIR/zig-local-cache"
						zig build test-artifacts -j"$NIX_BUILD_CORES" --system ${zigPkgCache} -Dtarget=${target} -Doptimize=ReleaseSafe --prefix "$out" --color off
					'';
				};
				mkCodescan = { target ? nativeZigTarget, pf ? null, profile ? "ReleaseFast", sourceRoot ? ./. }:
				let executable = if target != null && pkgs.lib.hasInfix "-windows-" target then "codescan.exe" else "codescan";
				in pkgs.stdenv.mkDerivation {
					pname = "codescan" + pkgs.lib.optionalString (pf != null) "-${pf}" + pkgs.lib.optionalString (profile != "ReleaseFast") "-${profile}";
					version = "0.1.0";

					src = if sourceRoot == ./. then projectSource else compiledSource sourceRoot;

					nativeBuildInputs = [ pkgs.zig_0_16 ];

					dontConfigure = true;
					dontFixup = true;

					buildPhase = ''
						export ZIG_LIB_DIR="${zigStdlib}"
						export SQLITE_VEC_SQLITE_AMALGAMATION_DIR="${sqlite-amalgamation}"
						export CODESCAN_GRAMMAR_ROOT="${grammarSources}"
						export ZIG_GLOBAL_CACHE_DIR="$TMPDIR/zig-cache"
						export ZIG_LOCAL_CACHE_DIR="$TMPDIR/zig-local-cache"
						mkdir -p "$ZIG_GLOBAL_CACHE_DIR" "$ZIG_LOCAL_CACHE_DIR"

						zig build \
							-j"$NIX_BUILD_CORES" \
							--system ${zigPkgCache} \
							-Doptimize=${profile} \
							${pkgs.lib.optionalString (target != null) "-Dtarget=${target}"} \
							--color off
					'';

					installPhase = ''
						mkdir -p $out/bin
						cp zig-out/bin/${executable} $out/bin/
					'';

					meta = with pkgs.lib; {
						description = "Semantic code search powered by embeddings and tree-sitter";
						license = licenses.mit;
						platforms = platforms.unix;
						mainProgram = executable;
					};
				};
			in {
				packages.default = self.packages.${system}."release-${nativePF}";
				packages.pages = pkgs.runCommand "codescan-pages" {
					workbench = import ./docs/demo/default.nix { inherit pkgs; };
					elmChecks = import ./docs/demo/checks.nix { inherit pkgs; };
					matcher = pkgs.runCommand "codescan-fields.wasm" {
						nativeBuildInputs = [ pkgs.zig_0_16 ];
					} ''
						export ZIG_GLOBAL_CACHE_DIR="$TMPDIR/zig"
						ln -s ${./src} src
						cp ${./docs/demo/matcher.zig} matcher.zig
						zig build-exe matcher.zig -target wasm32-freestanding -O ReleaseSmall \
							-fno-entry -rdynamic -fstrip --max-memory=2097152 -femit-bin="$out"
					'';
					nativeBuildInputs = [ pkgs.nodejs pkgs.librsvg ];
					FONTCONFIG_FILE = pkgs.makeFontsConf { fontDirectories = [ pkgs.dejavu_fonts ]; };
					source = pkgs.lib.fileset.toSource {
						root = ./.;
						fileset = pkgs.lib.fileset.unions [ ./README.md ./docs/demo ];
					};
				} ''
					mkdir -p "$out"
					cd "$source/docs/demo"
					export XDG_CACHE_HOME="$TMPDIR/.cache"
					node generate.mjs "$out" "$workbench/elm.min.js" "$matcher"
					node check.mjs "$out"
					rsvg-convert -w 32 mark.svg > "$out/icon.png"
					rsvg-convert -w 180 mark.svg > "$out/touch.png"
					rsvg-convert card.svg > "$out/card.png"
				'';
				checks.pages = self.packages.${system}.pages;
				packages.debug = mkCodescan { profile = "Debug"; };
				packages.release-linux-amd64 = mkCodescan { pf = "linux-amd64"; target = "x86_64-linux-musl"; };
				packages.release-linux-arm64 = mkCodescan { pf = "linux-arm64"; target = "aarch64-linux-musl"; };
				packages.release-macos-arm64 = mkCodescan { pf = "macos-arm64"; target = "aarch64-macos"; };
				packages.release-mswin-amd64 = mkCodescan { pf = "mswin-amd64"; target = "x86_64-windows-gnu"; };
				packages.release-mswin-arm64 = mkCodescan { pf = "mswin-arm64"; target = "aarch64-windows-gnu"; };
				packages.zig-stdlib = zigStdlib;
				packages.cancellation-native = mkCancellationTests { pf = nativePF; target = nativeZigTarget; };
				packages.cancellation-mswin-amd64 = mkCancellationTests { pf = "mswin-amd64"; target = "x86_64-windows-gnu"; };
				packages.cancellation-mswin-arm64 = mkCancellationTests { pf = "mswin-arm64"; target = "aarch64-windows-gnu"; };
				packages.cancellation-native-unpatched = mkCancellationTests {
					pf = nativePF; target = nativeZigTarget;
					stdlib = "${pkgs.zig_0_16}/lib/zig"; suffix = "-unpatched";
				};
				packages.cancellation-mswin-amd64-unpatched = mkCancellationTests {
					pf = "mswin-amd64"; target = "x86_64-windows-gnu";
					stdlib = "${pkgs.zig_0_16}/lib/zig"; suffix = "-unpatched";
				};
				packages.cancellation-mswin-arm64-unpatched = mkCancellationTests {
					pf = "mswin-arm64"; target = "aarch64-windows-gnu";
					stdlib = "${pkgs.zig_0_16}/lib/zig"; suffix = "-unpatched";
				};
				packages.test-git-mswin-amd64 = mkWindowsTestGit "amd64";
				packages.test-git-mswin-arm64 = mkWindowsTestGit "arm64";
				packages.publication-tools = pkgs.flock;

				checks.publication-lock = pkgs.runCommand "codescan-publication-lock" {
					nativeBuildInputs = [ pkgs.bash pkgs.coreutils pkgs.ripgrep ];
					source = pkgs.lib.fileset.toSource {
						root = ./.;
						fileset = pkgs.lib.fileset.unions [ ./tests/unit/test-publication-lock ./tests/lib/capture.bash ];
					};
				} ''
					timeout --kill-after=5 30 bash "$source/tests/unit/test-publication-lock" ${self.packages.${system}.publication-tools}/bin/flock || exit "$?"
					if timeout --kill-after=5 30 bash "$source/tests/unit/test-publication-lock" ${pkgs.coreutils}/bin/true > mutation-out 2> mutation-error; then
						printf 'always-successful lock tool escaped the control\n' >&2
						exit 1
					else
						mutation_status="$?"
					fi
					[ "$mutation_status" -eq 1 ] || { printf 'unexpected lock control exit: %s\n' "$mutation_status" >&2; exit 1; }
					rg -Fq 'contender did not reject a held publication lease' mutation-error || exit 1
					printf 'Always-successful lock impostor rejected\n'
					touch "$out"
				'';

				checks.publication-serialization = pkgs.runCommand "codescan-publication-serialization" {
					nativeBuildInputs = [ pkgs.bash pkgs.coreutils pkgs.ripgrep ];
					# Renamed multicall binaries dispatch by argv[0], not by symlink target.
					impostor = pkgs.writeShellScriptBin "flock" "exit 0";
					source = pkgs.lib.fileset.toSource {
						root = ./.;
						fileset = pkgs.lib.fileset.unions [ ./build ./scripts/ci-verify-release ./scripts/ci-verify-macos-arm64 ./tests/lib/build-fixture.bash ./tests/lib/capture.bash ./tests/unit/test-publication-serialization ];
					};
				} ''
					timeout --kill-after=5 30 bash "$source/tests/unit/test-publication-serialization" ${self.packages.${system}.publication-tools} || exit "$?"
					if timeout --kill-after=5 30 bash "$source/tests/unit/test-publication-serialization" "$impostor" > mutation-out 2> mutation-error; then
						printf 'unlocked publisher escaped the integration control\n' >&2
						exit 1
					else
						mutation_status="$?"
					fi
					[ "$mutation_status" -eq 1 ] || { sed -n '1,40p' mutation-error >&2; printf 'unexpected publisher control exit: %s\n' "$mutation_status" >&2; exit 1; }
					if ! rg -Fq 'competing publisher entered the selection phase' mutation-error; then
						sed -n '1,40p' mutation-error >&2
						exit 1
					fi
					printf 'Unlocked publisher rejected by the integration control\n'
					touch "$out"
				'';

				checks.cancellation-artifacts = pkgs.runCommand "codescan-cancellation-artifacts" {
					nativeBuildInputs = [ pkgs.bash pkgs.coreutils pkgs.file ];
					source = ./tests;
				} ''
					umask 077
					export HOME="$TMPDIR/home" XDG_CONFIG_HOME="$TMPDIR/config" XDG_CACHE_HOME="$TMPDIR/cache"
					export XDG_DATA_HOME="$TMPDIR/data" XDG_STATE_HOME="$TMPDIR/state" XDG_RUNTIME_DIR="$TMPDIR/runtime"
					mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_RUNTIME_DIR"
					bash "$source/unit/test-cancellation-artifacts" \
						${self.packages.${system}.cancellation-native} \
						${self.packages.${system}.cancellation-mswin-amd64} \
						${self.packages.${system}.cancellation-mswin-arm64} || exit "$?"
					bash "$source/unit/test-cancellation-artifact-controls" \
						${self.packages.${system}.cancellation-native} \
						${self.packages.${system}.cancellation-mswin-amd64} \
						${self.packages.${system}.cancellation-mswin-arm64} || exit "$?"
					bash "$source/unit/test-cancellation-artifacts" \
						${self.packages.${system}.cancellation-native-unpatched} \
						${self.packages.${system}.cancellation-mswin-amd64-unpatched} \
						${self.packages.${system}.cancellation-mswin-arm64-unpatched} || exit "$?"
					touch "$out"
				'';

				checks.windows-cancellation-harness = pkgs.runCommand "codescan-windows-cancellation-harness" {
					nativeBuildInputs = [ pkgs.powershell pkgs.git ];
					source = pkgs.lib.fileset.toSource {
						root = ./.;
						fileset = pkgs.lib.fileset.unions [ ./scripts/ci-test-windows.ps1 ./tests/unit/test-windows-cancellation.ps1 ./tests/unit/expected-unit-diagnostics.json ./.github/workflows/native-windows.yml ];
					};
				} ''
					umask 077
					export HOME="$TMPDIR/home" XDG_CONFIG_HOME="$TMPDIR/config" XDG_CACHE_HOME="$TMPDIR/cache"
					export XDG_DATA_HOME="$TMPDIR/data" XDG_STATE_HOME="$TMPDIR/state" XDG_RUNTIME_DIR="$TMPDIR/runtime"
					export DOTNET_CLI_TELEMETRY_OPTOUT=1 POWERSHELL_TELEMETRY_OPTOUT=1
					mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_RUNTIME_DIR"
					pwsh -NoLogo -NoProfile -NonInteractive -File "$source/tests/unit/test-windows-cancellation.ps1" \
						-Amd64Executable ${self.packages.${system}.cancellation-mswin-amd64}/bin/codescan-cancellation-tests.exe \
						-Arm64Executable ${self.packages.${system}.cancellation-mswin-arm64}/bin/codescan-cancellation-tests.exe \
						-OriginalAmd64Executable ${self.packages.${system}.cancellation-mswin-amd64-unpatched}/bin/codescan-cancellation-tests.exe \
						-OriginalArm64Executable ${self.packages.${system}.cancellation-mswin-arm64-unpatched}/bin/codescan-cancellation-tests.exe \
						-NativeUnitExecutable ${self.packages.${system}.test-binaries}/bin/codescan-unit-tests || exit "$?"
					touch "$out"
				'';

				checks.swift-source = grammar-swift;
				checks.ocaml-source = pkgs.runCommand "codescan-ocaml-source-identity" {
					source = grammarSources;
				} ''
					cd -P "$source/ocaml/.." || exit "$?"
					sha256sum -c ${./deps/tree-sitter-ocaml/SOURCE_SHA256} || exit "$?"
					cmp LICENSE ${./deps/tree-sitter-ocaml/LICENSE} || exit "$?"
					touch "$out"
				'';
				checks.erlang-source = pkgs.runCommand "codescan-erlang-source-identity" {
					source = grammarSources;
				} ''
					cd -P "$source/erlang/.." || exit "$?"
					sha256sum -c ${./deps/tree-sitter-erlang/SOURCE_SHA256} || exit "$?"
					cmp LICENSE ${./deps/tree-sitter-erlang/LICENSE} || exit "$?"
					touch "$out"
				'';
				checks.clojure-source = pkgs.runCommand "codescan-clojure-source-identity" {
					source = grammarSources;
				} ''
					cd -P "$source/clojure/.." || exit "$?"
					sha256sum -c ${./deps/tree-sitter-clojure/SOURCE_SHA256} || exit "$?"
					cmp COPYING.txt ${./deps/tree-sitter-clojure/COPYING.txt} || exit "$?"
					touch "$out"
				'';
				checks.nix-source = pkgs.runCommand "codescan-nix-source-identity" {
					source = grammarSources;
				} ''
					cd -P "$source/nix/.." || exit "$?"
					sha256sum -c ${./deps/tree-sitter-nix/SOURCE_SHA256} || exit "$?"
					cmp LICENSE ${./deps/tree-sitter-nix/LICENSE} || exit "$?"
					touch "$out"
				'';
				checks.llvm-source = pkgs.runCommand "codescan-llvm-source-identity" {
					source = grammarSources;
				} ''
					cd -P "$source/llvm/.." || exit "$?"
					sha256sum -c ${./deps/tree-sitter-llvm/SOURCE_SHA256} || exit "$?"
					cmp LICENSE ${./deps/tree-sitter-llvm/LICENSE} || exit "$?"
					touch "$out"
				'';
				checks.asm-source = pkgs.runCommand "codescan-asm-source-identity" {
					source = grammarSources;
				} ''
					cd -P "$source/asm/.." || exit "$?"
					sha256sum -c ${./deps/tree-sitter-asm/SOURCE_SHA256} || exit "$?"
					cmp LICENSE ${./deps/tree-sitter-asm/LICENSE} || exit "$?"
					touch "$out"
				'';
				checks.ruby-source = pkgs.runCommand "codescan-ruby-source-identity" {
					source = grammarSources;
				} ''
					cd -P "$source/ruby/.." || exit "$?"
					sha256sum -c ${./deps/tree-sitter-ruby/SOURCE_SHA256} || exit "$?"
					cmp LICENSE ${./deps/tree-sitter-ruby/LICENSE} || exit "$?"
					touch "$out"
				'';
				checks.go-source = pkgs.runCommand "codescan-go-source-identity" {
					source = grammarSources;
				} ''
					cd -P "$source/go/.." || exit "$?"
					sha256sum -c ${./deps/tree-sitter-go/SOURCE_SHA256} || exit "$?"
					cmp LICENSE ${./deps/tree-sitter-go/LICENSE} || exit "$?"
					touch "$out"
				'';
				checks.bash-source = pkgs.runCommand "codescan-bash-source-identity" {
					source = grammarSources;
				} ''
					cd -P "$source/bash/.." || exit "$?"
					sha256sum -c ${./deps/tree-sitter-bash/SOURCE_SHA256} || exit "$?"
					cmp LICENSE ${./deps/tree-sitter-bash/LICENSE} || exit "$?"
					touch "$out"
				'';
				checks.lua-source = pkgs.runCommand "codescan-lua-source-identity" {
					source = grammarSources;
				} ''
					cd -P "$source/lua/.." || exit "$?"
					sha256sum -c ${./deps/tree-sitter-lua/SOURCE_SHA256} || exit "$?"
					cmp LICENSE.md ${./deps/tree-sitter-lua/LICENSE.md} || exit "$?"
					touch "$out"
					'';
				checks.swift-scanner-shifts = pkgs.runCommand "codescan-swift-scanner-shifts" {
					source = "${grammar-swift}/src";
					nativeBuildInputs = [ pkgs.zig_0_16 ];
				} ''
					export ZIG_GLOBAL_CACHE_DIR="$TMPDIR/zig-cache"
					for target in ${nativeZigTarget} x86_64-windows-gnu aarch64-windows-gnu; do
						zig cc -target "$target" -std=c11 -I "$source" -Werror=shift-count-overflow \
							-c "$source/scanner.c" -o "$TMPDIR/$target.o" || exit "$?"
						test -s "$TMPDIR/$target.o" || exit 1
					done
					cp "$source/scanner.c" overflow.c || exit "$?"
					substituteInPlace overflow.c --replace-fail '1ULL << FAKE_TRY_BANG' '1UL << FAKE_TRY_BANG' || exit "$?"
					for target in x86_64-windows-gnu aarch64-windows-gnu; do
						if zig cc -target "$target" -std=c11 -I "$source" -Werror=shift-count-overflow \
							-c overflow.c -o "$TMPDIR/overflow-$target.o" > diagnostic 2>&1; then
							echo "Swift shift control failed to reject $target overflow" >&2
							exit 1
						else
							status=$?
							[ "$status" -eq 1 ] || exit "$status"
						fi
						grep -F 'shift count >= width of type' diagnostic >/dev/null || { cat diagnostic >&2; exit 1; }
					done
					echo "Swift scanner: three ABI compilations and both overflow mutations passed"
					touch "$out"
				'';

				checks.source-closure =
					let
						# Check the actual prerequisites of the three package gates.
						# Evaluating this assertion must not realize the web toolchain.
						webGate = self.checks.${system}.test.pagesContract or null;
						fixturePackage = mkCodescan { sourceRoot = ./tests/fixtures/source-closure; };
						expected = [ "build.zig" "build.zig.zon" "deps/parser/future.h" "deps/parser/parser.c" "src/docs/data.txt" "src/future/module.zig" "src/main.zig" ];
					in
					assert pkgs.lib.assertMsg (
						if system == "aarch64-darwin" then webGate == null
						else webGate != null && webGate.drvPath == self.packages.${system}.pages.drvPath
					) "Pages must gate both Linux test jobs without pulling Elm into native Mac packaging";
					pkgs.runCommand "codescan-source-closure" {
						bashSourceContract = self.checks.${system}.bash-source;
						luaSourceContract = self.checks.${system}.lua-source;
						goSourceContract = self.checks.${system}.go-source;
						rubySourceContract = self.checks.${system}.ruby-source;
						asmSourceContract = self.checks.${system}.asm-source;
						llvmSourceContract = self.checks.${system}.llvm-source;
						nixSourceContract = self.checks.${system}.nix-source;
						clojureSourceContract = self.checks.${system}.clojure-source;
							erlangSourceContract = self.checks.${system}.erlang-source;
							ocamlSourceContract = self.checks.${system}.ocaml-source;
						swiftScannerContract = self.checks.${system}.swift-scanner-shifts;
						fixtureSource = fixturePackage.src;
						unfilteredFixture = ./tests/fixtures/source-closure;
						expectedFiles = pkgs.writeText "codescan-expected-source-files" (pkgs.lib.concatStringsSep "\n" expected + "\n");
						nativeBuildInputs = [ pkgs.findutils pkgs.coreutils pkgs.diffutils ];
					} ''
						find "$fixtureSource" -type f -printf '%P\n' > paths || exit "$?"
						LC_ALL=C sort paths > actual || exit "$?"
						diff -u "$expectedFiles" actual || exit "$?"
						find "$unfilteredFixture" -type f -printf '%P\n' > control-paths || exit "$?"
						LC_ALL=C sort control-paths > control || exit "$?"
						if cmp -s "$expectedFiles" control; then
							echo "source-closure negative control must contain excluded inputs" >&2
							exit 1
						else
							control_status=$?
							[ "$control_status" -eq 1 ] || exit "$control_status"
						fi
						touch "$out"
					'';

				packages.test-binaries = mkTestBinaries "codescan-test-binaries" nativeZigTarget;
				packages.test-binaries-mswin-amd64 = mkTestBinaries "codescan-test-binaries-mswin-amd64" "x86_64-windows-gnu";
				packages.test-binaries-mswin-arm64 = mkTestBinaries "codescan-test-binaries-mswin-arm64" "aarch64-windows-gnu";

				checks.compiler-concurrency = pkgs.runCommand "codescan-compiler-concurrency" {
					cliPhase = self.packages.${system}.default.buildPhase;
					unitPhase = self.packages.${system}.test-binaries.buildPhase;
					windowsAmd64UnitPhase = self.packages.${system}.test-binaries-mswin-amd64.buildPhase;
					windowsArm64UnitPhase = self.packages.${system}.test-binaries-mswin-arm64.buildPhase;
					cancellationPhase = self.packages.${system}.cancellation-native.buildPhase;
					passAsFile = [ "cliPhase" "unitPhase" "windowsAmd64UnitPhase" "windowsArm64UnitPhase" "cancellationPhase" ];
					nativeBuildInputs = [ pkgs.bash pkgs.coreutils pkgs.patch ];
				} ''
					set +e
					set -u
					zig() {
						[ "$1" = build ] || return 64
						printf 'call\n' >> "$PROBE_CALLS"
						local argument
						for argument in "$@"; do
							case "$argument" in -j*) printf '%s\n' "$argument" >> "$PROBE_JOBS" ;; esac
						done
					}
					export -f zig
					failed=0
					for phase in "$cliPhasePath" "$unitPhasePath" "$windowsAmd64UnitPhasePath" "$windowsArm64UnitPhasePath" "$cancellationPhasePath"; do
						for cores in 1 4 12; do
							export PROBE_CALLS="$TMPDIR/calls" PROBE_JOBS="$TMPDIR/jobs"
							: > "$PROBE_CALLS"
							: > "$PROBE_JOBS"
							probe="$TMPDIR/$(basename "$phase")-$cores"
							mkdir "$probe" || exit "$?"
							if (cd "$probe" && env NIX_BUILD_CORES="$cores" out="$probe/product" bash "$phase"); then :; else failed=1; fi
							if [ "$(< "$PROBE_CALLS")" != call ] || [ "$(< "$PROBE_JOBS")" != "-j$cores" ]; then
								printf 'compiler phase did not request exactly one -j%s build\n' "$cores" >&2
								failed=1
							fi
						done
					done
					[ "$failed" -eq 0 ] || exit 1
					touch "$out"
				'';

				# Reuse the complete prepared runtime suite inside the Nix sandbox.
				# Compilation stays in separate reusable artifact derivations.
				checks.test = pkgs.stdenv.mkDerivation {
					pname = "codescan-test";
					version = "0.1.0";
					bashSourceContract = self.checks.${system}.bash-source;
					compilerConcurrencyContract = self.checks.${system}.compiler-concurrency;
					luaSourceContract = self.checks.${system}.lua-source;
					goSourceContract = self.checks.${system}.go-source;
					rubySourceContract = self.checks.${system}.ruby-source;
					asmSourceContract = self.checks.${system}.asm-source;
					llvmSourceContract = self.checks.${system}.llvm-source;
					nixSourceContract = self.checks.${system}.nix-source;
					clojureSourceContract = self.checks.${system}.clojure-source;
					erlangSourceContract = self.checks.${system}.erlang-source;
					ocamlSourceContract = self.checks.${system}.ocaml-source;
					cancellationArtifactContract = self.checks.${system}.cancellation-artifacts;
					windowsHarnessContract = self.checks.${system}.windows-cancellation-harness;
					publicationLockContract = self.checks.${system}.publication-lock;
					publicationSerializationContract = self.checks.${system}.publication-serialization;
					# Both Linux test jobs must pass before packaging. Rebuilding
					# their portable site on Darwin bootstraps GHC from source.
					# Keep checks.pages separately available on every host.
					pagesContract = if pkgs.stdenv.isLinux then self.checks.${system}.pages else null;
					swiftScannerContract = self.checks.${system}.swift-scanner-shifts;
					src = ./.;
					nativeBuildInputs = runtimeTools;
					dontConfigure = true;
					dontFixup = true;
					buildPhase = ''
						export HOME="$TMPDIR/home"
						export XDG_CONFIG_HOME="$TMPDIR/config" XDG_DATA_HOME="$TMPDIR/data"
						export XDG_STATE_HOME="$TMPDIR/state" XDG_CACHE_HOME="$TMPDIR/cache"
						export XDG_RUNTIME_DIR="$TMPDIR/runtime" TEST_WORKSPACE="$TMPDIR/workspace"
						mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_CACHE_HOME" "$XDG_RUNTIME_DIR" "$TEST_WORKSPACE"
						patchShebangs build run reindex_all scripts/ci-build scripts/ci-verify-macos-arm64 tests
						git init -q
						git add .
						export CODESCAN_TEST_BIN=${self.packages.${system}.default}/bin/codescan
						export CODESCAN_TEST_DB_BIN=${self.packages.${system}.test-binaries}/bin/mk-test-db
						export CODESCAN_UNIT_TEST_BIN=${self.packages.${system}.test-binaries}/bin/codescan-unit-tests
						export CODESCAN_PUBLICATION_TOOLS=${self.packages.${system}.publication-tools}
						export CODESCAN_EXPECT_PF=${nativePF} CODESCAN_EXPECT_VARIANT="${if pkgs.stdenv.isLinux then "musl" else ""}"
						export OLLAMA_URL=http://127.0.0.1:1
						bash ./tests/run-prepared
					'';
					installPhase = ''
						mkdir -p $out
						echo "available runtime suites passed; live-provider exclusions are recorded in the build log" > $out/result
					'';
				};

				devShells.default = pkgs.mkShell {
					packages = with pkgs; [
						zig_0_16
						git
						bash
						coreutils
						diffutils
						gnutar
						zip
						unzip
						ripgrep
						curl
						jq
						file
						sqlite
						luajit
						luajitPackages.cjson
					] ++ [ profilingPackage ] ++ pkgs.lib.optionals pkgs.stdenv.isLinux [ pkgs.bubblewrap ];
					shellHook = "
						export CODESCAN_TEST_PATH=\"${pkgs.lib.makeBinPath runtimeTools}\"
						export CODESCAN_PUBLICATION_TOOLS=\"${self.packages.${system}.publication-tools}\"
						export SQLITE_VEC_SQLITE_AMALGAMATION_DIR=\"${sqlite-amalgamation}\"
						export CODESCAN_GRAMMAR_ROOT=\"${grammarSources}\"
						export ZIG_LIB_DIR=\"${zigStdlib}\"
						export ZIG_GLOBAL_CACHE_DIR=\"\${ZIG_GLOBAL_CACHE_DIR:-$HOME/.cache/zig}\"
						export ZIG_LOCAL_CACHE_DIR=\"\${ZIG_LOCAL_CACHE_DIR:-$PWD/zig-cache}\"
						export NIX_CFLAGS_COMPILE=\"\"
					";
				};
			}
		);
}
