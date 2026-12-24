const std = @import("std");
const model = @import("model.zig");
const util = @import("extract_util.zig");

const ts = @cImport({
	@cInclude("tree_sitter/api.h");
});
extern fn tree_sitter_rust() *ts.TSLanguage;

// @big_o {"function":"extract_rust::extract","id":"rs_source","n":"source bytes plus emitted bytes","work":"tree traversal and output copies","model":"O(n)","basis":"ordinary Rust parse"}
pub fn extract(allocator: std.mem.Allocator, file_path: []const u8, source: []const u8) ![]model.Symbol {
	return extractItems(allocator, file_path, source, source, false);
}

// @big_o {"function":"extract_rust::extractRattle","id":"rt_source","n":"source bytes plus emitted bytes","work":"projection and extraction","model":"O(n)","basis":"ordinary Rust parse"}
pub fn extractRattle(allocator: std.mem.Allocator, file_path: []const u8, source: []const u8) ![]model.Symbol {
	const view = try @import("rattle.zig").rustView(allocator, source);
	defer allocator.free(view);
	return extractItems(allocator, file_path, source, view, true);
}

// @big_o {"function":"extract_rust::extractItems","id":"rs_items","n":"tree nodes plus emitted bytes","work":"cursor visits and copies","model":"O(n)","basis":"ordinary Rust parse"}
fn extractItems(
	allocator: std.mem.Allocator,
	file_path: []const u8,
	source: []const u8,
	parsed: []const u8,
	comptime rattle: bool,
) ![]model.Symbol {
	const parser = ts.ts_parser_new() orelse return error.ParseFailed;
	defer ts.ts_parser_delete(parser);

	if (!ts.ts_parser_set_language(parser, tree_sitter_rust())) {
		return error.ParseFailed;
	}

	const tree = ts.ts_parser_parse_string(
		parser,
		null,
		parsed.ptr,
		@intCast(source.len),
	) orelse return error.ParseFailed;
	defer ts.ts_tree_delete(tree);

	var results = @as(std.ArrayListUnmanaged(model.Symbol), .empty);
	errdefer {
		for (results.items) |*sym| sym.deinit(allocator);
		results.deinit(allocator);
	}

	var lines = try util.splitLines(allocator, source);
	defer lines.deinit(allocator);

	var cursor = ts.ts_tree_cursor_new(ts.ts_tree_root_node(tree));
	defer ts.ts_tree_cursor_delete(&cursor);

	var done = false;
	while (!done) {
		const node = ts.ts_tree_cursor_current_node(&cursor);
		const ty = std.mem.span(ts.ts_node_type(node));
		const function = std.mem.eql(u8, ty, "function_item") or (rattle and std.mem.eql(u8, ty, "function_signature_item"));
		if (function or isNamedDecl(node) or (rattle and std.mem.eql(u8, ty, "associated_type"))) {
			if (try extractNamedDecl(allocator, file_path, source, parsed, lines.items, node, rattle, function)) |symbol| {
				var owned = symbol;
				errdefer owned.deinit(allocator);
				try results.append(allocator, owned);
			}
		}

		if (ts.ts_tree_cursor_goto_first_child(&cursor)) continue;
		if (ts.ts_tree_cursor_goto_next_sibling(&cursor)) continue;

		while (true) {
			if (!ts.ts_tree_cursor_goto_parent(&cursor)) {
				done = true;
				break;
			}
			if (ts.ts_tree_cursor_goto_next_sibling(&cursor)) break;
		}
	}

	return results.toOwnedSlice(allocator);
}

fn isNamedDecl(node: ts.TSNode) bool {
	const ty = std.mem.span(ts.ts_node_type(node));
	return std.mem.eql(u8, ty, "struct_item") or
		std.mem.eql(u8, ty, "enum_item") or
		std.mem.eql(u8, ty, "trait_item") or
		std.mem.eql(u8, ty, "impl_item") or
		std.mem.eql(u8, ty, "type_item") or
		std.mem.eql(u8, ty, "const_item") or
		std.mem.eql(u8, ty, "static_item") or
		std.mem.eql(u8, ty, "mod_item");
}

