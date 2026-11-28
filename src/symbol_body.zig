const std = @import("std");
const model = @import("model.zig");
const dirtree = @import("extract_dirtree.zig");

const max_body_bytes: usize = 16 * 1024; // 16 KB cap per symbol body

/// Structured metadata already carries its searchable text. Do not duplicate
/// it or rescan the whole source prefix for every annotation.
pub fn extract(allocator: std.mem.Allocator, source: []const u8, symbol: model.Symbol) !?[]const u8 {
	if (symbol.symbol_kind) |symbol_kind| {
		if (std.mem.eql(u8, symbol_kind, "frontmatter") or
			(std.mem.eql(u8, symbol.language, dirtree.language) and std.mem.eql(u8, symbol_kind, dirtree.annotation_kind)))
		{
			return null;
		}
	}
	return extractSourceBody(allocator, source, symbol.start_line, symbol.end_line);
}

/// Extract the source body for a symbol from source text, given its 1-based line range.
/// Returns an owned slice truncated to max_body_bytes, or null if the range is invalid.
fn extractSourceBody(allocator: std.mem.Allocator, source: []const u8, start_line: usize, end_line: usize) !?[]const u8 {
	if (start_line == 0 or end_line == 0 or start_line > end_line) return null;

	// Walk source to find byte offsets for the line range
	var line: usize = 1;
	var body_start: ?usize = null;
	if (start_line == 1) body_start = 0;

	for (source, 0..) |ch, i| {
		if (ch == '\n') {
			if (line == end_line) {
				// End of the last line we want (include the newline)
				const bs = body_start orelse return null;
				const raw = source[bs .. i + 1];
				const len = @min(raw.len, max_body_bytes);
				return try allocator.dupe(u8, raw[0..len]);
			}
			line += 1;
			if (line == start_line) {
				body_start = i + 1;
			}
		}
	}

	// Handle last line (no trailing newline)
	if (line >= start_line and line <= end_line) {
		const bs = body_start orelse return null;
		const raw = source[bs..];
		const len = @min(raw.len, max_body_bytes);
		return try allocator.dupe(u8, raw[0..len]);
	}

	return null;
}
