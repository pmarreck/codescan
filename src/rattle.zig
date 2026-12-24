//! Translate Rattle's declaration syntax to an offset-identical Rust view.
//! See compiler/syntax/src/parser/{types,signatures,items}.rt and antt_text.rt.
//! The tree is for navigation only. Never return the view as source text.
const std = @import("std");
const syntax = @import("signature_syntax.zig").Rust;
const Tokens = syntax.Tokens;
const eq = std.mem.eql;

// @big_o {"function":"rattle::blank","id":"rt_blank","n":"span bytes","work":"byte visits","model":"O(n)"}
fn blank(span: []u8) void {
	for (span) |*b| if (b.* != '\n' and b.* != '\r') {
		b.* = ' ';
	};
}

// AnTT uses -- and nested {- -} comments, escaped names and byte literals.
// @big_o {"function":"rattle::anttEnd","id":"rt_antt","n":"AnTT bytes","work":"scanner advances","model":"O(n)"}
fn anttEnd(text: []const u8, open: usize) ?usize {
	var depth: usize = 1;
	var comments: usize = 0;
	var gap = true;
	var i = open + 1;
	while (i < text.len) : (i += 1) {
		const rest = text[i..];
		if (std.mem.startsWith(u8, rest, "{-")) {
			comments += 1;
			i += 1;
		} else if (comments > 0) {
			if (std.mem.startsWith(u8, rest, "-}")) {
				comments -= 1;
				i += 1;
				gap = true;
			}
		} else if (gap and std.mem.startsWith(u8, rest, "--")) {
			i = std.mem.indexOfScalarPos(u8, text, i, '\n') orelse return null;
		} else if (std.mem.startsWith(u8, rest, "«")) {
			i = (std.mem.indexOfPos(u8, text, i + 2, "»") orelse return null) + 1;
			gap = true;
		} else if (gap and rest.len >= 4 and rest[0] == 'b' and rest[1] == '\'' and rest[3] == '\'') {
			i += 3;
			gap = false;
		} else {
			switch (text[i]) {
				'{' => depth += 1,
				'}' => {
					depth -= 1;
					if (depth == 0) return i + 1;
				},
				'"' => {
					i += 1;
					while (i < text.len and text[i] != '"' and text[i] != '\n') : (i += 1) {
						if (text[i] == '\\' and i + 1 < text.len) i += 1;
					}
					if (i == text.len) return null;
				},
				else => {},
			}
			gap = std.ascii.isWhitespace(text[i]) or std.mem.indexOfScalar(u8, "(){}.;,@\"", text[i]) != null;
		}
	}
	return null;
}

// @big_o {"function":"rattle::rawEnd","id":"rt_raw","n":"literal bytes","work":"delimiter comparisons","model":"O(n)"}
fn rawEnd(text: []const u8, offset: usize) ?usize {
	var i = offset;
	while (i < text.len and text[i] == '#') i += 1;
	if (i == text.len or text[i] != '"') return null;
	const hashes = text[offset..i];
	while (std.mem.indexOfScalarPos(u8, text, i + 1, '"')) |close| {
		if (std.mem.startsWith(u8, text[close + 1 ..], hashes)) return close + 1 + hashes.len;
		i = close;
	}
	return text.len;
}

// @big_o {"function":"rattle::clause","id":"rt_clause","n":"keyword bytes","work":"fixed keyword tests","model":"O(1)"}
fn clause(token: []const u8) bool {
	for ([_][]const u8{ "requires", "ensures", "always", "canceled", "cost", "panics_only_if", "spec", "total_if" }) |word| {
		if (eq(u8, token, word)) return true;
	}
	return false;
}