// @big_o {"function":"extract_rust::extractNamedDecl","id":"rs_decl","n":"declaration and path bytes","work":"signature, documentation and name copies","model":"O(n)"}
fn extractNamedDecl(
	allocator: std.mem.Allocator,
	file_path: []const u8,
	source: []const u8,
	parsed: []const u8,
	lines: []const []const u8,
	node: ts.TSNode,
	comptime rattle: bool,
	function: bool,
) !?model.Symbol {
	// Try "name" field first, then "type" for impl items
	var name_node = ts.ts_node_child_by_field_name(node, "name", "name".len);
	if (ts.ts_node_is_null(name_node)) {
		name_node = ts.ts_node_child_by_field_name(node, "type", "type".len);
	}
	if (ts.ts_node_is_null(name_node)) return null;
	const name = nodeText(source, name_node);
	if (name.len == 0) return null;

	const start = ts.ts_node_start_byte(node);
	const body = ts.ts_node_child_by_field_name(node, "body", "body".len);
	var end: usize = if (ts.ts_node_is_null(body)) ts.ts_node_end_byte(node) else ts.ts_node_start_byte(body);
	if (end < start or end > source.len) return null;
	var doc_node = node;
	if (rattle) {
		// A trait method can end in a semicolon instead of a body. Trim
		// the projected suffix, then slice only the original source.
		if (function and end > start and parsed[end - 1] == ';') end -= 1;
		while (true) {
			const prev = ts.ts_node_prev_named_sibling(doc_node);
			if (ts.ts_node_is_null(prev) or !std.mem.eql(u8, std.mem.span(ts.ts_node_type(prev)), "attribute_item")) break;
			doc_node = prev;
		}
	}
	const length = std.mem.trimEnd(u8, parsed[start..end], " \t\r\n").len;
	const language = try allocator.dupe(u8, if (rattle) "rattle" else "rust");
	errdefer allocator.free(language);
	const path = try allocator.dupe(u8, file_path);
	errdefer allocator.free(path);
	const owned_name = try allocator.dupe(u8, name);
	errdefer allocator.free(owned_name);
	const signature = try allocator.dupe(u8, source[start..][0..length]);
	errdefer allocator.free(signature);
	const kind = if (rattle and function) try allocator.dupe(u8, "fn") else null;
	errdefer if (kind) |value| allocator.free(value);
	const scope = if (function and isMethod(node)) try allocator.dupe(u8, "method") else null;
	errdefer if (scope) |value| allocator.free(value);
	return model.Symbol{
		.language = language,
		.file_path = path,
		.name = owned_name,
		.signature = signature,
		.symbol_kind = kind,
		.symbol_scope = scope,
		.doc_comment = try util.extractDocComment(allocator, lines, ts.ts_node_start_point(doc_node).row, .{
			.line_prefixes = &.{ "///", "//" },
			.block_start = "/**",
			.block_end = "*/",
		}),
		.start_line = ts.ts_node_start_point(node).row + 1,
		.end_line = ts.ts_node_end_point(node).row + 1,
	};
}

// A method is a direct child of an impl or trait declaration list.
// Neither a module function nor a local function in a method qualifies.
// @big_o {"function":"extract_rust::isMethod","id":"rs_method","n":"ancestor levels","work":"parent lookups","model":"O(1)"}
fn isMethod(node: ts.TSNode) bool {
	const list = ts.ts_node_parent(node);
	if (ts.ts_node_is_null(list) or !std.mem.eql(u8, std.mem.span(ts.ts_node_type(list)), "declaration_list")) return false;
	const owner = ts.ts_node_parent(list);
	if (ts.ts_node_is_null(owner)) return false;
	const ty = std.mem.span(ts.ts_node_type(owner));
	return std.mem.eql(u8, ty, "impl_item") or std.mem.eql(u8, ty, "trait_item");
}

fn nodeText(source: []const u8, node: ts.TSNode) []const u8 {
	const start = @as(usize, @intCast(ts.ts_node_start_byte(node)));
	const end = @as(usize, @intCast(ts.ts_node_end_byte(node)));
	if (start >= source.len or end <= start or end > source.len) return "";
	return source[start..end];
}

test "extract finds rust structs and enums" {
	const allocator = std.testing.allocator;
	const source =
		"/// A color\n" ++
		"enum Color {\n" ++
		"    Red,\n" ++
		"    Green,\n" ++
		"}\n" ++
		"\n" ++
		"struct Point {\n" ++
		"    x: f64,\n" ++
		"    y: f64,\n" ++
		"}\n";

	const symbols = try extract(allocator, "src/types.rs", source);
	defer {
		for (symbols) |*sym| sym.deinit(allocator);
		allocator.free(symbols);
	}

	try std.testing.expectEqual(@as(usize, 2), symbols.len);
	try std.testing.expectEqualStrings("Color", symbols[0].name);
	try std.testing.expectEqualStrings("A color", symbols[0].doc_comment.?);
	try std.testing.expectEqualStrings("Point", symbols[1].name);
}

test "extract finds rust functions" {
	const allocator = std.testing.allocator;
	const source =
		"/// adds\n" ++
		"fn add(a: i32, b: i32) -> i32 { a + b }\n";

	const symbols = try extract(allocator, "src/lib.rs", source);
	defer {
		for (symbols) |*sym| sym.deinit(allocator);
		allocator.free(symbols);
	}

	try std.testing.expectEqual(@as(usize, 1), symbols.len);
	try std.testing.expectEqualStrings("add", symbols[0].name);
	try std.testing.expectEqualStrings("adds", symbols[0].doc_comment.?);
}
