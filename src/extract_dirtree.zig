const std = @import("std");
const model = @import("model.zig");

pub const language = "dirtree";
pub const annotation_kind = "annotation";

pub fn matchesPath(path: []const u8) bool {
	return std.mem.eql(u8, std.fs.path.basename(path), ".dirtree-state");
}

const Annotation = struct {
	description: []const u8,
	line: usize,
};

pub fn extract(allocator: std.mem.Allocator, state_path: []const u8, source: []const u8) ![]model.Symbol {
	var annotations: std.StringArrayHashMapUnmanaged(Annotation) = .empty;
	defer annotations.deinit(allocator);
	var lines = std.mem.splitScalar(u8, source, '\n');
	var line_number: usize = 0;

	while (lines.next()) |raw| {
		line_number += 1;
		const header = splitEntry(raw) orelse continue;
		if (!std.mem.eql(u8, header.value, "[")) continue;
		const is_annotation = std.mem.eql(u8, header.key, "annotate");

		// Find the close before accepting entries. An interrupted write may
		// leave an unfinished block; another array's contents are not metadata.
		var block = lines;
		const first_line = line_number + 1;
		const closed = while (lines.next()) |line| {
			line_number += 1;
			if (std.mem.eql(u8, trim(line), "]")) break true;
		} else false;
		if (!closed) break;
		if (!is_annotation) continue;

		for (first_line..line_number) |entry_line| {
			const entry = splitEntry(block.next().?) orelse continue;
			if (!isRelativeTarget(entry.key) or !isText(entry.value, true)) continue;
			// Dirtree resolves repeated entries last-wins. Empty descriptions
			// are tombstones, including when they replace an earlier entry.
			try annotations.put(allocator, entry.key, .{ .description = entry.value, .line = entry_line });
		}
	}

	var symbols: std.ArrayListUnmanaged(model.Symbol) = .empty;
	errdefer {
		for (symbols.items) |*symbol| symbol.deinit(allocator);
		symbols.deinit(allocator);
	}
	for (annotations.keys(), annotations.values()) |target, entry| {
		if (entry.description.len == 0) continue;
		const symbol = try makeSymbol(allocator, state_path, target, entry);
		errdefer {
			var owned = symbol;
			owned.deinit(allocator);
		}
		try symbols.append(allocator, symbol);
	}
	return symbols.toOwnedSlice(allocator);
}

fn makeSymbol(allocator: std.mem.Allocator, state_path: []const u8, target: []const u8, entry: Annotation) !model.Symbol {
	const name = if (std.fs.path.dirname(state_path)) |dir|
		if (std.mem.eql(u8, target, ".")) try allocator.dupe(u8, dir) else try std.fmt.allocPrint(allocator, "{s}/{s}", .{ dir, target })
	else
		try allocator.dupe(u8, target);
	errdefer allocator.free(name);
	const signature = try std.fmt.allocPrint(allocator, "{s}: {s}", .{ name, entry.description });
	errdefer allocator.free(signature);
	const file_path = try allocator.dupe(u8, state_path);
	errdefer allocator.free(file_path);
	const lang = try allocator.dupe(u8, language);
	errdefer allocator.free(lang);
	const symbol_kind = try allocator.dupe(u8, annotation_kind);
	return .{
		.language = lang,
		.file_path = file_path,
		.name = name,
		.signature = signature,
		.doc_comment = null,
		.symbol_kind = symbol_kind,
		.start_line = entry.line,
		.end_line = entry.line,
	};
}

fn trim(value: []const u8) []const u8 {
	return std.mem.trim(u8, value, " \t\r");
}

fn splitEntry(raw: []const u8) ?struct { key: []const u8, value: []const u8 } {
	const line = trim(raw);
	if (line.len == 0 or line[0] == '#') return null;
	const equals = std.mem.indexOfScalar(u8, line, '=') orelse return null;
	return .{ .key = trim(line[0..equals]), .value = trim(line[equals + 1 ..]) };
}

fn isRelativeTarget(path: []const u8) bool {
	// Dirtree writes forward-slash paths. Do not publish absolute paths or
	// parent traversals as targets, regardless of the host OS.
	if (path.len == 0 or !isText(path, false)) return false;
	if (std.mem.indexOfScalar(u8, path, '\\') != null) return false;
	if (path.len >= 2 and std.ascii.isAlphabetic(path[0]) and path[1] == ':') return false;
	if (std.mem.eql(u8, path, ".")) return true;
	var components = std.mem.splitScalar(u8, path, '/');
	while (components.next()) |component| {
		if (component.len == 0 or std.mem.eql(u8, component, ".") or std.mem.eql(u8, component, "..")) return false;
	}
	return true;
}

fn isText(value: []const u8, allow_tabs: bool) bool {
	if (!std.unicode.utf8ValidateSlice(value)) return false;
	for (value) |byte| {
		if ((byte < 0x20 or byte == 0x7f) and !(allow_tabs and byte == '\t')) return false;
	}
	return true;
}
