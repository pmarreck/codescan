//! Bounded, synchronous adapter for one sample symbol. No host imports.
const std = @import("std");
const search = @import("src/search.zig");

var bytes: [1024]u8 = undefined;
var scratch: [128 * 1024]u8 = undefined;

export fn input() usize {
	return @intFromPtr(&bytes);
}

export fn capacity() usize {
	return bytes.len;
}

// The four UTF-8 fields are packed consecutively. Check lengths before
// slicing, even for a caller passing values that would wrap a wasm32 sum.
export fn score(query_len: u32, name_len: u32, signature_len: u32, body_len: u32) f32 {
	if (query_len > 512 or name_len == 0) return -1;
	if (@as(u64, query_len) + name_len + signature_len + body_len > bytes.len) return -1;
	const query = bytes[0..query_len];
	if (std.mem.trim(u8, query, " \t\r\n").len == 0) return -1;
	const signature_start = query_len + name_len;
	const body_start = signature_start + signature_len;
	var arena = std.heap.FixedBufferAllocator.init(&scratch);
	return search.scoreLexicalFields(arena.allocator(), query, .{
		.language = "python",
		.file_path = "",
		.name = bytes[query_len..signature_start],
		.signature = bytes[signature_start..body_start],
		.body = bytes[body_start..][0..body_len],
		.doc_comment = null,
		.start_line = 1,
		.end_line = 1,
	}, false) catch -1;
}