// @big_o {"function":"rattle::rustView","id":"rt_view","n":"source bytes","work":"token and clause visits","model":"O(n)"}
pub fn rustView(allocator: std.mem.Allocator, source: []const u8) ![]u8 {
	const view = try allocator.dupe(u8, source);
	var tokens = Tokens{ .text = source };
	var header: enum { other, function, implementation } = .other;
	var groups: usize = 0;
	var previous: []const u8 = "";
	while (tokens.next()) |word| {
		const start = tokens.offset - word.len;
		defer previous = word;
		if (eq(u8, word, "r") or eq(u8, word, "br")) {
			if (rawEnd(source, tokens.offset)) |end| tokens.offset = end;
		}
		// An array return type [T; N] contains a semicolon, not a
		// declaration terminator. Attributes also contain arbitrary words.
		if (eq(u8, word, "(") or eq(u8, word, "[")) groups += 1;
		if (eq(u8, word, ")") or eq(u8, word, "]")) groups -|= 1;
		if (groups != 0) continue;

		var probe = tokens;
		if (eq(u8, word, "fn")) {
			if (syntax.word((probe.next() orelse break)[0])) header = .function;
		} else if (eq(u8, word, "impl") and header != .function) {
			header = .implementation;
		} else if (eq(u8, word, "{") or eq(u8, word, "}") or eq(u8, word, ";")) {
			header = .other;
		} else if (header == .implementation and eq(u8, word, "as")) {
			if (syntax.word((probe.next() orelse break)[0])) {
				blank(view[start..probe.offset]);
				tokens = probe;
			}
		} else if (eq(u8, word, "ghost") or eq(u8, word, "prove") or
			(header == .function and (clause(word) or eq(u8, word, "for"))))
		{
			const ghost = eq(u8, word, "ghost");
			const proof = eq(u8, word, "prove");
			var next = probe.next() orelse break;
			var separator: ?usize = null;
			if (proof) {
				if (!eq(u8, next, "!")) continue;
				next = probe.next() orelse break;
			} else if (ghost) {
				if (syntax.word(next[0])) {
					next = probe.next() orelse break;
					if (!eq(u8, next, ":") and !eq(u8, next, "=")) continue;
					separator = probe.offset - 1;
					next = probe.next() orelse break;
				}
			} else if (eq(u8, word, "for")) {
				if (next[0] != '"') continue;
				next = probe.next() orelse break;
			} else {
				// Contextual words like 'cost' may also be types or names.
				if (eq(u8, previous, "->") or eq(u8, previous, "::") or eq(u8, previous, ":") or
					eq(u8, previous, "fn") or eq(u8, previous, "&") or eq(u8, previous, "impl")) continue;
				if (eq(u8, next, "*")) next = probe.next() orelse break;
				if (syntax.word(next[0])) next = probe.next() orelse break;
			}
			if (!eq(u8, next, "{")) continue;
			const open = probe.offset - 1;
			probe.offset = anttEnd(source, open) orelse break;
			if (ghost and header != .function) {
				var tail = probe;
				var after = tail.next() orelse "";
				if (eq(u8, after, "=") and eq(u8, tail.next() orelse "", "{")) {
					tail.offset = anttEnd(source, tail.offset - 1) orelse break;
					probe = tail;
					after = tail.next() orelse "";
				}
				if (separator) |sep| {
					// Retain named members as associated items, fields as fields.
					blank(view[open..probe.offset]);
					view[open] = 'T';
					if (eq(u8, after, ";")) {
						@memcpy(view[start..][0..5], "type ");
						view[sep] = '=';
					} else blank(view[start..][0..5]);
					tokens = probe;
					continue;
				}
				if (eq(u8, after, ";")) probe = tail;
			}
			blank(view[start..probe.offset]);
			tokens = probe;
		}
	}
	return view;
}

test "contracts are transparent to Rust parsing without shifting UTF-8 or CRLF offsets" {
	const allocator = std.testing.allocator;
	const prefix = "fn cost<'a>(x: &'a [u8]) -> [u8; 2]\r\n";
	const body = "{ [x[0], x[1]] }\r\nfn after() {}";
	const clauses =
		"requires bound { length x.now ≥ 2 }\r\n" ++
		"ensures {\r\n  record { a = \"}\"; b = «}»; c = b'}' } -- }\r\n}\r\n" ++
		"always io { {- nested {- } -} -} P } canceled { Q } cost steps { 42 }\r\n";
	const source = prefix ++ clauses ++ body;
	const view = try rustView(allocator, source);
	defer allocator.free(view);
	try std.testing.expectEqual(source.len, view.len);
	try std.testing.expectEqualStrings(prefix, view[0..prefix.len]);
	try std.testing.expectEqualStrings(body, view[prefix.len + clauses.len ..]);
	for (clauses, view[prefix.len..][0..clauses.len]) |ch, masked| {
		try std.testing.expectEqual(if (ch == '\r' or ch == '\n') ch else @as(u8, ' '), masked);
	}
}
