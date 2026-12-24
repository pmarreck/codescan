const std = @import("std");
const model = @import("model.zig");
const kind = @import("kind.zig");
const plugin = @import("plugin.zig");
const Registry = plugin.Registry;
const Extractor = plugin.Extractor;
const defaultRegistry = plugin.defaultRegistry;

test "Python registry classifies source and stubs without accepting generated files" {
	const registry = defaultRegistry();
	const paths = [_][]const u8{ "main.py", "types.pyi", "path with spaces/café.py", "cache.pyc", "cache.pyo", "notebook.ipynb", "script.py.txt" };
	const accepted = [_]bool{ true, true, true, false, false, false, false };
	for (paths, accepted) |path, expected| {
		const found = registry.find(path);
		try std.testing.expectEqual(expected, found != null and std.mem.eql(u8, found.?.language, "python"));
	}
	try std.testing.expectEqual(kind.Kind.code, registry.kindForLanguage("python").?);
}

test "Roc files select a code extractor and retain names and documentation" {
	const registry = defaultRegistry();
	const paths = [_][]const u8{ "main.roc", "src/Label.roc", "path with spaces/example.roc" };
	for (paths) |path| {
		const found = registry.find(path);
		try std.testing.expect(found != null);
		try std.testing.expectEqualStrings("roc", found.?.language);
		try std.testing.expectEqual(kind.Kind.code, found.?.kind);
	}
	const allocator = std.testing.allocator;
	const symbols = try registry.find("main.roc").?.extract(allocator, "main.roc", "## Adds numbers\nadd : I64, I64 -> I64\nadd = |a, b| a + b\n");
	defer {
		for (symbols) |*sym| sym.deinit(allocator);
		allocator.free(symbols);
	}
	try std.testing.expectEqual(@as(usize, 1), symbols.len);
	try std.testing.expectEqualStrings("add", symbols[0].name);
	try std.testing.expectEqualStrings("Adds numbers", symbols[0].doc_comment.?);
	try std.testing.expectEqualStrings("fn", symbols[0].symbol_kind.?);
	try std.testing.expectEqualStrings("add : I64, I64 -> I64", symbols[0].signature);
	try std.testing.expectEqual(@as(usize, 2), symbols[0].start_line);
	try std.testing.expectEqual(@as(usize, 3), symbols[0].end_line);
}

test "registry finds extractor by extension" {
	const reg = Registry{
		.extractors = &[_]Extractor{
			.{
				.language = "zig",
				.kind = .code,
				.extensions = &[_][]const u8{".zig"},
				.ignore_patterns = &[_][]const u8{},
				.extract = dummyExtract,
			},
			.{
				.language = "elixir",
				.kind = .code,
				.extensions = &[_][]const u8{".ex"},
				.ignore_patterns = &[_][]const u8{},
				.extract = dummyExtract,
			},
		},
	};

	const found = reg.find("src/main.zig") orelse return error.TestExpectedEqual;
	try std.testing.expectEqualStrings("zig", found.language);
	try std.testing.expect(reg.find("lib/app.ex") != null);
	try std.testing.expect(reg.find("README.md") == null);
}

test "default registry classifies the approved language matrix over a path set" {
	const Case = struct {
		path: []const u8,
		language: []const u8,
	};
	const cases = [_]Case{
		.{ .path = "shell/config.fish", .language = "fish" },
		.{ .path = "shell/pipeline.nu", .language = "nushell" },
		.{ .path = "shell/profile.ps1", .language = "powershell" },
		.{ .path = "shell/module.psm1", .language = "powershell" },
		.{ .path = "shell/package.psd1", .language = "powershell" },
		.{ .path = "shell/tool.tcl", .language = "tcl" },
		.{ .path = "shell/library.tm", .language = "tcl" },
		.{ .path = "shell/release.osh", .language = "oil" },
		.{ .path = "shell/upgrade.ysh", .language = "oil" },
		.{ .path = "src/Library.fs", .language = "fsharp" },
		.{ .path = "src/Library.fsi", .language = "fsharp" },
		.{ .path = "scripts/check.fsx", .language = "fsharp" },
		.{ .path = "src/Main.elm", .language = "elm" },
		.{ .path = "src/main.rt", .language = "rattle" },
		.{ .path = "src/main.rs", .language = "rust" },
		.{ .path = "src/main.gleam", .language = "gleam" },
		.{ .path = "src/core.scm", .language = "scheme" },
		.{ .path = "src/base.ss", .language = "scheme" },
		.{ .path = "src/main.rkt", .language = "racket" },
		.{ .path = "src/data.rktd", .language = "racket" },
		.{ .path = "src/manual.scrbl", .language = "racket" },
		.{ .path = "src/system.lisp", .language = "common-lisp" },
		.{ .path = "src/system.asd", .language = "common-lisp" },
		.{ .path = "src/main.sml", .language = "sml" },
		.{ .path = "src/signature.sig", .language = "sml" },
		.{ .path = "src/module.fun", .language = "sml" },
		.{ .path = "wasm/codec.wat", .language = "wat" },
		.{ .path = "wasm/behavior.wast", .language = "wat" },
	};

	const registry = defaultRegistry();
	for (cases) |case| {
		const extractor = registry.find(case.path) orelse {
			std.debug.print("missing extractor for {s}\n", .{case.path});
			return error.TestExpectedEqual;
		};
		try std.testing.expectEqualStrings(case.language, extractor.language);
	}
}

test "registry prefers matcher when provided" {
	const reg = Registry{
		.extractors = &[_]Extractor{
			.{
				.language = "markdown",
				.kind = .doc,
				.extensions = &[_][]const u8{},
				.ignore_patterns = &[_][]const u8{},
				.matches_path = markdownMatch,
				.extract = dummyExtract,
			},
		},
	};

	try std.testing.expect(reg.find("README") != null);
	try std.testing.expect(reg.find("README.md") != null);
	try std.testing.expect(reg.find("docs/guide.txt") == null);
}

fn dummyExtract(
	allocator: std.mem.Allocator,
	file_path: []const u8,
	source: []const u8,
) anyerror![]model.Symbol {
	_ = file_path;
	_ = source;
	return allocator.alloc(model.Symbol, 0);
}

fn markdownMatch(path: []const u8) bool {
	const base = std.fs.path.basename(path);
	if (std.ascii.eqlIgnoreCase(base, "README")) return true;
	if (std.ascii.startsWithIgnoreCase(base, "README.")) return true;
	return false;
}
