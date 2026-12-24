const std = @import("std");
const builtin = @import("builtin");
const about = @import("about.zig");
const build_options = @import("build_options");
const cli = @import("cli.zig");
const config = @import("config.zig");
const storage = @import("storage.zig");
const extract_util = @import("extract_util.zig");
const embedding = @import("embedding.zig");
const embedding_http = @import("embedding_http.zig");
const indexer = @import("indexer.zig");
const index_service = @import("index_service.zig");
const search = @import("search.zig");
const output = @import("output.zig");
const server = @import("server.zig");
const plugin = @import("plugin.zig");
const scan = @import("scan.zig");
const filters = @import("filters.zig");
const model = @import("model.zig");
const symbol_tree = @import("symbol_tree.zig");
const ts_symbols = @import("ts_symbols.zig");
const hashline = @import("hashline.zig");
const diff = @import("diff.zig");
const lsp = @import("lsp.zig");
const pcre2 = @import("pcre2.zig");
const watcher = @import("watcher.zig");
const freshness = @import("freshness.zig");
const freshness_service = @import("freshness_service.zig");
const pidfile = @import("pidfile.zig");
const watcher_mgmt = @import("watcher_mgmt.zig");
const progress_mod = @import("progress.zig");
const fs_watch = @import("fs_watch.zig");
const weights = @import("weights.zig");
const diagnostics = @import("diagnostics.zig");
const doctor = @import("doctor.zig");
const syslog = @import("syslog.zig");
const setup_model_text = @import("setup_model_text.zig");
const preflight = @import("preflight.zig");
const search_service = @import("search_service.zig");
const update_service = @import("update_service.zig");
const root_command = @import("root_command.zig");
const read_file_command = @import("read_file_command.zig");
const retirement = @import("retirement.zig");
const mcp_install = @import("mcp_install.zig");
const io_singleton = @import("io_singleton.zig");

/// File-scope atomic flag for POSIX signal handlers (which cannot capture closures).
var g_stop_flag: std.atomic.Value(bool) = std.atomic.Value(bool).init(false);

const Defaults = struct {
	output: cli.OutputFormat = .human,
	top_n: usize = 5,
	root_path: []const u8 = ".",
	db_path: []const u8 = ".codescan/index.sqlite3",
	embedding_url: []const u8 = "http://localhost:11434",
	embedding_model: []const u8 = "bge-large",
    embedding_dim: usize = 1024,
    batch_size: usize = 16,
	max_file_size: usize = 5 * 1024 * 1024,
	/// Verbatim watcher idle limit from config; parsed when the watcher starts
	/// so an invalid value fails loudly instead of silently defaulting.
	watcher_idle_timeout: ?[]const u8 = null,
	search_mode: search.SearchMode = .hybrid,
	fusion: search.FusionMode = .weighted_sum,
	rrf_k: f32 = 60,
	fts_mode: search.FtsMode = .broad,
	weight_vector: f32 = 0.7,
	weight_lexical: f32 = 0.3,
	min_score: f32 = 0.0,
	http_host: []const u8 = "127.0.0.1",
	http_port: u16 = 8123,
	include_docs: bool = false,
	include_node_modules: bool = false,
	index_type: []const u8 = "code,doc",
};

const Settings = struct {
	output: cli.OutputFormat,
	show_comments: bool,
    no_progress: bool,
	top_n: usize,
	root_path: []const u8,
	db_path: []const u8,
	db_path_owned: bool,
	embedding_url: []const u8,
	embedding_model: []const u8,
	embedding_model_owned: bool,
	embedding_dialect: embedding_http.ApiDialect = .ollama,
	embedding_auth_header: ?[]const u8 = null,
	embedding_auth_header_owned: bool = false,
	embedding_provider_configured: bool = false,
	embedding_model_configured: bool = false,
	embedding_dim: usize,
	batch_size: usize,
	max_file_size: usize,
	watcher_idle_timeout: ?[]const u8,
	search_mode: search.SearchMode,
	fusion: search.FusionMode,
	rrf_k: f32,
	fts_mode: search.FtsMode,
	weight_vector: f32,
	weight_lexical: f32,
	min_score: f32,
	include_docs: bool,
	docs_only: bool,
	comments_only: bool,
	include_node_modules: bool,
	index_ext: ?[]const u8,
	index_type: ?[]const u8,
	search_ext: ?[]const u8,
	search_type: ?[]const u8,
	search_lang: ?[]const u8,
	search_symbol_kind: ?[]const u8,
	primary_lang: ?[]const u8,
	ignore_global: []const []const u8,
	always_include: []const []const u8,
	ignore_lang: []const config.IgnoreOverride,
	lsp_overrides: []const config.LspOverride,
	http_host: []const u8,
	http_port: u16,
	search_weights: ?*const weights.Table,

	fn deinit(self: *Settings, allocator: std.mem.Allocator) void {
		if (self.db_path_owned) allocator.free(self.db_path);
		if (self.embedding_model_owned) allocator.free(self.embedding_model);
		if (self.embedding_auth_header_owned) allocator.free(self.embedding_auth_header.?);
		self.* = undefined;
	}
};

fn mcpSettings(value: Settings) @import("mcp.zig").Settings {
	return .{
		.root_path = value.root_path,
		.db_path = value.db_path,
		.lsp_overrides = value.lsp_overrides,
		.embedding_url = value.embedding_url,
		.embedding_dialect = value.embedding_dialect,
		.embedding_auth_header = value.embedding_auth_header,
		.embedding_model = value.embedding_model,
		.embedding_dim = value.embedding_dim,
		.batch_size = value.batch_size,
		.max_file_size = value.max_file_size,
		.index_ext = value.index_ext,
		.index_type = value.index_type,
		.search_top_n = value.top_n,
		.search_mode = value.search_mode,
		.search_fusion = value.fusion,
		.search_rrf_k = value.rrf_k,
		.search_fts_mode = value.fts_mode,
		.search_weight_vector = value.weight_vector,
		.search_weight_lexical = value.weight_lexical,
		.search_min_score = value.min_score,
		.search_ext = value.search_ext,
		.search_type = value.search_type,
		.search_lang = value.search_lang,
		.search_symbol_kind = value.search_symbol_kind,
		.primary_lang = value.primary_lang,
		.include_docs = value.include_docs,
		.docs_only = value.docs_only,
		.comments_only = value.comments_only,
		.ignore_global = value.ignore_global,
		.always_include = value.always_include,
		.ignore_lang = value.ignore_lang,
		.include_node_modules = value.include_node_modules,
		.search_weights = value.search_weights,
	};
}

const McpSettingsSource = struct {
	parsed: cli.Parsed,
	root: []const u8,

	/// The supplied request arena owns every borrowed setting through rendering.
	fn load(ctx: *anyopaque, allocator: std.mem.Allocator) !@import("mcp.zig").Settings {
		const self: *McpSettingsSource = @ptrCast(@alignCast(ctx));
		const cfg = try loadConfig(allocator, self.root);
		const table = try allocator.create(weights.Table);
		table.* = try loadWeights(allocator, self.root);
		var resolved = try resolveSettings(allocator, self.parsed, cfg, self.root);
		resolved.search_weights = table;
		return mcpSettings(resolved);
	}
};


pub fn main(init: std.process.Init) !void {
	const allocator = init.gpa;
	const io = init.io;
	// CONTRACT: `io_singleton.set(io)` MUST be the first call before any
	// code path can reach `io_singleton.getOrInit()`. The watcher daemon is
	// spawned via `std.process.spawn(...self_exe..."watch"...)`, which
	// re-enters `pub fn main` in a fresh process — set() still runs here
	// before any watcher code. Audited 2026-06-02 (PLAN.md Phase 5b).
	io_singleton.set(io);
	io_singleton.setEnvMap(init.environ_map);

	const args_slice = try init.minimal.args.toSlice(init.arena.allocator());
	const args = try allocator.alloc([]const u8, args_slice.len);
	defer allocator.free(args);
	for (args_slice, 0..) |a, i| args[i] = a;

    var built_json_args: ?JsonEnvelopeArgs = null;
    defer if (built_json_args) |*value| value.deinit(allocator);

    const parse_args = blk: {
        if (shouldAttemptJsonEnvelope(args, std.Io.File.stdin().isTty(io) catch false)) {
            const stdin_text = try readStdin(allocator);
            defer allocator.free(stdin_text);
            const trimmed = std.mem.trim(u8, stdin_text, " \t\r\n");
            if (trimmed.len > 0 and (trimmed[0] == '{' or trimmed[0] == '[')) {
                built_json_args = try parseJsonEnvelopeArgs(allocator, trimmed, args[0]);
                break :blk built_json_args.?.args;
            }
        }
        break :blk args;
    };

	var stdout_buf: [4096]u8 = undefined;
	var stdout_writer = std.Io.File.stdout().writer(io_singleton.getOrInit(), &stdout_buf);
	const stdout = &stdout_writer.interface;

    var parsed = cli.parse(allocator, parse_args) catch |err| {
		if (isUsageError(err)) {
			var stderr_buf: [4096]u8 = undefined;
			var stderr_writer = io_singleton.stderrWriter(&stderr_buf);
			const stderr = &stderr_writer.interface;
			if (cli.last_err_context.len > 0) {
				_ = stderr.print("error: {s} for {s}\n\n", .{ usageErrorMessage(err), cli.last_err_context }) catch {};
			} else {
				_ = stderr.print("error: {s}\n\n", .{usageErrorMessage(err)}) catch {};
            }
            _ = printUsage(stderr, null) catch {};
			_ = stderr.flush() catch {};
			std.process.exit(64);
		}
		return err;
	};
	defer parsed.deinit(allocator);

	if (parsed.command == .about) {
		const platform = about.forTarget(builtin.os.tag, builtin.cpu.arch, builtin.abi) orelse return error.UnsupportedPlatform;
		const text = try about.format(allocator, build_options.version, platform);
		defer allocator.free(text);
		try stdout.writeAll(text);
		try stdout.flush();
		return;
	}

	if (parsed.command == .help) {
        try printUsage(stdout, parsed.help_topic);
		try stdout.flush();
		return;
	}
	if (parsed.search_all and
		(!(std.Io.File.stdin().isTty(io) catch false) or
		!(std.Io.File.stdout().isTty(io) catch false)))
	{
		var buffer: [256]u8 = undefined;
		var writer = io_singleton.stderrWriter(&buffer);
		try writer.interface.writeAll("error: --all requires interactive terminal input and output; use --top N for noninteractive searches.\n");
		try writer.interface.flush();
		std.process.exit(64);
	}

	if (parsed.assumed_search) {
		var stderr_buf: [256]u8 = undefined;
		var stderr_writer = io_singleton.stderrWriter(&stderr_buf);
		const stderr = &stderr_writer.interface;
		_ = stderr.print("note: No verb specified, assuming 'search'.\n", .{}) catch {};
		_ = stderr.flush() catch {};
	}

	var discovered_root: ?[]u8 = null;
	defer if (discovered_root) |path| allocator.free(path);

	var config_root = parsed.root_path;
	if (!parsed.seen.root_path and parsed.command != .init and parsed.command != .clean) {
		discovered_root = try findRepoRoot(allocator, parsed.root_path);
		if (discovered_root) |root| {
			config_root = root;
		}
	}

	// Doctor deliberately validates configuration itself so a malformed setting
	// becomes a reported check rather than preventing diagnostics from starting.
	if (parsed.command == .doctor) {
		const healthy = try runDoctor(allocator, config_root, parsed, stdout);
		try stdout.flush();
		if (!healthy) std.process.exit(1);
		return;
	}

	var cfg = try loadConfig(allocator, config_root);
	defer cfg.deinit(allocator);

	var search_weights = try loadWeights(allocator, config_root);
	defer search_weights.deinit(allocator);

	var settings = try resolveSettings(allocator, parsed, cfg, config_root);
	settings.search_weights = &search_weights;
	defer settings.deinit(allocator);

	if (settings.embedding_dialect == .openai and settings.embedding_auth_header == null and parsed.command != .config and parsed.command != .mcp_serve) {
		var stderr_buf: [4096]u8 = undefined;
		var stderr_writer = io_singleton.stderrWriter(&stderr_buf);
		const se = &stderr_writer.interface;
		_ = se.print("error: embedding_api=openai requires an API key.\n" ++
			"  Set CODESCAN_EMBEDDING_SERVER_API_KEY env var or embedding_api_key in .codescan/config.ini\n", .{}) catch {};
		_ = se.flush() catch {};
		std.process.exit(1);
	}

	const registry = plugin.defaultRegistry();

	switch (parsed.command) {
		.config => {
			const cfg_path = try configPath(allocator, config_root);
			defer allocator.free(cfg_path);

			if (parsed.config_action == .show) {
				try showConfig(allocator, cfg_path, stdout);
				try stdout.flush();
			} else {
				try editConfig(allocator, cfg_path);
			}
		},
		.init => try runInit(allocator, settings, config_root, registry, parsed.force, stdout),
		.index => try runIndex(allocator, settings, registry, parsed.lexical_only, stdout),
		.update => try runUpdate(allocator, settings, registry, parsed.lexical_only, stdout),
		.search => try runSearch(allocator, settings, registry, parsed, stdout),
		.serve => {
			try server.serve(allocator, .{
				.root_path = settings.root_path,
				.db_path = settings.db_path,
				.embedding_dim = settings.embedding_dim,
				.batch_size = settings.batch_size,
				.max_file_size = settings.max_file_size,
				.embedding_url = settings.embedding_url,
				.embedding_dialect = settings.embedding_dialect,
				.embedding_auth_header = settings.embedding_auth_header,
				.embedding_model = settings.embedding_model,
				.index_ext = settings.index_ext,
				.index_type = settings.index_type,
				.search_ext = settings.search_ext,
				.search_type = settings.search_type,
				.search_lang = settings.search_lang,
				.search_symbol_kind = settings.search_symbol_kind,
				.primary_lang = settings.primary_lang,
				.include_docs = settings.include_docs,
				.docs_only = settings.docs_only,
				.comments_only = settings.comments_only,
				.search_top_n = settings.top_n,
				.search_mode = settings.search_mode,
				.search_fusion = settings.fusion,
				.search_rrf_k = settings.rrf_k,
				.search_fts_mode = settings.fts_mode,
				.search_weight_vector = settings.weight_vector,
				.search_weight_lexical = settings.weight_lexical,
				.search_min_score = settings.min_score,
				.ignore_global = settings.ignore_global,
				.always_include = settings.always_include,
				.ignore_lang = settings.ignore_lang,
				.include_node_modules = settings.include_node_modules,
				.http_host = settings.http_host,
				.http_port = settings.http_port,
				.lsp_overrides = settings.lsp_overrides,
				.search_weights = settings.search_weights,
			});
		},
		.symbols => {
			try runSymbols(allocator, parsed.symbols_files.items, parsed.pattern, parsed.include_body, parsed.output, stdout, settings.root_path, parsed.symbol_depth);
			try stdout.flush();
		},
		.replace_symbol => {
			const pattern = parsed.pattern orelse
				exitWithError("error: replace-symbol requires a name path\nusage: echo 'new body' | codescan replace-symbol <name_path> --file <path>\n");
            const file_path = if (parsed.symbols_files.items.len > 0) parsed.symbols_files.items[0] else exitWithError("error: replace-symbol requires --file <path>\n");
			const input_text = try readStdin(allocator);
			defer allocator.free(input_text);
			try runReplaceSymbol(allocator, file_path, pattern, input_text, parsed.version_hash, stdout);
			tryReindexFile(allocator, settings.db_path, settings.root_path, file_path, registry, settings.embedding_dim);
			try stdout.flush();
		},
		.insert_after => {
			const pattern = parsed.pattern orelse
				exitWithError("error: insert-after requires a name path\nusage: echo 'code' | codescan insert-after <name_path> --file <path>\n");
            const file_path = if (parsed.symbols_files.items.len > 0) parsed.symbols_files.items[0] else exitWithError("error: insert-after requires --file <path>\n");
			const input_text = try readStdin(allocator);
			defer allocator.free(input_text);
			try runInsertAfter(allocator, file_path, pattern, input_text, parsed.version_hash, stdout);
			tryReindexFile(allocator, settings.db_path, settings.root_path, file_path, registry, settings.embedding_dim);
			try stdout.flush();
		},
		.insert_before => {
			const pattern = parsed.pattern orelse
				exitWithError("error: insert-before requires a name path\nusage: echo 'code' | codescan insert-before <name_path> --file <path>\n");
            const file_path = if (parsed.symbols_files.items.len > 0) parsed.symbols_files.items[0] else exitWithError("error: insert-before requires --file <path>\n");
			const input_text = try readStdin(allocator);
			defer allocator.free(input_text);
			try runInsertBefore(allocator, file_path, pattern, input_text, parsed.version_hash, stdout);
			tryReindexFile(allocator, settings.db_path, settings.root_path, file_path, registry, settings.embedding_dim);
			try stdout.flush();
		},
		.replace_lines => {
            const file_path = if (parsed.symbols_files.items.len > 0) parsed.symbols_files.items[0] else exitWithError("error: replace-lines requires --file <path>\n");
			const from_ref = parsed.from_ref orelse
				exitWithError("error: replace-lines requires --from <line:hash>\n");
			const to_ref = parsed.to_ref orelse
				exitWithError("error: replace-lines requires --to <line:hash>\n");
			const input_text = try readStdin(allocator);
			defer allocator.free(input_text);
			try runReplaceLines(allocator, file_path, from_ref, to_ref, input_text, parsed.version_hash, stdout);
			tryReindexFile(allocator, settings.db_path, settings.root_path, file_path, registry, settings.embedding_dim);
			try stdout.flush();
		},
		.insert_at => {
            const file_path = if (parsed.symbols_files.items.len > 0) parsed.symbols_files.items[0] else exitWithError("error: insert-at requires --file <path>\n");
			const ref = parsed.hashline_ref orelse
				exitWithError("error: insert-at requires a hashline ref\nusage: echo 'code' | codescan insert-at <line:hash> --file <path>\n");
			const input_text = try readStdin(allocator);
			defer allocator.free(input_text);
			try runInsertAt(allocator, file_path, ref, input_text, parsed.version_hash, stdout);
			tryReindexFile(allocator, settings.db_path, settings.root_path, file_path, registry, settings.embedding_dim);
			try stdout.flush();
		},
		.replace_content => {
			const needle = parsed.pattern orelse
				exitWithError("error: replace-content requires a pattern\n" ++
					"usage: echo 'replacement' | codescan replace-content '<needle>' --file <path> [--regex] [--all]\n");
			const input_text = try readStdin(allocator);
			defer allocator.free(input_text);
			if (parsed.path_filters.items.len > 0) {
				// Multi-file mode with --path
				const db = try storage.openFileWithVec(allocator, settings.db_path);
				defer storage.close(db);
				var schema_result = try storage.initSchema(allocator, db, .{ .embedding_dim = settings.embedding_dim, .embedding_model = settings.embedding_model });
				defer schema_result.deinit(allocator);
				try runReplaceContentMultiFile(allocator, db, needle, parsed.regex_mode, parsed.replace_all, input_text, parsed.path_filters.items, parsed.confirm_hash, settings.root_path, stdout);
			} else {
				// Single-file mode with --file
				const file_path = if (parsed.symbols_files.items.len > 0) parsed.symbols_files.items[0] else exitWithError("error: replace-content requires --file <path> or --path <glob>\n");
				try runReplaceContent(allocator, file_path, needle, parsed.regex_mode, parsed.replace_all, input_text, parsed.version_hash, stdout);
				tryReindexFile(allocator, settings.db_path, settings.root_path, file_path, registry, settings.embedding_dim);
			}
			try stdout.flush();
		},
		.create_file => {
			const file_path = if (parsed.symbols_files.items.len > 0) parsed.symbols_files.items[0] else exitWithError("error: create-file requires --file <path>\nusage: echo 'content' | codescan create-file --file <path>\n");
			const input_text = try readStdin(allocator);
			defer allocator.free(input_text);
			try runCreateFile(allocator, file_path, input_text, stdout);
			tryReindexFile(allocator, settings.db_path, settings.root_path, file_path, registry, settings.embedding_dim);
			try stdout.flush();
		},
		.read_file => {
			const file_path = parsed.pattern orelse
				if (parsed.symbols_files.items.len > 0) parsed.symbols_files.items[0] else exitWithError("error: read-file requires a file path\nusage: codescan read-file <path> [--from N] [--to N]\n");
			const resolved_path = try resolveProjectFilePath(allocator, settings.root_path, file_path);
			defer allocator.free(resolved_path);
			try runReadFile(allocator, resolved_path, parsed.from_line, parsed.to_line, parsed.output, stdout);
			try stdout.flush();
		},
		.destroy_file => {
			const file_path = if (parsed.symbols_files.items.len > 0) parsed.symbols_files.items[0] else exitWithError("error: destroy-file requires --file <path>\nusage: codescan destroy-file --file <path> [--version <hash>]\n");
			try runDestroyFile(allocator, file_path, parsed.version_hash, stdout);
			try stdout.flush();
		},
		.diff => {
			try runDiff(allocator, parsed.staged, settings.root_path, settings.output, stdout);
			try stdout.flush();
		},
		.references => {
			const pattern = parsed.pattern orelse
				exitWithError("error: references requires a name path pattern\nusage: codescan references <pattern> --file <path>\n");
            const file_path = if (parsed.symbols_files.items.len > 0) parsed.symbols_files.items[0] else exitWithError("error: references requires --file <path>\n");
			try runReferences(allocator, file_path, pattern, parsed.output, settings.root_path, settings.lsp_overrides, stdout);
			try stdout.flush();
		},
		.rename => {
			const pattern = parsed.pattern orelse
				exitWithError("error: rename requires a name path pattern\nusage: codescan rename <pattern> --file <path> --to <new_name>\n");
            const file_path = if (parsed.symbols_files.items.len > 0) parsed.symbols_files.items[0] else exitWithError("error: rename requires --file <path>\n");
			const new_name = parsed.rename_to orelse
				exitWithError("error: rename requires --to <new_name>\n");
			try runRename(allocator, file_path, pattern, new_name, parsed.output, parsed.dry_run, settings.db_path, settings.root_path, registry, settings.lsp_overrides, settings.embedding_dim, stdout);
			try stdout.flush();
		},
		.mcp_serve => {
			const mcp = @import("mcp.zig");
			var source = McpSettingsSource{ .parsed = parsed, .root = config_root };
			var current = mcpSettings(settings);
			current.source = .{ .ctx = &source, .load = McpSettingsSource.load };
			try mcp.serve(allocator, current);
		},
		.mcp_install => {
			try runMcpInstall(allocator, parsed, settings.root_path, stdout);
			try stdout.flush();
		},
		.watch => try runWatch(allocator, settings, registry, parsed, stdout),
		.status => {
			try runStatus(allocator, settings.db_path, settings.root_path, parsed.output, stdout);
			try stdout.flush();
		},
		.doctor => unreachable,
		.log => {
			const log_cmd = @import("log_cmd.zig");
			const platform = log_cmd.currentPlatform();
			if (platform == .unsupported) {
				try stdout.print("codescan log: unsupported platform (supported: macOS, Linux)\n", .{});
				try stdout.flush();
				std.process.exit(1);
			}

			const effective_root: ?[]const u8 = if (parsed.log_all) null else (parsed.log_root orelse settings.root_path);

			const opts: log_cmd.Options = .{
				.root = effective_root,
				.since = parsed.log_since,
				.follow = parsed.log_follow,
				.all = parsed.log_all,
				.limit = parsed.log_limit,
			};

			const log_output = log_cmd.run(allocator, opts, null) catch |err| switch (err) {
				error.InvalidDuration => {
					var stderr_buf: [512]u8 = undefined;
					var stderr_writer = io_singleton.stderrWriter(&stderr_buf);
					const stderr = &stderr_writer.interface;
					try stderr.print("error: invalid --since '{s}'; use a positive duration such as 30m, 2h, or 1d\n", .{parsed.log_since});
					try stderr.flush();
					std.process.exit(64);
				},
				else => return err,
			};
			defer allocator.free(log_output);
			try stdout.writeAll(log_output);
			try stdout.flush();
		},
		.root => {
			try runRoot(allocator, parsed.output, stdout);
			try stdout.flush();
		},
        .setup_model => {
            const dialect: setup_model_text.Dialect = switch (settings.embedding_dialect) {
                .ollama => .ollama,
                .openai => .openai,
            };
            setup_model_text.print(stdout, dialect) catch {};
            try stdout.flush();
        },
        .clean => {
            const codescan_dir = std.fs.path.dirname(settings.db_path) orelse ".codescan";

			// Require confirmation to prevent accidental data loss
			if (!parsed.confirm) {
				if (std.Io.File.stdin().isTty(io_singleton.getOrInit()) catch false) {
					var stderr_buf: [4096]u8 = undefined;
					var stderr_writer = io_singleton.stderrWriter(&stderr_buf);
					const stderr = &stderr_writer.interface;
					_ = stderr.print("This will stop the watcher and delete {s}/. Continue? [y/N] ", .{codescan_dir}) catch {};
					_ = stderr.flush() catch {};
					var input_buf: [16]u8 = undefined;
					var stdin_reader2 = std.Io.File.stdin().reader(io_singleton.getOrInit(), &input_buf);
					const input = readInteractiveLine(&stdin_reader2.interface) catch null;
					const line = input orelse "";
					if (!parseYesNoResponse(line, false)) {
						try stdout.print("Aborted.\n", .{});
						try stdout.flush();
						return;
					}
				} else {
					try stdout.print("error: clean/clear requires confirmation in non-interactive mode\n", .{});
					try stdout.print("usage: codescan clean --confirm\n", .{});
					try stdout.flush();
					std.process.exit(1);
				}
			}

			// Stop watcher if running
			if (comptime builtin.os.tag != .windows) {
				if (pidfile.readAndCheckPid(allocator, codescan_dir) catch null) |pid_val| {
					try watcher_mgmt.stopWatcher(pid_val);
					if (!pidfile.waitForExit(pid_val, 5 * std.time.ns_per_s)) {
						try stdout.print("error: watcher shutdown is still pending (PID {d}); project state was not removed\n", .{pid_val});
						try stdout.flush();
						return error.WatcherStillStopping;
					}
					try stdout.print("Stopped watcher (PID {d})\n", .{pid_val});
				}
			}

			// Delete .codescan/ directory
			std.Io.Dir.cwd().deleteTree(io_singleton.getOrInit(), codescan_dir) catch |err| {
				try stdout.print("error: could not remove {s}: {s}\n", .{ codescan_dir, @errorName(err) });
				try stdout.flush();
				std.process.exit(1);
			};
			try stdout.print("Removed {s}/\n", .{codescan_dir});
			try stdout.flush();
		},
		.help, .about => {},
	}
}

fn resolveSettings(allocator: std.mem.Allocator, parsed: cli.Parsed, cfg: config.Config, default_root: []const u8) !Settings {
	const defaults = Defaults{};
	var settings = Settings{
		.output = defaults.output,
		.show_comments = false,
        .no_progress = parsed.no_progress,
		.top_n = defaults.top_n,
		.root_path = default_root,
		.db_path = defaults.db_path,
		.db_path_owned = false,
		.embedding_url = defaults.embedding_url,
		.embedding_model = defaults.embedding_model,
		.embedding_model_owned = false,
		.embedding_dim = defaults.embedding_dim,
		.batch_size = defaults.batch_size,
		.max_file_size = defaults.max_file_size,
		.watcher_idle_timeout = defaults.watcher_idle_timeout,
		.search_mode = defaults.search_mode,
		.fusion = defaults.fusion,
		.rrf_k = defaults.rrf_k,
		.fts_mode = defaults.fts_mode,
		.weight_vector = defaults.weight_vector,
		.weight_lexical = defaults.weight_lexical,
		.min_score = defaults.min_score,
		.include_docs = defaults.include_docs,
		.docs_only = false,
		.comments_only = false,
		.include_node_modules = defaults.include_node_modules,
		.index_ext = null,
		.index_type = defaults.index_type,
		.search_ext = null,
		.search_type = null,
		.search_lang = null,
		.search_symbol_kind = null,
		.primary_lang = null,
		.ignore_global = &[_][]const u8{},
		.always_include = &[_][]const u8{},
		.ignore_lang = &[_]config.IgnoreOverride{},
		.lsp_overrides = &[_]config.LspOverride{},
		.http_host = defaults.http_host,
		.http_port = defaults.http_port,
		.search_weights = null,
	};

	settings.embedding_provider_configured = cfg.embedding_url != null or cfg.embedding_api != null or parsed.seen.embedding_url;
	settings.embedding_model_configured = cfg.embedding_model != null or parsed.seen.embedding_model;

	if (cfg.output) |value| settings.output = value;
	if (cfg.top_n) |value| settings.top_n = value;
	if (cfg.root_path) |value| settings.root_path = value;
	if (cfg.db_path) |value| settings.db_path = value;
	if (cfg.embedding_url) |value| settings.embedding_url = value;
	if (cfg.embedding_model) |value| settings.embedding_model = value;
	if (cfg.embedding_dim) |value| settings.embedding_dim = value;
	if (cfg.batch_size) |value| settings.batch_size = value;
	if (cfg.max_file_size) |value| settings.max_file_size = value;
	if (cfg.watcher_idle_timeout) |value| settings.watcher_idle_timeout = value;
	if (cfg.search_mode) |value| settings.search_mode = try search.SearchMode.parse(value);
	if (cfg.fusion) |value| settings.fusion = try search.FusionMode.parse(value);
	if (cfg.rrf_k) |value| settings.rrf_k = value;
	if (cfg.fts_mode) |value| settings.fts_mode = try search.FtsMode.parse(value);
	if (cfg.weight_vector) |value| settings.weight_vector = value;
	if (cfg.weight_lexical) |value| settings.weight_lexical = value;
	if (cfg.min_score) |value| settings.min_score = value;
	if (cfg.index_ext) |value| settings.index_ext = value;
	if (cfg.index_type) |value| settings.index_type = value;
	if (cfg.search_ext) |value| settings.search_ext = value;
	if (cfg.search_type) |value| settings.search_type = value;
	if (cfg.search_lang) |value| settings.search_lang = value;
	if (cfg.search_symbol_kind) |value| settings.search_symbol_kind = value;
	if (cfg.primary_lang) |value| settings.primary_lang = value;
	if (cfg.include_docs) |value| settings.include_docs = value;
	if (cfg.docs_only) |value| settings.docs_only = value;
	if (cfg.comments_only) |value| settings.comments_only = value;
	if (cfg.include_node_modules) |value| settings.include_node_modules = value;
	settings.ignore_global = cfg.ignore_global.items;
	settings.always_include = cfg.always_include.items;
	settings.ignore_lang = cfg.ignore_lang.items;
	settings.lsp_overrides = cfg.lsp_overrides.items;
	if (cfg.http_host) |value| settings.http_host = value;
	if (cfg.http_port) |value| settings.http_port = value;

	if (parsed.seen.output) settings.output = parsed.output;
	if (parsed.seen.show_comments) settings.show_comments = parsed.show_comments;
	if (parsed.seen.top_n) settings.top_n = parsed.top_n;
	if (parsed.seen.root_path) settings.root_path = parsed.root_path;
	if (parsed.seen.db_path) settings.db_path = parsed.db_path;
	if (parsed.seen.embedding_url) settings.embedding_url = parsed.embedding_url;
	if (parsed.seen.embedding_model) {
		if (settings.embedding_model_owned) {
			allocator.free(settings.embedding_model);
			settings.embedding_model_owned = false;
		}
		settings.embedding_model = parsed.embedding_model;
	}
	if (parsed.seen.embedding_dim) settings.embedding_dim = parsed.embedding_dim;
	if (parsed.seen.batch_size) settings.batch_size = parsed.batch_size;
	if (parsed.seen.max_file_size) settings.max_file_size = parsed.max_file_size;
	if (parsed.seen.search_mode) settings.search_mode = parsed.search_mode;
	if (parsed.seen.fusion) settings.fusion = parsed.fusion;
	if (parsed.seen.rrf_k) settings.rrf_k = parsed.rrf_k;
	if (parsed.seen.fts_mode) settings.fts_mode = parsed.fts_mode;
	if (parsed.seen.weight_vector) settings.weight_vector = parsed.weight_vector;
	if (parsed.seen.weight_lexical) settings.weight_lexical = parsed.weight_lexical;
	if (parsed.seen.min_score) settings.min_score = parsed.min_score;
	if (parsed.seen.include_docs) settings.include_docs = parsed.include_docs;
	if (parsed.seen.docs_only) settings.docs_only = parsed.docs_only;
	if (parsed.seen.comments_only) settings.comments_only = parsed.comments_only;
	if (parsed.seen.include_node_modules) settings.include_node_modules = parsed.include_node_modules;
	if (parsed.seen.ext_filter) {
		if (parsed.command == .index or parsed.command == .update or parsed.command == .watch) {
			settings.index_ext = parsed.ext_filter;
		} else if (parsed.command == .search) {
			settings.search_ext = parsed.ext_filter;
		}
	}
	if (parsed.seen.type_filter) {
		if (parsed.command == .index or parsed.command == .update or parsed.command == .watch) {
			settings.index_type = parsed.type_filter;
		} else if (parsed.command == .search) {
			settings.search_type = parsed.type_filter;
		}
	}
	if (parsed.seen.lang_filter and parsed.command == .search) {
		settings.search_lang = parsed.lang_filter;
	}
	if (parsed.seen.kind_filter and parsed.command == .search) {
		settings.search_symbol_kind = parsed.kind_filter;
	}
	if (parsed.seen.http_host) settings.http_host = parsed.http_host;
	if (parsed.seen.http_port) settings.http_port = parsed.http_port;

	// --comments / --only-comments implies --show-comments
	if (settings.comments_only) settings.show_comments = true;

	if (!std.fs.path.isAbsolute(settings.db_path) and !std.mem.eql(u8, settings.root_path, ".")) {
		settings.db_path = try std.fs.path.join(allocator, &.{ settings.root_path, settings.db_path });
		settings.db_path_owned = true;
	}

	// Parse embedding_api dialect from config
	if (cfg.embedding_api) |api_str| {
		if (std.mem.eql(u8, api_str, "openai")) {
			settings.embedding_dialect = .openai;
		}
	}

	// Configuration already merges global < environment < project overrides.
	if (cfg.embedding_api_key) |key| {
		settings.embedding_auth_header = try std.fmt.allocPrint(allocator, "Bearer {s}", .{key});
		settings.embedding_auth_header_owned = true;
	}

	return settings;
}


const embedding_model_recommendation = setup_model_text.recommendation;

const ModelChoice = union(enum) {
	retry,
	cancel,
	model: []const u8,
};

/// Reads one submitted terminal line without waiting for the stream to close
/// or for the reader's backing buffer to fill.
fn readInteractiveLine(reader: *std.Io.Reader) !?[]const u8 {
	return try reader.takeDelimiter('\n');
}

fn parseYesNoResponse(input: []const u8, default_value: bool) bool {
	const trimmed = std.mem.trim(u8, input, " \t\r\n");
	if (trimmed.len == 0) return default_value;
	return trimmed[0] == 'y' or trimmed[0] == 'Y';
}

fn parseEmbeddingModelChoice(
	input: []const u8,
	recommended_model: []const u8,
	recommended_installed: bool,
) ModelChoice {
	const trimmed = std.mem.trim(u8, input, " \t\r\n");
	if (trimmed.len == 0) {
		return if (recommended_installed)
			.{ .model = recommended_model }
		else
			.retry;
	}
	if (std.ascii.eqlIgnoreCase(trimmed, "q") or std.ascii.eqlIgnoreCase(trimmed, "quit")) {
		return .cancel;
	}
	return .{ .model = trimmed };
}

/// Verifies that a provider serves one non-empty embedding; Ollama additionally
/// checks local installation before probing the shared embedding endpoint.
fn validateEmbeddingModel(
	allocator: std.mem.Allocator,
	transport: embedding_http.Transport,
	base_url: []const u8,
	model_name: []const u8,
	dialect: embedding_http.ApiDialect,
	auth_header: ?[]const u8,
) !usize {
	if (dialect == .ollama) {
		embedding_http.ensureModelAvailable(
			allocator,
			transport,
			base_url,
			model_name,
			dialect,
		) catch |err| switch (err) {
			error.ModelLoading => {},
			else => return err,
		};
	}

	const inputs = [_][]const u8{"codescan embedding compatibility probe"};
	const embeddings = embedding_http.embed(
		allocator,
		transport,
		base_url,
		model_name,
		&inputs,
		null,
		dialect,
		auth_header,
	) catch |err| switch (err) {
		error.HttpStatus,
		error.InvalidResponse,
		error.MissingEmbeddings,
		error.InvalidEmbeddings,
		=> return error.IncompatibleEmbeddingModel,
		else => return err,
	};
	defer embedding_http.freeEmbeddings(allocator, embeddings);

	if (embeddings.len != 1 or embeddings[0].len == 0) {
		return error.IncompatibleEmbeddingModel;
	}
	return embeddings[0].len;
}

/// Persists provider/model metadata only after the compatibility probe succeeds.
fn configureEmbeddingModel(
	allocator: std.mem.Allocator,
	transport: embedding_http.Transport,
	base_url: []const u8,
	config_root: []const u8,
	model_name: []const u8,
	dialect: embedding_http.ApiDialect,
	auth_header: ?[]const u8,
) !usize {
	const dimension = try validateEmbeddingModel(
		allocator,
		transport,
		base_url,
		model_name,
		dialect,
		auth_header,
	);
	try writeDetectedConfig(
		allocator,
		config_root,
		base_url,
		dialect,
		model_name,
		dimension,
	);
	return dimension;
}

fn ollamaModelInstalled(
	allocator: std.mem.Allocator,
	transport: embedding_http.Transport,
	base_url: []const u8,
	model_name: []const u8,
) bool {
	embedding_http.ensureModelAvailable(
		allocator,
		transport,
		base_url,
		model_name,
		.ollama,
	) catch |err| switch (err) {
		error.ModelLoading => return true,
		else => return false,
	};
	return true;
}

fn renderOllamaModelChoicePrompt(
	allocator: std.mem.Allocator,
	recommended_installed: bool,
) ![]u8 {
	return if (recommended_installed)
		std.fmt.allocPrint(
			allocator,
			"  Recommended: {s} (installed)\n" ++
				"  Why: {s}.\n" ++
				"  Model [{s}] (or 'q' to abort): ",
			.{
				embedding_model_recommendation.name,
				embedding_model_recommendation.rationale,
				embedding_model_recommendation.name,
			},
		)
	else
		std.fmt.allocPrint(
			allocator,
			"  Recommended: {s} (not installed)\n" ++
				"  Why: {s}.\n" ++
				"  Jina currently needs its GGUF pooling metadata adjusted for Ollama.\n" ++
				"  See README.md, \"Set up Jina locally through Ollama\", or {s}.\n" ++
				"  Enter another installed Ollama embedding model (or 'q' to abort): ",
			.{
				embedding_model_recommendation.name,
				embedding_model_recommendation.rationale,
				embedding_model_recommendation.setup_guide,
			},
		);
}

const ValidatedEmbeddingModel = struct {
	name: []u8,
	dimension: usize,

	fn deinit(self: ValidatedEmbeddingModel, allocator: std.mem.Allocator) void {
		allocator.free(self.name);
	}
};

fn promptForOllamaEmbeddingModel(
	allocator: std.mem.Allocator,
	transport: embedding_http.Transport,
	base_url: []const u8,
	config_root: []const u8,
	stderr: *std.Io.Writer,
) !?ValidatedEmbeddingModel {
	const io = io_singleton.getOrInit();
	if (!(std.Io.File.stdin().isTty(io) catch false)) return null;

	const recommended_installed = ollamaModelInstalled(
		allocator,
		transport,
		base_url,
		embedding_model_recommendation.name,
	);
	const prompt = try renderOllamaModelChoicePrompt(allocator, recommended_installed);
	defer allocator.free(prompt);

	while (true) {
		try stderr.writeAll(prompt);
		try stderr.flush();

		var input_buf: [512]u8 = undefined;
		var stdin_reader = std.Io.File.stdin().reader(io, &input_buf);
		const input = readInteractiveLine(&stdin_reader.interface) catch |err| switch (err) {
			error.StreamTooLong => return error.ModelNameTooLong,
			error.ReadFailed => return null,
		};
		const input_line = input orelse return null;

		switch (parseEmbeddingModelChoice(
			input_line,
			embedding_model_recommendation.name,
			recommended_installed,
		)) {
			.retry => {
				try stderr.writeAll("  Enter an installed model name, or 'q' to abort.\n");
				continue;
			},
			.cancel => return null,
			.model => |model_name| {
				const owned_name = try allocator.dupe(u8, model_name);
				errdefer allocator.free(owned_name);
				try stderr.print(
					"  Validating embedding model '{s}'; Ollama may need to load it...\n",
					.{owned_name},
				);
				try stderr.flush();
				const dimension = configureEmbeddingModel(
					allocator,
					transport,
					base_url,
					config_root,
					owned_name,
					.ollama,
					null,
				) catch |err| switch (err) {
					error.ModelNotFound => {
						try stderr.print(
							"  Model '{s}' is not installed in Ollama; choose another model.\n",
							.{owned_name},
						);
						allocator.free(owned_name);
						continue;
					},
					error.IncompatibleEmbeddingModel => {
						try stderr.print(
							"  Model '{s}' did not return a usable embedding; choose an embedding model.\n",
							.{owned_name},
						);
						allocator.free(owned_name);
						continue;
					},
					else => return err,
				};
				return .{
					.name = owned_name,
					.dimension = dimension,
				};
			},
		}
	}
}

fn ensureModelAvailableOrExit(
	allocator: std.mem.Allocator,
	transport: embedding_http.Transport,
	base_url: []const u8,
	model_name: []const u8,
	dialect: embedding_http.ApiDialect,
) !void {
	if (dialect == .openai) return;
	embedding_http.ensureModelAvailable(allocator, transport, base_url, model_name, dialect) catch |err| switch (err) {
		error.ModelNotFound => {
			var stderr_buf: [4096]u8 = undefined;
			var stderr_writer = io_singleton.stderrWriter(&stderr_buf);
			const stderr = &stderr_writer.interface;
			_ = stderr.print(
				"error: Ollama model '{s}' not found. Run: ollama pull {s}\n",
				.{ model_name, model_name },
			) catch {};
			_ = stderr.flush() catch {};
			std.process.exit(1);
		},
		error.ModelLoading => {
			// Model exists but not loaded — the first embed call will trigger loading.
			var stderr_buf: [4096]u8 = undefined;
			var stderr_writer = io_singleton.stderrWriter(&stderr_buf);
			const stderr = &stderr_writer.interface;
			_ = stderr.print(
				"note: Ollama model '{s}' is loading into memory. This may take a moment...\n",
				.{model_name},
			) catch {};
			_ = stderr.flush() catch {};
			// Continue — embed() will block until model is loaded
		},
		else => {
			var stderr_buf: [4096]u8 = undefined;
			var stderr_writer = io_singleton.stderrWriter(&stderr_buf);
			const stderr = &stderr_writer.interface;
			_ = stderr.print(
				"error: Cannot connect to embedding server at {s}\n" ++
					"  Is Ollama running? Start it with: ollama serve\n",
				.{ base_url },
			) catch {};
			_ = stderr.flush() catch {};
			std.process.exit(1);
		},
	};
}

/// Like ensureModelAvailableOrExit, but prompts for lexical-only fallback instead of exiting.
/// Sets use_null to true if user opts for lexical-only. Returns error if user declines.
fn ensureModelAvailableOrPrompt(
	allocator: std.mem.Allocator,
	transport: embedding_http.Transport,
	base_url: []const u8,
	model_name: []const u8,
	dialect: embedding_http.ApiDialect,
	use_null: *bool,
) !void {
	if (dialect == .openai) return;
	embedding_http.ensureModelAvailable(allocator, transport, base_url, model_name, dialect) catch |err| switch (err) {
		error.ModelNotFound => {
			var stderr_buf: [4096]u8 = undefined;
			var stderr_writer = io_singleton.stderrWriter(&stderr_buf);
			const stderr = &stderr_writer.interface;
			_ = stderr.print(
				"  Ollama model '{s}' not found.\n" ++
					"  Index in lexical-only mode? [Y/n] ",
				.{model_name},
			) catch {};
			if (promptYesNo(stderr, false)) {
				use_null.* = true;
				return;
			}
			_ = stderr.print("Run 'ollama pull {s}' to install, then try again.\n", .{model_name}) catch {};
			_ = stderr.flush() catch {};
			return error.ModelNotFound;
		},
		error.ModelLoading => {
			var stderr_buf: [4096]u8 = undefined;
			var stderr_writer = io_singleton.stderrWriter(&stderr_buf);
			const stderr = &stderr_writer.interface;
			_ = stderr.print(
				"  note: Ollama model '{s}' is loading into memory. This may take a moment...\n",
				.{model_name},
			) catch {};
			_ = stderr.flush() catch {};
		},
		else => {
			var stderr_buf: [4096]u8 = undefined;
			var stderr_writer = io_singleton.stderrWriter(&stderr_buf);
			const stderr = &stderr_writer.interface;
			_ = stderr.print(
				"  Embedding server unreachable at {s}.\n" ++
					"  Index in lexical-only mode? [Y/n] ",
				.{base_url},
			) catch {};
			if (promptYesNo(stderr, false)) {
				use_null.* = true;
				return;
			}
			_ = stderr.print("Start Ollama with: ollama serve\n", .{}) catch {};
			_ = stderr.flush() catch {};
			return err;
		},
	};
}

fn shouldShowProgress(is_tty: bool, out_format: cli.OutputFormat, no_progress: bool) bool {
    return !no_progress and is_tty and out_format == .human;
}

/// Tries to connect to Ollama and ensure the model is available.
/// Returns whether Ollama is available. On failure, prints a warning to stderr.
fn tryInitOllama(
	allocator: std.mem.Allocator,
	http_client: *embedding_http.StdHttpTransport,
	embedding_url: []const u8,
	embedding_model: []const u8,
	dialect: embedding_http.ApiDialect,
	stderr: *std.Io.Writer,
) bool {
	if (dialect == .openai) return true;
	embedding_http.ensureModelAvailable(
		allocator,
		http_client.transport(),
		embedding_url,
		embedding_model,
		dialect,
	) catch |err| {
		switch (err) {
			error.ModelNotFound => {
				_ = stderr.print(
					"  note: Ollama model '{s}' not found. Using lexical-only search.\n" ++
						"  Run 'ollama pull {s}' then 'codescan update' for semantic search.\n",
					.{ embedding_model, embedding_model },
				) catch {};
				_ = stderr.flush() catch {};
				return false;
			},
			error.ModelLoading => {
				// Model exists but not loaded — embed() will trigger loading
				_ = stderr.print(
					"  note: Ollama model '{s}' is loading into memory. This may take a moment...\n",
					.{embedding_model},
				) catch {};
				_ = stderr.flush() catch {};
				return true; // Proceed — embed will block until loaded
			},
			else => {
				_ = stderr.print(
					"  note: Ollama not available. Using lexical-only search.\n" ++
						"  Run 'codescan update' after starting Ollama for semantic search.\n",
					.{},
				) catch {};
				_ = stderr.flush() catch {};
				return false;
			},
		}
	};
	return true;
}

const DetectedServer = struct {
    url: []const u8,
    dialect: embedding_http.ApiDialect,
    model_available: bool,
    default_model: ?[]const u8 = null, // from oMLX /health response
};

/// Probes the configured API and URL first, then OpenAI-compatible on :8000.
/// Returns null if no server responds.
fn detectEmbeddingServer(
	allocator: std.mem.Allocator,
	transport: embedding_http.Transport,
	configured_url: []const u8,
	configured_dialect: embedding_http.ApiDialect,
	model_name: []const u8,
	auth_header: ?[]const u8,
) ?DetectedServer {
	return detectEmbeddingServerWithFallback(allocator, transport, configured_url, configured_dialect, model_name, auth_header, true);
}

fn detectEmbeddingServerWithFallback(
	allocator: std.mem.Allocator,
	transport: embedding_http.Transport,
	configured_url: []const u8,
	configured_dialect: embedding_http.ApiDialect,
	model_name: []const u8,
	auth_header: ?[]const u8,
	allow_fallback: bool,
) ?DetectedServer {
	const configured = switch (configured_dialect) {
		.ollama => probeOllama(allocator, transport, configured_url, model_name),
		.openai => probeOpenAI(allocator, transport, configured_url, auth_header),
	};
	if (configured) |result| return result;
	if (!allow_fallback) return null;

	const fallback_url = "http://localhost:8000";
	if (configured_dialect != .openai or !std.mem.eql(u8, configured_url, fallback_url)) {
		return probeOpenAI(allocator, transport, fallback_url, auth_header);
	}
	return null;
}

fn probeOllama(
    allocator: std.mem.Allocator,
    transport: embedding_http.Transport,
    base_url: []const u8,
    model_name: []const u8,
) ?DetectedServer {
    embedding_http.ensureModelAvailable(allocator, transport, base_url, model_name, .ollama) catch |err| {
        switch (err) {
            error.ModelNotFound => return .{
                .url = base_url,
                .dialect = .ollama,
                .model_available = false,
            },
            error.ModelLoading => return .{
                .url = base_url,
                .dialect = .ollama,
                .model_available = true,
            },
            else => return null, // Server not reachable
        }
    };
    return .{
        .url = base_url,
        .dialect = .ollama,
        .model_available = true,
    };
}

fn probeOpenAI(
    allocator: std.mem.Allocator,
    transport: embedding_http.Transport,
    base_url: []const u8,
    auth_header: ?[]const u8,
) ?DetectedServer {
    // Try /health first (oMLX returns 401 on /v1/models without auth)
    const health_url = buildUrl(allocator, base_url, "/health") catch return null;
    defer allocator.free(health_url);

    const headers = [_]std.http.Header{
        .{ .name = "Accept", .value = "application/json" },
    };

    var health_model: ?[]const u8 = null;
    if (transport.send(transport.ctx, allocator, .{
        .method = "GET",
        .url = health_url,
        .headers = &headers,
        .body = "",
    })) |response| {
        defer allocator.free(response.body);
        if (response.status == 200) {
            health_model = parseHealthDefaultModel(allocator, response.body);
        } else {
            return null;
        }
    } else |_| {
        return null;
    }

    // If we have auth, try /v1/models to find a code-specific model
    var best_model: ?[]const u8 = null;
    if (auth_header) |auth| {
        best_model = probeOpenAIModels(allocator, transport, base_url, auth);
    }

    const chosen_model = best_model orelse health_model;
    // Free the one we didn't choose
    if (best_model != null and health_model != null) {
        allocator.free(health_model.?);
    }

    return .{
        .url = base_url,
        .dialect = .openai,
        .model_available = false,
        .default_model = chosen_model,
    };
}

/// Query /v1/models with auth and prefer a model with "code" in its name.
fn probeOpenAIModels(
    allocator: std.mem.Allocator,
    transport: embedding_http.Transport,
    base_url: []const u8,
    auth_header: []const u8,
) ?[]const u8 {
    const url = buildUrl(allocator, base_url, "/v1/models") catch return null;
    defer allocator.free(url);

    const headers = [_]std.http.Header{
        .{ .name = "Accept", .value = "application/json" },
        .{ .name = "Authorization", .value = auth_header },
    };

    const response = transport.send(transport.ctx, allocator, .{
        .method = "GET",
        .url = url,
        .headers = &headers,
        .body = "",
    }) catch return null;
    defer allocator.free(response.body);

    if (response.status != 200) return null;

    var parsed = std.json.parseFromSlice(std.json.Value, allocator, response.body, .{}) catch return null;
    defer parsed.deinit();

    if (parsed.value != .object) return null;
    const data = parsed.value.object.get("data") orelse return null;
    if (data != .array) return null;

    for (data.array.items) |item| {
        if (item != .object) continue;
        const id_val = item.object.get("id") orelse continue;
        if (id_val != .string) continue;
        if (std.mem.indexOf(u8, id_val.string, "code") != null) {
            return allocator.dupe(u8, id_val.string) catch null;
        }
    }

    return null; // No code model found — health default_model will be used
}

fn buildUrl(allocator: std.mem.Allocator, base_url: []const u8, path: []const u8) ![]u8 {
    const trimmed = std.mem.trimEnd(u8, base_url, "/");
    return std.fmt.allocPrint(allocator, "{s}{s}", .{ trimmed, path });
}

/// Prompts the user with a yes/no question. Returns true for yes.
/// In non-TTY mode, returns `non_tty_default`.
/// Parse "default_model" from an oMLX /health JSON response.
/// Returns an allocator-owned string, or null if not found.
fn parseHealthDefaultModel(allocator: std.mem.Allocator, body: []const u8) ?[]const u8 {
    var parsed = std.json.parseFromSlice(std.json.Value, allocator, body, .{}) catch return null;
    defer parsed.deinit();

    if (parsed.value != .object) return null;
    const model_value = parsed.value.object.get("default_model") orelse return null;
    if (model_value != .string) return null;
    return allocator.dupe(u8, model_value.string) catch null;
}

fn promptYesNo(stderr: *std.Io.Writer, non_tty_default: bool) bool {
    _ = stderr.flush() catch {};
    const io = io_singleton.getOrInit();
    const is_tty = std.Io.File.stdin().isTty(io) catch false;
    if (!is_tty) return non_tty_default;
    var input_buf: [16]u8 = undefined;
    const stdin = std.Io.File.stdin();
    var stdin_reader = stdin.reader(io, &input_buf);
    const input = readInteractiveLine(&stdin_reader.interface) catch return false;
    const line = input orelse return false;
    return parseYesNoResponse(line, non_tty_default);
}

fn writeDetectedConfig(
	allocator: std.mem.Allocator,
	config_root: []const u8,
	url: []const u8,
	dialect: embedding_http.ApiDialect,
	detected_model: []const u8,
	detected_dimension: usize,
) !void {
	const project_path = try configPath(allocator, config_root);
	defer allocator.free(project_path);
	var project = config.loadFromPath(allocator, project_path) catch |err| switch (err) {
		error.FileNotFound, error.NotDir => config.Config{},
		else => return err,
	};
	defer project.deinit(allocator);
	const local_identity = project.embedding_url != null or project.embedding_model != null or project.embedding_api != null or project.embedding_dim != null;
	const global_path: ?[]u8 = if (local_identity) null else (try config.globalPath(allocator)) orelse return error.GlobalConfigUnavailable;
	defer if (global_path) |path| allocator.free(path);
	const cfg_path = global_path orelse project_path;
	try io_singleton.ensureParentDir(cfg_path);
	const content = std.Io.Dir.cwd().readFileAlloc(io_singleton.getOrInit(), cfg_path, allocator, .limited(64 * 1024)) catch |err| switch (err) {
		error.FileNotFound => try allocator.dupe(u8, config.global_template),
		else => return err,
	};
    defer allocator.free(content);
    const dialect_str = if (dialect == .ollama) "ollama" else "openai";
	var dimension_buf: [32]u8 = undefined;
	const value = try std.fmt.bufPrint(&dimension_buf, "{d}", .{detected_dimension});
	const kvs = [_]config.KV{
		.{ .key = "embedding_url", .value = url },
		.{ .key = "embedding_api", .value = dialect_str },
		.{ .key = "embedding_model", .value = detected_model },
		.{ .key = "embedding_dim", .value = value },
	};
    const updated = try config.writeConfigValues(allocator, content, &kvs);
    defer allocator.free(updated);
	if (std.mem.eql(u8, content, updated)) return;
	const io = io_singleton.getOrInit();
	// Resolve an existing symlink rather than replacing a managed config link.
	const write_path: [:0]u8 = std.Io.Dir.cwd().realPathFileAlloc(io, cfg_path, allocator) catch |err| switch (err) {
		error.FileNotFound => try allocator.dupeZ(u8, cfg_path),
		else => return err,
	};
	defer allocator.free(write_path);
	const existing = std.Io.Dir.cwd().statFile(io, write_path, .{}) catch |err| switch (err) {
		error.FileNotFound => null,
		else => return err,
	};
	const private_permissions: std.Io.File.Permissions = if (builtin.os.tag == .windows) .default_file else .fromMode(0o600);
	var atomic = try std.Io.Dir.cwd().createFileAtomic(io, write_path, .{ .replace = true, .permissions = if (existing) |stat| stat.permissions else private_permissions });
	defer atomic.deinit(io);
	try atomic.file.writeStreamingAll(io, updated);
	try atomic.replace(io);
}

fn writeDetectedConfigLexical(allocator: std.mem.Allocator, config_root: []const u8) !void {
    const cfg_path = try configPath(allocator, config_root);
    defer allocator.free(cfg_path);
    const content = try std.Io.Dir.cwd().readFileAlloc(io_singleton.getOrInit(), cfg_path, allocator, .limited(64 * 1024));
    defer allocator.free(content);
    const kvs = [_]config.KV{
        .{ .key = "search_mode", .value = "lexical" },
    };
    const updated = try config.writeConfigValues(allocator, content, &kvs);
    defer allocator.free(updated);
    const file = try std.Io.Dir.cwd().createFile(io_singleton.getOrInit(), cfg_path, .{ .truncate = true });
    defer file.close(io_singleton.getOrInit());
    try file.writeStreamingAll(io_singleton.getOrInit(), updated);
}

/// Performs a full index (shared between `codescan index` and auto-index-before-search).
fn performFullIndex(
	allocator: std.mem.Allocator,
	db: storage.Db,
	settings: Settings,
	registry: plugin.Registry,
	embedder: embedding.Embedder,
	stderr: *std.Io.Writer,
	show_progress: bool,
) !indexer.Stats {
	// Auto-detect embedding dimension from a test embed
	const effective_dim = update_service.probeEmbeddingDim(allocator, embedder) orelse settings.embedding_dim;

	const result = try index_service.execute(
		allocator,
		db,
		registry,
		embedder,
		.{
			.mode = .full,
			.root_path = settings.root_path,
			.embedding_dim = effective_dim,
			.embedding_model = settings.embedding_model,
			.batch_size = settings.batch_size,
			.max_file_size = settings.max_file_size,
			.index_ext = settings.index_ext,
			.index_type = settings.index_type,
			.ignore_global = settings.ignore_global,
			.ignore_per_language = settings.ignore_lang,
			.include_node_modules = settings.include_node_modules,
			.always_include = settings.always_include,
			.show_progress = show_progress,
		},
	);
	const stats = result.full;

	if (show_progress) {
		_ = stderr.print("  Indexed {d} files, {d} symbols\n", .{ stats.files, stats.symbols }) catch {};
		_ = stderr.flush() catch {};
	}

	return stats;
}

/// Everything the watcher daemon needs from the embedding server, decided in the
/// parent where the failure can still be reported. The daemon's stdio is closed,
/// so anything missed here dies invisibly after we have already claimed success.
///
/// Both checks run over the shared embedding transport, so these verdicts cannot
/// disagree with the code that actually embeds — a hand-rolled socket probe here
/// once rejected servers `index` reached fine.
fn checkEmbeddingPreflight(
	allocator: std.mem.Allocator,
	settings: Settings,
	dialect_name: []const u8,
) ?preflight.PreflightFailure {
	var http = embedding_http.StdHttpTransport.init(allocator);
	defer http.deinit();
	const transport = http.transport();

	if (!embedding_http.serverReachable(allocator, transport, settings.embedding_url, settings.embedding_dialect)) {
		return preflight.PreflightFailure{ .server_unreachable = .{
			.url = settings.embedding_url,
			.dialect = dialect_name,
		} };
	}

	if (preflight.checkModelAvailable(
		allocator,
		transport,
		settings.embedding_url,
		settings.embedding_model,
		settings.embedding_dialect,
	)) |failure| return failure;

	return preflight.checkIndexConsistency(
		allocator,
		settings.db_path,
		settings.embedding_model,
		settings.embedding_dim,
	) catch null;
}

/// Spawns `codescan watch` in the background if not already running. Returns
/// false only when an explicit startup attempt fails.
fn maybeStartWatcher(
	allocator: std.mem.Allocator,
	settings: Settings,
	stderr: *std.Io.Writer,
	reason: freshness.WatcherStartReason,
) bool {
	if (!freshness.shouldStartWatcher(reason)) return true;

	// Derive the .codescan dir from db_path (parent of index.sqlite3)
	const codescan_dir = std.fs.path.dirname(settings.db_path) orelse return false;

	// Check if watcher is already running
	if (pidfile.isWatcherRunning(allocator, codescan_dir)) {
		return true;
	}

	// Clean up stale PID file if it exists (process is dead)
	pidfile.removePid(allocator, codescan_dir);
	watcher.removeStartupReady(allocator, codescan_dir);
	watcher.removeFailureRecord(allocator, codescan_dir);

	// Daemon standard streams go to the null device. Run preflight checks in
	// the parent so actionable failures remain visible before detachment.
	// Run all checks in the parent so we can print actionable messages to the
	// user's terminal AND log via syslog.
	const dialect_name: []const u8 = switch (settings.embedding_dialect) {
		.ollama => "ollama",
		.openai => "openai (oMLX / OpenAI-compatible)",
	};

	var failure_opt = checkEmbeddingPreflight(allocator, settings, dialect_name);

	if (failure_opt) |*failure| {
		defer failure.deinit(allocator);
		_ = stderr.writeAll("\x1b[31m") catch {};
		preflight.formatActionable(failure.*, stderr) catch {};
		_ = stderr.writeAll("\x1b[0m") catch {};
		_ = stderr.flush() catch {};
		syslog.init("codescan");
		defer syslog.deinit();
		var msg_buf: [512]u8 = undefined;
		const msg = switch (failure.*) {
			.server_unreachable => |s| std.fmt.bufPrint(
				&msg_buf,
				"failed to start watcher: cannot reach embedding server at {s} (dialect={s})",
				.{ s.url, s.dialect },
			) catch "failed to start watcher: cannot reach embedding server",
			.db_open_failed => |s| std.fmt.bufPrint(
				&msg_buf,
				"failed to start watcher: cannot open index db at {s} ({s})",
				.{ s.path, s.err_name },
			) catch "failed to start watcher: cannot open index db",
			.schema_mismatch => |m| std.fmt.bufPrint(
				&msg_buf,
				"failed to start watcher: schema mismatch (stored model='{s}' dim={d}, current model='{s}' dim={d}); run 'codescan index'",
				.{ m.stored_model orelse "unknown", m.stored_dim orelse 0, m.current_model, m.current_dim },
			) catch "failed to start watcher: schema mismatch; run 'codescan index'",
			.model_unavailable => |s| std.fmt.bufPrint(
				&msg_buf,
				"failed to start watcher: embedding model '{s}' not installed on {s}",
				.{ s.model, s.url },
			) catch "failed to start watcher: embedding model not installed",
		};
		syslog.logWithRoot(syslog.LOG_ERR, settings.root_path, msg);
		return false;
	}

	// Find our own binary
	const self_exe = std.process.executablePathAlloc(io_singleton.getOrInit(), allocator) catch |err| {
		_ = stderr.print("note: could not find codescan binary to start watcher: {s}\n", .{@errorName(err)}) catch {};
		_ = stderr.flush() catch {};
		return false;
	};
	defer allocator.free(self_exe);

	// Spawn an internal daemon child. The marker is deliberately omitted from
	// public help: an interactive `codescan watch` remains foreground.
	const io_spawn = io_singleton.getOrInit();
	const child = watcher_mgmt.spawnDaemon(io_spawn, &.{ self_exe, "watch", "--daemon", "--root", settings.root_path }) catch |err| {
		_ = stderr.print("note: failed to start watcher: {s}\n", .{@errorName(err)}) catch {};
		_ = stderr.flush() catch {};
		syslog.init("codescan");
		defer syslog.deinit();
		var msg_buf: [256]u8 = undefined;
		const msg = std.fmt.bufPrint(&msg_buf, "failed to start watcher: {s}", .{@errorName(err)}) catch "failed to start watcher";
		syslog.logWithRoot(syslog.LOG_ERR, settings.root_path, msg);
		return false;
	};

	// A PID proves only that the child entered watchLoop. The watcher must also
	// complete its first incremental pass before the parent says it started.
	var startup_ctx = WatcherStartupProbe{ .allocator = allocator, .codescan_dir = codescan_dir };
	var startup_state: watcher.StartupState = .pending;
	var remaining = watcher_start_attempts;
	while (true) {
		startup_state = WatcherStartupProbe.probe(&startup_ctx);
		if (startup_state != .pending or remaining == 0) break;
		remaining -= 1;
		WatcherStartupProbe.tick(&startup_ctx);
	}

	switch (startup_state) {
		.ready => {},
		.failed => {
			reportWatcherStartupFailure(allocator, codescan_dir, stderr);
			return false;
		},
		.pending => {
			_ = stderr.print(
				"note: Watcher is still initializing (PID {d}); check 'codescan watch status' and .codescan/watcher-error.log\n",
				.{spawnedProcessId(child.id)},
			) catch {};
			_ = stderr.flush() catch {};
			return true;
		},
	}

	_ = stderr.print("note: Started background watcher (PID {d})\n", .{spawnedProcessId(child.id)}) catch {};
	_ = stderr.flush() catch {};
	return true;
}

/// Startup stays bounded, but waits long enough to observe a child error from
/// its initial incremental pass instead of reporting a PID as false success.
const watcher_start_attempts: usize = 500;
const watcher_start_poll_ns: u64 = 20 * std.time.ns_per_ms;

const WindowsProcess = struct {
	extern "kernel32" fn GetProcessId(std.os.windows.HANDLE) callconv(.winapi) std.os.windows.DWORD;
};

fn spawnedProcessId(id: ?std.process.Child.Id) u32 {
	const value = id orelse return 0;
	if (comptime builtin.os.tag == .windows) return WindowsProcess.GetProcessId(value);
	return @intCast(value);
}

test "spawnedProcessId reports numeric PIDs on every platform" {
	try std.testing.expectEqual(@as(u32, 0), spawnedProcessId(null));
	const current_id: std.process.Child.Id = if (comptime builtin.os.tag == .windows)
		std.os.windows.GetCurrentProcess()
	else
		std.c.getpid();
	const expected: u32 = if (comptime builtin.os.tag == .windows)
		std.os.windows.GetCurrentProcessId()
	else
		@intCast(std.c.getpid());
	try std.testing.expectEqual(expected, spawnedProcessId(current_id));
}

const WatcherStartupProbe = struct {
	allocator: std.mem.Allocator,
	codescan_dir: []const u8,

	fn probe(self: *WatcherStartupProbe) watcher.StartupState {
		return watcher.startupState(
			pidfile.isWatcherRunning(self.allocator, self.codescan_dir),
			watcher.startupReadyExists(self.allocator, self.codescan_dir),
			watcher.failureRecordExists(self.allocator, self.codescan_dir),
		);
	}

	fn tick(_: *WatcherStartupProbe) void {
		io_singleton.getOrInit().sleep(std.Io.Duration.fromNanoseconds(watcher_start_poll_ns), .awake) catch {};
	}
};

/// Prints the daemon's retained reason to the command that launched it. The
/// project log remains available for failures that happen after startup.
fn reportWatcherStartupFailure(
	allocator: std.mem.Allocator,
	codescan_dir: []const u8,
	writer: *std.Io.Writer,
) void {
	const failure_path = watcher.failureLogPath(allocator, codescan_dir) catch {
		_ = writer.writeAll("error: watcher failed during startup; no failure record could be read\n") catch {};
		return;
	};
	defer allocator.free(failure_path);
	const record = std.Io.Dir.cwd().readFileAlloc(io_singleton.getOrInit(), failure_path, allocator, .limited(4096)) catch {
		_ = writer.print("error: watcher failed during startup; see {s}\n", .{failure_path}) catch {};
		return;
	};
	defer allocator.free(record);
	_ = writer.print("error: watcher failed during startup:\n{s}", .{record}) catch {};
	_ = writer.flush() catch {};
}

fn findRepoRoot(allocator: std.mem.Allocator, start_path: []const u8) !?[]u8 {
	return findRepoRootUntil(allocator, start_path, null);
}

pub const RootInfo = struct {
	project_root: []u8, // absolute path of the dir containing .codescan/
	codescan_dir: []u8, // absolute path of the .codescan/ dir itself
	walk_up_steps: usize,     // number of dir levels traversed from start_path
};

/// Resolves implicit project state only when `.codescan` is adjacent to the
/// nearest Git/Jujutsu marker, preventing state leakage across repository roots.
pub fn findRepoRootInfo(allocator: std.mem.Allocator, start_path: []const u8) !?RootInfo {
	return findRepoRootInfoUntil(allocator, start_path, null);
}

fn findRepoRootInfoUntil(
	allocator: std.mem.Allocator,
	start_path: []const u8,
	stop_at: ?[]const u8,
) !?RootInfo {
	const start_abs_z = try std.Io.Dir.cwd().realPathFileAlloc(io_singleton.getOrInit(), start_path, allocator);
	defer allocator.free(start_abs_z);
	const start_abs = try allocator.dupe(u8, start_abs_z);
	var current = start_abs;
	errdefer allocator.free(current);

	var stop_abs: ?[]u8 = null;
	defer if (stop_abs) |path| allocator.free(path);
	if (stop_at) |stop_path| {
		const z = try std.Io.Dir.cwd().realPathFileAlloc(io_singleton.getOrInit(), stop_path, allocator);
		defer allocator.free(z);
		stop_abs = try allocator.dupe(u8, z);
	}

	var steps: usize = 0;
	while (true) {
		if (try hasVcsMarker(current)) {
			if (try hasCodescanDir(current)) {
				const codescan_dir = try std.fs.path.join(allocator, &.{ current, ".codescan" });
				return RootInfo{
					.project_root = current,
					.codescan_dir = codescan_dir,
					.walk_up_steps = steps,
				};
			}
			break;
		}

		if (stop_abs) |stop_path| {
			if (std.mem.eql(u8, current, stop_path)) break;
		}

		const parent = std.fs.path.dirname(current) orelse break;
		if (std.mem.eql(u8, parent, current)) break;
		const next = try allocator.dupe(u8, parent);
		allocator.free(current);
		current = next;
		steps += 1;
	}
	allocator.free(current);
	return null;
}

fn findRepoRootUntil(
	allocator: std.mem.Allocator,
	start_path: []const u8,
	stop_at: ?[]const u8,
) !?[]u8 {
	const info = try findRepoRootInfoUntil(allocator, start_path, stop_at);
	if (info) |found| {
		allocator.free(found.codescan_dir);
		return found.project_root;
	}
	return null;
}

/// Detects the first repository boundary; `statFile` intentionally accepts
/// both a `.git` directory and the `.git` file used by linked worktrees.
fn hasVcsMarker(path: []const u8) !bool {
	var dir = try std.Io.Dir.openDirAbsolute(io_singleton.getOrInit(), path, .{});
	defer dir.close(io_singleton.getOrInit());

	const markers = [_][]const u8{ ".git", ".jj" };
	for (&markers) |marker| {
		_ = dir.statFile(io_singleton.getOrInit(), marker, .{}) catch |err| switch (err) {
			error.FileNotFound, error.NotDir => continue,
			else => return err,
		};
		return true;
	}
	return false;
}

fn hasCodescanDir(path: []const u8) !bool {
	var dir = try std.Io.Dir.openDirAbsolute(io_singleton.getOrInit(), path, .{});
	defer dir.close(io_singleton.getOrInit());
	var codescan_dir = dir.openDir(io_singleton.getOrInit(), ".codescan", .{}) catch |err| switch (err) {
		error.FileNotFound, error.NotDir => return false,
		else => return err,
	};
	codescan_dir.close(io_singleton.getOrInit());
	return true;
}

fn loadConfig(allocator: std.mem.Allocator, root_path: []const u8) !config.Config {
	// Machine-wide settings first, then the project's on top of them, key by
	// key. Settings shared across every project (embedding URL, model,
	// dimension) can therefore live in one file instead of being copied into
	// each repository.
	var merged = global: {
		const global_path = (try config.globalPath(allocator)) orelse break :global config.Config{};
		defer allocator.free(global_path);
		break :global config.loadFromPath(allocator, global_path) catch |err| switch (err) {
			// No global config is the common case, not an error.
			error.FileNotFound, error.NotDir => config.Config{},
			else => return err,
		};
	};
	errdefer merged.deinit(allocator);
	var environment = try config.embeddingEnvironment(allocator);
	defer environment.deinit(allocator);
	try config.applyOver(allocator, &merged, &environment);

	const path = try configPath(allocator, root_path);
	defer allocator.free(path);

	var project = config.loadFromPath(allocator, path) catch |err| switch (err) {
		error.FileNotFound => config.Config{},
		error.NotDir => config.Config{},
		else => return err,
	};
	defer project.deinit(allocator);

	try config.applyOver(allocator, &merged, &project);
	return merged;
}


fn loadWeights(allocator: std.mem.Allocator, root_path: []const u8) !weights.Table {
	const path = try weightsPath(allocator, root_path);
	defer allocator.free(path);

	return weights.loadFromPath(allocator, path) catch |err| switch (err) {
		error.FileNotFound => weights.Table{},
		error.NotDir => weights.Table{},
		else => err,
	};
}

fn configPath(allocator: std.mem.Allocator, root_path: []const u8) ![]u8 {
	// Prefer config.ini, fall back to legacy config for backwards compatibility
	const ini_path = try std.fs.path.join(allocator, &.{ root_path, ".codescan", "config.ini" });
	if (std.Io.Dir.cwd().statFile(io_singleton.getOrInit(), ini_path, .{})) |_| {
		return ini_path;
	} else |_| {
		allocator.free(ini_path);
		const legacy_path = try std.fs.path.join(allocator, &.{ root_path, ".codescan", "config" });
		if (std.Io.Dir.cwd().statFile(io_singleton.getOrInit(), legacy_path, .{})) |_| {
			return legacy_path;
		} else |_| {
			allocator.free(legacy_path);
			// Neither exists — return config.ini for creation
			return std.fs.path.join(allocator, &.{ root_path, ".codescan", "config.ini" });
		}
	}
}

fn weightsPath(allocator: std.mem.Allocator, root_path: []const u8) ![]u8 {
	return std.fs.path.join(allocator, &.{ root_path, ".codescan", "weights.toml" });
}

/// Renders the configuration that is actually in force. Since a machine-wide
/// file now merges under the project's, showing only the project file would
/// misreport where a setting came from — and a config display that omits half
/// the inputs is worse than none.
fn showConfig(allocator: std.mem.Allocator, path: []const u8, writer: *std.Io.Writer) !void {
	if (try config.globalPath(allocator)) |global_path| {
		defer allocator.free(global_path);
		if (readConfigText(allocator, global_path)) |data| {
			defer allocator.free(data);
			try writer.print("# global: {s}\n", .{global_path});
			try writer.writeAll(data);
			if (data.len == 0 or data[data.len - 1] != '\n') try writer.writeAll("\n");
			try writer.writeAll("\n");
		}
	}

	const data = readConfigText(allocator, path) orelse {
		try writer.print("No project config found at {s}\n", .{path});
		try writer.writeAll("Use: codescan config edit\n");
		return;
	};
	defer allocator.free(data);

	try writer.print("# project: {s}\n", .{path});
	try writer.writeAll(data);
	if (data.len == 0 or data[data.len - 1] != '\n') {
		try writer.writeAll("\n");
	}
	try writer.writeAll("# Project values override global ones, key by key.\n");
	try writer.writeAll("# To edit: codescan config edit\n");
}

/// Reads a config file, treating "absent" as null rather than an error so a
/// missing tier is skipped silently.
fn readConfigText(allocator: std.mem.Allocator, path: []const u8) ?[]u8 {
	const file = std.Io.Dir.cwd().openFile(io_singleton.getOrInit(), path, .{}) catch return null;
	defer file.close(io_singleton.getOrInit());
	return io_singleton.readToEndAlloc(file, allocator, 1024 * 1024) catch null;
}


fn editConfig(allocator: std.mem.Allocator, path: []const u8) !void {
	try io_singleton.ensureParentDir(path);
	try ensureConfigWithDefaults(path);

	const editor = getEditor(allocator) catch |err| switch (err) {
		error.MissingEditor => {
			var stderr_buf: [4096]u8 = undefined;
			var stderr_writer = io_singleton.stderrWriter(&stderr_buf);
			const stderr = &stderr_writer.interface;
			_ = stderr.writeAll("error: $VISUAL or $EDITOR is not set\n") catch {};
			_ = stderr.flush() catch {};
			std.process.exit(1);
		},
		else => return err,
	};
	defer allocator.free(editor);

	const quoted_path = try shellQuote(allocator, path);
	defer allocator.free(quoted_path);
	const cmd = try std.fmt.allocPrint(allocator, "{s} {s}", .{ editor, quoted_path });
	defer allocator.free(cmd);

	const argv = &[_][]const u8{ "sh", "-c", cmd };
	const io = io_singleton.getOrInit();
	var child = try std.process.spawn(io, .{
		.argv = argv,
		.stdin = .inherit,
		.stdout = .inherit,
		.stderr = .inherit,
	});

	const term = try child.wait(io);
	switch (term) {
		.exited => |code| {
			if (code != 0) return error.EditorFailed;
		},
		else => return error.EditorFailed,
	}
}

fn getEditor(allocator: std.mem.Allocator) ![]u8 {
	const visual = io_singleton.getEnvVarOwned(allocator, "VISUAL") catch |err| switch (err) {
		error.EnvironmentVariableNotFound => null,
		else => return err,
	};
	if (visual) |value| return value;
	const editor = io_singleton.getEnvVarOwned(allocator, "EDITOR") catch |err| switch (err) {
		error.EnvironmentVariableNotFound => return error.MissingEditor,
		else => return err,
	};
	return editor;
}

fn shellQuote(allocator: std.mem.Allocator, value: []const u8) ![]u8 {
	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();
	try out.writer.writeAll("'");
	for (value) |ch| {
		if (ch == '\'') {
			try out.writer.writeAll("'\"'\"'");
		} else {
			try out.writer.writeByte(ch);
		}
	}
	try out.writer.writeAll("'");
	return out.toOwnedSlice();
}

fn ensureFileExists(path: []const u8) !void {
	const result = std.Io.Dir.cwd().openFile(io_singleton.getOrInit(), path, .{});
	if (result) |file| {
		file.close(io_singleton.getOrInit());
		return;
	} else |err| switch (err) {
		error.FileNotFound => {
			const file = try std.Io.Dir.cwd().createFile(io_singleton.getOrInit(), path, .{ .read = true, .truncate = false });
			file.close(io_singleton.getOrInit());
		},
		else => return err,
	}
}

fn ensureConfigWithDefaults(path: []const u8) !void {
	const result = std.Io.Dir.cwd().openFile(io_singleton.getOrInit(), path, .{});
	if (result) |file| {
		// File exists — check if it's empty. `defer` so a `stat` failure
		// (revoked perms, IO error mid-syscall) doesn't leak the descriptor.
		defer file.close(io_singleton.getOrInit());
		const stat = try file.stat(io_singleton.getOrInit());
		if (stat.size == 0) {
			const f = try std.Io.Dir.cwd().createFile(io_singleton.getOrInit(), path, .{ .truncate = true });
			defer f.close(io_singleton.getOrInit());
			try f.writeStreamingAll(io_singleton.getOrInit(), config.default_template);
		}
	} else |err| switch (err) {
		error.FileNotFound => {
			const file = try std.Io.Dir.cwd().createFile(io_singleton.getOrInit(), path, .{});
			defer file.close(io_singleton.getOrInit());
			try file.writeStreamingAll(io_singleton.getOrInit(), config.default_template);
		},
		else => return err,
	}
}

fn ensureWeightsWithDefaults(path: []const u8) !void {
	const result = std.Io.Dir.cwd().openFile(io_singleton.getOrInit(), path, .{});
	if (result) |file| {
		defer file.close(io_singleton.getOrInit());
		const stat = try file.stat(io_singleton.getOrInit());
		if (stat.size == 0) {
			const f = try std.Io.Dir.cwd().createFile(io_singleton.getOrInit(), path, .{ .truncate = true });
			defer f.close(io_singleton.getOrInit());
			try f.writeStreamingAll(io_singleton.getOrInit(), weights.default_template);
		}
	} else |err| switch (err) {
		error.FileNotFound => {
			const file = try std.Io.Dir.cwd().createFile(io_singleton.getOrInit(), path, .{});
			defer file.close(io_singleton.getOrInit());
			try file.writeStreamingAll(io_singleton.getOrInit(), weights.default_template);
		},
		else => return err,
	}
}

/// Try to reindex a file after an edit. Logs errors to stderr as warnings.
/// Opens the DB, calls indexer.reindexFile, and closes the DB.
/// If no index exists or any step fails, the edit is still successful —
/// the background watcher will eventually catch up.
fn tryReindexFile(allocator: std.mem.Allocator, db_path: []const u8, root_path: []const u8, file_path: []const u8, registry: plugin.Registry, embedding_dim: usize) void {
	var stderr_buf: [4096]u8 = undefined;
	var stderr_writer = io_singleton.stderrWriter(&stderr_buf);
	const stderr = &stderr_writer.interface;

	const db = storage.openFileWithVec(allocator, db_path) catch |err| {
		_ = stderr.print("warning: reindex skipped (could not open index): {}\n", .{err}) catch {};
		_ = stderr.flush() catch {};
		return;
	};
	defer storage.close(db);
	_ = storage.initSchema(allocator, db, .{ .embedding_dim = embedding_dim }) catch |err| {
		_ = stderr.print("warning: reindex skipped (schema migration failed): {}\n", .{err}) catch {};
		_ = stderr.flush() catch {};
		return;
	};
	const abs_root = std.Io.Dir.cwd().realPathFileAlloc(io_singleton.getOrInit(), root_path, allocator) catch |err| {
		_ = stderr.print("warning: reindex skipped (could not resolve root): {}\n", .{err}) catch {};
		_ = stderr.flush() catch {};
		return;
	};
	defer allocator.free(abs_root);
	const abs_file = std.Io.Dir.cwd().realPathFileAlloc(io_singleton.getOrInit(), file_path, allocator) catch |err| {
		_ = stderr.print("warning: reindex skipped (could not resolve file): {}\n", .{err}) catch {};
		_ = stderr.flush() catch {};
		return;
	};
	defer allocator.free(abs_file);
	const rel_path_io = io_singleton.getOrInit();
	const cwd_buf = std.process.currentPathAlloc(rel_path_io, allocator) catch return;
	defer allocator.free(cwd_buf);
	const rel_path = std.fs.path.relative(allocator, cwd_buf, io_singleton.getEnvMap(), abs_root, abs_file) catch |err| {
		_ = stderr.print("warning: reindex skipped (could not compute relative path): {}\n", .{err}) catch {};
		_ = stderr.flush() catch {};
		return;
	};
	defer allocator.free(rel_path);
	indexer.reindexFile(allocator, db, rel_path, root_path, registry) catch |err| {
		_ = stderr.print("warning: reindex failed for '{s}': {}\n", .{ file_path, err }) catch {};
		_ = stderr.flush() catch {};
		return;
	};
}

const MIN_TMP_SPACE_BYTES: u64 = 50 * 1024 * 1024; // 50 MB

/// Platform-dispatched statvfs: manual extern struct for Linux (musl
/// cross-compilation makes @cImport opaque), @cImport for macOS.
const posix_fs = if (builtin.os.tag == .linux) struct {
	const Statvfs = extern struct {
		f_bsize: c_ulong,
		f_frsize: c_ulong,
		f_blocks: c_ulonglong,
		f_bfree: c_ulonglong,
		f_bavail: c_ulonglong,
		f_files: c_ulonglong,
		f_ffree: c_ulonglong,
		f_favail: c_ulonglong,
		f_fsid: c_ulong,
		f_flag: c_ulong,
		f_namemax: c_ulong,
		f_type: c_uint,
		__reserved: [5]c_int,
	};
	extern "c" fn statvfs(path: [*:0]const u8, buf: *Statvfs) c_int;

	fn avail(path: [*:0]const u8) ?u64 {
		var st: Statvfs = undefined;
		if (statvfs(path, &st) != 0) return null;
		return @as(u64, st.f_bavail) * @as(u64, st.f_frsize);
	}
} else if (builtin.os.tag == .macos) struct {
	const c_fs = @cImport(@cInclude("sys/statvfs.h"));

	fn avail(path: [*:0]const u8) ?u64 {
		var st: c_fs.struct_statvfs = undefined;
		if (c_fs.statvfs(path, &st) != 0) return null;
		return @as(u64, st.f_bavail) * @as(u64, st.f_frsize);
	}
} else struct {
	fn avail(_: [*:0]const u8) ?u64 {
		return null;
	}
};

/// Check that the temp directory has sufficient free space for SQLite
/// journal/WAL writes. Prints an error to stderr and exits if space
/// is below the threshold. Best-effort: silently succeeds on any
/// failure to read filesystem stats (e.g. unsupported platform).
var tmp_path_buf: [std.fs.max_path_bytes + 1]u8 = undefined;

fn checkTmpSpace() void {
	const tmp_path: [*:0]const u8 = blk: {
		const env_map = io_singleton.getEnvMap() orelse break :blk "/tmp";
		const v = env_map.get("TMPDIR") orelse break :blk "/tmp";
		if (v.len >= tmp_path_buf.len) break :blk "/tmp";
		@memcpy(tmp_path_buf[0..v.len], v);
		tmp_path_buf[v.len] = 0;
		break :blk @as([*:0]const u8, @ptrCast(&tmp_path_buf[0]));
	};
	const avail = posix_fs.avail(tmp_path) orelse return;
	if (avail >= MIN_TMP_SPACE_BYTES) return;
	var eb: [512]u8 = undefined;
	var ew = io_singleton.stderrWriter(&eb);
	const se = &ew.interface;
	_ = se.print("error: insufficient disk space on temp directory ({d} MB free, need at least {d} MB)\n", .{
		avail / (1024 * 1024),
		MIN_TMP_SPACE_BYTES / (1024 * 1024),
	}) catch {};
	_ = se.print("hint: clean up $TMPDIR or /tmp, or set TMPDIR to a path with more space\n", .{}) catch {};
	_ = se.flush() catch {};
	std.process.exit(1);
}

/// Compute the hashline hash for a specific 1-indexed line in a file.
/// Returns the 3-char hash or null on any failure.
fn computeHashAtLine(allocator: std.mem.Allocator, file_path: []const u8, line_1: usize) ?hashline.Hash {
	const source = readFileContents(allocator, file_path) catch return null;
	defer allocator.free(source);
	const hashes = hashline.computeSourceHashes(allocator, source) catch return null;
	defer allocator.free(hashes);
	if (line_1 == 0 or line_1 > hashes.len) return null;
	return hashes[line_1 - 1];
}

fn exitWithError(comptime msg: []const u8) noreturn {
	var eb: [512]u8 = undefined;
	var ew = io_singleton.stderrWriter(&eb);
	const se = &ew.interface;
	_ = se.writeAll(msg) catch {};
	_ = se.flush() catch {};
	std.process.exit(1);
}

fn readFileContents(allocator: std.mem.Allocator, path: []const u8) ![]u8 {
	const file = try std.Io.Dir.cwd().openFile(io_singleton.getOrInit(), path, .{});
	defer file.close(io_singleton.getOrInit());
	return try io_singleton.readToEndAlloc(file, allocator, 10 * 1024 * 1024);
}

/// Initialize a new codescan index in the current directory.
///
/// Creates `.codescan/`, default config + weights, opens (or recreates) the
/// SQLite DB, auto-detects an Ollama/oMLX embedding server, asks the user
/// to confirm lexical-only mode when no model is available, runs the
/// initial full index, and starts the background watcher. Extracted from
/// the `.init` switch arm of `pub fn main` (2026-06-01).
fn runInit(
	allocator: std.mem.Allocator,
	settings: Settings,
	config_root: []const u8,
	registry: plugin.Registry,
	force: bool,
	stdout: *std.Io.Writer,
) !void {
	try validatePreparationWorkers(allocator);
	var stderr_buf: [4096]u8 = undefined;
	var stderr_writer = io_singleton.stderrWriter(&stderr_buf);
	const stderr = &stderr_writer.interface;

	const codescan_dir = std.fs.path.dirname(settings.db_path) orelse ".codescan";

	// Check if .codescan/ already exists
	const dir_exists = blk: {
		var d = std.Io.Dir.cwd().openDir(io_singleton.getOrInit(), codescan_dir, .{}) catch break :blk false;
		d.close(io_singleton.getOrInit());
		break :blk true;
	};

	if (dir_exists) {
		if (force) {
			// --force: delete and recreate
			try stderr.print("  Removing existing {s}/...\n", .{codescan_dir});
			try stderr.flush();
			std.Io.Dir.cwd().deleteTree(io_singleton.getOrInit(), codescan_dir) catch |err| {
				_ = stderr.print("error: could not remove {s}: {s}\n", .{ codescan_dir, @errorName(err) }) catch {};
				_ = stderr.flush() catch {};
				std.process.exit(1);
			};
		} else if (std.Io.File.stdin().isTty(io_singleton.getOrInit()) catch false) {
			// Interactive: prompt user
			_ = stderr.print("{s}/ already exists. Remove and reinitialize? [y/N] ", .{codescan_dir}) catch {};
			_ = stderr.flush() catch {};
			var input_buf: [16]u8 = undefined;
			const stdin = std.Io.File.stdin();
			var stdin_reader = stdin.reader(io_singleton.getOrInit(), &input_buf);
			const input = readInteractiveLine(&stdin_reader.interface) catch null;
			const line = input orelse "";
			if (parseYesNoResponse(line, false)) {
				try stderr.print("\n  Removing existing {s}/...\n", .{codescan_dir});
				try stderr.flush();
				std.Io.Dir.cwd().deleteTree(io_singleton.getOrInit(), codescan_dir) catch |err| {
					_ = stderr.print("error: could not remove {s}: {s}\n", .{ codescan_dir, @errorName(err) }) catch {};
					_ = stderr.flush() catch {};
					std.process.exit(1);
				};
			} else {
				try stdout.print("Using existing index.\n", .{});
				try stdout.flush();
				return;
			}
		} else {
			// Non-interactive: bail
			try stdout.print("Already initialized. Use --force to reinitialize.\n", .{});
			try stdout.flush();
			return;
		}
	}

	// Create .codescan/ directory and write default config
	try io_singleton.ensureParentDir(settings.db_path);
	{
		const cfg_path = try configPath(allocator, config_root);
		defer allocator.free(cfg_path);
		try ensureConfigWithDefaults(cfg_path);
	}
	{
		const weights_cfg_path = try weightsPath(allocator, config_root);
		defer allocator.free(weights_cfg_path);
		try ensureWeightsWithDefaults(weights_cfg_path);
	}

	// Auto-detect embedding server
	var http_client = embedding_http.StdHttpTransport.init(allocator);
	defer http_client.deinit();

	try stderr.writeAll("  Detecting embedding provider and available model...\n");
	try stderr.flush();
	const detected = detectEmbeddingServerWithFallback(allocator, http_client.transport(), settings.embedding_url, settings.embedding_dialect, settings.embedding_model, settings.embedding_auth_header, !settings.embedding_provider_configured);
	defer if (detected) |d| {
		if (d.dialect == .openai) {
			if (d.default_model) |model_name| allocator.free(model_name);
		}
	};
	var resolved_settings = settings;
	var selected_model: ?ValidatedEmbeddingModel = null;
	defer if (selected_model) |validated_model| validated_model.deinit(allocator);
	var use_embeddings = false;

	if (detected) |d| {
		resolved_settings.embedding_url = d.url;
		resolved_settings.embedding_dialect = d.dialect;
		if (d.dialect == .ollama) {
			const configured_dimension: ?usize = if (d.model_available) blk: {
				try stderr.print(
					"  Validating embedding model '{s}'; Ollama may need to load it...\n",
					.{settings.embedding_model},
				);
				try stderr.flush();
				break :blk configureEmbeddingModel(
					allocator,
					http_client.transport(),
					d.url,
					config_root,
					settings.embedding_model,
					.ollama,
					null,
				) catch |err| switch (err) {
					error.ModelNotFound, error.IncompatibleEmbeddingModel => null,
					else => return err,
				};
			} else
				null;

			if (configured_dimension) |dimension| {
				resolved_settings.embedding_model = settings.embedding_model;
				resolved_settings.embedding_dim = dimension;
				use_embeddings = true;
				try stderr.print(
					"  Detected Ollama on {s}; model '{s}' returned {d}-dimensional embeddings.\n" ++
						"  Saved validated provider defaults (global unless explicitly overridden by this project).\n",
					.{ d.url, settings.embedding_model, dimension },
				);
			} else if (std.Io.File.stdin().isTty(io_singleton.getOrInit()) catch false) {
				if (d.model_available) {
					try stderr.print(
						"  Ollama model '{s}' is installed but did not return a usable embedding.\n" ++
							"  Choose a compatible embeddings model instead.\n",
						.{settings.embedding_model},
					);
				} else {
					try stderr.print(
						"  Found Ollama on {s} but configured model '{s}' is not installed.\n" ++
							"  Choose which embeddings model Codescan should use.\n",
						.{ d.url, settings.embedding_model },
					);
				}
				selected_model = try promptForOllamaEmbeddingModel(
					allocator,
					http_client.transport(),
					d.url,
					config_root,
					stderr,
				);
				if (selected_model) |validated_model| {
					resolved_settings.embedding_model = validated_model.name;
					resolved_settings.embedding_dim = validated_model.dimension;
					use_embeddings = true;
					try stderr.print(
						"  Model '{s}' returned {d}-dimensional embeddings and was saved.\n",
						.{ validated_model.name, validated_model.dimension },
					);
				} else {
					try stdout.writeAll("Aborted without changing embedding settings.\n");
					try stdout.flush();
					return;
				}
			}
		} else {
			const model_name = if (settings.embedding_model_configured) settings.embedding_model else d.default_model orelse settings.embedding_model;
			const configured_dimension: ?usize = if (settings.embedding_auth_header) |auth_header| blk: {
				try stderr.print(
					"  Validating authenticated oMLX embedding model '{s}'...\n",
					.{model_name},
				);
				try stderr.flush();
				break :blk configureEmbeddingModel(
					allocator,
					http_client.transport(),
					d.url,
					config_root,
					model_name,
					.openai,
					auth_header,
				) catch |err| switch (err) {
					error.Unauthorized, error.IncompatibleEmbeddingModel => null,
					else => return err,
				};
			} else
				null;

			if (configured_dimension) |dimension| {
				resolved_settings.embedding_model = model_name;
				resolved_settings.embedding_dim = dimension;
				use_embeddings = true;
				try stderr.print(
					"  Detected oMLX on {s}; model '{s}' returned {d}-dimensional embeddings.\n" ++
						"  Saved validated provider defaults (global unless explicitly overridden by this project).\n",
					.{ d.url, model_name, dimension },
				);
			} else {
				if (d.default_model) |default_model| {
					try stderr.print(
						"  Found oMLX on {s} with unverified model '{s}'.\n",
						.{ d.url, default_model },
					);
				} else {
					try stderr.print("  Found oMLX on {s}.\n", .{d.url});
				}
				try stderr.writeAll(
					"  Set CODESCAN_EMBEDDING_SERVER_API_KEY (or embedding_api_key) and\n" ++
						"  select a model before semantic indexing.\n",
				);
				try stderr.writeAll("  Index in lexical-only mode? [Y/n] ");
				if (!promptYesNo(stderr, true)) {
					try stdout.writeAll("Aborted. Run 'codescan setup-model' for setup instructions.\n");
					try stdout.flush();
					return;
				}
			}
		}
	} else {
		// No server found
		_ = stderr.print("  No embedding server detected.\n" ++
			"  Index in lexical-only mode? (Semantic search available later via 'codescan setup-model'). [Y/n] ", .{}) catch {};
		if (!promptYesNo(stderr, true)) {
			try stdout.print("Aborted. Run 'codescan setup-model' for setup instructions.\n", .{});
			try stdout.flush();
			return;
		}
	}

	if (!use_embeddings) {
		// Write search_mode=lexical to config
		writeDetectedConfigLexical(allocator, config_root) catch |err| {
			_ = stderr.print("  warning: could not update config: {s}\n", .{@errorName(err)}) catch {};
			_ = stderr.flush() catch {};
		};
	}

	// The schema is branded only after model compatibility and dimension have
	// been established, preventing a canceled choice from creating false state.
	var db = try storage.openFileWithVec(allocator, resolved_settings.db_path);
	_ = storage.initSchema(allocator, db, .{
		.embedding_dim = resolved_settings.embedding_dim,
		.embedding_model = resolved_settings.embedding_model,
	}) catch {
		storage.close(db);
		_ = stderr.print("\x1b[33mnote: Database corrupt or incompatible; recreating index.\x1b[0m\n", .{}) catch {};
		_ = stderr.flush() catch {};
		db = try storage.openFileWithVecRecreate(allocator, resolved_settings.db_path);
		_ = try storage.initSchema(allocator, db, .{
			.embedding_dim = resolved_settings.embedding_dim,
			.embedding_model = resolved_settings.embedding_model,
		});
	};
	defer storage.close(db);

	var embedder_adapter = embedding.HttpEmbedder{
		.transport = http_client.transport(),
		.base_url = resolved_settings.embedding_url,
		.model = resolved_settings.embedding_model,
		.dialect = resolved_settings.embedding_dialect,
		.auth_header = resolved_settings.embedding_auth_header,
	};
	const active_embedder = if (use_embeddings)
		embedder_adapter.embedder()
	else
		embedding.NullEmbedder.embedder();

    const show_progress = shouldShowProgress(
        std.Io.File.stderr().isTty(io_singleton.getOrInit()) catch false,
        resolved_settings.output,
        resolved_settings.no_progress,
    );

	try stderr.writeAll("  Indexing project files...\n");
	try stderr.flush();
	const stats = try performFullIndex(
		allocator,
		db,
		resolved_settings,
		registry,
		active_embedder,
		stderr,
		show_progress,
	);

	// Print summary
	if (resolved_settings.output == .json) {
		try stdout.print("{{\"status\":\"ok\",\"files\":{d},\"symbols\":{d},\"semantic\":{s}}}\n", .{
			stats.files, stats.symbols, if (use_embeddings) "true" else "false",
		});
	} else {
		try stdout.print("Initialized codescan: {d} files, {d} symbols indexed", .{ stats.files, stats.symbols });
		if (!use_embeddings) {
			try stdout.print(" (lexical only)", .{});
		}
		try stdout.print("\n", .{});
	}
	try stdout.flush();
	// Start background watcher
	_ = maybeStartWatcher(allocator, resolved_settings, stderr, .initialization_completed);
}

fn validatePreparationWorkers(allocator: std.mem.Allocator) !void {
	_ = indexer.resolvePreparationWorkers(allocator) catch |err| {
		var buf: [256]u8 = undefined;
		var writer = io_singleton.stderrWriter(&buf);
		try writer.interface.writeAll("error: CODESCAN_INDEX_WORKERS must be an integer from 1 through 64; the existing index was left unchanged.\n");
		try writer.interface.flush();
		return err;
	};
}

/// Run a full index of the repository: scan, extract, embed, and store.
/// Extracted from the `.index` switch arm of `pub fn main` (2026-06-01).
fn runIndex(
	allocator: std.mem.Allocator,
	settings: Settings,
	registry: plugin.Registry,
	lexical_only: bool,
	stdout: *std.Io.Writer,
) !void {
	try validatePreparationWorkers(allocator);
	checkTmpSpace();
	var http_client = embedding_http.StdHttpTransport.init(allocator);
	defer http_client.deinit();
	var use_null_embedder = false;
	if (lexical_only) {
		use_null_embedder = true;
	} else {
		ensureModelAvailableOrPrompt(allocator, http_client.transport(), settings.embedding_url, settings.embedding_model, settings.embedding_dialect, &use_null_embedder) catch {
			std.process.exit(1);
		};
	}
	var embedder_adapter = embedding.HttpEmbedder{
		.transport = http_client.transport(),
		.base_url = settings.embedding_url,
		.model = settings.embedding_model,
		.dialect = settings.embedding_dialect,
		.auth_header = settings.embedding_auth_header,
	};
	const active_embedder = if (use_null_embedder)
		embedding.NullEmbedder.embedder()
	else
		embedder_adapter.embedder();

	// Auto-detect embedding dimension if using a real embedder
	const effective_dim = if (!use_null_embedder)
		update_service.probeEmbeddingDim(allocator, active_embedder) orelse {
			var buffer: [512]u8 = undefined;
			var writer = io_singleton.stderrWriter(&buffer);
			try writer.interface.writeAll("error: embedding provider could not produce a usable embedding; the existing index was left unchanged. Check the model, credentials, and server, then retry.\n");
			try writer.interface.flush();
			return error.EmbeddingUnavailable;
		}
	else
		settings.embedding_dim;

	// A responding endpoint is insufficient. Only replace the database after
	// a real embedding succeeds, or lexical-only indexing was accepted.
	try io_singleton.ensureParentDir(settings.db_path);
	const db = try storage.openFileWithVecRecreate(allocator, settings.db_path);
	defer storage.close(db);

	const result = try index_service.execute(
		allocator,
		db,
		registry,
		active_embedder,
		.{
			.mode = .full,
			.root_path = settings.root_path,
			.embedding_dim = effective_dim,
			.embedding_model = settings.embedding_model,
			.batch_size = settings.batch_size,
			.max_file_size = settings.max_file_size,
			.index_ext = settings.index_ext,
			.index_type = settings.index_type,
			.ignore_global = settings.ignore_global,
			.ignore_per_language = settings.ignore_lang,
			.include_node_modules = settings.include_node_modules,
			.always_include = settings.always_include,
			.show_progress = shouldShowProgress(
				std.Io.File.stderr().isTty(io_singleton.getOrInit()) catch false,
				settings.output,
				settings.no_progress,
			),
		},
	);
	const stats = result.full;

	if (settings.output == .json) {
		try stdout.print("{{\"status\":\"ok\",\"files\":{d},\"symbols\":{d}}}\n", .{ stats.files, stats.symbols });
	} else {
		try stdout.print("Indexed {d} files, {d} symbols\n", .{ stats.files, stats.symbols });
	}
	try stdout.flush();
}

/// Run an incremental index — scan for new/modified/deleted files and update.
/// Extracted from the `.update` switch arm of `pub fn main` (2026-06-01).
/// Explains the pause before codescan probes the embedding provider ahead of a
/// rebuild, so an interactive user is not left watching a command that appears
/// to have stalled. Passed to the update service only on explicit invocations.
fn notifyVerifyingEmbeddingModel() void {
	var buf: [4096]u8 = undefined;
	var writer = io_singleton.stderrWriter(&buf);
	_ = writer.interface.writeAll(
		"Just a moment... verifying the embedding model before rebuilding the index.\n",
	) catch {};
	_ = writer.interface.flush() catch {};
}


const UpdateInvocation = update_service.Invocation;

const DiscoveryProgress = struct {
	const Clock = union(enum) {
		system: std.Io,
		injected: *const i96,
	};

	writer: *std.Io.Writer,
	clock: Clock,
	started_ns: i96,
	last_seen: usize = 0,
	last_reported: usize = 0,
	visible: bool = false,

	fn init(writer: *std.Io.Writer, io: std.Io) DiscoveryProgress {
		return .{
			.writer = writer,
			.clock = .{ .system = io },
			.started_ns = std.Io.Clock.awake.now(io).nanoseconds,
		};
	}

	fn initForTest(writer: *std.Io.Writer, now_ns: *const i96) DiscoveryProgress {
		return .{
			.writer = writer,
			.clock = .{ .injected = now_ns },
			.started_ns = now_ns.*,
		};
	}

	fn now(self: DiscoveryProgress) i96 {
		return switch (self.clock) {
			.system => |io| std.Io.Clock.awake.now(io).nanoseconds,
			.injected => |value| value.*,
		};
	}

	fn adapter(self: *DiscoveryProgress) scan.FileProgress {
		return .{
			.context = self,
			.observe_fn = observeCallback,
			.finish_fn = finishCallback,
		};
	}

	fn observeCallback(context: *anyopaque, eligible_files: usize) void {
		const self: *DiscoveryProgress = @ptrCast(@alignCast(context));
		self.observe(eligible_files);
	}

	fn finishCallback(context: *anyopaque) void {
		const self: *DiscoveryProgress = @ptrCast(@alignCast(context));
		self.finish();
	}

	fn observe(self: *DiscoveryProgress, eligible_files: usize) void {
		self.last_seen = eligible_files;
		if (!self.visible) {
			if (self.now() - self.started_ns <= std.time.ns_per_s) return;
			self.visible = true;
		} else if (eligible_files < self.last_reported + 100) {
			return;
		}
		output.writeDiscoveryProgress(self.writer, eligible_files, false) catch return;
		self.writer.flush() catch {};
		self.last_reported = eligible_files;
	}

	fn finish(self: *DiscoveryProgress) void {
		if (!self.visible) return;
		output.writeDiscoveryProgress(self.writer, self.last_seen, true) catch return;
		self.writer.flush() catch {};
	}
};

pub const UpdateSettings = struct {
	output: cli.OutputFormat,
    no_progress: bool = false,
	root_path: []const u8,
	db_path: []const u8,
	embedding_url: []const u8,
	embedding_model: []const u8,
	embedding_dialect: embedding_http.ApiDialect,
	embedding_auth_header: ?[]const u8,
	embedding_dim: usize,
	batch_size: usize,
	max_file_size: usize,
	index_ext: ?[]const u8,
	index_type: ?[]const u8,
	ignore_global: []const []const u8,
	always_include: []const []const u8,
	ignore_lang: []const config.IgnoreOverride,
	include_node_modules: bool,
};

fn updateSettings(settings: Settings) UpdateSettings {
	return .{
		.output = settings.output,
        .no_progress = settings.no_progress,
		.root_path = settings.root_path,
		.db_path = settings.db_path,
		.embedding_url = settings.embedding_url,
		.embedding_model = settings.embedding_model,
		.embedding_dialect = settings.embedding_dialect,
		.embedding_auth_header = settings.embedding_auth_header,
		.embedding_dim = settings.embedding_dim,
		.batch_size = settings.batch_size,
		.max_file_size = settings.max_file_size,
		.index_ext = settings.index_ext,
		.index_type = settings.index_type,
		.ignore_global = settings.ignore_global,
		.always_include = settings.always_include,
		.ignore_lang = settings.ignore_lang,
		.include_node_modules = settings.include_node_modules,
	};
}

fn runUpdate(
	allocator: std.mem.Allocator,
	settings: Settings,
	registry: plugin.Registry,
	lexical_only: bool,
	stdout: *std.Io.Writer,
) !void {
	return runUpdateWithInvocation(allocator, updateSettings(settings), registry, lexical_only, stdout, .explicit, null);
}

fn runUpdateWithInvocation(
	allocator: std.mem.Allocator,
	settings: UpdateSettings,
	registry: plugin.Registry,
	lexical_only: bool,
	stdout: ?*std.Io.Writer,
	invocation: UpdateInvocation,
	embedding_failure: ?*?anyerror,
) !void {
	const invocation_started = std.Io.Clock.awake.now(io_singleton.getOrInit());
	checkTmpSpace();
	try io_singleton.ensureParentDir(settings.db_path);
	// Warn if watcher is already running (concurrent indexing causes constraint errors)
	{
		const codescan_dir = std.fs.path.dirname(settings.db_path) orelse ".codescan";
		if (pidfile.isWatcherRunning(allocator, codescan_dir)) {
			if (invocation == .explicit) {
				var sb: [4096]u8 = undefined;
				var sw = io_singleton.stderrWriter(&sb);
				const se = &sw.interface;
				_ = se.print("note: watcher is already running and keeping the index up to date.\n      Manual update is unnecessary. Use 'codescan watch stop' first if you need to force an update.\n", .{}) catch {};
				_ = se.flush() catch {};
			}
			return;
		}
	}

	var http_client = embedding_http.StdHttpTransport.init(allocator);
	defer http_client.deinit();
	var use_null_embedder = lexical_only;
	if (!lexical_only and invocation == .explicit) {
		ensureModelAvailableOrPrompt(allocator, http_client.transport(), settings.embedding_url, settings.embedding_model, settings.embedding_dialect, &use_null_embedder) catch {
			std.process.exit(1);
		};
	}
	var embedder_adapter = embedding.HttpEmbedder{
		.transport = http_client.transport(),
		.base_url = settings.embedding_url,
		.model = settings.embedding_model,
		.dialect = settings.embedding_dialect,
		.auth_header = settings.embedding_auth_header,
		.error_capture = embedding_failure,
	};
	const active_embedder = if (use_null_embedder)
		embedding.NullEmbedder.embedder()
	else
		embedder_adapter.embedder();

	// A null embedder cannot regenerate what a rebuild would delete, so the
	// pre-search path must report rather than destroy. An explicit update has
	// asked for the rebuild and accepts an index without vectors.
	const rebuild_policy = update_service.rebuildPolicy(invocation, use_null_embedder);

	var prepared = try update_service.prepare(allocator, active_embedder, .{
		.db_path = settings.db_path,
		.embedding_dim = settings.embedding_dim,
		.embedding_model = settings.embedding_model,
		.policy = rebuild_policy,
		.on_verify_start = if (invocation == .explicit) notifyVerifyingEmbeddingModel else null,
	});
	defer prepared.deinit(allocator);
	const effective_dim = prepared.effective_dim;
	const db = prepared.db;
	const schema_result = &prepared.schema_result;

	if (invocation == .explicit) switch (prepared.rebuild_reason) {
		.incompatible => {
			var sb: [4096]u8 = undefined;
			var sw = io_singleton.stderrWriter(&sb);
			const se = &sw.interface;
			_ = se.print("\x1b[33mnote: Database corrupt or incompatible; recreating index before update.\x1b[0m\n", .{}) catch {};
			_ = se.flush() catch {};
		},
		.embedding_mismatch => {
			var sb: [4096]u8 = undefined;
			var sw = io_singleton.stderrWriter(&sb);
			const se = &sw.interface;
			_ = se.print(
				"\x1b[33mnote: Embedding model/dimension changed ({s}, {d} -> {s}, {d}); recreating and regenerating the index.\x1b[0m\n",
				.{
					prepared.previous_embedding_model orelse "unknown",
					prepared.previous_embedding_dim orelse 0,
					settings.embedding_model,
					settings.embedding_dim,
				},
			) catch {};
			_ = se.flush() catch {};
		},
		.none => {},
	};

	if (invocation == .explicit and schema_result.did_schema_upgrade) {
		var sb: [4096]u8 = undefined;
		var sw = io_singleton.stderrWriter(&sb);
		const se = &sw.interface;
		_ = se.print("\x1b[33mnote: Database schema upgraded. A full re-index is strongly recommended:\n  codescan index\x1b[0m\n", .{}) catch {};
		_ = se.flush() catch {};
	}

	const show_progress = invocation == .explicit and
        shouldShowProgress(
            std.Io.File.stderr().isTty(io_singleton.getOrInit()) catch false,
            settings.output,
            settings.no_progress,
        );
	var discovery_stderr_buf: [4096]u8 = undefined;
	var discovery_stderr_writer = io_singleton.stderrWriter(&discovery_stderr_buf);
	var discovery_progress = DiscoveryProgress.init(
		&discovery_stderr_writer.interface,
		io_singleton.getOrInit(),
	);
	const discovery_adapter: ?scan.FileProgress = if (show_progress)
		discovery_progress.adapter()
	else
		null;

	const result = try index_service.execute(
		allocator,
		db,
		registry,
		active_embedder,
		.{
			.mode = .incremental,
			.root_path = settings.root_path,
			.embedding_dim = effective_dim,
			.embedding_model = settings.embedding_model,
			.batch_size = settings.batch_size,
			.max_file_size = settings.max_file_size,
			.index_ext = settings.index_ext,
			.index_type = settings.index_type,
			.ignore_global = settings.ignore_global,
			.ignore_per_language = settings.ignore_lang,
			.include_node_modules = settings.include_node_modules,
			.always_include = settings.always_include,
			.require_embeddings = !use_null_embedder,
			.show_progress = show_progress,
			.discovery_progress = discovery_adapter,
		},
	);
	const stats = result.incremental;
	const invocation_duration = invocation_started.durationTo(
		std.Io.Clock.awake.now(io_singleton.getOrInit()),
	).nanoseconds;
	const invocation_elapsed_ns: u64 = if (invocation_duration > 0)
		@intCast(invocation_duration)
	else
		0;
	const watcher_advisory = if (invocation == .explicit and invocation_elapsed_ns > std.time.ns_per_s) advice: {
		const io = io_singleton.getOrInit();
		const activity = freshness.detectGitActivity(
			allocator,
			io,
			settings.root_path,
			std.Io.Clock.real.now(io).nanoseconds,
		);
		break :advice freshness.watcherAdvisory(invocation_elapsed_ns, activity);
	} else null;

	if (invocation == .explicit and settings.output == .json) {
		try stdout.?.print("{{\"status\":\"ok\",\"new\":{d},\"modified\":{d},\"deleted\":{d},\"unchanged\":{d},\"recovered\":{d},\"symbols\":{d},\"update_seconds\":{d:.6},\"watcher_recommended\":{s},\"watcher_help\":\"codescan help watch\"}}\n", .{
			stats.new_files,
			stats.modified_files,
			stats.deleted_files,
			stats.unchanged_files,
			stats.recovered_files,
			stats.symbols,
			@as(f64, @floatFromInt(invocation_elapsed_ns)) /
				@as(f64, @floatFromInt(std.time.ns_per_s)),
			if (watcher_advisory != null) "true" else "false",
		});
	} else if (invocation == .explicit) {
		try stdout.?.print("+{d} new, ~{d} modified, -{d} deleted, ={d} unchanged, !{d} recovered ({d} symbols re-embedded)\n", .{
			stats.new_files,
			stats.modified_files,
			stats.deleted_files,
			stats.unchanged_files,
			stats.recovered_files,
			stats.symbols,
		});
	}
	if (invocation == .explicit) try stdout.?.flush();
	if (watcher_advisory) |advisory| {
		var advisory_stderr_buf: [4096]u8 = undefined;
		var advisory_stderr_writer = io_singleton.stderrWriter(&advisory_stderr_buf);
		_ = advisory_stderr_writer.interface.print(
			"note: This update took {d:.2} seconds; consider `codescan watch start` for active projects. See `codescan help watch`.\n",
			.{advisory.elapsed_seconds},
		) catch {};
		_ = advisory_stderr_writer.interface.flush() catch {};
	}
}

const SearchUpdateContext = struct {
	allocator: std.mem.Allocator,
	settings: UpdateSettings,
	registry: plugin.Registry,
	lexical_only: bool,

	fn reconcile(context: *anyopaque, embedding_failure: *?anyerror) !void {
		const self: *SearchUpdateContext = @ptrCast(@alignCast(context));
		return runUpdateWithInvocation(
			self.allocator,
			self.settings,
			self.registry,
			self.lexical_only,
			null,
			.pre_search,
			embedding_failure,
		);
	}
};

pub const SearchFreshness = freshness_service.Result;

/// Counts paths that a semantic incremental update would still reconcile.
/// This is intentionally read-only so an active watcher remains the sole
/// writer of the project index.
pub fn semanticIndexPendingPathCount(
	allocator: std.mem.Allocator,
	db: storage.Db,
	settings: UpdateSettings,
	registry: plugin.Registry,
) !usize {
	const pending = try index_service.pendingPathCounts(allocator, db, registry, .{
		.root_path = settings.root_path,
		.embedding_dim = settings.embedding_dim,
		.embedding_model = settings.embedding_model,
		.batch_size = settings.batch_size,
		.max_file_size = settings.max_file_size,
		.index_ext = settings.index_ext,
		.index_type = settings.index_type,
		.ignore_global = settings.ignore_global,
		.ignore_per_language = settings.ignore_lang,
		.include_node_modules = settings.include_node_modules,
		.always_include = settings.always_include,
		.require_embeddings = true,
	});
	return pending.total();
}

/// Reconciles on demand when no watcher owns freshness for this project.
pub fn ensureSearchFreshness(
	allocator: std.mem.Allocator,
	settings: UpdateSettings,
	registry: plugin.Registry,
	lexical_only: bool,
) !SearchFreshness {
	var context = SearchUpdateContext{
		.allocator = allocator,
		.settings = settings,
		.registry = registry,
		.lexical_only = lexical_only,
	};
	return freshness_service.ensure(allocator, .{
		.root_path = settings.root_path,
		.db_path = settings.db_path,
		.embedding_url = settings.embedding_url,
		.embedding_model = settings.embedding_model,
		.embedding_dialect = settings.embedding_dialect,
		.lexical_only = lexical_only,
	}, .{ .context = &context, .run_fn = SearchUpdateContext.reconcile });
}

/// Run a search query against the index — vector, lexical (FTS5),
/// regex, or hybrid mode depending on settings. Extracted from the
/// `.search` switch arm of `pub fn main` (2026-06-01).
fn runSearch(
	allocator: std.mem.Allocator,
	settings: Settings,
	registry: plugin.Registry,
	parsed: cli.Parsed,
	stdout: *std.Io.Writer,
) !void {
	const query = parsed.query orelse "";

	var stderr_buf: [4096]u8 = undefined;
	var stderr_writer = io_singleton.stderrWriter(&stderr_buf);
	const stderr = &stderr_writer.interface;

	const freshness_settings = updateSettings(settings);
	var freshness_result = ensureSearchFreshness(
		allocator,
		freshness_settings,
		registry,
		parsed.regex_search or settings.search_mode == .lexical,
	) catch |err| {
		_ = stderr.print(
			"error: could not update the index before search, and no usable existing index is available: {s}\n",
			.{@errorName(err)},
		) catch {};
		_ = stderr.flush() catch {};
		return err;
	};
	var effective_search_mode = if (freshness_result.outcome == .stale)
		search.SearchMode.lexical
	else
		settings.search_mode;
	if (freshness_result.outcome == .stale) {
		if (freshness_result.inference_unavailable) {
			_ = stderr.print(
				"warning: embedding server unavailable at {s}; searching the existing index in lexical mode (results may be stale).\n",
				.{settings.embedding_url},
			) catch {};
		} else {
			_ = stderr.writeAll(
				"warning: pre-search index update failed; searching the existing index in lexical mode (results may be stale).\n",
			) catch {};
		}
		_ = stderr.flush() catch {};
	}
	if (freshness_result.watcher_advisory) |advisory| {
		_ = stderr.print(
			"note: Updating the index before search took {d:.2} seconds; consider a watcher for active projects to reduce this to zero. See `codescan help watch`.\n",
			.{advisory.elapsed_seconds},
		) catch {};
		_ = stderr.flush() catch {};
	}

	try io_singleton.ensureParentDir(settings.db_path);
	var db = try storage.openFileWithVec(allocator, settings.db_path);

	// Always run schema init/migration so older DBs get new columns
	var schema_result: storage.InitSchemaResult = storage.initSchema(allocator, db, .{ .embedding_dim = settings.embedding_dim, .embedding_model = settings.embedding_model }) catch blk_retry: {
		storage.close(db);
		_ = stderr.print("\x1b[33mnote: Database corrupt or incompatible; recreating index.\x1b[0m\n", .{}) catch {};
		_ = stderr.flush() catch {};
		db = try storage.openFileWithVecRecreate(allocator, settings.db_path);
		break :blk_retry try storage.initSchema(allocator, db, .{ .embedding_dim = settings.embedding_dim, .embedding_model = settings.embedding_model });
	};
	defer storage.close(db);
	defer schema_result.deinit(allocator);
	if (schema_result.did_schema_upgrade) {
		_ = stderr.print("\x1b[33mnote: Database schema upgraded. A full re-index is strongly recommended:\n  codescan index\x1b[0m\n", .{}) catch {};
		_ = stderr.flush() catch {};
	}
	if ((schema_result.embedding_model_mismatch or schema_result.embedding_dim_mismatch) and
		freshness_result.outcome != .stale)
	{
		if (schema_result.embedding_model_mismatch) {
			_ = stderr.print("error: Embedding model mismatch. Index was built with '{s}', but current model is '{s}'.\n", .{ schema_result.stored_embedding_model orelse "unknown", settings.embedding_model }) catch {};
		}
		if (schema_result.embedding_dim_mismatch) {
			_ = stderr.print("error: Embedding dimension mismatch. Index was built with {d}, but current setting is {d}.\n", .{ schema_result.stored_embedding_dim orelse 0, settings.embedding_dim }) catch {};
		}
		_ = stderr.print("Run 'codescan index' to rebuild the index with the current model.\n", .{}) catch {};
		_ = stderr.flush() catch {};
		std.process.exit(1);
	}
	if (freshness_result.outcome == .watcher_active and !parsed.regex_search) {
		freshness_result.semantic_index_pending_paths = semanticIndexPendingPathCount(
			allocator,
			db,
			freshness_settings,
			registry,
		) catch null;
		if (freshness_result.semantic_index_pending_paths) |pending_paths| {
			output.writeSemanticIndexPendingNote(stderr, pending_paths) catch {};
			_ = stderr.flush() catch {};
		}
	}

	// Regex search: skip vector/FTS entirely
	if (parsed.regex_search) {
		if (query.len == 0) {
			_ = stderr.print("error: --regex requires a search query\n", .{}) catch {};
			_ = stderr.flush() catch {};
			std.process.exit(1);
		}
		var path_filters_regex = @as(std.ArrayListUnmanaged([]const u8), .empty);
		defer path_filters_regex.deinit(allocator);
		for (parsed.path_filters.items) |p| {
			try path_filters_regex.append(allocator, p);
		}
		if (parsed.file_filter) |f| {
			try path_filters_regex.append(allocator, f);
		}
		try runRegexSearch(
			allocator,
			db,
			query,
			parsed.context_lines,
			if (parsed.search_all) std.math.maxInt(usize) else settings.top_n,
			path_filters_regex.items,
			settings.search_lang,
			parsed.ignore_case,
			registry,
			settings.root_path,
			settings.output,
			stdout,
			parsed.include_body,
		);
		try stdout.flush();
		return;
	}

	var http_client = embedding_http.StdHttpTransport.init(allocator);
	defer http_client.deinit();

	if (effective_search_mode != .lexical and !embedding_http.inferenceAvailable(
		allocator,
		http_client.transport(),
		settings.embedding_url,
		settings.embedding_model,
		settings.embedding_dialect,
	)) {
		effective_search_mode = .lexical;
		freshness_result.inference_unavailable = true;
		freshness_result.inference_url = settings.embedding_url;
		_ = stderr.print(
			"warning: embedding server unavailable at {s}; searching the existing index in lexical mode (results may be stale).\n",
			.{settings.embedding_url},
		) catch {};
		_ = stderr.flush() catch {};
	}
	if (freshness_result.inference_unavailable and !(try storage.isIndexPopulated(db, allocator))) {
		_ = stderr.writeAll(
			"error: embedding server unavailable and no usable existing index is available. Start or repair the server, then run codescan index.\n",
		) catch {};
		_ = stderr.flush() catch {};
		return error.EmbeddingUnavailable;
	}

	var embedder_adapter = embedding.HttpEmbedder{
		.transport = http_client.transport(),
		.base_url = settings.embedding_url,
		.model = settings.embedding_model,
		.dialect = settings.embedding_dialect,
		.auth_header = settings.embedding_auth_header,
	};

	// Build path filters from --path and --file flags
	var path_filters = @as(std.ArrayListUnmanaged([]const u8), .empty);
	defer path_filters.deinit(allocator);
	for (parsed.path_filters.items) |p| {
		try path_filters.append(allocator, p);
	}
	if (parsed.file_filter) |f| {
		try path_filters.append(allocator, f);
	}

	var execution = try search_service.executeWithInferenceFallback(
		allocator,
		db,
		registry,
		embedder_adapter.embedder(),
		.{
			.query = query,
			.top_n = settings.top_n,
			.all_results = parsed.search_all,
			.mode = effective_search_mode,
			.fusion = settings.fusion,
			.rrf_k = settings.rrf_k,
			.fts_mode = settings.fts_mode,
			.weight_vector = settings.weight_vector,
			.weight_lexical = settings.weight_lexical,
			.explicit_weight_override = parsed.seen.weight_vector or parsed.seen.weight_lexical,
			.min_score = settings.min_score,
			.search_ext = settings.search_ext,
			.search_type = settings.search_type,
			.search_lang = settings.search_lang,
			.search_symbol_kind = settings.search_symbol_kind,
			.primary_lang = settings.primary_lang,
			.include_docs = settings.include_docs,
			.docs_only = settings.docs_only,
			.comments_only = settings.comments_only,
			.allowed_paths = path_filters.items,
			.search_weights = settings.search_weights,
		},
	);
	defer execution.deinit();
	if (execution.used_lexical_fallback) {
		freshness_result.inference_unavailable = true;
		freshness_result.inference_url = settings.embedding_url;
		_ = stderr.print(
			"warning: embedding server became unavailable at {s}; searching the existing index in lexical mode (results may be stale).\n",
			.{settings.embedding_url},
		) catch {};
		_ = stderr.flush() catch {};
	}
	const sr = execution.execution.result;

	if (sr.results.len == 0) {
		const codescan_dir = std.fs.path.dirname(settings.db_path) orelse ".codescan";
		// Show per-filter diagnostic counts when 2+ filter dimensions were active
		const diag = diagnostics.countDiagnostics(allocator, db, embedder_adapter.embedder(), query, execution.execution.options) catch null;
		const has_diag = diag != null and (diag.?.query_only != null or diag.?.kind_only != null or diag.?.lang_only != null);
		if (has_diag) {
			const d = diag.?;
			// Build a short description of active filters for the note header
			const kind_str = if (execution.execution.options.allowed_symbol_kinds.len > 0) execution.execution.options.allowed_symbol_kinds[0] else "";
			// Only name a language the caller actually asked for. The implicit
			// default spans every code language, so printing allowed_langs[0]
			// would invent a filter and misdirect the reader.
			const lang_str = if (execution.execution.options.allowed_langs.len > 0 and !execution.execution.options.langs_are_default)
				execution.execution.options.allowed_langs[0]
			else
				"";
			if (kind_str.len > 0 and lang_str.len > 0) {
				_ = stderr.print("note: no results for query \"{s}\" with kind={s} lang={s}\n", .{ query, kind_str, lang_str }) catch {};
			} else if (kind_str.len > 0) {
				_ = stderr.print("note: no results for query \"{s}\" with kind={s}\n", .{ query, kind_str }) catch {};
			} else if (lang_str.len > 0) {
				_ = stderr.print("note: no results for query \"{s}\" with lang={s}\n", .{ query, lang_str }) catch {};
			} else {
				_ = stderr.print("note: no results for query \"{s}\" with active filters\n", .{query}) catch {};
			}
			if (d.query_only) |n| {
				_ = stderr.print("  -> query alone: {d} result(s)\n", .{n}) catch {};
			}
			if (d.kind_only) |n| {
				_ = stderr.print("  -> kind filter alone: {d} result(s)\n", .{n}) catch {};
			}
			if (d.lang_only) |n| {
				_ = stderr.print("  -> lang filter alone: {d} result(s)\n", .{n}) catch {};
			}
			_ = stderr.print(
				"  -> broaden the filters or consider re-indexing with `codescan update`.\n",
				.{},
			) catch {};
		} else if (pidfile.isWatcherRunning(allocator, codescan_dir)) {
			_ = stderr.print(
				"note: no results found (watcher is running and index is up to date).\n",
				.{},
			) catch {};
		} else {
			_ = stderr.print(
				"note: no results found; consider re-indexing with `codescan update` or starting the watcher with `codescan watch start`.\n",
				.{},
			) catch {};
		}
		_ = stderr.flush() catch {};
	}

	// Explicit result choices override the default body-output cap.
	var display_results = sr.results;
	const body_limit: usize = 3;
	if (parsed.include_body and !parsed.seen.top_n and !parsed.search_all and sr.results.len > body_limit) {
		display_results = sr.results[0..body_limit];
		_ = stderr.print("note: --include-body limits output to {d} results to avoid overfilling context (use --top N to override).\n", .{body_limit}) catch {};
		_ = stderr.flush() catch {};
	}

	// Fetch body text for each result when --include-body is set
	if (parsed.include_body) {
		for (display_results) |*res| {
			if (res.symbol.body == null) {
				res.symbol.body = storage.getSymbolBody(allocator, db, res.id) catch null;
			}
		}
	}

	const no_color_set = blk: {
		const env_map = io_singleton.getEnvMap() orelse break :blk false;
		break :blk env_map.get("NO_COLOR") != null;
	};
	const stdout_is_tty = std.Io.File.stdout().isTty(io_singleton.getOrInit()) catch false;
	const use_color = output.shouldUseColor(parsed.color, settings.output == .human, no_color_set, stdout_is_tty);
	if (settings.output == .human) {
		try output.writeConfidenceNote(stderr, display_results);
		try stderr.flush();
	}
	try output.writeResults(allocator, stdout, settings.output, display_results, .{
		.show_comments = settings.show_comments,
		.show_body = parsed.include_body,
		.use_color = use_color,
		.total_relevant = sr.total_relevant,
		.top_n = settings.top_n,
		.freshness = freshness_result.outputMetadata(),
	});
	try stdout.flush();
}

const WatcherDatabase = struct {
	db: storage.Db,
	schema: storage.InitSchemaResult,

	fn deinit(self: *WatcherDatabase, allocator: std.mem.Allocator) void {
		self.schema.deinit(allocator);
		storage.close(self.db);
	}
};

/// Keeps schema failures from becoming unrequested index replacement. The
/// caller owns successful opens; failed initialization closes only the handle.
fn openWatcherDatabase(allocator: std.mem.Allocator, path: []const u8, schema: storage.Schema, error_capture: ?*storage.ErrorCapture) !WatcherDatabase {
	const db = try storage.openFileWithVecDiagnostics(allocator, path, error_capture);
	errdefer storage.close(db);
	const schema_result = try storage.initSchema(allocator, db, schema);
	return .{ .db = db, .schema = schema_result };
}

/// Manage the background watcher (start/stop/status/list/prune).
/// Extracted from the `.watch` switch arm of `pub fn main` (2026-06-01).
fn runWatch(
	allocator: std.mem.Allocator,
	settings: Settings,
	registry: plugin.Registry,
	parsed: cli.Parsed,
	stdout: *std.Io.Writer,
) !void {
	const codescan_dir = std.fs.path.dirname(settings.db_path) orelse ".codescan";

	switch (parsed.watch_action) {
		.stop => {
			if (comptime builtin.os.tag == .windows) {
				try stdout.print("error: watch stop is not supported on Windows\n", .{});
				try stdout.flush();
			} else {
				if (pidfile.readAndCheckPid(allocator, codescan_dir) catch null) |pid_val| {
					try watcher_mgmt.stopWatcher(pid_val);
					if (pidfile.waitForExit(pid_val, 5 * std.time.ns_per_s)) {
						try stdout.print("Stopped watcher (PID {d})\n", .{pid_val});
					} else {
						try stdout.print("error: watcher shutdown is still pending (PID {d}); its ownership record was preserved\n", .{pid_val});
						try stdout.flush();
						return error.WatcherStillStopping;
					}
					try stdout.flush();
				} else {
					try stdout.print("No watcher running\n", .{});
					try stdout.flush();
				}
			}
		},
		.start => {
			if (pidfile.isWatcherRunning(allocator, codescan_dir)) {
				if (pidfile.readAndCheckPid(allocator, codescan_dir) catch null) |existing_pid| {
					try stdout.print("Watcher already running (PID {d})\n", .{existing_pid});
				} else {
					try stdout.print("Watcher already running\n", .{});
				}
				try stdout.flush();
			} else {
				if (!maybeStartWatcher(allocator, settings, stdout, .explicit_watch_command)) {
					std.process.exit(1);
				}
			}
		},
		.restart => {
			if (comptime builtin.os.tag == .windows) {
				try stdout.print("error: watch restart is not supported on Windows\n", .{});
				try stdout.flush();
			} else {
				// Confirm process exit before starting a replacement. A missing
				// ownership record or a fixed short sleep is not that proof.
				if (pidfile.readAndCheckPid(allocator, codescan_dir) catch null) |pid_val| {
					try watcher_mgmt.stopWatcher(pid_val);
					if (!pidfile.waitForExit(pid_val, 5 * std.time.ns_per_s)) {
						try stdout.print("error: watcher shutdown is still pending (PID {d}); no replacement was started. Retry after it exits\n", .{pid_val});
						try stdout.flush();
						return error.WatcherStillStopping;
					}
					try stdout.print("Stopped watcher (PID {d})\n", .{pid_val});
				}
				if (!maybeStartWatcher(allocator, settings, stdout, .explicit_watch_command)) {
					std.process.exit(1);
				}
			}
		},
		.status => {
			if (pidfile.readAndCheckPid(allocator, codescan_dir) catch null) |pid_val| {
				try stdout.print("Watcher running (PID {d})\n", .{pid_val});
			} else {
				try stdout.print("No watcher running\n", .{});
				if (watcher.failureRecordExists(allocator, codescan_dir)) {
					const failure_path = try watcher.failureLogPath(allocator, codescan_dir);
					defer allocator.free(failure_path);
					try stdout.print("Last watcher failure: {s}\n", .{failure_path});
				}
			}
			try stdout.flush();
		},
		.pid => {
			if (pidfile.readAndCheckPid(allocator, codescan_dir) catch null) |pid_val| {
				try stdout.print("{d}\n", .{pid_val});
			}
			try stdout.flush();
		},
		.list => {
			var watchers = watcher_mgmt.discoverWatchers(allocator) catch |err| {
				try stdout.print("error: failed to discover watchers: {}\n", .{err});
				try stdout.flush();
				std.process.exit(1);
			};
			defer {
				for (watchers.items) |*w| w.deinit(allocator);
				watchers.deinit(allocator);
			}

			if (watchers.items.len == 0) {
				try stdout.print("No codescan watchers running.\n", .{});
				try stdout.flush();
			} else {
				// Get active cwds to mark orphans
				var cwds = watcher_mgmt.getActiveCwds(allocator) catch @as(std.ArrayListUnmanaged(watcher_mgmt.LsofEntry), .empty);
				defer {
					for (cwds.items) |e| e.deinit(allocator);
					cwds.deinit(allocator);
				}
				watcher_mgmt.markActiveWatchers(watchers.items, cwds.items);

				try stdout.print("{s:<8}{s:<7}{s:<14}{s:<6}{s}\n", .{ "PID", "CPU%", "UPTIME", "USED", "ROOT" });
				for (watchers.items) |w| {
					try stdout.print("{:<8}{s:<7}{s:<14}{s:<6}{s}\n", .{
						@as(u32, @intCast(w.pid)),
						w.cpu_pct,
						w.elapsed,
						if (w.active) "yes" else "no",
						w.root,
                    });
                }
				var orphan_count: usize = 0;
				for (watchers.items) |w| {
					if (!w.active) orphan_count += 1;
				}
				try stdout.print("\n{d} watcher{s}, {d} orphaned\n", .{
					watchers.items.len,
					if (watchers.items.len != 1) "s" else "",
					orphan_count,
				});
				try stdout.flush();
			}
		},
		.prune => {
			var watchers = watcher_mgmt.discoverWatchers(allocator) catch |err| {
				try stdout.print("error: failed to discover watchers: {}\n", .{err});
				try stdout.flush();
				std.process.exit(1);
			};
			defer {
				for (watchers.items) |*w| w.deinit(allocator);
				watchers.deinit(allocator);
			}

			var cwds = watcher_mgmt.getActiveCwds(allocator) catch @as(std.ArrayListUnmanaged(watcher_mgmt.LsofEntry), .empty);
			defer {
				for (cwds.items) |e| e.deinit(allocator);
				cwds.deinit(allocator);
			}
			watcher_mgmt.markActiveWatchers(watchers.items, cwds.items);

			var orphan_count: usize = 0;
			for (watchers.items) |w| {
				if (!w.active) orphan_count += 1;
			}

			if (orphan_count == 0) {
				try stdout.print("No orphaned watchers found.\n", .{});
				try stdout.flush();
			} else if (!parsed.confirm) {
				try stdout.print("Orphaned watchers (no active sessions):\n", .{});
				for (watchers.items) |w| {
					if (!w.active) {
						try stdout.print("  PID {d}  {s}\n", .{ w.pid, w.root });
					}
				}
				try stdout.print("\nRun with --confirm to stop {d} orphaned watcher{s}.\n", .{
					orphan_count,
					if (orphan_count != 1) "s" else "",
				});
				try stdout.flush();
			} else {
				var stopped: usize = 0;
				for (watchers.items) |w| {
					if (!w.active) {
						if (watcher_mgmt.stopWatcher(w.pid)) |_| {
							try stdout.print("Stopped watcher for {s} (PID {d})\n", .{ w.root, w.pid });
							stopped += 1;
						} else |err| switch (err) {
							error.WatcherNotSupportedOnPlatform => {
								try stdout.print("error: watch prune is not supported on Windows.\n", .{});
								try stdout.flush();
								std.process.exit(1);
							},
							error.SignalFailed => {
								try stdout.print("Failed to stop watcher for {s} (PID {d}): kill(2) returned nonzero\n", .{ w.root, w.pid });
							},
						}
					}
				}
				const remaining = watchers.items.len - stopped;
				try stdout.print("\nStopped {d} orphaned watcher{s}. {d} active watcher{s} remain.\n", .{
					stopped,
					if (stopped != 1) "s" else "",
					remaining,
					if (remaining != 1) "s" else "",
				});
				try stdout.flush();
			}
		},
		.run => {
			syslog.init("codescan");
			defer syslog.deinit();
			var http_client = embedding_http.StdHttpTransport.init(allocator);
			defer http_client.deinit();
			var embedding_error: ?anyerror = null;
			const sql_diagnostics = try allocator.create(storage.ErrorCapture);
			defer allocator.destroy(sql_diagnostics);
			sql_diagnostics.* = .{};
			var daemon_failure_buf: [512]u8 = undefined;
			errdefer |err| {
				var detail_buf: [2048]u8 = undefined;
				const reason = sql_diagnostics.describe(&detail_buf, watcherStartupFailureReason(&daemon_failure_buf, settings.embedding_url, settings.embedding_model, err, .{
					.embedding_error = embedding_error,
					.http_failure = http_client.last_failure,
					.http_status = http_client.last_response_status,
				}), err);
				recordDaemonFailure(allocator, codescan_dir, settings.root_path, reason);
				if (!parsed.watch_daemon) {
					var error_buf: [4096]u8 = undefined;
					var error_writer = io_singleton.stderrWriter(&error_buf);
					error_writer.interface.print("error: {s}\n", .{reason}) catch {};
					error_writer.interface.flush() catch {};
				}
			}
			if (parsed.watch_daemon and comptime builtin.os.tag != .windows) {
				if (std.c.setsid() == -1) return error.WatcherSessionDetachFailed;
			}
			try ensureModelAvailableOrExit(allocator, http_client.transport(), settings.embedding_url, settings.embedding_model, settings.embedding_dialect);
			http_client.last_failure = null;
			try io_singleton.ensureParentDir(settings.db_path);
			// Open existing DB or create new one (don't destroy existing index)
			var initialized = try openWatcherDatabase(allocator, settings.db_path, .{ .embedding_dim = settings.embedding_dim, .embedding_model = settings.embedding_model }, sql_diagnostics);
			defer initialized.deinit(allocator);
			const db = initialized.db;
			const schema_result = initialized.schema;
			if (schema_result.did_schema_upgrade) {
				var sb: [4096]u8 = undefined;
				var sw = io_singleton.stderrWriter(&sb);
				const se = &sw.interface;
				_ = se.print("\x1b[33mnote: Database schema upgraded. A full re-index is strongly recommended:\n  codescan index\x1b[0m\n", .{}) catch {};
				_ = se.flush() catch {};
			}
			if (schema_result.embedding_model_mismatch or schema_result.embedding_dim_mismatch) {
				var sb: [4096]u8 = undefined;
				var sw = io_singleton.stderrWriter(&sb);
				const se = &sw.interface;
				if (schema_result.embedding_model_mismatch) {
					_ = se.print("error: Embedding model mismatch. Index was built with '{s}', but current model is '{s}'.\n", .{ schema_result.stored_embedding_model orelse "unknown", settings.embedding_model }) catch {};
				}
				if (schema_result.embedding_dim_mismatch) {
					_ = se.print("error: Embedding dimension mismatch. Index was built with {d}, but current setting is {d}.\n", .{ schema_result.stored_embedding_dim orelse 0, settings.embedding_dim }) catch {};
				}
				_ = se.print("Run 'codescan index' to rebuild the index with the current model.\n", .{}) catch {};
				_ = se.flush() catch {};
				return error.EmbeddingSchemaMismatch;
			}

			var embedder_adapter = embedding.HttpEmbedder{
				.transport = http_client.transport(),
				.base_url = settings.embedding_url,
				.model = settings.embedding_model,
				.dialect = settings.embedding_dialect,
				.auth_header = settings.embedding_auth_header,
				.error_capture = &embedding_error,
			};

			var index_filters = try filters.buildIndexFilters(allocator, settings.index_ext, settings.index_type);
			defer index_filters.deinit(allocator);

			g_stop_flag.store(false, .release);
			if (comptime builtin.os.tag != .windows) {
				const act = std.posix.Sigaction{
					.handler = .{ .handler = struct {
						fn handler(_: std.c.SIG) callconv(.c) void {
							g_stop_flag.store(true, .release);
						}
					}.handler },
					.mask = std.posix.sigemptyset(),
					.flags = 0,
				};
				std.posix.sigaction(std.posix.SIG.INT, &act, null);
				std.posix.sigaction(std.posix.SIG.TERM, &act, null);
			}

			// An unparseable limit stops the watcher rather than silently
			// becoming "never" or "immediately" — both are plausible enough
			// that a typo would otherwise go unnoticed for a long time.
			const watcher_idle_limit: ?u64 = if (settings.watcher_idle_timeout) |text|
				retirement.parseIdleLimit(text) catch {
					var idle_buf: [512]u8 = undefined;
					var idle_writer = io_singleton.stderrWriter(&idle_buf);
					_ = idle_writer.interface.print(
						"error: invalid watcher_idle_timeout '{s}'. Use a duration like 1d, 12h, 30m, or 'never'.\n",
						.{text},
					) catch {};
					_ = idle_writer.interface.flush() catch {};
					return error.InvalidIdleLimit;
				}
			else
				null;

			watcher.watchLoop(
				allocator,
				db,
				settings.root_path,
				registry,
				embedder_adapter.embedder(),
				.{
					.interval_ms = parsed.watch_interval,
					.idle_limit_ns = watcher_idle_limit,
					.codescan_dir = codescan_dir,
					.sql_diagnostics = sql_diagnostics,
					.version = build_options.version,
				.index_request = .{
					.mode = .incremental,
					.root_path = settings.root_path,
					.embedding_dim = settings.embedding_dim,
					.embedding_model = settings.embedding_model,
					.batch_size = settings.batch_size,
					.max_file_size = settings.max_file_size,
					.index_ext = settings.index_ext,
					.index_type = settings.index_type,
					.ignore_global = settings.ignore_global,
					.ignore_per_language = settings.ignore_lang,
					.include_node_modules = settings.include_node_modules,
					.always_include = settings.always_include,
					.show_progress = false,
				},
				},
				&g_stop_flag,
			) catch |err| switch (err) {
				error.WatcherAlreadyRunning => return, // message already printed
				else => return @as(anyerror!void, err),
			};
		},
	}
}

/// Persists a daemon-only error and mirrors it into the system log. The
/// background child has closed standard streams, so its error return must not
/// be allowed to disappear with the process.
fn recordDaemonFailure(
	allocator: std.mem.Allocator,
	codescan_dir: []const u8,
	root_path: []const u8,
	reason: []const u8,
) void {
	watcher.writeFailureRecord(allocator, codescan_dir, root_path, reason, build_options.version) catch {};
	syslog.logWithRoot(syslog.LOG_ERR, root_path, reason);
}

fn watcherDaemonFailureReason(
	buf: []u8,
	embedding_url: []const u8,
	embedding_model: []const u8,
	err: anyerror,
) []const u8 {
	return switch (err) {
		error.HttpStatus => std.fmt.bufPrint(
			buf,
			"embedding server at {s} rejected an HTTP request while initializing model '{s}'",
			.{ embedding_url, embedding_model },
		) catch "embedding server rejected an HTTP request while initializing the watcher",
		error.Unauthorized => std.fmt.bufPrint(
			buf,
			"embedding server at {s} rejected the credentials while initializing model '{s}'",
			.{ embedding_url, embedding_model },
		) catch "embedding server rejected credentials while initializing the watcher",
		error.WriteFailed => std.fmt.bufPrint(
			buf,
			"embedding request to {s} for model '{s}' failed after retrying the connection; run 'codescan doctor' to verify the server and project state",
			.{ embedding_url, embedding_model },
		) catch "embedding request failed after retrying the connection; run 'codescan doctor'",
		else => std.fmt.bufPrint(buf, "watcher daemon failed: {s}", .{@errorName(err)}) catch "watcher daemon failed",
	};
}

const WatcherFailureContext = struct {
	embedding_error: ?anyerror = null,
	http_failure: ?embedding_http.StdHttpTransport.Failure = null,
	http_status: ?u16 = null,
};

fn watcherStartupFailureReason(buf: []u8, url: []const u8, model_name: []const u8, err: anyerror, context: WatcherFailureContext) []const u8 {
	if (context.http_failure) |failure| {
		if (failure.err == err) {
			var cause_buf: [256]u8 = undefined;
			return std.fmt.bufPrint(buf, "watcher HTTP request to {s} for configured model '{s}' failed: {s}; run 'codescan doctor'", .{ url, model_name, failure.describe(&cause_buf) }) catch "watcher HTTP request failed; inspect transport diagnostics";
		}
	}
	if (err == error.HttpStatus or err == error.Unauthorized) {
		if (context.http_status) |status| {
			return std.fmt.bufPrint(buf, "embedding server at {s} returned HTTP {d} for configured model '{s}'; run 'codescan doctor'", .{ url, status, model_name }) catch "embedding server rejected an HTTP request";
		}
	}
	if (err == error.WriteFailed and context.embedding_error == null) {
		return "watcher startup write failed (WriteFailed); an embedding POST failure was not confirmed. Check local output and file access as well as HTTP diagnostics";
	}
	return watcherDaemonFailureReason(buf, url, model_name, err);
}

test "watcher does not mislabel an unconfirmed output write failure as an embedding failure" {
	var buf: [512]u8 = undefined;
	const reason = watcherStartupFailureReason(&buf, "http://provider:11434", "fixture-model", error.WriteFailed, .{});
	try std.testing.expect(std.mem.indexOf(u8, reason, "not confirmed") != null);
	try std.testing.expect(std.mem.indexOf(u8, reason, "retrying the connection") == null);
}

test "watcher preserves the confirmed HTTP stage socket cause and response status" {
	var buf: [512]u8 = undefined;
	const reason = watcherStartupFailureReason(&buf, "http://provider:11434", "fixture-model", error.WriteFailed, .{
		.embedding_error = error.WriteFailed,
		.http_failure = .{ .stage = .write_request, .err = error.WriteFailed, .cause = error.BrokenPipe },
	});
	try std.testing.expect(std.mem.indexOf(u8, reason, "write_request") != null);
	try std.testing.expect(std.mem.indexOf(u8, reason, "BrokenPipe") != null);
	const rejected = watcherStartupFailureReason(&buf, "http://provider:11434", "fixture-model", error.HttpStatus, .{ .embedding_error = error.HttpStatus, .http_status = 503 });
	try std.testing.expect(std.mem.indexOf(u8, rejected, "HTTP 503") != null);
}

test "recordDaemonFailure preserves a post-fork watcher error" {
	const allocator = std.testing.allocator;
	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();

	try tmp.dir.createDirPath(io_singleton.getOrInit(), ".codescan");
	const codescan_dir = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), ".codescan", allocator);
	defer allocator.free(codescan_dir);

	recordDaemonFailure(allocator, codescan_dir, "/project", "watcher daemon failed: ConnectionRefused");

	const saved = try tmp.dir.readFileAlloc(io_singleton.getOrInit(), ".codescan/watcher-error.log", allocator, .limited(1024));
	defer allocator.free(saved);
	try std.testing.expect(std.mem.indexOf(u8, saved, "watcher daemon failed: ConnectionRefused") != null);
}

test "watcher HTTP startup failure identifies the embedding endpoint and model" {
	var buf: [512]u8 = undefined;
	const reason = watcherDaemonFailureReason(
		&buf,
		"http://127.0.0.1:11434",
		"jina-code-embeddings:1.5b",
		error.HttpStatus,
	);
	try std.testing.expect(std.mem.indexOf(u8, reason, "http://127.0.0.1:11434") != null);
	try std.testing.expect(std.mem.indexOf(u8, reason, "jina-code-embeddings:1.5b") != null);
	try std.testing.expect(std.mem.indexOf(u8, reason, "HTTP") != null);
}

test "watcher transient write failure identifies the embedding endpoint and retry exhaustion" {
	var buf: [512]u8 = undefined;
	const reason = watcherDaemonFailureReason(
		&buf,
		"http://127.0.0.1:11434",
		"jina-code-embeddings:1.5b",
		error.WriteFailed,
	);
	try std.testing.expect(std.mem.indexOf(u8, reason, "http://127.0.0.1:11434") != null);
	try std.testing.expect(std.mem.indexOf(u8, reason, "jina-code-embeddings:1.5b") != null);
	try std.testing.expect(std.mem.indexOf(u8, reason, "retry") != null);
}

pub fn runSymbols(
	allocator: std.mem.Allocator,
	files: []const []const u8,
	pattern: ?[]const u8,
	include_body: bool,
	out_fmt: cli.OutputFormat,
	writer: *std.Io.Writer,
	root_path: ?[]const u8,
	max_depth: ?usize,
) !void {
	// If no files specified, discover all code files under root
	var discovered_files: ?[]const []const u8 = null;
	defer if (discovered_files) |df| {
		for (df) |f| allocator.free(f);
		allocator.free(df);
	};

	const file_list: []const []const u8 = if (files.len > 0)
		files
	else blk: {
		discovered_files = scan.findFiles(allocator, root_path orelse ".", plugin.defaultRegistry(), .{
			.global = &.{},
			.per_language = &.{},
			.include_node_modules = false,
		}) catch {
			try writer.writeAll("error: failed to scan files\n");
			return;
		};
		break :blk discovered_files.?;
	};

	const multi = file_list.len > 1;

	if (out_fmt == .json and multi) {
		try writer.writeAll("[");
	}

	var first_file = true;
	var any_found = false;
	for (file_list) |file_path| {
		const rooted_file_path: ?[]const u8 = if (!std.fs.path.isAbsolute(file_path))
			try std.fs.path.join(allocator, &.{ root_path orelse ".", file_path })
		else
			null;
		defer if (rooted_file_path) |path| allocator.free(path);
		const source = readFileContents(allocator, rooted_file_path orelse file_path) catch continue;
		defer allocator.free(source);

		const ext = std.fs.path.extension(file_path);
		var tree: symbol_tree.SymbolTree = undefined;
		var tree_valid = false;

		if (std.mem.eql(u8, ext, ".zig")) {
			tree = symbol_tree.extractZig(allocator, source) catch continue;
			tree_valid = true;
		} else if (ts_symbols.Language.fromExtension(ext) orelse ts_symbols.Language.fromShebang(source)) |lang| {
			tree = ts_symbols.extract(allocator, source, lang) catch continue;
			tree_valid = true;
		}

		if (!tree_valid) continue;
		defer tree.deinit(allocator);

		// Compute per-file chain hashes
		var lines_list: std.ArrayListUnmanaged([]const u8) = .empty;
		defer lines_list.deinit(allocator);
		{
			var it = std.mem.splitScalar(u8, source, '\n');
			while (it.next()) |line| {
				try lines_list.append(allocator, line);
			}
		}
		const lines = lines_list.items;
		const all_hashes = try hashline.computeChainHashes(allocator, lines);
		defer allocator.free(all_hashes);

		if (pattern) |pat| {
			// Find matching symbols
			var found = false;
			if (out_fmt == .json) {
				if (multi) {
					// In multi-file JSON, each match is a separate object with file field
					for (tree.symbols) |*sym| {
						try findAndPrintMatchMulti(allocator, sym, pat, null, include_body, lines, all_hashes, file_path, out_fmt, writer, &found, &first_file, max_depth);
					}
				} else {
					for (tree.symbols) |*sym| {
						try findAndPrintMatch(allocator, sym, pat, null, include_body, lines, all_hashes, out_fmt, writer, &found, max_depth);
					}
				}
			} else {
				if (multi and tree.symbols.len > 0) {
					// Check if any matches exist before printing header
					var file_found = false;
					var check_arena = std.heap.ArenaAllocator.init(allocator);
					defer check_arena.deinit();
					const arena_alloc = check_arena.allocator();
					for (tree.symbols) |*sym| {
						try findAndPrintMatchCheck(arena_alloc, sym, pat, null, &file_found);
					}
					if (file_found) {
						try writer.print("\n==> {s} <==\n", .{file_path});
						for (tree.symbols) |*sym| {
							try findAndPrintMatch(allocator, sym, pat, null, include_body, lines, all_hashes, out_fmt, writer, &found, max_depth);
						}
					}
				} else {
					for (tree.symbols) |*sym| {
						try findAndPrintMatch(allocator, sym, pat, null, include_body, lines, all_hashes, out_fmt, writer, &found, max_depth);
					}
				}
			}
			if (found) any_found = true;
		} else {
			// List all symbols
			any_found = true;
			if (out_fmt == .json) {
				if (multi) {
					if (!first_file) try writer.writeAll(",");
					first_file = false;
					try writer.writeAll("{\"file\":");
					try writeJsonString(file_path, writer);
					try writer.writeAll(",\"symbols\":");
					const rendered = try renderSymbolsJson(allocator, tree.symbols, all_hashes, max_depth);
					defer allocator.free(rendered);
					try writer.writeAll(rendered);
					try writer.writeAll("}");
				} else {
					const rendered = try renderSymbolsJson(allocator, tree.symbols, all_hashes, max_depth);
					defer allocator.free(rendered);
					try writer.writeAll(rendered);
				}
			} else {
				if (multi) {
					try writer.print("\n==> {s} <==\n", .{file_path});
				}
				const rendered = try renderSymbolsHuman(allocator, tree.symbols, all_hashes, 0, max_depth);
				defer allocator.free(rendered);
				try writer.writeAll(rendered);
			}
		}
	}

	if (out_fmt == .json and multi) {
		try writer.writeAll("]\n");
	}

	if (pattern != null and !any_found and out_fmt != .json) {
		if (files.len == 1) {
			try writer.print("No symbols matching '{s}' found in {s}\n", .{ pattern.?, files[0] });
		} else {
			try writer.print("No symbols matching '{s}' found\n", .{pattern.?});
		}
	}
}

test "runSymbols resolves discovered files from absolute and relative project roots" {
	const allocator = std.testing.allocator;
	const io = io_singleton.getOrInit();
	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();
	try tmp.dir.writeFile(io, .{
		.sub_path = "automatic-root-fixture.zig", .data = "pub fn discoveredRootSymbol() void {}\n",
	});
	const root = try tmp.dir.realPathFileAlloc(io, ".", allocator);
	defer allocator.free(root);
	const cwd = try std.Io.Dir.cwd().realPathFileAlloc(io, ".", allocator);
	defer allocator.free(cwd);
	const relative_root = try std.fs.path.relative(allocator, cwd, io_singleton.getEnvMap(), cwd, root);
	defer allocator.free(relative_root);
	for ([_][]const u8{ root, relative_root }) |root_arg| {
		var rendered: std.Io.Writer.Allocating = .init(allocator);
		defer rendered.deinit();
		try runSymbols(allocator, &.{}, null, false, .json, &rendered.writer, root_arg, null);
		var parsed = try std.json.parseFromSlice(std.json.Value, allocator, rendered.written(), .{});
		defer parsed.deinit();
		try std.testing.expectEqual(@as(usize, 1), parsed.value.array.items.len);
		try std.testing.expectEqualStrings("discoveredRootSymbol", parsed.value.array.items[0].object.get("name").?.string);
	}
}

test "runSymbols resolves explicit relative files from the supplied root" {
	const allocator = std.testing.allocator;
	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();
	try tmp.dir.createDirPath(io_singleton.getOrInit(), "lean/Randoml");
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{
		.sub_path = "lean/Randoml/Fixed.lean",
		.data = "namespace Randoml.Fixed\ndef toIntTrunc : Nat := 0\nend Randoml.Fixed\n",
	});
	const root = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), ".", allocator);
	defer allocator.free(root);
	const files = [_][]const u8{"lean/Randoml/Fixed.lean"};

	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();
	try runSymbols(
		allocator,
		&files,
		"Randoml.Fixed.toIntTrunc",
		false,
		.human,
		&out.writer,
		root,
		null,
	);
	const rendered = try out.toOwnedSlice();
	defer allocator.free(rendered);
	try std.testing.expect(std.mem.indexOf(u8, rendered, "Randoml.Fixed/toIntTrunc") != null);
}

fn findAndPrintMatch(
	allocator: std.mem.Allocator,
	sym: *const symbol_tree.SymbolNode,
	pattern: []const u8,
	parent_path: ?[]const u8,
	include_body: bool,
	lines: []const []const u8,
	all_hashes: []const hashline.Hash,
	out_fmt: cli.OutputFormat,
	writer: *std.Io.Writer,
	found: *bool,
	max_depth: ?usize,
) !void {
	const name_path = try sym.namePath(allocator, parent_path);
	defer allocator.free(name_path);

	const start_idx = if (sym.start_line > 0) sym.start_line - 1 else 0;
	const end_idx = if (sym.end_line > 0) sym.end_line - 1 else 0;

	if (matchesNamePath(pattern, name_path, sym.name)) {
		found.* = true;
		const child_output = try renderMatchedChildren(allocator, sym, all_hashes, out_fmt, max_depth);
		defer if (child_output) |bytes| allocator.free(bytes);
		if (out_fmt == .json) {
			try writer.writeAll("{\"name_path\":");
			try writeJsonString(name_path, writer);
			try writer.print(",\"kind\":\"{s}\",\"start_line\":{d},\"end_line\":{d}", .{
				sym.kind.label(), sym.start_line, sym.end_line,
			});
			if (start_idx < all_hashes.len) {
				try writer.print(",\"start_hash\":\"{s}\"", .{&all_hashes[start_idx]});
			}
			if (end_idx < all_hashes.len) {
				try writer.print(",\"end_hash\":\"{s}\"", .{&all_hashes[end_idx]});
			}
			if (include_body) {
				const start = start_idx;
				const end = @min(sym.end_line, lines.len);
				try writer.writeAll(",\"body\":[");
				for (lines[start..end], 0..) |line, li| {
					if (li > 0) try writer.writeAll(",");
					try writeJsonString(line, writer);
				}
				try writer.writeAll("]");
			}
			if (child_output) |bytes| {
				try writer.writeAll(",\"children\":");
				try writer.writeAll(bytes);
			}
			try writer.writeAll("}\n");
		} else {
			if (sym.start_line == sym.end_line) {
				if (start_idx < all_hashes.len) {
					try writer.print("{s} {s} ({d}:{s})\n", .{
						sym.kind.label(), name_path, sym.start_line, &all_hashes[start_idx],
					});
				} else {
					try writer.print("{s} {s} ({d})\n", .{
						sym.kind.label(), name_path, sym.start_line,
					});
				}
			} else {
				if (start_idx < all_hashes.len and end_idx < all_hashes.len) {
					try writer.print("{s} {s} ({d}:{s}-{d}:{s})\n", .{
						sym.kind.label(), name_path, sym.start_line, &all_hashes[start_idx], sym.end_line, &all_hashes[end_idx],
					});
				} else {
					try writer.print("{s} {s} ({d}-{d})\n", .{
						sym.kind.label(), name_path, sym.start_line, sym.end_line,
					});
				}
			}
			if (include_body) {
				const start = start_idx;
				const end = @min(sym.end_line, lines.len);
				for (lines[start..end], all_hashes[start..end], 0..) |line, hash, idx| {
					try hashline.formatHashline(start + idx + 1, hash, line, writer);
					try writer.writeAll("\n");
				}
			}
			if (child_output) |bytes| try writer.writeAll(bytes);
		}
	}

	for (sym.children) |*child| {
		try findAndPrintMatch(allocator, child, pattern, name_path, include_body, lines, all_hashes, out_fmt, writer, found, max_depth);
	}
}

/// Like findAndPrintMatch but adds "file" field to JSON output for multi-file results.
fn findAndPrintMatchMulti(
	allocator: std.mem.Allocator,
	sym: *const symbol_tree.SymbolNode,
	pattern: []const u8,
	parent_path: ?[]const u8,
	include_body: bool,
	lines: []const []const u8,
	all_hashes: []const hashline.Hash,
	file_path: []const u8,
	out_fmt: cli.OutputFormat,
	writer: *std.Io.Writer,
	found: *bool,
	first_file: *bool,
	max_depth: ?usize,
) !void {
	_ = out_fmt;
	const name_path = try sym.namePath(allocator, parent_path);
	defer allocator.free(name_path);

	const start_idx = if (sym.start_line > 0) sym.start_line - 1 else 0;
	const end_idx = if (sym.end_line > 0) sym.end_line - 1 else 0;

	if (matchesNamePath(pattern, name_path, sym.name)) {
		found.* = true;
		const child_output = try renderMatchedChildren(allocator, sym, all_hashes, .json, max_depth);
		defer if (child_output) |bytes| allocator.free(bytes);
		if (!first_file.*) try writer.writeAll(",");
		first_file.* = false;
		try writer.writeAll("{\"file\":");
		try writeJsonString(file_path, writer);
		try writer.writeAll(",\"name_path\":");
		try writeJsonString(name_path, writer);
		try writer.print(",\"kind\":\"{s}\",\"start_line\":{d},\"end_line\":{d}", .{
			sym.kind.label(), sym.start_line, sym.end_line,
		});
		if (start_idx < all_hashes.len) {
			try writer.print(",\"start_hash\":\"{s}\"", .{&all_hashes[start_idx]});
		}
		if (end_idx < all_hashes.len) {
			try writer.print(",\"end_hash\":\"{s}\"", .{&all_hashes[end_idx]});
		}
		if (include_body) {
			const start = start_idx;
			const end = @min(sym.end_line, lines.len);
			try writer.writeAll(",\"body\":[");
			for (lines[start..end], 0..) |line, li| {
				if (li > 0) try writer.writeAll(",");
				try writeJsonString(line, writer);
			}
			try writer.writeAll("]");
		}
		if (child_output) |bytes| {
			try writer.writeAll(",\"children\":");
			try writer.writeAll(bytes);
		}
		try writer.writeAll("}");
	}

	for (sym.children) |*child| {
		try findAndPrintMatchMulti(allocator, child, pattern, name_path, include_body, lines, all_hashes, file_path, .json, writer, found, first_file, max_depth);
	}
}

/// Check if any symbols match without printing (for deciding whether to show file header).
///
/// `arena` is an arena allocator used for the `namePath` string allocated at
/// each node. The caller owns the arena and resets/deinits it after the walk;
/// avoids `page_allocator`'s 4 KB-rounding-per-call (a 500-node tree
/// transiently holds ~2 MB of pages otherwise).
fn findAndPrintMatchCheck(
	arena: std.mem.Allocator,
	sym: *const symbol_tree.SymbolNode,
	pattern: []const u8,
	parent_path: ?[]const u8,
	found: *bool,
) !void {
	if (found.*) return; // short-circuit once found
	const name_path = try sym.namePath(arena, parent_path);

	if (matchesNamePath(pattern, name_path, sym.name)) {
		found.* = true;
		return;
	}

	for (sym.children) |*child| {
		try findAndPrintMatchCheck(arena, child, pattern, name_path, found);
		if (found.*) return;
	}
}

// ─── Shared Editing Utilities ────────────────────────────────────────

const HashlineRef = struct {
	line: usize,
	hash: hashline.Hash,
};

fn parseHashlineRef(s: []const u8) !HashlineRef {
	const colon = std.mem.indexOf(u8, s, ":") orelse return error.InvalidHashlineRef;
	const line = std.fmt.parseInt(usize, s[0..colon], 10) catch return error.InvalidHashlineRef;
	const hash_str = s[colon + 1 ..];
	if (hash_str.len != hashline.HASH_LEN) return error.InvalidHashlineRef;
	return .{
		.line = line,
		.hash = hash_str[0..hashline.HASH_LEN].*,
	};
}

fn readStdin(allocator: std.mem.Allocator) ![]u8 {
	const io = io_singleton.getOrInit();
	const stdin = std.Io.File.stdin();
	var buf: [4096]u8 = undefined;
	var stdin_reader = stdin.reader(io, &buf);
	return try stdin_reader.interface.allocRemaining(allocator, .limited(10 * 1024 * 1024));
}

fn spliceFile(allocator: std.mem.Allocator, file_path: []const u8, start_byte: usize, end_byte: usize, new_content: []const u8) !void {
	const source = try readFileContents(allocator, file_path);
	defer allocator.free(source);

	if (start_byte > source.len or end_byte > source.len or start_byte > end_byte)
		return error.InvalidByteRange;

	const result_len = source.len - (end_byte - start_byte) + new_content.len;
	const result = try allocator.alloc(u8, result_len);
	defer allocator.free(result);

	@memcpy(result[0..start_byte], source[0..start_byte]);
	@memcpy(result[start_byte .. start_byte + new_content.len], new_content);
	@memcpy(result[start_byte + new_content.len ..], source[end_byte..]);

	const file = try std.Io.Dir.cwd().createFile(io_singleton.getOrInit(), file_path, .{});
	defer file.close(io_singleton.getOrInit());
	try file.writeStreamingAll(io_singleton.getOrInit(), result);
}

fn extractFileAndTree(allocator: std.mem.Allocator, file_path: []const u8) !struct { source: []u8, tree: symbol_tree.SymbolTree } {
	const source = try readFileContents(allocator, file_path);
	errdefer allocator.free(source);

	const ext = std.fs.path.extension(file_path);
	var tree: symbol_tree.SymbolTree = undefined;
	var tree_valid = false;

	if (std.mem.eql(u8, ext, ".zig")) {
		tree = try symbol_tree.extractZig(allocator, source);
		tree_valid = true;
	} else if (ts_symbols.Language.fromExtension(ext) orelse ts_symbols.Language.fromShebang(source)) |lang| {
		tree = try ts_symbols.extract(allocator, source, lang);
		tree_valid = true;
	}

	if (!tree_valid) {
		return error.UnsupportedFileType; // errdefer frees source
	}

	return .{ .source = source, .tree = tree };
}

const SymbolMatch = struct {
	start_byte: usize,
	end_byte: usize,
	start_line: usize,
	end_line: usize,
	name: []const u8, // points into SymbolNode.name (no ownership)
};

/// Given source text, a byte offset within a line, and a symbol name,
/// find the 0-based column where that name first appears on that line.
/// The byte offset can be anywhere on the line (not just the start).
/// Returns 0 as fallback if the name isn't found.
fn findNameCol(source: []const u8, byte_offset: usize, name: []const u8) u32 {
	if (byte_offset >= source.len or name.len == 0) return 0;
	// Find the actual start of the line containing byte_offset
	const line_start = if (std.mem.lastIndexOfScalar(u8, source[0..byte_offset], '\n')) |nl| nl + 1 else 0;
	// Find end of this line
	const line_end = std.mem.indexOfScalarPos(u8, source, byte_offset, '\n') orelse source.len;
	const line = source[line_start..line_end];
	// Find the name within the full line
	const col = std.mem.indexOf(u8, line, name) orelse return 0;
	return @intCast(col);
}

/// Fallback symbol finder for files without tree-sitter support (e.g. .ll).
/// Searches source text for the pattern and returns 0-based line and column.
fn findPatternPosition(source: []const u8, pattern: []const u8) ?struct { line: u32, col: u32 } {
	const pos = std.mem.indexOf(u8, source, pattern) orelse return null;
	// Count newlines before pos to get line number
	var line: u32 = 0;
	var last_newline: usize = 0;
	for (source[0..pos], 0..) |c, i| {
		if (c == '\n') {
			line += 1;
			last_newline = i + 1;
		}
	}
	const col: u32 = @intCast(pos - last_newline);
	return .{ .line = line, .col = col };
}

fn findFirstMatch(
	allocator: std.mem.Allocator,
	symbols: []const symbol_tree.SymbolNode,
	pattern: []const u8,
	parent_path: ?[]const u8,
) !?SymbolMatch {
	for (symbols) |*sym| {
		const name_path = try sym.namePath(allocator, parent_path);
		defer allocator.free(name_path);

		if (matchesNamePath(pattern, name_path, sym.name)) {
			return .{
				.start_byte = sym.start_byte,
				.end_byte = sym.end_byte,
				.start_line = sym.start_line,
				.end_line = sym.end_line,
				.name = sym.name,
			};
		}

		if (sym.children.len > 0) {
			if (try findFirstMatch(allocator, sym.children, pattern, name_path)) |m| {
				return m;
			}
		}
	}
	return null;
}

fn lineByteOffsets(source: []const u8, allocator: std.mem.Allocator) ![]usize {
	// Returns byte offset of the start of each line (0-indexed line numbers)
	var offsets: std.ArrayListUnmanaged(usize) = .empty;
	defer offsets.deinit(allocator);
	try offsets.append(allocator, 0);
	for (source, 0..) |ch, i| {
		if (ch == '\n' and i + 1 <= source.len) {
			try offsets.append(allocator, i + 1);
		}
	}
	return offsets.toOwnedSlice(allocator);
}

// ─── Read File Command ──────────────────────────────────────────────

/// Gives semantic-editing reads the same project-root contract as indexed
/// commands while leaving explicitly absolute filesystem paths untouched.
pub fn resolveProjectFilePath(allocator: std.mem.Allocator, root_path: []const u8, file_path: []const u8) ![]u8 {
	if (std.fs.path.isAbsolute(file_path)) return allocator.dupe(u8, file_path);
	return std.fs.path.join(allocator, &.{ root_path, file_path });
}

pub fn runReadFile(allocator: std.mem.Allocator, file_path: []const u8, from_line: ?usize, to_line: ?usize, format: cli.OutputFormat, writer: *std.Io.Writer) !void {
	return read_file_command.run(allocator, file_path, from_line, to_line, format, writer, readFileContents, writeJsonString);
}

// ─── Editing Command Implementations ─────────────────────────────────

pub fn runCreateFile(allocator: std.mem.Allocator, file_path: []const u8, body: []const u8, writer: *std.Io.Writer) !void {
	// Check file doesn't already exist
	if (std.Io.Dir.cwd().access(io_singleton.getOrInit(), file_path, .{})) |_| {
		try writer.print("error: file already exists: {s} (use replace_content to modify)\n", .{file_path});
		return;
	} else |_| {}

	// Create parent directories as needed
	if (std.fs.path.dirname(file_path)) |dir| {
		std.Io.Dir.cwd().createDirPath(io_singleton.getOrInit(), dir) catch {};
	}

	// Write the file
	const file = try std.Io.Dir.cwd().createFile(io_singleton.getOrInit(), file_path, .{});
	defer file.close(io_singleton.getOrInit());
	try file.writeStreamingAll(io_singleton.getOrInit(), body);

	// Compute version and line count
	const version = hashline.computeFileVersionFromPath(allocator, file_path);
	var line_count: usize = 0;
	var i: usize = 0;
	while (i < body.len) : (i += 1) {
		if (body[i] == '\n') line_count += 1;
	}
	if (body.len > 0 and body[body.len - 1] != '\n') line_count += 1;

	if (version) |v| {
		try writer.print("Created {s} ({d} lines, version: {s})\n", .{ file_path, line_count, &v });
	} else {
		try writer.print("Created {s} ({d} lines, version: ---)\n", .{ file_path, line_count });
	}
}

pub fn runDestroyFile(allocator: std.mem.Allocator, file_path: []const u8, version: ?[]const u8, writer: *std.Io.Writer) !void {
	// Read source for version check (also verifies file exists)
	const source = readFileContents(allocator, file_path) catch |err| {
		try writer.print("error: cannot read file '{s}': {}\n", .{ file_path, err });
		return;
	};
	defer allocator.free(source);

	// Version check is optional for destroy — soft mode
	if (version) |expected| {
		if (hashline.computeFileVersion(allocator, source) catch null) |current| {
			if (!std.mem.eql(u8, expected, &current)) {
				try writer.print("error: file modified since last read (expected version {s}, current {s}) — re-read and retry\n", .{ expected, &current });
				return;
			}
		}
	}

	// Get absolute path for trash commands
	const abs_path = try std.Io.Dir.cwd().realPathFileAlloc(io_singleton.getOrInit(), file_path, allocator);
	defer allocator.free(abs_path);

	if (comptime builtin.os.tag == .macos) {
		// macOS: move directly to ~/.Trash/ (avoids needing a Finder/UI session).
		// Files moved here appear in Trash and support "Put Back".
		const home = if (io_singleton.getEnvMap()) |env_map| (env_map.get("HOME") orelse "/tmp") else "/tmp";
		const trash_dir = try std.fs.path.join(allocator, &.{ home, ".Trash" });
		defer allocator.free(trash_dir);
		std.Io.Dir.cwd().createDirPath(io_singleton.getOrInit(), trash_dir) catch {};
		const basename = std.fs.path.basename(abs_path);
		const dest = try std.fs.path.join(allocator, &.{ trash_dir, basename });
		defer allocator.free(dest);
		std.Io.Dir.renameAbsolute(abs_path, dest, io_singleton.getOrInit()) catch {
			try writer.print("error: could not move '{s}' to trash\n", .{file_path});
			return;
		};
	} else {
		// Linux: try gio trash, then trash-put, then manual move
		// Try gio trash
		const io_trash = io_singleton.getOrInit();
		const gio_ok = blk: {
			var child = std.process.spawn(io_trash, .{
				.argv = &[_][]const u8{ "gio", "trash", abs_path },
				.stderr = .ignore,
				.stdout = .ignore,
			}) catch break :blk false;
			if (child.wait(io_trash)) |term| {
				break :blk term.exited == 0;
			} else |_| {
				break :blk false;
			}
		};

		// Try trash-put
		const trash_put_ok = if (!gio_ok) blk: {
			var child = std.process.spawn(io_trash, .{
				.argv = &[_][]const u8{ "trash-put", abs_path },
				.stderr = .ignore,
				.stdout = .ignore,
			}) catch break :blk false;
			if (child.wait(io_trash)) |term| {
				break :blk term.exited == 0;
			} else |_| {
				break :blk false;
			}
		} else true;

		// Fallback: move to ~/.local/share/Trash/files/
		if (!trash_put_ok) {
			const home = if (io_singleton.getEnvMap()) |env_map| (env_map.get("HOME") orelse "/tmp") else "/tmp";
			const trash_dir = try std.fs.path.join(allocator, &.{ home, ".local/share/Trash/files" });
			defer allocator.free(trash_dir);
			std.Io.Dir.cwd().createDirPath(io_singleton.getOrInit(), trash_dir) catch {};
			const basename = std.fs.path.basename(abs_path);
			const dest = try std.fs.path.join(allocator, &.{ trash_dir, basename });
			defer allocator.free(dest);
			std.Io.Dir.renameAbsolute(abs_path, dest, io_singleton.getOrInit()) catch {
				try writer.print("error: could not move '{s}' to trash\n", .{file_path});
				return;
			};
		}
	}

	if (version != null) {
		try writer.print("Moved {s} to trash\n", .{file_path});
	} else {
		try writer.print("Moved {s} to trash (without version check)\n", .{file_path});
	}
}

pub fn runDiff(allocator: std.mem.Allocator, staged: bool, root_path: []const u8, format: cli.OutputFormat, writer: *std.Io.Writer) !void {
	// Run git diff
	var argv = @as(std.ArrayListUnmanaged([]const u8), .empty);
	defer argv.deinit(allocator);
	try argv.appendSlice(allocator, &.{ "git", "diff", "-U3" });
	if (staged) try argv.append(allocator, "--staged");

	const io_diff = io_singleton.getOrInit();
	var child = try std.process.spawn(io_diff, .{
		.argv = argv.items,
		.stdout = .pipe,
		.stderr = .ignore,
		.cwd = .{ .path = root_path },
	});
	const git_output = try io_singleton.readToEndAlloc(child.stdout.?, allocator, 10 * 1024 * 1024);
	defer allocator.free(git_output);
	const term = try child.wait(io_diff);
	if (term.exited != 0) {
		try writer.print("error: git diff failed (exit code {d})\n", .{term.exited});
		return;
	}

	if (git_output.len == 0) {
		if (format == .json) {
			try writer.writeAll("{\"files\":[]}\n");
		} else {
			try writer.writeAll("No changes.\n");
		}
		return;
	}

	// Parse unified diff and annotate with hashlines
	var lines_iter = std.mem.splitScalar(u8, git_output, '\n');
	var current_file: ?[]const u8 = null;
	var current_hashes: ?[]hashline.Hash = null;
	defer if (current_hashes) |h| allocator.free(h);
	var new_line_num: usize = 0;
	var first_file = true;

	if (format == .json) {
		try writer.writeAll("{\"files\":[");
	}

	while (lines_iter.next()) |line| {
		if (std.mem.startsWith(u8, line, "+++ b/")) {
			// New file in diff
			const rel_path = line[6..];

			// Close previous JSON file object
			if (format == .json and !first_file) {
				try writer.writeAll("]},");
			}

			current_file = rel_path;
			if (current_hashes) |h| allocator.free(h);
			current_hashes = null;

			// Compute hashlines for the current file on disk
			const abs_path = std.fs.path.join(allocator, &.{ root_path, rel_path }) catch continue;
			defer allocator.free(abs_path);
			const source = readFileContents(allocator, abs_path) catch continue;
			defer allocator.free(source);
			current_hashes = hashline.computeSourceHashes(allocator, source) catch null;

			const version = if (current_hashes) |h| (if (h.len > 0) h[h.len - 1] else null) else null;

			if (format == .json) {
				try writer.writeAll("{\"file\":");
				try writeJsonString(rel_path, writer);
				if (version) |v| {
					try writer.print(",\"version\":\"{s}\"", .{v});
				}
				try writer.writeAll(",\"hunks\":[");
				first_file = false;
			} else {
				if (version) |v| {
					try writer.print("--- a/{s}  (version: {s})\n+++ b/{s}\n", .{ rel_path, v, rel_path });
				} else {
					try writer.print("--- a/{s}\n+++ b/{s}\n", .{ rel_path, rel_path });
				}
			}
			continue;
		}

		if (std.mem.startsWith(u8, line, "--- ")) continue; // skip old file header
		if (std.mem.startsWith(u8, line, "diff --git")) continue;
		if (std.mem.startsWith(u8, line, "index ")) continue;

		if (std.mem.startsWith(u8, line, "@@ ")) {
			// Parse hunk header to get new-file line number
			// Format: @@ -old_start,old_count +new_start,new_count @@
			if (std.mem.indexOf(u8, line, "+")) |plus_idx| {
				const after_plus = line[plus_idx + 1 ..];
				if (std.mem.indexOfAny(u8, after_plus, ",@ ")) |end| {
					new_line_num = std.fmt.parseInt(usize, after_plus[0..end], 10) catch 0;
				}
			}
			if (format == .json) {
				// Not tracking hunks separately in JSON for simplicity
			} else {
				try writer.print("{s}\n", .{line});
			}
			continue;
		}

		if (current_file == null) continue;

		if (line.len == 0) {
			if (format == .human) try writer.writeAll("\n");
			continue;
		}

		const prefix = line[0];
		const content = if (line.len > 1) line[1..] else "";

		switch (prefix) {
			' ' => {
				// Context line — use new file line number
				const hash_str = getHash(current_hashes, new_line_num);
				if (format == .json) {
					// skip context in JSON for brevity
				} else {
					try writer.print("  {d}:{s}|{s}\n", .{ new_line_num, hash_str, content });
				}
				new_line_num += 1;
			},
			'-' => {
				// Deleted line — no hash (doesn't exist in current file)
				if (format == .json) {
					// skip deletes in JSON for brevity
				} else {
					try writer.print("- {s}|{s}\n", .{ "---", content });
				}
			},
			'+' => {
				// Added line — hash from current file
				const hash_str = getHash(current_hashes, new_line_num);
				if (format == .json) {
					// skip adds in JSON for brevity
				} else {
					try writer.print("+ {d}:{s}|{s}\n", .{ new_line_num, hash_str, content });
				}
				new_line_num += 1;
			},
			else => {
				if (format == .human) {
					try writer.print("{s}\n", .{line});
				}
			},
		}
	}

	if (format == .json) {
		if (!first_file) try writer.writeAll("]}");
		try writer.writeAll("]}\n");
	}
}

fn getHash(hashes: ?[]hashline.Hash, line_1: usize) [3]u8 {
	if (hashes) |h| {
		if (line_1 > 0 and line_1 <= h.len) return h[line_1 - 1];
	}
	return .{ '-', '-', '-' };
}

pub fn runReplaceSymbol(allocator: std.mem.Allocator, file_path: []const u8, pattern: []const u8, input_text: []const u8, version: ?[]const u8, writer: *std.Io.Writer) !void {
	const result = try extractFileAndTree(allocator, file_path);
	var tree = result.tree;
	defer tree.deinit(allocator);
	defer allocator.free(result.source);

	// Version check for optimistic concurrency
	if (!try checkFileVersion(allocator, result.source, version, writer)) return;

	const match = try findFirstMatch(allocator, tree.symbols, pattern, null) orelse {
		try writer.print("error: no symbol matching '{s}' found in {s}\n", .{ pattern, file_path });
		return;
	};

	try spliceFile(allocator, file_path, match.start_byte, match.end_byte, input_text);
	// Compute new hashlines at the replacement boundaries
	if (computeHashAtLine(allocator, file_path, match.start_line)) |start_hash| {
		try writer.print("Replaced {s} (lines {d}:{s}-{d}, bytes {d}-{d})\n", .{
			pattern, match.start_line, &start_hash, match.end_line, match.start_byte, match.end_byte,
		});
	} else {
		try writer.print("Replaced {s} (lines {d}-{d}, bytes {d}-{d})\n", .{
			pattern, match.start_line, match.end_line, match.start_byte, match.end_byte,
		});
	}
	try emitNewVersion(allocator, file_path, writer);
}

pub fn runInsertAfter(allocator: std.mem.Allocator, file_path: []const u8, pattern: []const u8, input_text: []const u8, version: ?[]const u8, writer: *std.Io.Writer) !void {
	const result = try extractFileAndTree(allocator, file_path);
	var tree = result.tree;
	defer tree.deinit(allocator);
	defer allocator.free(result.source);

	// Version check for optimistic concurrency
	if (!try checkFileVersion(allocator, result.source, version, writer)) return;

	const match = try findFirstMatch(allocator, tree.symbols, pattern, null) orelse {
		try writer.print("error: no symbol matching '{s}' found in {s}\n", .{ pattern, file_path });
		return;
	};

	// Insert after the symbol's end byte with a newline separator
	const insert_content = try std.fmt.allocPrint(allocator, "\n{s}", .{input_text});
	defer allocator.free(insert_content);

	try spliceFile(allocator, file_path, match.end_byte, match.end_byte, insert_content);
	// The inserted content starts right after end_line, so line end_line+1 is the new content
	const new_line = match.end_line + 1;
	if (computeHashAtLine(allocator, file_path, new_line)) |h| {
		try writer.print("Inserted after {s} (after line {d}, new content at {d}:{s})\n", .{ pattern, match.end_line, new_line, &h });
	} else {
		try writer.print("Inserted after {s} (after line {d})\n", .{ pattern, match.end_line });
	}
	try emitNewVersion(allocator, file_path, writer);
}

pub fn runInsertBefore(allocator: std.mem.Allocator, file_path: []const u8, pattern: []const u8, input_text: []const u8, version: ?[]const u8, writer: *std.Io.Writer) !void {
	const result = try extractFileAndTree(allocator, file_path);
	var tree = result.tree;
	defer tree.deinit(allocator);
	defer allocator.free(result.source);

	// Version check for optimistic concurrency
	if (!try checkFileVersion(allocator, result.source, version, writer)) return;

	const match = try findFirstMatch(allocator, tree.symbols, pattern, null) orelse {
		try writer.print("error: no symbol matching '{s}' found in {s}\n", .{ pattern, file_path });
		return;
	};

	// Insert before the symbol's start byte with a newline separator
	const insert_content = try std.fmt.allocPrint(allocator, "{s}\n", .{input_text});
	defer allocator.free(insert_content);

	try spliceFile(allocator, file_path, match.start_byte, match.start_byte, insert_content);
	// The inserted content is at start_line (original content shifted down)
	if (computeHashAtLine(allocator, file_path, match.start_line)) |h| {
		try writer.print("Inserted before {s} (new content at {d}:{s})\n", .{ pattern, match.start_line, &h });
	} else {
		try writer.print("Inserted before {s} (before line {d})\n", .{ pattern, match.start_line });
	}
	try emitNewVersion(allocator, file_path, writer);
}

pub fn runReplaceLines(allocator: std.mem.Allocator, file_path: []const u8, from_str: []const u8, to_str: []const u8, input_text: []const u8, version: ?[]const u8, writer: *std.Io.Writer) !void {
	const from = parseHashlineRef(from_str) catch {
		try writer.print("error: invalid --from hashline ref '{s}' (expected format: line:hash, e.g. 45:r2p)\n", .{from_str});
		return;
	};
	const to = parseHashlineRef(to_str) catch {
		try writer.print("error: invalid --to hashline ref '{s}' (expected format: line:hash, e.g. 47:3bw)\n", .{to_str});
		return;
	};

	if (from.line > to.line) {
		try writer.print("error: --from line ({d}) must be <= --to line ({d})\n", .{ from.line, to.line });
		return;
	}

	const source = try readFileContents(allocator, file_path);
	defer allocator.free(source);

	// Version check for optimistic concurrency
	if (!try checkFileVersion(allocator, source, version, writer)) return;

	// Split into lines and compute hashes
	var lines_list = try extract_util.splitLines(allocator, source);
	defer lines_list.deinit(allocator);
	const lines = lines_list.items;

	const all_hashes = try hashline.computeChainHashes(allocator, lines);
	defer allocator.free(all_hashes);

	// Verify hashes
	const from_idx = from.line - 1;
	const to_idx = to.line - 1;

	if (from_idx >= all_hashes.len) {
		try writer.print("error: line {d} is beyond end of file ({d} lines)\n", .{ from.line, all_hashes.len });
		return;
	}
	if (to_idx >= all_hashes.len) {
		try writer.print("error: line {d} is beyond end of file ({d} lines)\n", .{ to.line, all_hashes.len });
		return;
	}

	if (!std.mem.eql(u8, &all_hashes[from_idx], &from.hash)) {
		try writer.print("error: hashline mismatch at line {d} (expected {s}, got {s}) — file changed since last read\n", .{
			from.line, &from.hash, &all_hashes[from_idx],
		});
		return;
	}
	if (!std.mem.eql(u8, &all_hashes[to_idx], &to.hash)) {
		try writer.print("error: hashline mismatch at line {d} (expected {s}, got {s}) — file changed since last read\n", .{
			to.line, &to.hash, &all_hashes[to_idx],
		});
		return;
	}

	// Compute byte offsets for the line range
	const offsets = try lineByteOffsets(source, allocator);
	defer allocator.free(offsets);

	const start_byte = offsets[from_idx];
	const end_byte = if (to_idx + 1 < offsets.len) offsets[to_idx + 1] else source.len;

	// Ensure body ends with newline so replacement doesn't merge with next line
	const body = if (input_text.len > 0 and input_text[input_text.len - 1] != '\n') blk: {
		const with_nl = try allocator.alloc(u8, input_text.len + 1);
		@memcpy(with_nl[0..input_text.len], input_text);
		with_nl[input_text.len] = '\n';
		break :blk with_nl;
	} else input_text;
	defer if (body.ptr != input_text.ptr) allocator.free(body);

	try spliceFile(allocator, file_path, start_byte, end_byte, body);
	try writer.print("Replaced lines {d}-{d}\n", .{ from.line, to.line });
	try emitNewVersion(allocator, file_path, writer);
}

pub fn runInsertAt(allocator: std.mem.Allocator, file_path: []const u8, ref_str: []const u8, input_text: []const u8, version: ?[]const u8, writer: *std.Io.Writer) !void {
	const ref = parseHashlineRef(ref_str) catch {
		try writer.print("error: invalid hashline ref '{s}' (expected format: line:hash, e.g. 47:3bw)\n", .{ref_str});
		return;
	};

	const source = try readFileContents(allocator, file_path);
	defer allocator.free(source);

	// Version check for optimistic concurrency
	if (!try checkFileVersion(allocator, source, version, writer)) return;

	var lines_list = try extract_util.splitLines(allocator, source);
	defer lines_list.deinit(allocator);
	const lines = lines_list.items;

	const all_hashes = try hashline.computeChainHashes(allocator, lines);
	defer allocator.free(all_hashes);

	const ref_idx = ref.line - 1;
	if (ref_idx >= all_hashes.len) {
		try writer.print("error: line {d} is beyond end of file ({d} lines)\n", .{ ref.line, all_hashes.len });
		return;
	}

	if (!std.mem.eql(u8, &all_hashes[ref_idx], &ref.hash)) {
		try writer.print("error: hashline mismatch at line {d} (expected {s}, got {s}) — file changed since last read\n", .{
			ref.line, &ref.hash, &all_hashes[ref_idx],
		});
		return;
	}

	// Insert after the referenced line
	const offsets = try lineByteOffsets(source, allocator);
	defer allocator.free(offsets);

	const insert_byte = if (ref_idx + 1 < offsets.len) offsets[ref_idx + 1] else source.len;

	// Ensure new content ends with newline for clean insertion
	const insert_content = if (input_text.len > 0 and input_text[input_text.len - 1] != '\n')
		try std.fmt.allocPrint(allocator, "{s}\n", .{input_text})
	else
		try allocator.dupe(u8, input_text);
	defer allocator.free(insert_content);

	try spliceFile(allocator, file_path, insert_byte, insert_byte, insert_content);
	const new_line = ref.line + 1;
	if (computeHashAtLine(allocator, file_path, new_line)) |h| {
		try writer.print("Inserted after line {d} (new content at {d}:{s})\n", .{ ref.line, new_line, &h });
	} else {
		try writer.print("Inserted after line {d}\n", .{ref.line});
	}
	try emitNewVersion(allocator, file_path, writer);
}

/// Check if the file's current version matches the expected version.
/// Returns false if version mismatch (error already printed to writer).
/// Returns true if version matches or no version provided (warning printed).
fn checkFileVersion(allocator: std.mem.Allocator, source: []const u8, expected: ?[]const u8, writer: *std.Io.Writer) !bool {
	if (expected) |ev| {
		if (hashline.computeFileVersion(allocator, source) catch null) |current| {
			if (!std.mem.eql(u8, ev, &current)) {
				try writer.print("error: file modified since last read (expected version {s}, current {s}) — re-read and retry\n", .{ ev, &current });
				return false;
			}
		}
	} else {
		try writer.print("error: --version is required. Use codescan read-file to get the current version hash.\n", .{});
		return false;
	}
	return true;
}

/// Emit the new file version after a successful write.
fn emitNewVersion(allocator: std.mem.Allocator, file_path: []const u8, writer: *std.Io.Writer) !void {
	if (hashline.computeFileVersionFromPath(allocator, file_path)) |nv| {
		try writer.print("version: {s}\n", .{&nv});
	}
}

pub fn runReplaceContentMultiFile(
	allocator: std.mem.Allocator,
	db: storage.Db,
	needle: []const u8,
	regex_mode: bool,
	replace_all_flag: bool,
	input_text: []const u8,
	path_patterns: []const []const u8,
	confirm_hash: ?[]const u8,
	root_path: []const u8,
	writer: *std.Io.Writer,
) !void {
	const repl = if (input_text.len > 0 and input_text[input_text.len - 1] == '\n')
		input_text[0 .. input_text.len - 1]
	else
		input_text;

	// Get indexed files
	const indexed_files = try storage.getAllIndexedFiles(db, allocator);
	defer {
		for (indexed_files) |f| allocator.free(f.file_path);
		allocator.free(indexed_files);
	}

	// Collect all planned changes
	const FileChange = struct {
		rel_path: []const u8,
		abs_path: []const u8,
		original: []const u8,
		modified: []const u8,
		diff_text: []const u8,
		match_count: usize,
	};
	var changes = @as(std.ArrayListUnmanaged(FileChange), .empty);
	defer {
		for (changes.items) |c| {
			allocator.free(c.abs_path);
			allocator.free(c.original);
			allocator.free(c.modified);
			allocator.free(c.diff_text);
		}
		changes.deinit(allocator);
	}

	var total_matches: usize = 0;

	for (indexed_files) |indexed_file| {
		const rel_path = indexed_file.file_path;

		// Apply path filters
		var any_match = false;
		for (path_patterns) |pf| {
			if (search.pathMatchesGlob(rel_path, pf)) {
				any_match = true;
				break;
			}
		}
		if (!any_match) continue;

		// Read file
		const abs_path = std.fs.path.join(allocator, &.{ root_path, rel_path }) catch continue;
		errdefer allocator.free(abs_path);
		const source = readFileContents(allocator, abs_path) catch {
			allocator.free(abs_path);
			continue;
		};
		errdefer allocator.free(source);

		// Find matches
		if (regex_mode) {
			var re = pcre2.Regex.compile(allocator, needle) catch {
				try writer.print("error: invalid regex pattern: {s}\n", .{needle});
				return;
			};
			defer re.deinit();

			var match_positions = @as(std.ArrayListUnmanaged(pcre2.Match), .empty);
			defer match_positions.deinit(allocator);
			var offset: usize = 0;
			while (re.findPosition(source, offset)) |m| {
				try match_positions.append(allocator, m);
				offset = if (m.end > m.start) m.end else m.start + 1;
			}
			const redundant_terminal_empty_match = hasRedundantTerminalWholeFileMatch(match_positions.items, source.len);
			if (redundant_terminal_empty_match) match_positions.items.len -= 1;
			const match_count = match_positions.items.len;
			if (match_count == 0) {
				allocator.free(abs_path);
				allocator.free(source);
				continue;
			}
			if (match_count > 1 and !replace_all_flag) {
				try writer.print("error: found {d} matches in {s}; use --all to replace all\n", .{ match_count, rel_path });
				allocator.free(abs_path);
				allocator.free(source);
				return;
			}
			const result = re.substituteOwned(allocator, source, repl, replace_all_flag and !redundant_terminal_empty_match) catch {
				allocator.free(abs_path);
				allocator.free(source);
				continue;
			};
			errdefer allocator.free(result.output);

			const diff_text = diff.generateUnifiedDiff(allocator, source, result.output, rel_path) catch {
				allocator.free(abs_path);
				allocator.free(source);
				allocator.free(result.output);
				continue;
			};
			errdefer allocator.free(diff_text);

			total_matches += match_count;
			try changes.append(allocator, .{
				.rel_path = rel_path,
				.abs_path = abs_path,
				.original = source,
				.modified = result.output,
				.diff_text = diff_text,
				.match_count = match_count,
			});
		} else {
			// Literal mode
			var match_count: usize = 0;
			var offset: usize = 0;
			while (offset <= source.len -| needle.len) {
				if (std.mem.indexOf(u8, source[offset..], needle)) |pos| {
					match_count += 1;
					offset = offset + pos + needle.len;
				} else break;
			}
			if (match_count == 0) {
				allocator.free(abs_path);
				allocator.free(source);
				continue;
			}
			if (match_count > 1 and !replace_all_flag) {
				try writer.print("error: found {d} matches in {s}; use --all to replace all\n", .{ match_count, rel_path });
				allocator.free(abs_path);
				allocator.free(source);
				return;
			}

			// Build replacement
			var result_buf = @as(std.ArrayListUnmanaged(u8), .empty);
			defer result_buf.deinit(allocator);
			var src_off: usize = 0;
			var replaced: usize = 0;
			while (src_off <= source.len -| needle.len) {
				if (std.mem.indexOf(u8, source[src_off..], needle)) |pos| {
					try result_buf.appendSlice(allocator, source[src_off .. src_off + pos]);
					try result_buf.appendSlice(allocator, repl);
					src_off = src_off + pos + needle.len;
					replaced += 1;
					if (!replace_all_flag) break;
				} else break;
			}
			try result_buf.appendSlice(allocator, source[src_off..]);
			const modified = try allocator.dupe(u8, result_buf.items);
			errdefer allocator.free(modified);

			const diff_text = diff.generateUnifiedDiff(allocator, source, modified, rel_path) catch {
				allocator.free(abs_path);
				allocator.free(source);
				allocator.free(modified);
				continue;
			};
			errdefer allocator.free(diff_text);

			total_matches += match_count;
			try changes.append(allocator, .{
				.rel_path = rel_path,
				.abs_path = abs_path,
				.original = source,
				.modified = modified,
				.diff_text = diff_text,
				.match_count = match_count,
			});
		}
	}

	if (changes.items.len == 0) {
		try writer.print("No matches found for '{s}' in files matching path filter.\n", .{needle});
		return;
	}

	// Compute confirmation hash from all diffs combined
	var hasher = std.hash.XxHash64.init(0);
	for (changes.items) |c| {
		hasher.update(c.diff_text);
	}
	const confirm_digest = hasher.final();
	var confirm_code: hashline.Hash = undefined;
	{
		const ALPHABET = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ";
		var v = confirm_digest;
		comptime var ci: usize = hashline.HASH_LEN;
		inline while (ci > 0) {
			ci -= 1;
			confirm_code[ci] = ALPHABET[v % 62];
			v /= 62;
		}
	}

	if (confirm_hash) |expected| {
		// Verify hash matches
		if (!std.mem.eql(u8, expected, &confirm_code)) {
			try writer.print("error: confirm hash mismatch (expected {s}, computed {s}) — changes differ from dry run, re-run without --confirm to preview\n", .{ expected, &confirm_code });
			return;
		}

		// Apply all changes
		for (changes.items) |c| {
			const file = std.Io.Dir.cwd().createFile(io_singleton.getOrInit(), c.abs_path, .{}) catch {
				try writer.print("error: could not write {s}\n", .{c.rel_path});
				continue;
			};
			defer file.close(io_singleton.getOrInit());
			file.writeStreamingAll(io_singleton.getOrInit(), c.modified) catch {
				try writer.print("error: could not write {s}\n", .{c.rel_path});
				continue;
			};
		}
		try writer.print("Replaced {d} occurrences across {d} files.\n", .{ total_matches, changes.items.len });
	} else {
		// Dry run — show diffs and confirm hash
		try writer.print("Would replace {d} occurrences across {d} files:\n\n", .{ total_matches, changes.items.len });
		for (changes.items) |c| {
			try writer.writeAll(c.diff_text);
			try writer.writeAll("\n");
		}
		try writer.print("Confirm hash: {s}\nRe-run with --confirm {s} to apply.\n", .{ &confirm_code, &confirm_code });
	}
}

/// PCRE2 reports an empty match after a nonempty `.*` match that already
/// consumed the entire file. For content replacement that terminal suffix is
/// not a second occurrence and must not duplicate a whole-file replacement.
fn hasRedundantTerminalWholeFileMatch(matches: []const pcre2.Match, source_len: usize) bool {
	if (source_len == 0 or matches.len != 2) return false;
	const whole_file = matches[0];
	const terminal_empty = matches[1];
	return whole_file.start == 0 and whole_file.end == source_len and
		terminal_empty.start == source_len and terminal_empty.end == source_len;
}

pub fn runReplaceContent(allocator: std.mem.Allocator, file_path: []const u8, needle: []const u8, regex_mode: bool, replace_all_flag: bool, input_text: []const u8, version: ?[]const u8, writer: *std.Io.Writer) !void {
	// Strip trailing newline from replacement (stdin usually adds one)
	const repl = if (input_text.len > 0 and input_text[input_text.len - 1] == '\n')
		input_text[0 .. input_text.len - 1]
	else
		input_text;

	const source = try readFileContents(allocator, file_path);
	defer allocator.free(source);

	// Version check for optimistic concurrency
	if (!try checkFileVersion(allocator, source, version, writer)) return;

	if (regex_mode) {
		// Regex mode: use PCRE2
		var re = pcre2.Regex.compile(allocator, needle) catch {
			try writer.print("error: invalid regex pattern '{s}'\n", .{needle});
			return;
		};
		defer re.deinit();

		// Count matches for validation
		var match_positions = @as(std.ArrayListUnmanaged(pcre2.Match), .empty);
		defer match_positions.deinit(allocator);
		{
			var offset: usize = 0;
			while (re.findPosition(source, offset)) |m| {
				try match_positions.append(allocator, m);
				if (m.end > offset) {
					offset = m.end;
				} else {
					offset += 1; // avoid infinite loop on zero-length matches
				}
			}
		}

		const redundant_terminal_empty_match = hasRedundantTerminalWholeFileMatch(match_positions.items, source.len);
		if (redundant_terminal_empty_match) match_positions.items.len -= 1;
		const match_count = match_positions.items.len;

		if (match_count == 0) {
			try writer.print("error: no match found for '{s}' in {s}\n", .{ needle, file_path });
			return;
		}
		if (match_count > 1 and !replace_all_flag) {
			try writer.print("error: found {d} matches; use --all to replace all, or refine your pattern\n", .{match_count});
			return;
		}

		// Perform substitution
		const result = re.substituteOwned(allocator, source, repl, replace_all_flag and !redundant_terminal_empty_match) catch {
			try writer.print("error: substitution failed\n", .{});
			return;
		};
		defer allocator.free(result.output);

		const file = try std.Io.Dir.cwd().createFile(io_singleton.getOrInit(), file_path, .{});
		defer file.close(io_singleton.getOrInit());
		try file.writeStreamingAll(io_singleton.getOrInit(), result.output);

		// Report affected lines
		if (match_count == 1) {
			const line = byteOffsetToLine(source, match_positions.items[0].start);
			if (computeHashAtLine(allocator, file_path, line)) |h| {
				try writer.print("Replaced 1 occurrence in {s} (line {d}:{s})\n", .{ file_path, line, &h });
			} else {
				try writer.print("Replaced 1 occurrence in {s} (line {d})\n", .{ file_path, line });
			}
		} else {
			try writer.print("Replaced {d} occurrences in {s} (lines", .{ result.count, file_path });
			for (match_positions.items, 0..) |m, idx| {
				const line = byteOffsetToLine(source, m.start);
				if (idx > 0) try writer.writeAll(",");
				try writer.print(" {d}", .{line});
			}
			try writer.writeAll(")\n");
		}

		// Emit diff
		const diff_text = diff.generateUnifiedDiff(allocator, source, result.output, file_path) catch null;
		if (diff_text) |d| {
			defer allocator.free(d);
			if (d.len > 0) {
				try writer.writeAll(d);
			}
		}

		// Emit new version
		try emitNewVersion(allocator, file_path, writer);
	} else {
		// Literal mode: use std.mem.indexOf
		var match_positions = @as(std.ArrayListUnmanaged(usize), .empty);
		defer match_positions.deinit(allocator);
		{
			var offset: usize = 0;
			while (offset <= source.len -| needle.len) {
				if (std.mem.indexOf(u8, source[offset..], needle)) |pos| {
					try match_positions.append(allocator, offset + pos);
					offset = offset + pos + needle.len;
				} else break;
			}
		}

		const match_count = match_positions.items.len;
		if (match_count == 0) {
			try writer.print("error: no match found for '{s}' in {s}\n", .{ needle, file_path });
			return;
		}
		if (match_count > 1 and !replace_all_flag) {
			try writer.print("error: found {d} matches; use --all to replace all, or refine your pattern\n", .{match_count});
			return;
		}

		// Build result by splicing
		const positions = if (replace_all_flag) match_positions.items else match_positions.items[0..1];
		const result_len = source.len - (positions.len * needle.len) + (positions.len * repl.len);
		const result = try allocator.alloc(u8, result_len);
		defer allocator.free(result);

		var src_offset: usize = 0;
		var dst_offset: usize = 0;
		for (positions) |pos| {
			const before_len = pos - src_offset;
			@memcpy(result[dst_offset .. dst_offset + before_len], source[src_offset .. src_offset + before_len]);
			dst_offset += before_len;
			@memcpy(result[dst_offset .. dst_offset + repl.len], repl);
			dst_offset += repl.len;
			src_offset = pos + needle.len;
		}
		// Copy remainder
		const tail_len = source.len - src_offset;
		@memcpy(result[dst_offset .. dst_offset + tail_len], source[src_offset..]);

		const file = try std.Io.Dir.cwd().createFile(io_singleton.getOrInit(), file_path, .{});
		defer file.close(io_singleton.getOrInit());
		try file.writeStreamingAll(io_singleton.getOrInit(), result);

		// Report affected lines
		if (positions.len == 1) {
			const line = byteOffsetToLine(source, positions[0]);
			if (computeHashAtLine(allocator, file_path, line)) |h| {
				try writer.print("Replaced 1 occurrence in {s} (line {d}:{s})\n", .{ file_path, line, &h });
			} else {
				try writer.print("Replaced 1 occurrence in {s} (line {d})\n", .{ file_path, line });
			}
		} else {
			try writer.print("Replaced {d} occurrences in {s} (lines", .{ positions.len, file_path });
			for (positions, 0..) |pos, idx| {
				const line = byteOffsetToLine(source, pos);
				if (idx > 0) try writer.writeAll(",");
				try writer.print(" {d}", .{line});
			}
			try writer.writeAll(")\n");
		}

		// Emit diff
		const diff_text = diff.generateUnifiedDiff(allocator, source, result, file_path) catch null;
		if (diff_text) |d| {
			defer allocator.free(d);
			if (d.len > 0) {
				try writer.writeAll(d);
			}
		}

		// Emit new version
		try emitNewVersion(allocator, file_path, writer);
	}
}

/// Convert a byte offset in source text to a 1-based line number.
fn byteOffsetToLine(source: []const u8, byte_offset: usize) usize {
	var line: usize = 1;
	for (source[0..@min(byte_offset, source.len)]) |ch| {
		if (ch == '\n') line += 1;
	}
	return line;
}

fn resolveServer(ext: []const u8, overrides: []const config.LspOverride) ?lsp.ServerInfo {
	const lang_id = lsp.languageId(ext);
	for (overrides) |ovr| {
		if (std.mem.eql(u8, ovr.language, lang_id)) {
			return .{
				.binary = ovr.binary_path,
				.args = &[_][]const u8{},
			};
		}
	}
	return lsp.serverForExtension(ext);
}

fn printLspNotFound(writer: *std.Io.Writer, ext: []const u8, server_info: lsp.ServerInfo) !void {
	try writer.print("error: could not start language server '{s}' — is it installed and on PATH?\n", .{server_info.binary});
	if (server_info.install_hint.len > 0) {
		try writer.print("  install: {s}\n", .{server_info.install_hint});
	}
	if (server_info.install_url.len > 0) {
		try writer.print("  docs:    {s}\n", .{server_info.install_url});
	}
	try writer.print("  note:    no reindex needed — LSP operations work on-demand for '{s}' files\n", .{ext});
}

const LocateResult = struct {
	source: []u8,
	tree: ?symbol_tree.SymbolTree,
	line: u32,
	col: u32,
};

/// Locate a symbol in a file: tries tree-sitter extraction first, falls back to text search.
/// Returns null if the pattern was not found (caller should print the "not found" message).
/// On null return, all resources are cleaned up internally.
fn locateSymbol(allocator: std.mem.Allocator, file_path: []const u8, pattern: []const u8) !?LocateResult {
	if (extractFileAndTree(allocator, file_path)) |result| {
		const match = findFirstMatch(allocator, result.tree.symbols, pattern, "") catch null;
		if (match) |sym_match| {
			return .{
				.source = result.source,
				.tree = result.tree,
				.line = @intCast(sym_match.start_line - 1),
				.col = findNameCol(result.source, sym_match.start_byte, sym_match.name),
			};
		} else {
			// Symbol not in tree-sitter tree — fall back to text search (e.g. local variables)
			const pos = findPatternPosition(result.source, pattern) orelse {
				var t = result.tree;
				t.deinit(allocator);
				allocator.free(result.source);
				return null;
			};
			return .{ .source = result.source, .tree = result.tree, .line = pos.line, .col = pos.col };
		}
	} else |err| {
		if (err != error.UnsupportedFileType) return err;
		const source = try readFileContents(allocator, file_path);
		const pos = findPatternPosition(source, pattern) orelse {
			allocator.free(source);
			return null;
		};
		return .{ .source = source, .tree = null, .line = pos.line, .col = pos.col };
	}
}

pub fn runReferences(allocator: std.mem.Allocator, file_path: []const u8, pattern: []const u8, out_fmt: cli.OutputFormat, root_path: []const u8, lsp_overrides: []const config.LspOverride, writer: *std.Io.Writer) !void {
	const loc = try locateSymbol(allocator, file_path, pattern) orelse {
		try writer.print("error: '{s}' not found in '{s}'\n", .{ pattern, file_path });
		return;
	};
	const source = loc.source;
	var tree = loc.tree;
	const line = loc.line;
	const col = loc.col;
	defer allocator.free(source);
	defer if (tree) |*t| t.deinit(allocator);

	// Determine the language server binary
	const ext = std.fs.path.extension(file_path);
	const server_info = resolveServer(ext, lsp_overrides) orelse {
		try writer.print("error: no language server known for '{s}' files\n", .{ext});
		return;
	};

	// Resolve absolute path and root URI (use project root, not file parent)
	const abs_path = try std.Io.Dir.cwd().realPathFileAlloc(io_singleton.getOrInit(), file_path, allocator);
	defer allocator.free(abs_path);

	const abs_root = std.Io.Dir.cwd().realPathFileAlloc(io_singleton.getOrInit(), root_path, allocator) catch try allocator.dupe(u8, std.fs.path.dirname(abs_path) orelse "/");
	defer allocator.free(abs_root);

	const root_uri = try lsp.pathToUri(allocator, abs_root);
	defer allocator.free(root_uri);

	const file_uri = try lsp.pathToUri(allocator, abs_path);
	defer allocator.free(file_uri);

	// Start LSP, open file, request references
	var client = lsp.LspClient.start(allocator, server_info, root_uri) catch {
		try printLspNotFound(writer, ext, server_info);
		return;
	};
	defer client.deinit();

	const lang_id = lsp.languageId(ext);
	client.didOpen(file_uri, lang_id, source) catch {
		try writer.print("error: failed to send didOpen to language server\n", .{});
		return;
	};

	const locations = client.references(file_uri, line, col) catch {
		try writer.print("error: references request failed\n", .{});
		return;
	};
	defer {
		for (locations) |l| allocator.free(l.uri);
		allocator.free(locations);
	}

	if (locations.len == 0) {
		try writer.print("No references found for '{s}'\n", .{pattern});
		return;
	}

	// Build a cache of file path → chain hashes for hashline output
	var hash_cache = std.StringHashMap([]const hashline.Hash).init(allocator);
	defer {
		var it = hash_cache.valueIterator();
		while (it.next()) |hashes| allocator.free(hashes.*);
		hash_cache.deinit();
	}

	for (locations) |ref| {
		const path = lsp.uriToPath(ref.uri) orelse continue;
		if (hash_cache.contains(path)) continue;
		const ref_source = readFileContents(allocator, path) catch continue;
		defer allocator.free(ref_source);
		const hashes = hashline.computeSourceHashes(allocator, ref_source) catch continue;
		hash_cache.put(path, hashes) catch continue;
	}

	if (out_fmt == .json) {
		try writer.writeAll("[");
		for (locations, 0..) |ref, i| {
			if (i > 0) try writer.writeAll(",");
			const path = lsp.uriToPath(ref.uri) orelse ref.uri;
			const line_1 = ref.start_line + 1;
			const hash_str = getHashForLine(hash_cache, path, line_1);
			if (hash_str) |h| {
				try writer.print("{{\"file\":\"{s}\",\"line\":{d},\"hash\":\"{s}\",\"col\":{d}}}", .{
					path, line_1, h, ref.start_col,
				});
			} else {
				try writer.print("{{\"file\":\"{s}\",\"line\":{d},\"col\":{d}}}", .{
					path, line_1, ref.start_col,
				});
			}
		}
		try writer.writeAll("]\n");
	} else {
		try writer.print("References to '{s}' ({d} found):\n", .{ pattern, locations.len });
		for (locations) |ref| {
			const path = lsp.uriToPath(ref.uri) orelse ref.uri;
			const line_1 = ref.start_line + 1;
			const hash_str = getHashForLine(hash_cache, path, line_1);
			if (hash_str) |h| {
				try writer.print("  {s}:{d}:{s}:{d}\n", .{ path, line_1, h, ref.start_col });
			} else {
				try writer.print("  {s}:{d}:{d}\n", .{ path, line_1, ref.start_col });
			}
		}
	}
}

/// Look up the hash for a 1-indexed line in the hash cache.
fn getHashForLine(cache: std.StringHashMap([]const hashline.Hash), path: []const u8, line_1: u32) ?*const hashline.Hash {
	const hashes = cache.get(path) orelse return null;
	const idx = @as(usize, line_1) -| 1;
	if (idx >= hashes.len) return null;
	return &hashes[idx];
}

pub fn runRename(
	allocator: std.mem.Allocator,
	file_path: []const u8,
	pattern: []const u8,
	new_name: []const u8,
	out_fmt: cli.OutputFormat,
	dry_run: bool,
	db_path: []const u8,
	root_path: []const u8,
	registry: plugin.Registry,
	lsp_overrides: []const config.LspOverride,
	embedding_dim: usize,
	writer: *std.Io.Writer,
) !void {
	const loc = try locateSymbol(allocator, file_path, pattern) orelse {
		try writer.print("error: '{s}' not found in '{s}'\n", .{ pattern, file_path });
		return;
	};
	const source = loc.source;
	var tree = loc.tree;
	const line = loc.line;
	const col = loc.col;
	defer allocator.free(source);
	defer if (tree) |*t| t.deinit(allocator);

	// Determine the language server binary
	const ext = std.fs.path.extension(file_path);
	const server_info = resolveServer(ext, lsp_overrides) orelse {
		try writer.print("error: no language server known for '{s}' files\n", .{ext});
		return;
	};

	// Resolve absolute path and root URI (use project root, not file parent)
	const abs_path = try std.Io.Dir.cwd().realPathFileAlloc(io_singleton.getOrInit(), file_path, allocator);
	defer allocator.free(abs_path);

	const abs_root = std.Io.Dir.cwd().realPathFileAlloc(io_singleton.getOrInit(), root_path, allocator) catch try allocator.dupe(u8, std.fs.path.dirname(abs_path) orelse "/");
	defer allocator.free(abs_root);

	const root_uri = try lsp.pathToUri(allocator, abs_root);
	defer allocator.free(root_uri);

	const file_uri = try lsp.pathToUri(allocator, abs_path);
	defer allocator.free(file_uri);

	// Start LSP, open file, request rename
	var client = lsp.LspClient.start(allocator, server_info, root_uri) catch {
		try printLspNotFound(writer, ext, server_info);
		return;
	};
	defer client.deinit();

	const lang_id = lsp.languageId(ext);
	client.didOpen(file_uri, lang_id, source) catch {
		try writer.print("error: failed to send didOpen to language server\n", .{});
		return;
	};

	const workspace_edit = client.rename(file_uri, line, col, new_name) catch {
		try writer.print("error: rename request failed\n", .{});
		return;
	};
	defer {
		for (workspace_edit.file_edits) |fe| {
			allocator.free(fe.uri);
			for (fe.edits) |edit| allocator.free(edit.new_text);
			allocator.free(fe.edits);
		}
		allocator.free(workspace_edit.file_edits);
	}

	if (workspace_edit.file_edits.len == 0) {
		try writer.print("No edits returned for rename of '{s}' to '{s}'\n", .{ pattern, new_name });
		return;
	}

	var total_edits: usize = 0;
	for (workspace_edit.file_edits) |fe| {
		total_edits += fe.edits.len;
	}

	// Build hash cache for affected files (pre-edit hashes for stale detection)
	var rename_hash_cache = std.StringHashMap([]const hashline.Hash).init(allocator);
	defer {
		var vit = rename_hash_cache.valueIterator();
		while (vit.next()) |hashes| allocator.free(hashes.*);
		rename_hash_cache.deinit();
	}
	for (workspace_edit.file_edits) |fe| {
		const path = lsp.uriToPath(fe.uri) orelse continue;
		if (rename_hash_cache.contains(path)) continue;
		const src = readFileContents(allocator, path) catch continue;
		defer allocator.free(src);
		const hashes = hashline.computeSourceHashes(allocator, src) catch continue;
		rename_hash_cache.put(path, hashes) catch continue;
	}

	if (out_fmt == .json) {
		const applied_str = if (dry_run) "false" else "true";
		try writer.print("{{\"applied\":{s},\"edits\":[", .{applied_str});
		var first = true;
		for (workspace_edit.file_edits) |fe| {
			const path = lsp.uriToPath(fe.uri) orelse fe.uri;
			for (fe.edits) |edit| {
				if (!first) try writer.writeAll(",");
				first = false;
				const start_hash = getHashForLine(rename_hash_cache, path, edit.start_line + 1);
				if (start_hash) |h| {
					try writer.print("{{\"file\":\"{s}\",\"start_line\":{d},\"start_hash\":\"{s}\",\"end_line\":{d},\"new_text\":", .{
						path, edit.start_line + 1, h, edit.end_line + 1,
					});
				} else {
					try writer.print("{{\"file\":\"{s}\",\"start_line\":{d},\"end_line\":{d},\"new_text\":", .{
						path, edit.start_line + 1, edit.end_line + 1,
					});
				}
				try writeJsonString(edit.new_text, writer);
				try writer.writeAll("}");
			}
		}
		try writer.writeAll("]}\n");
	} else {
		if (dry_run) {
			try writer.print("Rename '{s}' -> '{s}' ({d} edits across {d} files, dry run):\n", .{
				pattern, new_name, total_edits, workspace_edit.file_edits.len,
			});
		} else {
			try writer.print("Renamed '{s}' -> '{s}' ({d} edits across {d} files):\n", .{
				pattern, new_name, total_edits, workspace_edit.file_edits.len,
			});
		}
		for (workspace_edit.file_edits) |fe| {
			const path = lsp.uriToPath(fe.uri) orelse fe.uri;
			for (fe.edits) |edit| {
				const edit_hash = getHashForLine(rename_hash_cache, path, edit.start_line + 1);
				if (edit_hash) |h| {
					try writer.print("  {s}:{d}:{s}:{d} -> \"{s}\"\n", .{
						path, edit.start_line + 1, h, edit.start_col, edit.new_text,
					});
				} else {
					try writer.print("  {s}:{d}:{d} -> \"{s}\"\n", .{
						path, edit.start_line + 1, edit.start_col, edit.new_text,
					});
				}
			}
		}
	}

	// Apply edits unless dry run
	if (!dry_run) {
		for (workspace_edit.file_edits) |fe| {
			const path = lsp.uriToPath(fe.uri) orelse continue;
			applyTextEdits(allocator, path, fe.edits) catch |err| {
				try writer.print("warning: failed to apply edits to {s}: {}\n", .{ path, err });
				continue;
			};
			tryReindexFile(allocator, db_path, root_path, path, registry, embedding_dim);
		}
	}
}

/// Apply LSP text edits to a file. Edits are applied in reverse document order
/// (bottom-to-top) to avoid offset shifts.
fn applyTextEdits(allocator: std.mem.Allocator, file_path: []const u8, edits: []const lsp.TextEdit) !void {
	if (edits.len == 0) return;

	const source = try readFileContents(allocator, file_path);
	defer allocator.free(source);

	// Compute line start offsets
	const offsets = try lineByteOffsets(source, allocator);
	defer allocator.free(offsets);

	// Sort edits by position, reversed (bottom-to-top)
	const sorted = try allocator.alloc(lsp.TextEdit, edits.len);
	defer allocator.free(sorted);
	@memcpy(sorted, edits);
	std.sort.heap(lsp.TextEdit, sorted, {}, struct {
		fn lessThan(_: void, a: lsp.TextEdit, b: lsp.TextEdit) bool {
			// Reverse order: higher positions first
			if (a.start_line != b.start_line) return a.start_line > b.start_line;
			return a.start_col > b.start_col;
		}
	}.lessThan);

	// Apply edits bottom-to-top on an in-memory copy
	var buf = @as(std.ArrayListUnmanaged(u8), .empty);
	defer buf.deinit(allocator);
	try buf.appendSlice(allocator, source);

	for (sorted) |edit| {
		const start_byte = lineColToByte(offsets, source.len, edit.start_line, edit.start_col);
		const end_byte = lineColToByte(offsets, source.len, edit.end_line, edit.end_col);
		if (start_byte > buf.items.len or end_byte > buf.items.len or start_byte > end_byte) continue;

		// Replace the range
		buf.replaceRange(allocator, start_byte, end_byte - start_byte, edit.new_text) catch continue;
	}

	const file = try std.Io.Dir.cwd().createFile(io_singleton.getOrInit(), file_path, .{});
	defer file.close(io_singleton.getOrInit());
	try file.writeStreamingAll(io_singleton.getOrInit(), buf.items);
}

/// Convert 0-based line:col to byte offset using precomputed line start offsets.
fn lineColToByte(offsets: []const usize, source_len: usize, line_0: u32, col_0: u32) usize {
	const line = @as(usize, line_0);
	if (line >= offsets.len) return source_len;
	const byte = offsets[line] + @as(usize, col_0);
	return @min(byte, source_len);
}

fn matchesNamePath(pattern: []const u8, name_path: []const u8, name: []const u8) bool {
	if (pattern.len == 0) return false;
	// Absolute path: starts with "/"
	if (pattern[0] == '/') {
		return std.mem.eql(u8, pattern[1..], name_path);
	}
	// A bare symbol name always selects the leaf, even when it contains dots.
	if (std.mem.eql(u8, pattern, name)) return true;
	// Relative path: contains "/"
	if (std.mem.indexOf(u8, pattern, "/") != null) {
		return std.mem.endsWith(u8, name_path, pattern);
	}
	// Lean's namespace-qualified names conventionally use dots. SymbolTree
	// preserves a dotted namespace segment and uses '/' only for nesting, so
	// accept a dotted suffix by treating those hierarchy separators as dots.
	if (std.mem.indexOfScalar(u8, pattern, '.') != null and std.mem.indexOfScalar(u8, name_path, '/') != null) {
		return matchesDottedNamePathSuffix(pattern, name_path);
	}
	return false;
}

fn matchesDottedNamePathSuffix(pattern: []const u8, name_path: []const u8) bool {
	if (pattern.len > name_path.len) return false;
	const suffix = name_path[name_path.len - pattern.len ..];
	for (pattern, suffix) |pattern_byte, path_byte| {
		if (pattern_byte != if (path_byte == '/') '.' else path_byte) return false;
	}
	return true;
}

test "symbols depth truncates JSON child expansion rather than name lookup" {
	const allocator = std.testing.allocator;
	const source = "const Outer = struct { const Inner = struct { fn target() void {} }; fn adjacent() void {} }; fn sibling() void {}";
	var tree = try symbol_tree.extractZig(allocator, source);
	defer tree.deinit(allocator);
	const Collector = struct {
		fn names(a: std.mem.Allocator, collected: *std.ArrayListUnmanaged([]const u8), nodes: []const std.json.Value) std.mem.Allocator.Error!void {
			for (nodes) |node| {
				try collected.append(a, node.object.get("name").?.string);
				if (node.object.get("children")) |children| try names(a, collected, children.array.items);
			}
		}
	};
	const cases = [_]struct { depth: ?usize, names: []const []const u8 }{
		.{ .depth = 0, .names = &.{ "Outer", "sibling" } },
		.{ .depth = 1, .names = &.{ "Outer", "Inner", "adjacent", "sibling" } },
		.{ .depth = 2, .names = &.{ "Outer", "Inner", "target", "adjacent", "sibling" } },
		.{ .depth = null, .names = &.{ "Outer", "Inner", "target", "adjacent", "sibling" } },
		.{ .depth = std.math.maxInt(usize), .names = &.{ "Outer", "Inner", "target", "adjacent", "sibling" } },
	};
	for (cases) |case| {
		const rendered = try renderSymbolsJson(allocator, tree.symbols, &.{}, case.depth);
		defer allocator.free(rendered);
		var parsed = try std.json.parseFromSlice(std.json.Value, allocator, rendered, .{});
		defer parsed.deinit();
		var actual: std.ArrayListUnmanaged([]const u8) = .empty;
		defer actual.deinit(allocator);
		try Collector.names(allocator, &actual, parsed.value.array.items);
		try std.testing.expectEqual(case.names.len, actual.items.len);
		for (case.names, actual.items) |expected, name| try std.testing.expectEqualStrings(expected, name);
	}
}

test "symbols depth expands children relative to a deeply matched symbol" {
	const allocator = std.testing.allocator;
	const source = "const Outer = struct { const Inner = struct { fn target() void {} }; };";
	var tree = try symbol_tree.extractZig(allocator, source);
	defer tree.deinit(allocator);
	const cases = [_]struct { depth: ?usize, children: usize }{
		.{ .depth = 0, .children = 0 }, .{ .depth = 1, .children = 1 }, .{ .depth = null, .children = 0 },
	};
	for (cases) |case| {
		var rendered: std.Io.Writer.Allocating = .init(allocator);
		defer rendered.deinit();
		var found = false;
		try findAndPrintMatch(allocator, &tree.symbols[0], "Outer/Inner", null, false, &.{source}, &.{}, .json, &rendered.writer, &found, case.depth);
		try std.testing.expect(found);
		var parsed = try std.json.parseFromSlice(std.json.Value, allocator, rendered.written(), .{});
		defer parsed.deinit();
		try std.testing.expectEqualStrings("Outer/Inner", parsed.value.object.get("name_path").?.string);
		const children = parsed.value.object.get("children");
		try std.testing.expectEqual(case.children, if (children) |value| value.array.items.len else @as(usize, 0));
		if (children) |value| try std.testing.expectEqualStrings("target", value.array.items[0].object.get("name").?.string);
	}
}

test "symbols depth truncates human child expansion" {
	const allocator = std.testing.allocator;
	const source = "const Outer = struct { const Inner = struct { fn target() void {} }; fn adjacent() void {} }; fn sibling() void {}";
	var tree = try symbol_tree.extractZig(allocator, source);
	defer tree.deinit(allocator);
	const cases = [_]struct { depth: ?usize, names: []const []const u8 }{
		.{ .depth = 0, .names = &.{ "Outer", "sibling" } },
		.{ .depth = 1, .names = &.{ "Outer", "Inner", "adjacent", "sibling" } },
		.{ .depth = 2, .names = &.{ "Outer", "Inner", "target", "adjacent", "sibling" } },
		.{ .depth = null, .names = &.{ "Outer", "Inner", "target", "adjacent", "sibling" } },
		.{ .depth = std.math.maxInt(usize), .names = &.{ "Outer", "Inner", "target", "adjacent", "sibling" } },
	};
	for (cases) |case| {
		const rendered = try renderSymbolsHuman(allocator, tree.symbols, &.{}, 0, case.depth);
		defer allocator.free(rendered);
		var names: std.ArrayListUnmanaged([]const u8) = .empty;
		defer names.deinit(allocator);
		var rows = std.mem.splitScalar(u8, rendered, '\n');
		while (rows.next()) |row| {
			var fields = std.mem.tokenizeAny(u8, row, " \t");
			if (fields.next() == null) continue;
			try names.append(allocator, fields.next() orelse return error.TestUnexpectedResult);
		}
		try std.testing.expectEqual(case.names.len, names.items.len);
		for (case.names, names.items) |expected, name| try std.testing.expectEqualStrings(expected, name);
	}
}

test "symbols depth render buffers retain allocation failure ownership" {
	const allocator = std.testing.allocator;
	var tree = try symbol_tree.extractZig(allocator, "const Outer = struct { fn child() void {} };");
	defer tree.deinit(allocator);
	const Check = struct {
		fn render(a: std.mem.Allocator, nodes: []const symbol_tree.SymbolNode) !void {
			const json = try renderSymbolsJson(a, nodes, &.{}, 1);
			defer a.free(json);
			const human = try renderSymbolsHuman(a, nodes, &.{}, 0, 1);
			defer a.free(human);
		}
	};
	try std.testing.checkAllAllocationFailures(allocator, Check.render, .{tree.symbols});
}

fn renderMatchedChildren(allocator: std.mem.Allocator, sym: *const symbol_tree.SymbolNode, all_hashes: []const hashline.Hash, out_fmt: cli.OutputFormat, max_depth: ?usize) !?[]u8 {
	const depth = max_depth orelse return null; // Preserve legacy match-only output.
	if (depth == 0 or sym.children.len == 0) return null;
	return if (out_fmt == .json)
		try renderSymbolsJson(allocator, sym.children, all_hashes, depth - 1)
	else
		try renderSymbolsHuman(allocator, sym.children, all_hashes, 1, depth - 1);
}

fn renderSymbolsHuman(allocator: std.mem.Allocator, symbols: []const symbol_tree.SymbolNode, all_hashes: []const hashline.Hash, indent: usize, max_depth: ?usize) std.mem.Allocator.Error![]u8 {
	var rendered: std.Io.Writer.Allocating = .init(allocator);
	defer rendered.deinit();
	// Allocating writers have no I/O failure: their WriteFailed means OOM.
	formatSymbolsWithHashes(symbols, all_hashes, &rendered.writer, indent, max_depth) catch return error.OutOfMemory;
	return rendered.toOwnedSlice();
}

fn renderSymbolsJson(allocator: std.mem.Allocator, symbols: []const symbol_tree.SymbolNode, all_hashes: []const hashline.Hash, max_depth: ?usize) std.mem.Allocator.Error![]u8 {
	var rendered: std.Io.Writer.Allocating = .init(allocator);
	defer rendered.deinit();
	writeSymbolsJson(symbols, all_hashes, &rendered.writer, max_depth) catch return error.OutOfMemory;
	return rendered.toOwnedSlice();
}

fn formatSymbolsWithHashes(symbols: []const symbol_tree.SymbolNode, all_hashes: []const hashline.Hash, writer: *std.Io.Writer, depth: usize, max_depth: ?usize) !void {
	for (symbols) |*sym| {
		for (0..depth) |_| try writer.writeAll("  ");

		const start_idx = if (sym.start_line > 0) sym.start_line - 1 else 0;
		const end_idx = if (sym.end_line > 0) sym.end_line - 1 else 0;

		if (sym.start_line == sym.end_line) {
			if (start_idx < all_hashes.len) {
				try writer.print("{s} {s} ({d}:{s})\n", .{
					sym.kind.label(), sym.name, sym.start_line, &all_hashes[start_idx],
				});
			} else {
				try writer.print("{s} {s} ({d})\n", .{
					sym.kind.label(), sym.name, sym.start_line,
				});
			}
		} else {
			if (start_idx < all_hashes.len and end_idx < all_hashes.len) {
				try writer.print("{s} {s} ({d}:{s}-{d}:{s})\n", .{
					sym.kind.label(), sym.name, sym.start_line, &all_hashes[start_idx], sym.end_line, &all_hashes[end_idx],
				});
			} else {
				try writer.print("{s} {s} ({d}-{d})\n", .{
					sym.kind.label(), sym.name, sym.start_line, sym.end_line,
				});
			}
		}

		if (sym.children.len > 0 and (max_depth == null or max_depth.? > 0)) {
			try formatSymbolsWithHashes(sym.children, all_hashes, writer, depth + 1, if (max_depth) |limit| limit - 1 else null);
		}
	}
}

fn writeSymbolsJson(symbols: []const symbol_tree.SymbolNode, all_hashes: []const hashline.Hash, writer: *std.Io.Writer, max_depth: ?usize) !void {
	try writer.writeAll("[");
	for (symbols, 0..) |*sym, i| {
		if (i > 0) try writer.writeAll(",");
		try writeSymbolJson(sym, all_hashes, writer, max_depth);
	}
	try writer.writeAll("]\n");
}

fn writeSymbolJson(sym: *const symbol_tree.SymbolNode, all_hashes: []const hashline.Hash, writer: *std.Io.Writer, max_depth: ?usize) !void {
	try writer.writeAll("{\"name\":");
	try writeJsonString(sym.name, writer);
	try writer.print(",\"kind\":\"{s}\",\"start_line\":{d},\"end_line\":{d}", .{
		sym.kind.label(), sym.start_line, sym.end_line,
	});
	const start_idx = if (sym.start_line > 0) sym.start_line - 1 else 0;
	const end_idx = if (sym.end_line > 0) sym.end_line - 1 else 0;
	if (start_idx < all_hashes.len) {
		try writer.print(",\"start_hash\":\"{s}\"", .{&all_hashes[start_idx]});
	}
	if (end_idx < all_hashes.len) {
		try writer.print(",\"end_hash\":\"{s}\"", .{&all_hashes[end_idx]});
	}
	if (sym.children.len > 0 and (max_depth == null or max_depth.? > 0)) {
		try writer.writeAll(",\"children\":[");
		for (sym.children, 0..) |*child, i| {
			if (i > 0) try writer.writeAll(",");
			try writeSymbolJson(child, all_hashes, writer, if (max_depth) |limit| limit - 1 else null);
		}
		try writer.writeAll("]");
	}
	try writer.writeAll("}");
}

fn writeJsonString(s: []const u8, writer: *std.Io.Writer) !void {
	try writer.writeAll("\"");
	for (s) |ch| {
		switch (ch) {
			'"' => try writer.writeAll("\\\""),
			'\\' => try writer.writeAll("\\\\"),
			'\n' => try writer.writeAll("\\n"),
			'\r' => try writer.writeAll("\\r"),
			'\t' => try writer.writeAll("\\t"),
			0x00...0x08, 0x0b, 0x0c, 0x0e...0x1f => {
				try writer.print("\\u{x:0>4}", .{@as(u16, ch)});
			},
			else => try writer.writeAll(&[_]u8{ch}),
		}
	}
	try writer.writeAll("\"");
}

const usage =
    \\codescan [command] [options]
    \\
    \\Commands:
    \\  search <query>            Semantic + lexical code search (default command)
    \\  symbols [pattern]         List or find symbols (functions, structs, etc.)
    \\  replace-symbol <pattern>  Replace a symbol's body (stdin)
    \\  insert-after <pattern>    Insert code after a symbol (stdin)
    \\  insert-before <pattern>   Insert code before a symbol (stdin)
    \\  replace-lines             Replace a hashline-validated line range (stdin)
    \\  insert-at <line:hash>     Insert code after a hashline (stdin)
    \\  replace-content <needle>  Find & replace text or regex (stdin)
    \\  read-file <path>          Read file with hashlines and version hash
    \\  create-file --file <path> Create a new file (stdin)
    \\  destroy-file --file <path> Move file to system trash
    \\  diff                      Show git changes with hashlines
    \\  references <pattern>      Find all references via LSP
    \\  rename <pattern>          Rename symbol across codebase via LSP
    \\  index                     Full re-index (drops & recreates DB)
    \\  update                    Incremental index (new/modified/deleted only)
    \\  watch [start|stop|status] Watch for changes and re-index continuously
    \\  config [show|edit]        Show or edit project config
    \\  serve                     Start HTTP API server
    \\  mcp-serve                 Start MCP server
    \\  status                    Show index & watcher status
    \\  doctor                    Check configuration, index, inference, watcher, and permissions
    \\  clean                     Remove all codescan data
    \\  log                       Read recent watcher logs from the system log
    \\
    \\Use 'codescan help <command>' for details on any command.
    \\Topics: hashlines, name-paths, languages, lsp
    \\Common: --root <path>  --json  --no-progress  --top <n>  --file <path>  -h/--help
    \\        --about  Show description, version, and compilation platform
    \\        --color <when>  --no-color/--no-ansi/--simple
    \\
;

const usage_search =
    \\Usage: codescan search <query> [options]
    \\
    \\Aliases:
    \\  query                           Alias for search
    \\  codescan <query>                If command is omitted, search is assumed
    \\
    \\Common search options:
    \\  --top <n>                       Number of hits (default 5)
	\\  --all                           All relevant hits (interactive stdin/stdout only;
	\\                                  cannot combine with --top; unavailable in MCP)
    \\  --mode <vector|lexical|hybrid>  Search mode (default hybrid)
    \\  --lexical-only                  Alias for --mode lexical; skips embeddings
    \\  --min-score <n>                 Minimum score threshold
    \\  --scope <code|docs|comments|all>
    \\                                  Unified result scope selector
    \\  --docs, --only-docs             Only markdown/README results
    \\  --comments, --only-comments     Only doc-comment results
    \\  --include-docs                  Include markdown/README with code
    \\  --ext <csv>                     Restrict to extensions
    \\  --type <csv>                    Restrict to types: code,doc,text,log
    \\  --lang <csv>                    Restrict to language(s)
    \\  --kind <csv>                    Restrict to symbol kind(s)
    \\                                  Values: fn (function, func), struct, enum,
    \\                                  union, class, interface, trait, impl,
    \\                                  const (constant, val), var (variable, mut),
    \\                                  field, test, mod (module), type, macro
    \\                                  Meta-kinds: declaration (const+var),
    \\                                  definition (any defined symbol), let (const+var)
    \\  --path <glob>                   Filter by file path (glob, repeatable)
    \\  --file <path>                   Filter to exact file path
    \\  --regex                         Treat query as PCRE2 regex pattern
    \\  --ignore-case, -i               Case-insensitive matching (regex search)
    \\  --context <n>, -C <n>           Total lines of context around matches
    \\                                  (includes match line, e.g. -C 5 = 2 before + 1 match + 2 after)
    \\  --include-body                  Include function body text in output
    \\                                  (limits to 3 results by default)
    \\  --json                          JSON output
    \\  --color <when>                  always, never, or auto (default: color on a
    \\                                  terminal, plain when piped or redirected)
    \\  --no-color, --no-ansi, --simple Plain output; same as --color never
    \\  --                              End of options; everything after it is
    \\                                  query text (e.g. search -- --lexical-only)
    \\
    \\Browse mode (no query required when filters are present):
    \\  codescan search --kind fn       List all functions
    \\  codescan search --kind struct   List all structs
    \\
    \\Examples:
    \\  codescan search "checksum"
    \\  codescan "h264 parser"
    \\  codescan search "design doc" --scope docs
    \\  codescan search "hash functions" --scope comments
    \\  codescan search "widget" --include-body
    \\  codescan search "config" --kind const,var
    \\  codescan search "init" --path "src/storage*"
    \\  codescan search "init" --file src/storage.zig
    \\  codescan search --kind definition --top 20
    \\  codescan search "pub fn \w+Init" --regex --context 5
    \\  codescan search "TODO|FIXME|HACK" --regex --top 20
    \\  codescan search "computeHash" --regex --include-body
    \\  codescan search "init" --kind fn --include-body
    \\
;

const usage_index =
    \\Usage: codescan index [options]
    \\
    \\Rebuilds the index from scratch (deletes and recreates the DB).
    \\
    \\Common index options:
    \\  --root <path>                   Project root
    \\  --db <path>                     Database path (default .codescan/index.sqlite3)
    \\  --max-file-size <n>             Max file size bytes
    \\  --type <csv>                    Index types (default code,doc)
    \\  --ext <csv>                     Restrict indexed extensions
    \\  --include-node-modules          Include node_modules
    \\  --lexical-only                  Skip embeddings, index for lexical search only
    \\  --no-progress                   Suppress interactive progress on stderr
    \\  --progress                      Restore automatic TTY progress if suppressed earlier
    \\  --json                          JSON output
    \\
    \\Examples:
    \\  codescan index
    \\  codescan index --root /path/to/repo
;
const usage_update =
    \\Usage: codescan update [options]
    \\
    \\Runs incremental index updates (new/modified/deleted files only).
    \\
    \\Common update options:
    \\  --root <path>                   Project root
    \\  --db <path>                     Database path
    \\  --max-file-size <n>             Max file size bytes
    \\  --type <csv>                    Indexed types (default code,doc)
    \\  --ext <csv>                     Restrict indexed extensions
    \\  --include-node-modules          Include node_modules
    \\  --lexical-only                  Skip embeddings, index for lexical search only
    \\  --no-progress                   Suppress interactive progress on stderr
    \\  --progress                      Restore automatic TTY progress if suppressed earlier
    \\  --json                          JSON output
    \\
    \\Examples:
    \\  codescan update
    \\  codescan update --root /path/to/repo
;
const usage_config =
    \\Usage: codescan config [show|edit]
    \\
    \\Subcommands:
    \\  show                            Print current project config
    \\  edit                            Open config in $VISUAL or $EDITOR
    \\
    \\Examples:
    \\  codescan config
    \\  codescan config edit
    \\
;

const usage_symbols =
    \\Usage: codescan symbols [pattern] [options]
    \\
    \\List or find symbols (functions, structs, types, etc.).
    \\Alias: find-symbol
    \\
    \\Options:
    \\  --file <path>            Restrict to file (repeatable)
    \\  --include-body           Include source body with hashlines
	\\  --depth <n>              Limit child expansion (0 = matched/root nodes only)
    \\  --json                   JSON output
	\\Depth is relative to each match, or file roots without a pattern.
	\\Name lookup and complete source bodies are not truncated.
	\\Omitting depth preserves existing listing/match behavior.
    \\
    \\Name path patterns:
    \\  init                     Match any symbol named 'init'
    \\  MyStruct/init            Match suffix of name path
    \\  /MyStruct/init           Match exact full name path
    \\  See 'codescan help name-paths' for details.
    \\
    \\Examples:
    \\  codescan symbols --file src/main.zig
    \\  codescan symbols "parse" --file src/cli.zig --include-body
    \\  codescan symbols "Config/init"
    \\
;

const usage_replace_symbol =
    \\Usage: codescan replace-symbol <pattern> [options] < new_body.txt
    \\
    \\Replace a symbol's entire body with content from stdin.
    \\The pattern uses name path matching (see 'codescan help name-paths').
    \\
    \\Options:
    \\  --file <path>            Target file (required)
    \\
    \\Examples:
    \\  echo 'fn init() void {}' | codescan replace-symbol "init" --file src/main.zig
    \\  codescan replace-symbol "Config/validate" --file src/config.zig < new_body.zig
    \\
;

const usage_insert_after =
    \\Usage: codescan insert-after <pattern> [options] < code.txt
    \\
    \\Insert code from stdin after a matched symbol.
    \\The pattern uses name path matching (see 'codescan help name-paths').
    \\
    \\Options:
    \\  --file <path>            Target file (required)
    \\
    \\Examples:
    \\  echo 'fn newFn() void {}' | codescan insert-after "init" --file src/main.zig
    \\
;

const usage_insert_before =
    \\Usage: codescan insert-before <pattern> [options] < code.txt
    \\
    \\Insert code from stdin before a matched symbol.
    \\The pattern uses name path matching (see 'codescan help name-paths').
    \\
    \\Options:
    \\  --file <path>            Target file (required)
    \\
    \\Examples:
    \\  echo '// section header' | codescan insert-before "init" --file src/main.zig
    \\
;

const usage_replace_lines =
    \\Usage: codescan replace-lines --file <path> --from <line:hash> --to <line:hash> < new.txt
    \\
    \\Replace a range of lines with content from stdin.
    \\Lines are validated by hashlines to prevent stale edits.
    \\See 'codescan help hashlines' for hash format details.
    \\
    \\Options:
    \\  --file <path>            Target file (required)
    \\  --from <line:hash>       Start of range, inclusive (e.g. 10:r2p)
    \\  --to <line:hash>         End of range, inclusive (e.g. 25:f4x)
    \\
    \\Examples:
    \\  echo 'replacement' | codescan replace-lines --file src/main.zig --from 10:r2p --to 15:f4x
    \\
;

const usage_insert_at =
    \\Usage: codescan insert-at <line:hash> --file <path> < code.txt
    \\
    \\Insert code from stdin after the specified hashline.
    \\See 'codescan help hashlines' for hash format details.
    \\
    \\Options:
    \\  --file <path>            Target file (required)
    \\
    \\Examples:
    \\  echo 'new line' | codescan insert-at 42:r2p --file src/main.zig
    \\
;

const usage_replace_content =
    \\Usage: codescan replace-content <needle> --file <path> [options] < replacement.txt
    \\
    \\Find and replace text in a file. Replacement comes from stdin.
    \\Requires unique match (errors on multiple matches unless --all).
    \\
    \\Options:
    \\  --file <path>            Target file (required)
    \\  --regex                  Treat needle as PCRE2 regex
    \\  --all                    Replace all occurrences (default: unique match only)
    \\  --version <hash>         Version hash from read-file (prevents race conditions)
    \\
    \\Examples:
    \\  echo 'new_name' | codescan replace-content 'old_name' --file src/main.zig --all
    \\  echo 'v2' | codescan replace-content 'v[0-9]+' --file config.toml --regex
    \\  echo 'new' | codescan replace-content 'old' --file src/foo.zig --version k7m
    \\
;

const usage_read_file =
    \\Usage: codescan read-file <path> [options]
    \\
    \\Read a file with hashline annotations and a version hash.
    \\The version hash is a 3-char content checksum of the entire file —
    \\pass it to write commands via --version to prevent race conditions.
    \\
    \\Options:
    \\  --from <line>            Start line (1-indexed)
    \\  --to <line>              End line (inclusive)
    \\  --json                   JSON output
    \\
    \\Examples:
    \\  codescan read-file src/main.zig
    \\  codescan read-file src/main.zig --from 10 --to 50
    \\  codescan read-file src/main.zig --json
    \\
;

const usage_create_file =
    \\Usage: codescan create-file --file <path> < content.txt
    \\
    \\Create a new file. Errors if the file already exists.
    \\Content comes from stdin. Creates parent directories as needed.
    \\Returns the new file's version hash.
    \\
    \\Options:
    \\  --file <path>            File path to create (required)
    \\
    \\Examples:
    \\  echo 'const std = @import("std");' | codescan create-file --file src/new.zig
    \\
;

const usage_destroy_file =
    \\Usage: codescan destroy-file --file <path> [options]
    \\
    \\Move a file to the system trash (safer than rm, supports undo).
    \\macOS: moves to ~/.Trash/. Linux: uses gio trash or freedesktop spec.
    \\
    \\Options:
    \\  --file <path>            File to trash (required)
    \\  --version <hash>         Version hash from read-file (prevents race conditions)
    \\
    \\Examples:
    \\  codescan destroy-file --file src/old.zig
    \\  codescan destroy-file --file src/old.zig --version k7m
    \\
;

const usage_diff =
    \\Usage: codescan diff [options]
    \\
    \\Show uncommitted git changes with hashline annotations.
    \\Each line includes its hashline from the current file version,
    \\enabling safe edits directly from diff output.
    \\
    \\Options:
    \\  --staged, --cached       Show staged changes only
    \\  --json                   JSON output
    \\
    \\Examples:
    \\  codescan diff
    \\  codescan diff --staged
    \\  codescan diff --json
    \\
;

const usage_references =
    \\Usage: codescan references <pattern> --file <path>
    \\
    \\Find all references to a symbol via LSP.
    \\Requires the appropriate language server on PATH.
    \\See 'codescan help lsp' for server requirements.
    \\
    \\Options:
    \\  --file <path>            File containing the symbol (required)
    \\  --json                   JSON output
    \\
    \\Examples:
    \\  codescan references "parseArgs" --file src/cli.zig
    \\  codescan references "Config" --file src/config.zig --json
    \\
;

const usage_rename =
    \\Usage: codescan rename <pattern> --file <path> --to <new_name> [options]
    \\
    \\Rename a symbol across the codebase via LSP.
    \\Requires the appropriate language server on PATH.
    \\See 'codescan help lsp' for server requirements.
    \\
    \\Options:
    \\  --file <path>            File containing the symbol (required)
    \\  --to <new_name>          New name for the symbol (required)
    \\  --dry-run, -n            Preview changes without applying
    \\  --json                   JSON output
    \\
    \\Examples:
    \\  codescan rename "oldFunc" --file src/main.zig --to "newFunc"
    \\  codescan rename "Config" --file src/lib.zig --to "Settings" --dry-run
    \\
;

const usage_watch =
    \\Usage: codescan watch [subcommand] [options]
    \\
    \\Opt in to continuous re-indexing for an active project.
    \\Without a watcher, each search silently runs an incremental update.
    \\macOS uses FSEvents; Linux uses fanotify when permitted; other cases
    \\fall back to polling. Watchman is not required.
    \\
    \\Subcommands:
    \\  (none)                   Run watcher in foreground
    \\  start                    Start watcher as background daemon
    \\  stop                     Stop background watcher
    \\  restart                  Restart background watcher
    \\  status                   Show watcher status
    \\  pid                      Print watcher PID
    \\
    \\Options:
    \\  --interval <ms>          Poll interval in milliseconds (default 2000)
    \\
    \\Background failures are saved in .codescan/watcher-error.log. `watch status`
    \\prints that path when the watcher is stopped; OS-log startup records include its PID.
    \\
    \\Examples:
    \\  codescan watch
    \\  codescan watch start --interval 5000
    \\  codescan watch stop
    \\
;

const usage_log =
    \\Usage: codescan log [options]
    \\
    \\Read recent codescan watcher logs from the system log.
    \\
    \\Defaults:
    \\  --root = current project root (auto-detected, like codescan status)
    \\  --since = 1h
    \\  --limit = none
    \\
    \\Options:
    \\  --root <path>     Filter to messages tagged with this project root
    \\  --since <dur>     Time window (e.g. "30m", "2h", "1d")
    \\  --follow          Live tail mode (foreground only)
    \\  --all             Show messages from all codescan projects
    \\  --limit <n>       Keep only the last N matching lines
    \\
    \\Examples:
    \\  codescan log                      # last 1h for current project
    \\  codescan log --since 15m
    \\  codescan log --all --since 2h     # all projects
    \\  codescan log --follow             # live tail
    \\
    \\Backend:
    \\  macOS: log show --predicate 'process == "codescan"'
    \\  Linux: journalctl -t codescan
    \\
;

const usage_serve =
    \\Usage: codescan serve [options]
    \\
    \\Start the HTTP API server for programmatic access.
    \\
    \\Options:
    \\  --http-host <host>       Bind address (default 127.0.0.1)
    \\  --http-port <port>       Port number (default 8123)
    \\
    \\Examples:
    \\  codescan serve
    \\  codescan serve --http-port 9000
    \\
;

const usage_mcp_serve =
    \\Usage: codescan mcp-serve
    \\
    \\Start an MCP (Model Context Protocol) server on stdin/stdout.
    \\Used by AI editors and tools that support MCP.
    \\
;

const usage_status =
    \\Usage: codescan status
    \\
    \\Show index and watcher status: file count, index age,
    \\watcher state (running/stopped), and database location.
    \\
;

const usage_doctor =
    \\Usage: codescan doctor [--json]
    \\
    \\Check settings syntax, SQLite integrity, a real embedding request,
    \\watcher state, and project-state permissions.
    \\
    \\The authenticated inference probe checks the configured vector dimension
    \\and has a 10-second deadline. Indexing's cold-model waits are unchanged.
    \\
    \\A stopped watcher is reported as a note and does not make doctor fail.
    \\
;

const usage_clean =
    \\Usage: codescan clean [options]
    \\
    \\Stop the watcher and remove all codescan data (.codescan/).
    \\Alias: clear
    \\
    \\Options:
    \\  --confirm, -y            Skip interactive confirmation prompt
    \\
    \\Examples:
    \\  codescan clean
    \\  codescan clean -y
    \\
;

const usage_mcp_install =
    \\Usage: codescan mcp-install [options]
    \\
    \\Register codescan as an MCP server with your coding agents, so they can
    \\use its search and editing tools. Idempotent: an agent that already has a
    \\`codescan` server is left alone unless --force is given.
    \\
    \\Supported agents: Claude Code (claude), Codex (codex).
    \\With no agent flag, every agent found on PATH is registered.
    \\
    \\Options:
    \\  --claude                 Register with Claude Code only
    \\  --codex                  Register with Codex only
    \\  --user                   Register for every project (default)
    \\  --project                Register for the current project only
    \\                           (Claude Code only; Codex has one global list)
    \\  --force                  Replace an existing registration
    \\  --dry-run, -n            Print the commands without running them
    \\
    \\Examples:
    \\  codescan mcp-install
    \\  codescan mcp-install --claude --force
    \\  codescan mcp-install --project --dry-run
    \\
;

const usage_init =
    \\Usage: codescan init [options]
    \\
    \\Initialize codescan for this project (creates .codescan/).
    \\Detects Ollama or oMLX, validates a real embedding, and saves the
    \\working model and returned dimension. If Ollama's configured model is
    \\unavailable, interactively recommends Jina or accepts another model.
    \\
    \\Options:
    \\  --force, -f              Re-initialize even if already initialized
    \\
    \\Examples:
    \\  codescan init
    \\  codescan init --force
    \\
;

const usage_hashlines =
    \\Hashlines
    \\
    \\Every line reference includes a 3-char chain hash (e.g. 45:r2p).
    \\Each hash depends on the line's content AND the previous line's hash,
    \\so any edit above cascades through all subsequent hashes. This means
    \\a stale reference (from a prior read) will fail with a mismatch error
    \\rather than silently editing the wrong line. Re-read the file to get
    \\current hashes before retrying.
    \\
    \\Format:     <line>:<hash>  (e.g. 45:r2p)
    \\Alphabet:   0-9 a-z A-Z (base-62, 238328 values)
    \\Used by:    replace-lines --from/--to, insert-at, symbols --include-body
    \\
    \\Commands using hashlines:
    \\  replace-lines            --from and --to specify the line range
    \\  insert-at                positional arg specifies insertion point
    \\  symbols --include-body   output includes hashlines for each line
    \\
;

const usage_name_paths =
    \\Name Path Patterns
    \\
    \\Symbol commands (symbols, replace-symbol, insert-after, insert-before)
    \\accept a name path pattern to match symbols.
    \\
    \\Matching rules:
    \\  init                     Match any symbol named 'init'
    \\  MyStruct/init            Match suffix of name path (partial path)
    \\  /MyStruct/init           Match exact full name path (leading /)
    \\
    \\The name path is the hierarchical identifier of a symbol, using /
    \\as the separator. For example, a method 'init' inside struct 'Config'
    \\has the name path 'Config/init'.
    \\
    \\Use 'codescan symbols --file <path>' to see available name paths.
    \\
;

const usage_languages =
    \\Supported Languages
    \\
    \\Symbol extraction:
    \\  Zig, C/C++, TypeScript/JavaScript, Rust, Rattle, Elixir, Bash, Lua,
    \\  Nix, Nim, Lean, Idris, Haskell, Go, Ruby, Erlang, OCaml,
    \\  Swift, LLVM IR, Clojure, Assembly, Fish, Nushell, PowerShell,
    \\  Tcl, Oil, F#, Elm, Gleam, Scheme, Racket, Common Lisp,
	\\  Standard ML, WebAssembly Text (WAT/WAST), Roc, Python
    \\
    \\Indexing and search:
    \\  Any text file (Markdown, logs, plain text, etc.)
    \\
    \\Auto-detection:
    \\  Extensionless executable text scripts with recognized direct,
    \\  /usr/bin/env, or env -S shebangs use the matching extractor.
    \\
    \\Language filter values (--lang):
    \\  zig, c, typescript, rust, rattle, elixir, bash, lua, nix, nim, lean,
    \\  idris, haskell, go, ruby, erlang, ocaml, swift, llvm, clojure,
    \\  assembly, fish, nushell, powershell, tcl, oil, fsharp, elm,
	\\  gleam, scheme, racket, common-lisp, sml, wat, roc, python, markdown, text, log
    \\
    \\Notes:
    \\  WAT line and nested block comments attach to symbols and inform
    \\  comment embeddings. Python supports .py/.pyi, decorators, and docstrings.
    \\  Scala is intentionally unsupported.
    \\  See README.md for extensions, grammar pins, and parser limitations.
    \\
;

const usage_lsp =
    \\LSP Integration
    \\
    \\The 'references' and 'rename' commands use Language Server Protocol.
    \\Codescan lazy-starts a language server for the file's language.
    \\
    \\Required servers (must be on PATH):
    \\  Zig          zls
    \\  C/C++        clangd
    \\  TypeScript   typescript-language-server
    \\  Rust         rust-analyzer
    \\  Go           gopls
    \\  Elixir       elixir-ls
    \\  Haskell      haskell-language-server
    \\  OCaml        ocamllsp
    \\  Lua          lua-language-server
    \\  Nix          nil
    \\
    \\If the server is not found, the command will error with instructions.
    \\
;

fn isUsageError(err: anyerror) bool {
	return err == error.MissingQuery or
		err == error.UnknownCommand or
		err == error.MissingValue or
        err == error.InvalidValue or
		err == error.InvalidMode or
		err == error.UnexpectedArg or
		err == error.UnknownFlag or
		err == error.TooManyArgs or
		err == error.InvalidNumber;
}

fn usageErrorMessage(err: anyerror) []const u8 {
	if (err == error.MissingQuery) return "missing search query";
	if (err == error.UnknownCommand) return "unknown command";
	if (err == error.MissingValue) return "missing required value";
    if (err == error.InvalidValue) return "invalid value";
	if (err == error.InvalidMode) return "invalid mode";
	if (err == error.UnexpectedArg) return "unexpected argument";
	if (err == error.UnknownFlag) return "unknown flag (use `--` before flag-shaped search text)";
	if (err == error.TooManyArgs) return "too many arguments";
	if (err == error.InvalidNumber) return "invalid number";
	return "invalid usage";
}

const JsonEnvelopeArgs = struct {
    args: []const []const u8,
    owned: [][]u8,

    fn deinit(self: *JsonEnvelopeArgs, allocator: std.mem.Allocator) void {
        for (self.owned) |value| allocator.free(value);
        allocator.free(self.owned);
        allocator.free(self.args);
    }
};

fn shouldAttemptJsonEnvelope(args: []const []const u8, stdin_is_tty: bool) bool {
    if (stdin_is_tty) return false;
    if (args.len == 1) return true;
    if (args.len == 2 and std.mem.eql(u8, args[1], "--json")) return true;
    return false;
}

fn parseJsonEnvelopeArgs(
    allocator: std.mem.Allocator,
    payload: []const u8,
    argv0: []const u8,
) !JsonEnvelopeArgs {
    var parsed = try std.json.parseFromSlice(std.json.Value, allocator, payload, .{});
    defer parsed.deinit();
    const obj = switch (parsed.value) {
        .object => |map| map,
        else => return error.InvalidJsonEnvelope,
    };
    const action = getJsonString(obj, "action") orelse return error.InvalidJsonEnvelope;

    var args_list: std.ArrayList([]const u8) = .empty;
    errdefer args_list.deinit(allocator);
    var owned_list: std.ArrayList([]u8) = .empty;
    errdefer {
        for (owned_list.items) |item| allocator.free(item);
        owned_list.deinit(allocator);
    }

    try args_list.append(allocator, argv0);
    if (std.mem.eql(u8, action, "search")) {
        try args_list.append(allocator, "search");
        const query = getJsonQuery(allocator, obj) catch return error.InvalidJsonEnvelope;
        defer if (query.owned) allocator.free(query.value);
        try appendOwnedArg(allocator, &args_list, &owned_list, query.value);
        try appendJsonStringFlag(allocator, obj, "root", "--root", &args_list, &owned_list);
        try appendJsonStringFlag(allocator, obj, "db", "--db", &args_list, &owned_list);
        try appendJsonIntegerFlag(allocator, obj, "top", "--top", &args_list, &owned_list);
        try appendJsonStringFlag(allocator, obj, "scope", "--scope", &args_list, &owned_list);
        try appendJsonStringFlag(allocator, obj, "mode", "--mode", &args_list, &owned_list);
        try appendJsonFloatFlag(allocator, obj, "min_score", "--min-score", &args_list, &owned_list);
        try appendJsonStringOrArrayFlag(allocator, obj, "ext", "--ext", &args_list, &owned_list);
        try appendJsonStringOrArrayFlag(allocator, obj, "type", "--type", &args_list, &owned_list);
        try appendJsonStringOrArrayFlag(allocator, obj, "lang", "--lang", &args_list, &owned_list);
        try appendJsonStringOrArrayFlag(allocator, obj, "kind", "--kind", &args_list, &owned_list);
        try appendJsonBoolFlag(allocator, obj, "include_docs", "--include-docs", &args_list);
        try appendJsonBoolFlag(allocator, obj, "docs_only", "--docs", &args_list);
        try appendJsonBoolFlag(allocator, obj, "comments_only", "--comments", &args_list);
    } else if (std.mem.eql(u8, action, "index")) {
        try args_list.append(allocator, "index");
        try appendJsonStringFlag(allocator, obj, "root", "--root", &args_list, &owned_list);
        try appendJsonStringFlag(allocator, obj, "db", "--db", &args_list, &owned_list);
        try appendJsonStringOrArrayFlag(allocator, obj, "ext", "--ext", &args_list, &owned_list);
        try appendJsonStringOrArrayFlag(allocator, obj, "type", "--type", &args_list, &owned_list);
    } else if (std.mem.eql(u8, action, "update") or std.mem.eql(u8, action, "reindex")) {
        try args_list.append(allocator, "update");
        try appendJsonStringFlag(allocator, obj, "root", "--root", &args_list, &owned_list);
        try appendJsonStringFlag(allocator, obj, "db", "--db", &args_list, &owned_list);
        try appendJsonStringOrArrayFlag(allocator, obj, "ext", "--ext", &args_list, &owned_list);
        try appendJsonStringOrArrayFlag(allocator, obj, "type", "--type", &args_list, &owned_list);
    } else if (std.mem.eql(u8, action, "status")) {
        try args_list.append(allocator, "status");
        try appendJsonStringFlag(allocator, obj, "root", "--root", &args_list, &owned_list);
        try appendJsonStringFlag(allocator, obj, "db", "--db", &args_list, &owned_list);
    } else {
        return error.InvalidJsonEnvelope;
    }

    try args_list.append(allocator, "--json");
    return .{
        .args = try args_list.toOwnedSlice(allocator),
        .owned = try owned_list.toOwnedSlice(allocator),
    };
}

const JsonQueryValue = struct {
    value: []const u8,
    owned: bool,
};

fn getJsonQuery(allocator: std.mem.Allocator, obj: std.json.ObjectMap) !JsonQueryValue {
    const value = obj.get("query") orelse return error.InvalidJsonEnvelope;
    switch (value) {
        .string => |text| return .{ .value = text, .owned = false },
        .array => |arr| {
            var parts : std.ArrayList([]const u8) = .empty;
            defer parts.deinit(allocator);
            for (arr.items) |item| {
                switch (item) {
                    .string => |part| try parts.append(allocator, part),
                    else => return error.InvalidJsonEnvelope,
                }
            }
            if (parts.items.len == 0) return error.InvalidJsonEnvelope;
            return .{
                .value = try joinSpaceArgs(allocator, parts.items),
                .owned = true,
            };
        },
        else => return error.InvalidJsonEnvelope,
    }
}

fn appendOwnedArg(
    allocator: std.mem.Allocator,
    args: *std.ArrayList([]const u8),
    owned: *std.ArrayList([]u8),
    value: []const u8,
) !void {
    const duped = try allocator.dupe(u8, value);
    try owned.append(allocator, duped);
    try args.append(allocator, duped);
}

fn getJsonString(obj: std.json.ObjectMap, key: []const u8) ?[]const u8 {
    const value = obj.get(key) orelse return null;
    return switch (value) {
        .string => |s| s,
        else => null,
    };
}

fn appendJsonStringFlag(
    allocator: std.mem.Allocator,
    obj: std.json.ObjectMap,
    key: []const u8,
    flag: []const u8,
    args: *std.ArrayList([]const u8),
    owned: *std.ArrayList([]u8),
) !void {
    const value = getJsonString(obj, key) orelse return;
    try args.append(allocator, flag);
    try appendOwnedArg(allocator, args, owned, value);
}

fn appendJsonStringOrArrayFlag(
    allocator: std.mem.Allocator,
    obj: std.json.ObjectMap,
    key: []const u8,
    flag: []const u8,
    args: *std.ArrayList([]const u8),
    owned: *std.ArrayList([]u8),
) !void {
    const value = obj.get(key) orelse return;
    switch (value) {
        .string => |s| {
            try args.append(allocator, flag);
            try appendOwnedArg(allocator, args, owned, s);
        },
        .array => |arr| {
            if (arr.items.len == 0) return;
            var list : std.ArrayList([]const u8) = .empty;
            defer list.deinit(allocator);
            for (arr.items) |item| {
                switch (item) {
                    .string => |s| try list.append(allocator, s),
                    else => return error.InvalidJsonEnvelope,
                }
            }
            const joined = try joinCsvArgs(allocator, list.items);
            errdefer allocator.free(joined);
            try args.append(allocator, flag);
            try owned.append(allocator, joined);
            try args.append(allocator, joined);
        },
        else => return error.InvalidJsonEnvelope,
    }
}

fn joinCsvArgs(allocator: std.mem.Allocator, parts: []const []const u8) ![]u8 {
    var total: usize = 0;
    for (parts, 0..) |part, idx| {
        total += part.len;
        if (idx + 1 < parts.len) total += 1;
    }
    const buf = try allocator.alloc(u8, total);
    var offset: usize = 0;
    for (parts, 0..) |part, idx| {
        std.mem.copyForwards(u8, buf[offset .. offset + part.len], part);
        offset += part.len;
        if (idx + 1 < parts.len) {
            buf[offset] = ',';
            offset += 1;
        }
    }
    return buf;
}

fn joinSpaceArgs(allocator: std.mem.Allocator, parts: []const []const u8) ![]u8 {
    var total: usize = 0;
    for (parts, 0..) |part, idx| {
        total += part.len;
        if (idx + 1 < parts.len) total += 1;
    }
    const buf = try allocator.alloc(u8, total);
    var offset: usize = 0;
    for (parts, 0..) |part, idx| {
        std.mem.copyForwards(u8, buf[offset .. offset + part.len], part);
        offset += part.len;
        if (idx + 1 < parts.len) {
            buf[offset] = ' ';
            offset += 1;
        }
    }
    return buf;
}

fn appendJsonIntegerFlag(
    allocator: std.mem.Allocator,
    obj: std.json.ObjectMap,
    key: []const u8,
    flag: []const u8,
    args: *std.ArrayList([]const u8),
    owned: *std.ArrayList([]u8),
) !void {
    const value = obj.get(key) orelse return;
    const int_value = switch (value) {
        .integer => |n| n,
        else => return error.InvalidJsonEnvelope,
    };
    const text = try std.fmt.allocPrint(allocator, "{d}", .{int_value});
    errdefer allocator.free(text);
    try args.append(allocator, flag);
    try owned.append(allocator, text);
    try args.append(allocator, text);
}

fn appendJsonFloatFlag(
    allocator: std.mem.Allocator,
    obj: std.json.ObjectMap,
    key: []const u8,
    flag: []const u8,
    args: *std.ArrayList([]const u8),
    owned: *std.ArrayList([]u8),
) !void {
    const value = obj.get(key) orelse return;
    const float_value = switch (value) {
        .float => |n| n,
        .integer => |n| @as(f64, @floatFromInt(n)),
        else => return error.InvalidJsonEnvelope,
    };
    const text = try std.fmt.allocPrint(allocator, "{d}", .{float_value});
    errdefer allocator.free(text);
    try args.append(allocator, flag);
    try owned.append(allocator, text);
    try args.append(allocator, text);
}

fn appendJsonBoolFlag(
    allocator: std.mem.Allocator,
    obj: std.json.ObjectMap,
    key: []const u8,
    flag: []const u8,
    args: *std.ArrayList([]const u8),
) !void {
    const value = obj.get(key) orelse return;
    const enabled = switch (value) {
        .bool => |b| b,
        else => return error.InvalidJsonEnvelope,
    };
    if (enabled) try args.append(allocator, flag);
}

pub fn runRoot(
	allocator: std.mem.Allocator,
	format: cli.OutputFormat,
	writer: *std.Io.Writer,
) !void {
	return root_command.run(allocator, format, writer, findRepoRootInfo);
}

/// Outcome of running one agent CLI. A failed spawn is kept distinct from a
/// non-zero exit: the first means the agent is not installed, the second means
/// it ran and answered.
const AgentRun = union(enum) {
	spawn_failed,
	exited: u8,
};

/// Runs an agent CLI without letting its output reach the user's terminal, so
/// codescan owns the reporting. The exit status is the only signal consumed.
fn runAgentQuietly(argv: []const []const u8) AgentRun {
	const io = io_singleton.getOrInit();
	var child = std.process.spawn(io, .{
		.argv = argv,
		.stdin = .ignore,
		.stdout = .ignore,
		.stderr = .ignore,
	}) catch return .spawn_failed;
	const term = child.wait(io) catch return .spawn_failed;
	return switch (term) {
		.exited => |code| .{ .exited = code },
		else => .{ .exited = 1 },
	};
}

/// Registers codescan as an MCP server with each installed coding agent.
///
/// Idempotency is delegated, not reimplemented: membership is decided by the
/// agent's own `mcp get <name>` exit status rather than by matching text in a
/// server listing, so a neighboring entry such as `codescan-old` can never be
/// mistaken for this one. A missing agent CLI is reported, never treated as a
/// failure — most machines have only one of these installed.
fn runMcpInstall(
	allocator: std.mem.Allocator,
	parsed: cli.Parsed,
	root_path: []const u8,
	stdout: *std.Io.Writer,
) !void {
	_ = root_path;
	const server_name = "codescan";
	const server_command = try std.process.executablePathAlloc(io_singleton.getOrInit(), allocator);
	defer allocator.free(server_command);
	const server_args = [_][]const u8{"mcp-serve"};

	// Naming no agent means "every agent you actually have"; naming one or both
	// restricts the set explicitly.
	const explicit = parsed.mcp_claude or parsed.mcp_codex;
	var requested: std.ArrayListUnmanaged(mcp_install.Agent) = .empty;
	defer requested.deinit(allocator);
	if (!explicit or parsed.mcp_claude) try requested.append(allocator, .claude);
	if (!explicit or parsed.mcp_codex) try requested.append(allocator, .codex);

	var stderr_buf: [4096]u8 = undefined;
	var stderr_writer = io_singleton.stderrWriter(&stderr_buf);
	const se = &stderr_writer.interface;

	var installed: usize = 0;
	var skipped: usize = 0;
	var absent: usize = 0;
	var failed: usize = 0;

	for (requested.items) |agent| {
		const probe = probe: {
			const argv = mcp_install.probeArgv(agent, server_name);
			break :probe runAgentQuietly(&argv);
		};
		const state = mcp_install.AgentState{
			.cli_present = probe != .spawn_failed,
			.already_registered = switch (probe) {
				.spawn_failed => false,
				.exited => |code| code == 0,
			},
		};
		const action = mcp_install.decideAction(state, parsed.force);

		switch (action) {
			.skip_cli_absent => {
				absent += 1;
				try stdout.print("- {s}: not installed (no '{s}' on PATH), skipped\n", .{ agent.label(), agent.cli() });
				continue;
			},
			.skip_already_registered => {
				skipped += 1;
				try stdout.print("- {s}: already registered, left unchanged\n", .{agent.label()});
				continue;
			},
			.install, .reinstall_forced => {},
		}

		const install_argv = try mcp_install.installArgv(
			allocator,
			agent,
			parsed.mcp_scope,
			server_name,
			server_command,
			&server_args,
		);
		defer allocator.free(install_argv);

		if (parsed.dry_run) {
			if (action == .reinstall_forced) {
				const remove_argv = try mcp_install.removeArgv(allocator, agent, parsed.mcp_scope, server_name);
				defer allocator.free(remove_argv);
				try stdout.print("- {s}: would run: ", .{agent.label()});
				try printArgv(stdout, remove_argv);
			}
			try stdout.print("- {s}: would run: ", .{agent.label()});
			try printArgv(stdout, install_argv);
			continue;
		}

		// `mcp add` refuses to overwrite, so a forced reinstall must remove
		// first. A failed remove is fatal for this agent: proceeding would
		// leave the old entry and still report success.
		if (action == .reinstall_forced) {
			const remove_argv = try mcp_install.removeArgv(allocator, agent, parsed.mcp_scope, server_name);
			defer allocator.free(remove_argv);
			switch (runAgentQuietly(remove_argv)) {
				.spawn_failed => {
					failed += 1;
					try stdout.print("- {s}: could not run its CLI to remove the existing entry\n", .{agent.label()});
					continue;
				},
				.exited => |code| if (code != 0) {
					failed += 1;
					try stdout.print("- {s}: removing the existing entry failed (exit {d})\n", .{ agent.label(), code });
					continue;
				},
			}
		}

		switch (runAgentQuietly(install_argv)) {
			.spawn_failed => {
				failed += 1;
				try stdout.print("- {s}: could not run its CLI\n", .{agent.label()});
			},
			.exited => |code| if (code == 0) {
				installed += 1;
				const scope_note = switch (agent) {
					.claude => parsed.mcp_scope.flagValue(),
					// Codex keeps one global list and has no scope concept.
					.codex => "global",
				};
				try stdout.print("- {s}: registered ({s} scope)\n", .{ agent.label(), scope_note });
			} else {
				failed += 1;
				try stdout.print("- {s}: registration failed (exit {d}); run manually: ", .{ agent.label(), code });
				try printArgv(stdout, install_argv);
			},
		}
	}

	// Flush the per-agent report before any stderr note, so the two streams
	// do not interleave out of order on a terminal.
	try stdout.flush();
	if (installed > 0) {
		_ = se.print("note: restart your agent for the new MCP server to load.\n", .{}) catch {};
		_ = se.flush() catch {};
	}
	if (installed == 0 and skipped == 0 and failed == 0 and absent > 0) {
		_ = se.print("note: no supported agent CLI was found. Supported today: claude, codex.\n", .{}) catch {};
		_ = se.flush() catch {};
	}
	if (failed > 0) return error.McpInstallFailed;
}

/// Renders an argv as a copy-pasteable command line.
fn printArgv(writer: *std.Io.Writer, argv: []const []const u8) !void {
	for (argv, 0..) |arg, idx| {
		if (idx > 0) try writer.writeAll(" ");
		try writer.writeAll(arg);
	}
	try writer.writeAll("\n");
}

/// Reports configuration, database, inference, watcher, and project-state
/// access without changing project data. A stopped watcher is informational:
/// users may intentionally run codescan on demand.
fn runDoctor(
	allocator: std.mem.Allocator,
	root_path: []const u8,
	parsed: cli.Parsed,
	writer: *std.Io.Writer,
) !bool {
	var report = doctor.Report.init(allocator);
	defer report.deinit();

	var settings_ok = true;
	var cfg: config.Config = loadConfig(allocator, root_path) catch |err| blk: {
		settings_ok = false;
		try report.addFmt(.fail, "Settings", "could not parse configuration: {s}", .{@errorName(err)});
		break :blk .{};
	};
	defer cfg.deinit(allocator);

	var search_weights: weights.Table = loadWeights(allocator, root_path) catch |err| blk: {
		settings_ok = false;
		try report.addFmt(.fail, "Settings", "could not parse .codescan/weights.toml: {s}", .{@errorName(err)});
		break :blk .{};
	};
	defer search_weights.deinit(allocator);

	var settings: ?Settings = null;
	defer if (settings) |*value| value.deinit(allocator);
	if (settings_ok) {
		const resolved: ?Settings = resolveSettings(allocator, parsed, cfg, root_path) catch |err| blk: {
			settings_ok = false;
			try report.addFmt(.fail, "Settings", "could not resolve configuration: {s}", .{@errorName(err)});
			break :blk null;
		};
		if (resolved) |value| {
			var configured = value;
			configured.search_weights = &search_weights;
			settings = configured;
			try report.add(.pass, "Settings", "configuration and weights syntax are valid");
		}
	}
	if (!settings_ok) {
		try report.add(.skipped, "Inference", "skipped because settings are invalid");
	}

	var fallback_db_path: ?[]u8 = null;
	defer if (fallback_db_path) |path| allocator.free(path);
	const db_path: []const u8 = if (settings) |value|
		value.db_path
	else blk: {
		fallback_db_path = try std.fs.path.join(allocator, &.{ root_path, ".codescan", "index.sqlite3" });
		break :blk fallback_db_path.?;
	};
	const state_dir = std.fs.path.dirname(db_path) orelse root_path;

	if (storage.checkIntegrity(allocator, db_path)) |result| {
		defer allocator.free(result);
		if (std.mem.eql(u8, result, "ok")) {
			try report.addFmt(.pass, "Database", "SQLite integrity check passed ({s})", .{db_path});
			if (settings) |value| {
				try doctor.checkIndex(&report, db_path, value.embedding_model, value.embedding_dim);
			}
		} else {
			try report.addFmt(.fail, "Database", "SQLite integrity check reported: {s}", .{result});
		}
	} else |err| {
		try report.addFmt(.fail, "Database", "could not verify {s}: {s}", .{ db_path, @errorName(err) });
	}

	if (settings) |value| {
		var http = embedding_http.StdHttpTransport.init(allocator);
		defer http.deinit();
		try doctor.checkInference(&report, http.transport(), .{
			.url = value.embedding_url,
			.model = value.embedding_model,
			.dialect = value.embedding_dialect,
			.auth_header = value.embedding_auth_header,
			.dimension = value.embedding_dim,
		});
	}

	if (pidfile.readAndCheckPid(allocator, state_dir) catch null) |pid| {
		try report.addFmt(.pass, "Watcher", "running (PID {d})", .{pid});
	} else {
		try report.add(.note, "Watcher", "stopped");
	}

	const root_access = hasDoctorAccess(root_path, .{ .read = true, .execute = true });
	const state_access = hasDoctorAccess(state_dir, .{ .read = true, .write = true, .execute = true });
	const db_access = if (hasDoctorAccess(db_path, .{})) hasDoctorAccess(db_path, .{ .read = true, .write = true }) else true;
	if (root_access and state_access and db_access) {
		try report.addFmt(.pass, "Permissions", "read and write access is available for {s}", .{state_dir});
	} else {
		try report.addFmt(.fail, "Permissions", "need read/execute access to {s} and read/write access to {s}", .{ root_path, state_dir });
	}

	const rendered = try doctor.render(allocator, root_path, report.checks.items, parsed.output);
	defer allocator.free(rendered);
	try writer.writeAll(rendered);
	return !doctor.hasFailures(report.checks.items);
}

fn hasDoctorAccess(path: []const u8, options: std.Io.Dir.AccessOptions) bool {
	std.Io.Dir.cwd().access(io_singleton.getOrInit(), path, options) catch return false;
	return true;
}

pub fn runStatus(
	allocator: std.mem.Allocator,
	db_path: []const u8,
	root_path: []const u8,
	format: cli.OutputFormat,
	writer: *std.Io.Writer,
) !void {
	const db = storage.openFileWithVec(allocator, db_path) catch {
		if (format == .json) {
			try writer.writeAll("{\"error\":\"no index found\"}\n");
		} else {
			try writer.writeAll("No codescan index found. Run `codescan init` first.\n");
		}
		return;
	};
	defer storage.close(db);

	// Gather stats
	const file_count = storage.countDistinctFiles(db, allocator) catch 0;
	const symbol_count = storage.countRows(db, allocator, "symbols") catch 0;
	const embedding_count = storage.countRows(db, allocator, "embeddings") catch 0;
	const comment_embedding_count = storage.countRows(db, allocator, "embeddings_comment") catch 0;

	var lang_stats_buf: []storage.LangStat = &.{};
	var lang_stats_owned = false;
	if (storage.languageStats(db, allocator)) |stats| {
		lang_stats_buf = stats;
		lang_stats_owned = true;
	} else |_| {}
	defer if (lang_stats_owned) {
		for (lang_stats_buf) |s| allocator.free(s.language);
		allocator.free(lang_stats_buf);
	};
	const lang_stats = lang_stats_buf;

	const last_indexed = storage.lastIndexedFile(db, allocator) catch null;
	defer if (last_indexed) |li| allocator.free(li.file_path);

	// Watcher status
	const codescan_dir = std.fs.path.dirname(db_path) orelse ".codescan";
	const watcher_pid = pidfile.readAndCheckPid(allocator, codescan_dir) catch null;

	// DB file size
	const db_size: u64 = blk: {
		const stat = std.Io.Dir.cwd().statFile(io_singleton.getOrInit(), db_path, .{}) catch break :blk 0;
		break :blk stat.size;
	};

	// Read watcher progress
	const watcher_progress = progress_mod.read(allocator, codescan_dir);
	defer if (watcher_progress) |wp| allocator.free(wp);

	if (format == .json) {
		try writeStatusJson(writer, root_path, db_path, db_size, watcher_pid, file_count, symbol_count, embedding_count, comment_embedding_count, lang_stats, last_indexed);
	} else {
		try writeStatusHuman(writer, root_path, db_path, db_size, watcher_pid, watcher_progress, file_count, symbol_count, embedding_count, comment_embedding_count, lang_stats, last_indexed);
	}
}

fn writeStatusJson(
	writer: *std.Io.Writer,
	root_path: []const u8,
	db_path: []const u8,
	db_size: u64,
	watcher_pid: ?pidfile.PidType,
	file_count: i64,
	symbol_count: i64,
	embedding_count: i64,
	comment_embedding_count: i64,
	lang_stats: []const storage.LangStat,
	last_indexed: ?storage.LastIndexedResult,
) !void {
	try writer.writeAll("{");

	// Root
	try writer.writeAll("\"root\":");
	try writeJsonString(root_path, writer);
	try writer.writeAll(",");

	// DB
	try writer.writeAll("\"db_path\":");
	try writeJsonString(db_path, writer);
	try writer.print(",\"db_size_bytes\":{d},", .{db_size});

	// Watcher
	if (watcher_pid) |pid| {
		try writer.print("\"watcher\":{{\"running\":true,\"pid\":{d}}},", .{pid});
	} else {
		try writer.writeAll("\"watcher\":{\"running\":false},");
	}

	// Index stats
	try writer.print("\"index\":{{\"files\":{d},\"symbols\":{d},\"embeddings\":{d},\"comment_embeddings\":{d}}},", .{
		file_count, symbol_count, embedding_count, comment_embedding_count,
	});

	// Languages
	try writer.writeAll("\"languages\":[");
	for (lang_stats, 0..) |ls, idx| {
		if (idx > 0) try writer.writeAll(",");
		try writer.writeAll("{\"language\":");
		try writeJsonString(ls.language, writer);
		try writer.print(",\"files\":{d},\"symbols\":{d}}}", .{ ls.file_count, ls.symbol_count });
	}
	try writer.writeAll("],");

	// Last indexed
	if (last_indexed) |li| {
		try writer.writeAll("\"last_indexed\":{\"file\":");
		try writeJsonString(li.file_path, writer);
		try writer.writeAll(",\"timestamp_utc\":\"");
		try writeIso8601(writer, li.indexed_at);
		try writer.print("\",\"epoch\":{d}}}", .{li.indexed_at});
	} else {
		try writer.writeAll("\"last_indexed\":null");
	}

	try writer.writeAll("}\n");
}

fn writeStatusHuman(
	writer: *std.Io.Writer,
	root_path: []const u8,
	db_path: []const u8,
	db_size: u64,
	watcher_pid: ?pidfile.PidType,
	watcher_progress: ?[]const u8,
	file_count: i64,
	symbol_count: i64,
	embedding_count: i64,
	comment_embedding_count: i64,
	lang_stats: []const storage.LangStat,
	last_indexed: ?storage.LastIndexedResult,
) !void {
	// Root
	try writer.print("Root:       {s}\n", .{root_path});

	// DB path + size
	try writer.writeAll("DB:         ");
	try writer.writeAll(db_path);
	if (db_size > 0) {
		try writer.writeAll(" (");
		try writeHumanSize(writer, db_size);
		try writer.writeAll(")");
	}
	try writer.writeAll("\n");

	// Watcher
	if (watcher_pid) |pid| {
		if (watcher_progress) |wp| {
			const trimmed = std.mem.trim(u8, wp, &std.ascii.whitespace);
			try writer.print("Watcher:    {s} (PID {d})\n", .{ trimmed, pid });
		} else {
			try writer.print("Watcher:    running (PID {d})\n", .{pid});
		}
	} else {
		try writer.writeAll("Watcher:    stopped\n");
	}

	try writer.writeAll("\nIndex:\n");
	try writer.print("  Files:      {d}\n", .{file_count});
	try writer.print("  Symbols:    {d}\n", .{symbol_count});
	try writer.print("  Embeddings: {d} code + {d} comment\n", .{ embedding_count, comment_embedding_count });

	if (lang_stats.len > 0) {
		try writer.writeAll("\nLanguages:\n");
		for (lang_stats) |ls| {
			// Pad language name to 14 chars
			try writer.writeAll("  ");
			try writer.writeAll(ls.language);
			var pad: usize = if (ls.language.len < 14) 14 - ls.language.len else 1;
			while (pad > 0) : (pad -= 1) {
				try writer.writeAll(" ");
			}
			try writer.print("{d} files   {d} symbols\n", .{ ls.file_count, ls.symbol_count });
		}
	}

	if (last_indexed) |li| {
		try writer.print("\nLast indexed: {s}\n", .{li.file_path});
		try writer.writeAll("  ");
		try writeIso8601(writer, li.indexed_at);
		try writer.writeAll(" UTC");
		// Also show local time
		try writeLocalTime(writer, li.indexed_at);
		try writer.writeAll("\n");
	}
}

fn writeIso8601(writer: *std.Io.Writer, epoch_secs: i64) !void {
	const es = std.time.epoch.EpochSeconds{ .secs = @intCast(epoch_secs) };
	const day = es.getEpochDay();
	const yd = day.calculateYearDay();
	const md = yd.calculateMonthDay();
	const ds = es.getDaySeconds();
	try writer.print("{d}-{d:0>2}-{d:0>2}T{d:0>2}:{d:0>2}:{d:0>2}Z", .{
		yd.year,
		@as(u32, @intFromEnum(md.month)),
		@as(u32, md.day_index) + 1,
		ds.getHoursIntoDay(),
		ds.getMinutesIntoHour(),
		ds.getSecondsIntoMinute(),
	});
}

fn writeLocalTime(writer: *std.Io.Writer, epoch_secs: i64) !void {
	const c_time = @cImport(@cInclude("time.h"));
	const time_val: c_time.time_t = @intCast(epoch_secs);
	var local: c_time.struct_tm = undefined;
	const converted = if (comptime builtin.os.tag == .windows)
		c_time._localtime64_s(&local, @ptrCast(&time_val)) == 0
	else
		c_time.localtime_r(&time_val, &local) != null;
	if (!converted) return;

	var timezone_buf: [64]u8 = undefined;
	const timezone_len = c_time.strftime(timezone_buf[0..].ptr, timezone_buf.len, "%Z", &local);
	const timezone: ?[]const u8 = if (timezone_len > 0 and std.unicode.utf8ValidateSlice(timezone_buf[0..timezone_len]))
		timezone_buf[0..timezone_len]
	else
		null;

	try writeLocalTimeParts(writer, .{
		.year = @as(i32, local.tm_year) + 1900,
		.month = @as(u32, @intCast(local.tm_mon)) + 1,
		.day = @intCast(local.tm_mday),
		.hour = @intCast(local.tm_hour),
		.minute = @intCast(local.tm_min),
		.second = @intCast(local.tm_sec),
		.timezone = timezone,
	});
}

const LocalTimeParts = struct {
	year: i32,
	month: u32,
	day: u32,
	hour: u32,
	minute: u32,
	second: u32,
	timezone: ?[]const u8 = null,
};

/// Renders a local timestamp after platform code has converted the epoch.
/// Keeping rendering independent from C time structs makes its text contract deterministic.
fn writeLocalTimeParts(writer: *std.Io.Writer, parts: LocalTimeParts) !void {
	try writer.writeAll(" (");
	try writer.print("{d}-{d:0>2}-{d:0>2} {d:0>2}:{d:0>2}:{d:0>2}", .{
		parts.year,
		parts.month,
		parts.day,
		parts.hour,
		parts.minute,
		parts.second,
	});

	if (parts.timezone) |timezone| {
		if (timezone.len > 0) {
			try writer.print(" {s}", .{timezone});
		}
	}

	try writer.writeAll(")");
}

test "writeLocalTimeParts renders date fields with an optional timezone" {
	const allocator = std.testing.allocator;

	var with_zone: std.Io.Writer.Allocating = .init(allocator);
	defer with_zone.deinit();
	try writeLocalTimeParts(&with_zone.writer, .{
		.year = 2026,
		.month = 2,
		.day = 17,
		.hour = 12,
		.minute = 55,
		.second = 0,
		.timezone = "EST",
	});
	const zoned = try with_zone.toOwnedSlice();
	defer allocator.free(zoned);
	try std.testing.expectEqualStrings(" (2026-02-17 12:55:00 EST)", zoned);

	var without_zone: std.Io.Writer.Allocating = .init(allocator);
	defer without_zone.deinit();
	try writeLocalTimeParts(&without_zone.writer, .{
		.year = 2026,
		.month = 2,
		.day = 17,
		.hour = 12,
		.minute = 55,
		.second = 0,
	});
	const unzoned = try without_zone.toOwnedSlice();
	defer allocator.free(unzoned);
	try std.testing.expectEqualStrings(" (2026-02-17 12:55:00)", unzoned);
}

fn writeHumanSize(writer: *std.Io.Writer, size: u64) !void {
	if (size < 1024) {
		try writer.print("{d} B", .{size});
	} else if (size < 1024 * 1024) {
		const kb = @as(f64, @floatFromInt(size)) / 1024.0;
		try writer.print("{d:.1} KB", .{kb});
	} else if (size < 1024 * 1024 * 1024) {
		const mb = @as(f64, @floatFromInt(size)) / (1024.0 * 1024.0);
		try writer.print("{d:.1} MB", .{mb});
	} else {
		const gb = @as(f64, @floatFromInt(size)) / (1024.0 * 1024.0 * 1024.0);
		try writer.print("{d:.1} GB", .{gb});
	}
}

fn usageForTopic(topic: []const u8) []const u8 {
    if (std.mem.eql(u8, topic, "search") or std.mem.eql(u8, topic, "query")) return usage_search;
    if (std.mem.eql(u8, topic, "index")) return usage_index;
    if (std.mem.eql(u8, topic, "update")) return usage_update;
    if (std.mem.eql(u8, topic, "config")) return usage_config;
    if (std.mem.eql(u8, topic, "symbols") or std.mem.eql(u8, topic, "find-symbol")) return usage_symbols;
    if (std.mem.eql(u8, topic, "replace-symbol")) return usage_replace_symbol;
    if (std.mem.eql(u8, topic, "insert-after")) return usage_insert_after;
    if (std.mem.eql(u8, topic, "insert-before")) return usage_insert_before;
    if (std.mem.eql(u8, topic, "replace-lines")) return usage_replace_lines;
    if (std.mem.eql(u8, topic, "insert-at")) return usage_insert_at;
    if (std.mem.eql(u8, topic, "replace-content")) return usage_replace_content;
    if (std.mem.eql(u8, topic, "read-file")) return usage_read_file;
    if (std.mem.eql(u8, topic, "create-file")) return usage_create_file;
    if (std.mem.eql(u8, topic, "destroy-file")) return usage_destroy_file;
    if (std.mem.eql(u8, topic, "diff")) return usage_diff;
    if (std.mem.eql(u8, topic, "references")) return usage_references;
    if (std.mem.eql(u8, topic, "rename")) return usage_rename;
    if (std.mem.eql(u8, topic, "watch")) return usage_watch;
    if (std.mem.eql(u8, topic, "log")) return usage_log;
    if (std.mem.eql(u8, topic, "serve")) return usage_serve;
    if (std.mem.eql(u8, topic, "mcp-serve")) return usage_mcp_serve;
    if (std.mem.eql(u8, topic, "mcp-install")) return usage_mcp_install;
    if (std.mem.eql(u8, topic, "status")) return usage_status;
	if (std.mem.eql(u8, topic, "doctor")) return usage_doctor;
    if (std.mem.eql(u8, topic, "clean") or std.mem.eql(u8, topic, "clear")) return usage_clean;
    if (std.mem.eql(u8, topic, "init")) return usage_init;
    if (std.mem.eql(u8, topic, "hashlines")) return usage_hashlines;
    if (std.mem.eql(u8, topic, "name-paths")) return usage_name_paths;
    if (std.mem.eql(u8, topic, "languages")) return usage_languages;
    if (std.mem.eql(u8, topic, "lsp")) return usage_lsp;
    return usage;
}

fn printUsage(writer: *std.Io.Writer, topic: ?[]const u8) !void {
    if (topic) |value| {
        try writer.writeAll(usageForTopic(value));
        return;
    }
	try writer.writeAll(usage);
}

/// Run a PCRE2 regex search across indexed files, returning matches with
/// hashline annotations and optional context lines.
pub fn runRegexSearch(
	allocator: std.mem.Allocator,
	db: storage.Db,
	pattern_str: []const u8,
	context_lines: usize,
	top_n: usize,
	path_filters: []const []const u8,
	lang_filter: ?[]const u8,
	ignore_case: bool,
	registry: plugin.Registry,
	root_path: []const u8,
	format: cli.OutputFormat,
	writer: *std.Io.Writer,
	include_body: bool,
) !void {
	// Compile the regex
	var regex = pcre2.Regex.compileEx(allocator, pattern_str, .{ .case_insensitive = ignore_case }) catch {
		if (format == .json) {
			try writer.writeAll("{\"error\":\"invalid regex pattern\"}\n");
		} else {
			try writer.print("error: invalid regex pattern: {s}\n", .{pattern_str});
		}
		return;
	};
	defer regex.deinit();

	// Get indexed files
	const indexed_files = try storage.getAllIndexedFiles(db, allocator);
	defer {
		for (indexed_files) |f| allocator.free(f.file_path);
		allocator.free(indexed_files);
	}

	const ContextLine = struct {
		line: usize,
		hash: hashline.Hash,
		content: []const u8,
		is_match: bool,
	};
	const Result = struct {
		file: []const u8,
		line: usize,
		hash: hashline.Hash,
		match_text: []const u8,
		context: []ContextLine,
		// body fields (populated when include_body=true and a containing symbol is found)
		body_name: ?[]const u8,
		body_start: usize,
		body_end: usize,
		body_lines: ?[]ContextLine,
	};

	var results = @as(std.ArrayListUnmanaged(Result), .empty);
	defer {
		for (results.items) |r| {
			allocator.free(r.match_text);
			for (r.context) |ctx| allocator.free(ctx.content);
			allocator.free(r.context);
			if (r.body_name) |n| allocator.free(n);
			if (r.body_lines) |bl| {
				for (bl) |ctx| allocator.free(ctx.content);
				allocator.free(bl);
			}
		}
		results.deinit(allocator);
	}

	var match_count: usize = 0;

	for (indexed_files) |indexed_file| {
		if (match_count >= top_n) break;

		const rel_path = indexed_file.file_path;

		// Apply path filters
		if (path_filters.len > 0) {
			var any_match = false;
			for (path_filters) |pf| {
				if (search.pathMatchesGlob(rel_path, pf)) {
					any_match = true;
					break;
				}
			}
			if (!any_match) continue;
		}

		// Apply language filter
		if (lang_filter) |lang| {
			const extractor = registry.find(rel_path);
			if (extractor) |ext| {
				if (!std.mem.eql(u8, ext.language, lang)) continue;
			} else {
				continue; // unknown language, skip
			}
		}

		// Read file from disk
		const abs_path = std.fs.path.join(allocator, &.{ root_path, rel_path }) catch continue;
		defer allocator.free(abs_path);

		const file = std.Io.Dir.openFileAbsolute(io_singleton.getOrInit(), abs_path, .{}) catch continue;
		defer file.close(io_singleton.getOrInit());
		const source = io_singleton.readToEndAlloc(file, allocator, 10 * 1024 * 1024) catch continue;
		defer allocator.free(source);

		// Compute hashlines
		const hashes = hashline.computeSourceHashes(allocator, source) catch continue;
		defer allocator.free(hashes);

		// Split source into lines for context
		var lines_list = @as(std.ArrayListUnmanaged([]const u8), .empty);
		defer lines_list.deinit(allocator);
		{
			var start: usize = 0;
			for (source, 0..) |ch, idx| {
				if (ch == '\n') {
					try lines_list.append(allocator, source[start..idx]);
					start = idx + 1;
				}
			}
			if (start <= source.len) {
				try lines_list.append(allocator, source[start..]);
			}
		}
		const lines = lines_list.items;

		// Build line offset index (byte offset -> line number)
		var line_offsets = @as(std.ArrayListUnmanaged(usize), .empty);
		defer line_offsets.deinit(allocator);
		{
			var off: usize = 0;
			for (lines) |line| {
				try line_offsets.append(allocator, off);
				off += line.len + 1; // +1 for newline
			}
		}

		// Find all regex matches
		var offset: usize = 0;
		// Track which lines we already reported to avoid duplicates
		var reported_lines = std.AutoHashMapUnmanaged(usize, void){};
		defer reported_lines.deinit(allocator);

		while (match_count < top_n) {
			const m = regex.findPosition(source, offset) orelse break;

			// Find line number for match start
			var line_num: usize = 0;
			for (line_offsets.items, 0..) |lo, li| {
				if (m.start < lo) break;
				line_num = li;
			}

			// Skip if we already reported this line
			if (reported_lines.get(line_num) != null) {
				offset = m.end;
				if (offset == m.start) offset += 1; // avoid infinite loop on zero-width match
				continue;
			}
			reported_lines.put(allocator, line_num, {}) catch {};

			if (line_num >= lines.len or line_num >= hashes.len) {
				offset = m.end;
				if (offset == m.start) offset += 1;
				continue;
			}

			// Compute context range
			const before: usize = if (context_lines <= 1) 0 else (context_lines - 1) / 2;
			const after: usize = if (context_lines <= 1) 0 else context_lines - 1 - before;

			const ctx_start = if (line_num >= before) line_num - before else 0;
			const ctx_end = @min(line_num + after + 1, lines.len);

			// Build context lines
			var ctx_list = @as(std.ArrayListUnmanaged(ContextLine), .empty);
			errdefer {
				for (ctx_list.items) |ctx| allocator.free(ctx.content);
				ctx_list.deinit(allocator);
			}
			for (ctx_start..ctx_end) |cl| {
				if (cl >= lines.len or cl >= hashes.len) break;
				const content_dupe = try allocator.dupe(u8, lines[cl]);
				errdefer allocator.free(content_dupe);
				try ctx_list.append(allocator, .{
					.line = cl + 1, // 1-indexed
					.hash = hashes[cl],
					.content = content_dupe,
					.is_match = cl == line_num,
				});
			}

			const match_text = try allocator.dupe(u8, lines[line_num]);
			errdefer allocator.free(match_text);
			const ctx_owned = try ctx_list.toOwnedSlice(allocator);
			errdefer {
				for (ctx_owned) |ctx| allocator.free(ctx.content);
				allocator.free(ctx_owned);
			}

			// Body lookup: find the innermost symbol containing this line
			var body_name: ?[]const u8 = null;
			var body_start: usize = 0;
			var body_end: usize = 0;
			var body_lines: ?[]ContextLine = null;
			if (include_body) blk: {
				const matched_line_1indexed = line_num + 1;
				const sql: [:0]const u8 =
					"SELECT symbol_name, start_line, end_line FROM symbols " ++
					"WHERE file_path = ?1 AND start_line <= ?2 AND end_line >= ?2 " ++
					"ORDER BY (end_line - start_line) ASC LIMIT 1;\x00";
				var stmt: ?*storage.sqlite.sqlite3_stmt = null;
				if (storage.sqlite.sqlite3_prepare_v2(db, sql, -1, &stmt, null) != storage.sqlite.SQLITE_OK) break :blk;
				defer _ = storage.sqlite.sqlite3_finalize(stmt.?);

				_ = storage.sqlite.sqlite3_bind_text(stmt.?, 1, rel_path.ptr, @intCast(rel_path.len), null);
				_ = storage.sqlite.sqlite3_bind_int64(stmt.?, 2, @intCast(matched_line_1indexed));

				if (storage.sqlite.sqlite3_step(stmt.?) == storage.sqlite.SQLITE_ROW) {
					const name_ptr = storage.sqlite.sqlite3_column_text(stmt.?, 0) orelse break :blk;
					const name_len: usize = @intCast(storage.sqlite.sqlite3_column_bytes(stmt.?, 0));
					body_name = try allocator.dupe(u8, name_ptr[0..name_len]);
					body_start = @intCast(storage.sqlite.sqlite3_column_int64(stmt.?, 1));
					body_end = @intCast(storage.sqlite.sqlite3_column_int64(stmt.?, 2));

					// Build body_lines from file source (0-indexed: body_start-1 .. body_end)
					var bl_list = @as(std.ArrayListUnmanaged(ContextLine), .empty);
					errdefer {
						for (bl_list.items) |ctx| allocator.free(ctx.content);
						bl_list.deinit(allocator);
					}
					const bl_start = body_start - 1; // convert to 0-indexed
					const bl_end = @min(body_end, lines.len);
					for (bl_start..bl_end) |li| {
						if (li >= lines.len or li >= hashes.len) break;
						const content_dupe = try allocator.dupe(u8, lines[li]);
						errdefer allocator.free(content_dupe);
						try bl_list.append(allocator, .{
							.line = li + 1, // 1-indexed
							.hash = hashes[li],
							.content = content_dupe,
							.is_match = li == line_num,
						});
					}
					body_lines = try bl_list.toOwnedSlice(allocator);
				}
			}

			try results.append(allocator, .{
				.file = rel_path,
				.line = line_num + 1, // 1-indexed
				.hash = hashes[line_num],
				.match_text = match_text,
				.context = ctx_owned,
				.body_name = body_name,
				.body_start = body_start,
				.body_end = body_end,
				.body_lines = body_lines,
			});
			match_count += 1;

			offset = m.end;
			if (offset == m.start) offset += 1;
		}
	}

	// Output results
	switch (format) {
		.json => {
			try writer.writeAll("{\"total_matches\":");
			try writer.print("{d}", .{results.items.len});
			try writer.writeAll(",\"showing\":");
			try writer.print("{d}", .{results.items.len});
			try writer.writeAll(",\"results\":[");
			for (results.items, 0..) |r, ri| {
				if (ri > 0) try writer.writeAll(",");
				try writer.writeAll("{\"file\":");
				try writeJsonString(r.file, writer);
				try writer.print(",\"line\":{d},\"hash\":\"{s}\",\"match\":", .{ r.line, r.hash });
				try writeJsonString(r.match_text, writer);
				if (r.context.len > 0) {
					try writer.writeAll(",\"context\":[");
					for (r.context, 0..) |ctx, ci| {
						if (ci > 0) try writer.writeAll(",");
						try writer.writeAll("{\"line\":");
						try writer.print("{d}", .{ctx.line});
						try writer.print(",\"hash\":\"{s}\",\"content\":", .{ctx.hash});
						try writeJsonString(ctx.content, writer);
						if (ctx.is_match) {
							try writer.writeAll(",\"is_match\":true");
						}
						try writer.writeAll("}");
					}
					try writer.writeAll("]");
				}
				if (r.body_name) |bname| {
					try writer.writeAll(",\"body\":{\"symbol\":");
					try writeJsonString(bname, writer);
					try writer.print(",\"start_line\":{d},\"end_line\":{d},\"lines\":[", .{ r.body_start, r.body_end });
					if (r.body_lines) |bl| {
						for (bl, 0..) |ctx, bi| {
							if (bi > 0) try writer.writeAll(",");
							try writer.writeAll("{\"line\":");
							try writer.print("{d}", .{ctx.line});
							try writer.print(",\"hash\":\"{s}\",\"content\":", .{ctx.hash});
							try writeJsonString(ctx.content, writer);
							if (ctx.is_match) {
								try writer.writeAll(",\"is_match\":true");
							}
							try writer.writeAll("}");
						}
					}
					try writer.writeAll("]}");
				}
				try writer.writeAll("}");
			}
			try writer.writeAll("]}\n");
		},
		.human => {
			if (results.items.len == 0) {
				try writer.writeAll("No regex matches found.\n");
				return;
			}
			for (results.items) |r| {
				if (r.body_name) |bname| {
					try writer.print("{s}:{d}:{s}  (in {s}, lines {d}-{d})\n", .{ r.file, r.line, r.hash, bname, r.body_start, r.body_end });
					if (r.body_lines) |bl| {
						for (bl) |ctx| {
							const prefix: []const u8 = if (ctx.is_match) "> " else "  ";
							try writer.print("{s}{d}:{s}|{s}\n", .{ prefix, ctx.line, ctx.hash, ctx.content });
						}
					}
				} else {
					try writer.print("{s}:{d}:{s}\n", .{ r.file, r.line, r.hash });
					if (r.context.len > 0) {
						for (r.context) |ctx| {
							const prefix: []const u8 = if (ctx.is_match) "> " else "  ";
							try writer.print("{s}{d}:{s}|{s}\n", .{ prefix, ctx.line, ctx.hash, ctx.content });
						}
					}
				}
			}
		},
	}
}

// writeJsonString is defined earlier in this file (takes s, writer)

test "watcher schema failure preserves an existing index instead of recreating it" {
	const allocator = std.testing.allocator;
	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();
	const root = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), ".", allocator);
	defer allocator.free(root);
	const path = try std.fs.path.join(allocator, &.{ root, "index.sqlite3" });
	defer allocator.free(path);
	const schema = storage.Schema{ .embedding_dim = 2, .embedding_model = "fixture-model" };
	{
		const db = try storage.openFileWithVec(allocator, path);
		defer storage.close(db);
		var initialized = try storage.initSchema(allocator, db, schema);
		defer initialized.deinit(allocator);
		try std.testing.expectEqual(@as(c_int, storage.sqlite.SQLITE_OK), storage.sqlite.sqlite3_exec(
			db,
			"INSERT INTO symbols(lang, file_path, start_line, end_line, symbol_name) " ++
				"VALUES ('zig', 'src/preserved.zig', 1, 1, 'preserved'); " ++
				"INSERT INTO indexed_files(file_path, mtime_ns, size, indexed_at) " ++
				"VALUES ('src/preserved.zig', 1, 2, 3); " ++
				"DROP INDEX idx_symbols_unique; " ++
				"CREATE TABLE idx_symbols_unique(value INTEGER);",
			null,
			null,
			null,
		));
		try storage.insertEmbedding(db, allocator, 1, &.{ 0.25, 0.75 });
	}

	if (openWatcherDatabase(allocator, path, schema, null)) |opened| {
		var unexpected = opened;
		defer unexpected.deinit(allocator);
		try std.testing.expectEqual(@as(i64, 1), try storage.countRows(unexpected.db, allocator, "symbols"));
		return error.TestExpectedSchemaFailure;
	} else |err| {
		try std.testing.expect(err == error.SqlError);
	}

	const retained = try storage.openFileWithVec(allocator, path);
	defer storage.close(retained);
	for ([_][]const u8{ "symbols", "embeddings", "indexed_files" }) |table| {
		try std.testing.expectEqual(@as(i64, 1), try storage.countRows(retained, allocator, table));
	}
}

test "watcher database initialization accepts valid existing and missing indexes" {
	const allocator = std.testing.allocator;
	for ([_]bool{ true, false }) |already_exists| {
		var tmp = std.testing.tmpDir(.{});
		defer tmp.cleanup();
		const root = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), ".", allocator);
		defer allocator.free(root);
		const path = try std.fs.path.join(allocator, &.{ root, "index.sqlite3" });
		defer allocator.free(path);
		const schema = storage.Schema{ .embedding_dim = 2, .embedding_model = "fixture-model" };
		if (already_exists) {
			const db = try storage.openFileWithVec(allocator, path);
			defer storage.close(db);
			var initialized = try storage.initSchema(allocator, db, schema);
			defer initialized.deinit(allocator);
			try std.testing.expectEqual(@as(c_int, storage.sqlite.SQLITE_OK), storage.sqlite.sqlite3_exec(
				db,
				"INSERT INTO symbols(lang, file_path, start_line, end_line, symbol_name) " ++
					"VALUES ('zig', 'src/preserved.zig', 1, 1, 'preserved');",
				null,
				null,
				null,
			));
		}
		var opened = try openWatcherDatabase(allocator, path, schema, null);
		defer opened.deinit(allocator);
		try std.testing.expectEqual(@as(i64, if (already_exists) 1 else 0), try storage.countRows(opened.db, allocator, "symbols"));
		try std.testing.expect(!opened.schema.embedding_model_mismatch);
		try std.testing.expect(!opened.schema.embedding_dim_mismatch);
	}
}

// ── Test mocks for detectEmbeddingServer ─────────────────────────────────────

const OpenAIFallbackMock = struct {
	ollama_probes: usize = 0,
	health_probes: usize = 0,
	fn send(ctx: *anyopaque, allocator: std.mem.Allocator, req: embedding_http.HttpRequest) !embedding_http.HttpResponse {
		const self: *OpenAIFallbackMock = @ptrCast(@alignCast(ctx));
		if (std.mem.endsWith(u8, req.url, "/api/tags")) self.ollama_probes += 1;
		if (std.mem.endsWith(u8, req.url, "/health")) {
			self.health_probes += 1;
			return .{ .status = 200, .body = try allocator.dupe(u8, "{\"status\":\"healthy\",\"default_model\":\"test-model-mlx\"}") };
		}
		if (std.mem.endsWith(u8, req.url, "/v1/models")) {
			return .{ .status = 200, .body = try allocator.dupe(u8, "{\"data\":[]}") };
		}
		return error.ConnectionRefused;
	}
	fn transport(self: *OpenAIFallbackMock) embedding_http.Transport {
		return .{ .ctx = self, .send = send };
	}
};

const AllFailMock = struct {
    fn send(_: *anyopaque, _: std.mem.Allocator, _: embedding_http.HttpRequest) !embedding_http.HttpResponse {
        return error.ConnectionRefused;
    }
    fn transport(self: *AllFailMock) embedding_http.Transport {
        return .{ .ctx = self, .send = send };
    }
};

test "detectEmbeddingServer finds Ollama" {
    const allocator = std.testing.allocator;
    var mock = embedding_http.MockTransportCtx{
        .tags_body =
            \\{"models":[{"name":"bge-large:latest"}]}
        ,
        .ps_body =
            \\{"models":[]}
        ,
    };
    const result = detectEmbeddingServer(
        allocator,
        mock.transport(),
        "http://localhost:11434",
		.ollama,
        "bge-large",
        null,
    );
    try std.testing.expect(result != null);
    try std.testing.expectEqualStrings("http://localhost:11434", result.?.url);
    try std.testing.expectEqual(embedding_http.ApiDialect.ollama, result.?.dialect);
    try std.testing.expect(result.?.model_available);
}

test "detectEmbeddingServer finds oMLX when Ollama unavailable" {
    const allocator = std.testing.allocator;
    var mock = OpenAIFallbackMock{};
    const result = detectEmbeddingServer(
        allocator,
        mock.transport(),
        "http://localhost:11434",
		.ollama,
        "bge-large",
        null,
    );
    try std.testing.expect(result != null);
    try std.testing.expectEqualStrings("http://localhost:8000", result.?.url);
    try std.testing.expectEqual(embedding_http.ApiDialect.openai, result.?.dialect);
    try std.testing.expect(!result.?.model_available); // can't verify auth via /health
    try std.testing.expect(result.?.default_model != null);
    try std.testing.expectEqualStrings("test-model-mlx", result.?.default_model.?);
    allocator.free(result.?.default_model.?);
}

test "an explicitly configured provider never falls back to another host" {
	var mock = OpenAIFallbackMock{};
	const result = detectEmbeddingServerWithFallback(std.testing.allocator, mock.transport(), "http://provider.invalid:11434", .ollama, "test-model", null, false);
	try std.testing.expect(result == null);
	try std.testing.expectEqual(@as(usize, 1), mock.ollama_probes);
	try std.testing.expectEqual(@as(usize, 0), mock.health_probes);
}

test "detectEmbeddingServer respects the configured OpenAI-compatible URL" {
	const allocator = std.testing.allocator;
	var mock = OpenAIFallbackMock{};
	const result = detectEmbeddingServer(
		allocator,
		mock.transport(),
		"http://localhost:19000",
		.openai,
		"test-model-mlx",
		null,
	) orelse return error.TestUnexpectedResult;
	defer if (result.default_model) |name| allocator.free(name);
	try std.testing.expectEqualStrings("http://localhost:19000", result.url);
	try std.testing.expectEqual(embedding_http.ApiDialect.openai, result.dialect);
	try std.testing.expectEqual(@as(usize, 0), mock.ollama_probes);
}

test "detectEmbeddingServer returns null when nothing available" {
    const allocator = std.testing.allocator;
    var mock = AllFailMock{};
    const result = detectEmbeddingServer(
        allocator,
        mock.transport(),
        "http://localhost:11434",
		.ollama,
        "bge-large",
        null,
    );
    try std.testing.expect(result == null);
}

test "detectEmbeddingServer Ollama up but model missing" {
    const allocator = std.testing.allocator;
    var mock = embedding_http.MockTransportCtx{
        .tags_body =
            \\{"models":[{"name":"llama3:latest"}]}
        ,
        .ps_body =
            \\{"models":[]}
        ,
    };
    const result = detectEmbeddingServer(
        allocator,
        mock.transport(),
        "http://localhost:11434",
		.ollama,
        "bge-large",
        null,
    );
    try std.testing.expect(result != null);
    try std.testing.expectEqualStrings("http://localhost:11434", result.?.url);
    try std.testing.expect(!result.?.model_available);
}

test "validateEmbeddingModel probes an installed Ollama model and returns its dimension" {
	const allocator = std.testing.allocator;
	const tags_body = try std.fmt.allocPrint(
		allocator,
		\\{{"models":[{{"name":"{s}"}}]}}
		,
		.{embedding_model_recommendation.name},
	);
	defer allocator.free(tags_body);
	var mock = embedding_http.MockTransportCtx{
		.tags_body = tags_body,
		.ps_body =
			\\{"models":[]}
		,
	};

	const dimension = try validateEmbeddingModel(
		allocator,
		mock.transport(),
		"http://localhost:11434",
		embedding_model_recommendation.name,
		.ollama,
		null,
	);

	try std.testing.expectEqual(@as(usize, 2), dimension);
	try std.testing.expectEqual(@as(usize, 1), mock.embed_count);
}

test "detected provider defaults are saved globally without copying them into new projects" {
	const allocator = std.testing.allocator;
	const io = io_singleton.getOrInit();
	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();
	try tmp.dir.createDirPath(io, "project/.codescan");
	try tmp.dir.createDirPath(io, "xdg");
	try tmp.dir.writeFile(io, .{ .sub_path = "project/.codescan/config.ini", .data = "top=7\n" });
	const root = try tmp.dir.realPathFileAlloc(io, "project", allocator);
	defer allocator.free(root);
	const xdg = try tmp.dir.realPathFileAlloc(io, "xdg", allocator);
	defer allocator.free(xdg);
	var env = std.process.Environ.Map.init(allocator);
	defer env.deinit();
	try env.put("XDG_CONFIG_HOME", xdg);
	const previous = io_singleton.getEnvMap();
	io_singleton.setEnvMap(&env);
	defer io_singleton.setEnvMap(previous);
	try writeDetectedConfig(allocator, root, "http://provider:8000", .openai, "test-model", 2);
	const project = try tmp.dir.readFileAlloc(io, "project/.codescan/config.ini", allocator, .limited(4096));
	defer allocator.free(project);
	try std.testing.expectEqualStrings("top=7\n", project);
	const path = (try config.globalPath(allocator)).?;
	defer allocator.free(path);
	var saved = try config.loadFromPath(allocator, path);
	defer saved.deinit(allocator);
	try std.testing.expectEqualStrings("http://provider:8000", saved.embedding_url.?);
	try std.testing.expectEqualStrings("test-model", saved.embedding_model.?);
	try std.testing.expectEqual(@as(?usize, 2), saved.embedding_dim);
}

test "explicit project provider choices do not change shared defaults" {
	const allocator = std.testing.allocator;
	const io = io_singleton.getOrInit();
	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();
	try tmp.dir.createDirPath(io, "project/.codescan");
	try tmp.dir.createDirPath(io, "xdg/codescan");
	try tmp.dir.writeFile(io, .{ .sub_path = "project/.codescan/config.ini", .data = "embedding_url=http://project:11434\ntop=7\n" });
	const shared = "embedding_url=http://shared:11434\nembedding_model=shared-model\n";
	try tmp.dir.writeFile(io, .{ .sub_path = "xdg/codescan/config.ini", .data = shared });
	const root = try tmp.dir.realPathFileAlloc(io, "project", allocator);
	defer allocator.free(root);
	const xdg = try tmp.dir.realPathFileAlloc(io, "xdg", allocator);
	defer allocator.free(xdg);
	var env = std.process.Environ.Map.init(allocator);
	defer env.deinit();
	try env.put("XDG_CONFIG_HOME", xdg);
	const previous = io_singleton.getEnvMap();
	io_singleton.setEnvMap(&env);
	defer io_singleton.setEnvMap(previous);
	try writeDetectedConfig(allocator, root, "http://project:8000", .openai, "project-model", 2);
	const after = try tmp.dir.readFileAlloc(io, "xdg/codescan/config.ini", allocator, .limited(4096));
	defer allocator.free(after);
	try std.testing.expectEqualStrings(shared, after);
	const project_path = try configPath(allocator, root);
	defer allocator.free(project_path);
	var project = try config.loadFromPath(allocator, project_path);
	defer project.deinit(allocator);
	try std.testing.expectEqualStrings("http://project:8000", project.embedding_url.?);
	try std.testing.expectEqualStrings("project-model", project.embedding_model.?);
}

test "validateEmbeddingModel supports authenticated OpenAI-compatible providers" {
	const allocator = std.testing.allocator;
	var mock = embedding_http.MockTransportCtx{
		.tags_body = "{}",
		.ps_body = "{}",
	};

	const dimension = try validateEmbeddingModel(
		allocator,
		mock.transport(),
		"http://localhost:8000",
		"jinaai/jina-code-embeddings-1.5b-mlx",
		.openai,
		"Bearer local-key",
	);

	try std.testing.expectEqual(@as(usize, 2), dimension);
	try std.testing.expect(mock.auth_header_sent);
}

test "incompatible Ollama model is rejected before config access" {
	const allocator = std.testing.allocator;
	var mock = embedding_http.MockTransportCtx{
		.tags_body =
			\\{"models":[{"name":"llama3:latest"}]}
		,
		.ps_body =
			\\{"models":[]}
		,
		.status_override = 400,
	};

	try std.testing.expectError(
		error.IncompatibleEmbeddingModel,
		configureEmbeddingModel(
			allocator,
			mock.transport(),
			"http://localhost:11434",
			"/this/config/root/must/not/be/accessed",
			"llama3:latest",
			.ollama,
			null,
		),
	);
	try std.testing.expectEqual(@as(usize, 1), mock.embed_count);
}

test "embedding model choice defaults only to an installed recommendation" {
	const recommended = embedding_model_recommendation.name;

	try std.testing.expectEqualDeep(
		ModelChoice{ .model = recommended },
		parseEmbeddingModelChoice("  \n", recommended, true),
	);
	try std.testing.expectEqual(
		ModelChoice.retry,
		parseEmbeddingModelChoice("\n", recommended, false),
	);
	try std.testing.expectEqual(
		ModelChoice.cancel,
		parseEmbeddingModelChoice("q\n", recommended, true),
	);
	try std.testing.expectEqualDeep(
		ModelChoice{ .model = "nomic-embed-text:latest" },
		parseEmbeddingModelChoice(" nomic-embed-text:latest \n", recommended, false),
	);
}

test "interactive line returns at newline without waiting for EOF or a full buffer" {
	const FailingStream = struct {
		fn stream(
			_: *std.Io.Reader,
			_: *std.Io.Writer,
			_: std.Io.Limit,
		) std.Io.Reader.StreamError!usize {
			return error.ReadFailed;
		}
	};
	var buffer: [16]u8 = undefined;
	@memcpy(buffer[0..2], "y\n");
	var reader: std.Io.Reader = .{
		.vtable = &.{ .stream = FailingStream.stream },
		.buffer = &buffer,
		.seek = 0,
		.end = 2,
	};

	const line = try readInteractiveLine(&reader);

	try std.testing.expectEqualStrings("y", line.?);
}

test "yes/no response honors the displayed default and explicit answer" {
	const cases = [_]struct {
		input: []const u8,
		default: bool,
		expected: bool,
	}{
		.{ .input = "", .default = true, .expected = true },
		.{ .input = "", .default = false, .expected = false },
		.{ .input = "yes", .default = false, .expected = true },
		.{ .input = "Y", .default = false, .expected = true },
		.{ .input = "no", .default = true, .expected = false },
		.{ .input = "N", .default = true, .expected = false },
	};
	for (cases) |case| {
		try std.testing.expectEqual(
			case.expected,
			parseYesNoResponse(case.input, case.default),
		);
	}
}

test "Ollama model prompt renders the global recommendation and setup guide" {
	const allocator = std.testing.allocator;
	const prompt = try renderOllamaModelChoicePrompt(allocator, false);
	defer allocator.free(prompt);

	try std.testing.expect(std.mem.indexOf(
		u8,
		prompt,
		embedding_model_recommendation.name,
	) != null);
	try std.testing.expect(std.mem.indexOf(
		u8,
		prompt,
		embedding_model_recommendation.setup_guide,
	) != null);
}

test "findRepoRoot finds nearest .codescan ancestor" {
	const allocator = std.testing.allocator;
	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();

	try tmp.dir.createDirPath(io_singleton.getOrInit(), "repo/.git");
	try tmp.dir.createDirPath(io_singleton.getOrInit(), "repo/.codescan");
	try tmp.dir.createDirPath(io_singleton.getOrInit(), "repo/sub/dir");

	const start = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "repo/sub/dir", allocator);
	defer allocator.free(start);

	const expected = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "repo", allocator);
	defer allocator.free(expected);

	const root = try findRepoRoot(allocator, start);
	defer if (root) |path| allocator.free(path);

	try std.testing.expect(root != null);
	try std.testing.expectEqualStrings(expected, root.?);
}

test "findRepoRoot does not cross nearest git repository boundary" {
	const allocator = std.testing.allocator;
	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();

	try tmp.dir.createDirPath(io_singleton.getOrInit(), "workspace/.codescan");
	try tmp.dir.createDirPath(io_singleton.getOrInit(), "workspace/repo/.git");
	try tmp.dir.createDirPath(io_singleton.getOrInit(), "workspace/repo/sub/dir");

	const start = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "workspace/repo/sub/dir", allocator);
	defer allocator.free(start);

	const root = try findRepoRoot(allocator, start);
	defer if (root) |path| allocator.free(path);

	try std.testing.expect(root == null);

	const info = try findRepoRootInfo(allocator, start);
	if (info) |found| {
		allocator.free(found.project_root);
		allocator.free(found.codescan_dir);
	}
	try std.testing.expect(info == null);
}

test "findRepoRoot accepts a linked-worktree git file" {
	const allocator = std.testing.allocator;
	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();

	try tmp.dir.createDirPath(io_singleton.getOrInit(), "repo/.codescan");
	try tmp.dir.createDirPath(io_singleton.getOrInit(), "repo/sub");
	const git_file = try tmp.dir.createFile(io_singleton.getOrInit(), "repo/.git", .{});
	git_file.close(io_singleton.getOrInit());

	const start = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "repo/sub", allocator);
	defer allocator.free(start);
	const expected = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "repo", allocator);
	defer allocator.free(expected);

	const root = try findRepoRoot(allocator, start);
	defer if (root) |path| allocator.free(path);

	try std.testing.expect(root != null);
	try std.testing.expectEqualStrings(expected, root.?);
}

test "findRepoRoot accepts a jj repository marker" {
	const allocator = std.testing.allocator;
	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();

	try tmp.dir.createDirPath(io_singleton.getOrInit(), "repo/.jj");
	try tmp.dir.createDirPath(io_singleton.getOrInit(), "repo/.codescan");
	try tmp.dir.createDirPath(io_singleton.getOrInit(), "repo/sub");

	const start = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "repo/sub", allocator);
	defer allocator.free(start);

	const root = try findRepoRoot(allocator, start);
	defer if (root) |path| allocator.free(path);

	try std.testing.expect(root != null);
}

test "findRepoRootUntil ignores codescan state without an adjacent VCS marker" {
	const allocator = std.testing.allocator;
	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();

	try tmp.dir.createDirPath(io_singleton.getOrInit(), "workspace/.codescan");
	try tmp.dir.createDirPath(io_singleton.getOrInit(), "workspace/sub");

	const start = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "workspace/sub", allocator);
	defer allocator.free(start);
	const stop_at = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "workspace", allocator);
	defer allocator.free(stop_at);

	const root = try findRepoRootUntil(allocator, start, stop_at);
	defer if (root) |path| allocator.free(path);

	try std.testing.expect(root == null);
}

test "findRepoRoot returns null when missing" {
	const allocator = std.testing.allocator;
	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();

	try tmp.dir.createDirPath(io_singleton.getOrInit(), "repo/sub/dir");

	const start = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "repo/sub/dir", allocator);
	defer allocator.free(start);

	const stop_at = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "repo", allocator);
	defer allocator.free(stop_at);

	const root = try findRepoRootUntil(allocator, start, stop_at);
	defer if (root) |path| allocator.free(path);

	try std.testing.expect(root == null);
}

test "shouldShowProgress requires tty and human output" {
    try std.testing.expect(shouldShowProgress(true, .human, false));
    try std.testing.expect(!shouldShowProgress(false, .human, false));
    try std.testing.expect(!shouldShowProgress(true, .json, false));
    try std.testing.expect(!shouldShowProgress(true, .human, true));
}

test "help topic search returns focused usage" {
    const text = usageForTopic("search");
    try std.testing.expect(std.mem.indexOf(u8, text, "Usage: codescan search") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "Usage: codescan index") == null);
}

test "help topic unknown falls back to global usage" {
    const text = usageForTopic("does-not-exist");
    try std.testing.expectEqualStrings(usage, text);
}

test "json envelope search request converts to argv" {
    const allocator = std.testing.allocator;
    const payload = "{\"action\":\"search\",\"query\":\"checksum\",\"root\":\"/repo\",\"top\":7,\"scope\":\"docs\",\"mode\":\"hybrid\",\"min_score\":0.25}";
    var built = try parseJsonEnvelopeArgs(allocator, payload, "codescan");
    defer built.deinit(allocator);

    try std.testing.expectEqual(@as(usize, 14), built.args.len);
    try std.testing.expectEqualStrings("codescan", built.args[0]);
    try std.testing.expectEqualStrings("search", built.args[1]);
    try std.testing.expectEqualStrings("checksum", built.args[2]);
    try std.testing.expectEqualStrings("--root", built.args[3]);
    try std.testing.expectEqualStrings("/repo", built.args[4]);
    try std.testing.expectEqualStrings("--top", built.args[5]);
    try std.testing.expectEqualStrings("7", built.args[6]);
    try std.testing.expectEqualStrings("--scope", built.args[7]);
    try std.testing.expectEqualStrings("docs", built.args[8]);
    try std.testing.expectEqualStrings("--mode", built.args[9]);
    try std.testing.expectEqualStrings("hybrid", built.args[10]);
    try std.testing.expectEqualStrings("--min-score", built.args[11]);
    const min_score = try std.fmt.parseFloat(f32, built.args[12]);
    try std.testing.expectApproxEqAbs(@as(f32, 0.25), min_score, 0.0001);
    try std.testing.expectEqualStrings("--json", built.args[13]);
}

test "json envelope status request converts to argv" {
    const allocator = std.testing.allocator;
    const payload = "{\"action\":\"status\",\"root\":\"/repo\"}";
    var built = try parseJsonEnvelopeArgs(allocator, payload, "codescan");
    defer built.deinit(allocator);

    try std.testing.expectEqual(@as(usize, 5), built.args.len);
    try std.testing.expectEqualStrings("codescan", built.args[0]);
    try std.testing.expectEqualStrings("status", built.args[1]);
    try std.testing.expectEqualStrings("--root", built.args[2]);
    try std.testing.expectEqualStrings("/repo", built.args[3]);
    try std.testing.expectEqualStrings("--json", built.args[4]);
}

test "json envelope requires action" {
    const allocator = std.testing.allocator;
    const payload = "{\"query\":\"checksum\"}";
    try std.testing.expectError(error.InvalidJsonEnvelope, parseJsonEnvelopeArgs(allocator, payload, "codescan"));
}

test "buildSearchFilters defaults to code languages and excludes docs" {
	const allocator = std.testing.allocator;
	const db = try storage.openMemoryWithVec(allocator);
	defer storage.close(db);

	_ = try storage.initSchema(allocator, db, .{ .embedding_dim = 2 });

	var sym1 = model.Symbol{
		.language = try allocator.dupe(u8, "zig"),
		.file_path = try allocator.dupe(u8, "src/a.zig"),
		.name = try allocator.dupe(u8, "a"),
		.signature = try allocator.dupe(u8, "fn a() void"),
		.doc_comment = null,
		.start_line = 1,
		.end_line = 1,
	};
	defer sym1.deinit(allocator);
	var sym2 = model.Symbol{
		.language = try allocator.dupe(u8, "zig"),
		.file_path = try allocator.dupe(u8, "src/b.zig"),
		.name = try allocator.dupe(u8, "b"),
		.signature = try allocator.dupe(u8, "fn b() void"),
		.doc_comment = null,
		.start_line = 1,
		.end_line = 1,
	};
	defer sym2.deinit(allocator);
	var sym3 = model.Symbol{
		.language = try allocator.dupe(u8, "markdown"),
		.file_path = try allocator.dupe(u8, "README.md"),
		.name = try allocator.dupe(u8, "Title"),
		.signature = try allocator.dupe(u8, "Intro"),
		.doc_comment = null,
		.start_line = 1,
		.end_line = 1,
	};
	defer sym3.deinit(allocator);

	_ = try storage.insertSymbol(db, sym1);
	_ = try storage.insertSymbol(db, sym2);
	_ = try storage.insertSymbol(db, sym3);

	const args = [_][]const u8{ "codescan", "search", "query" };
	var parsed = try cli.parse(std.testing.allocator, &args);
	defer parsed.deinit(std.testing.allocator);
	var cfg = config.Config{};
	defer cfg.deinit(allocator);
	var settings = try resolveSettings(allocator, parsed, cfg, ".");
	defer settings.deinit(allocator);
	settings.include_docs = false;

	var filter_lists = try filters.buildSearchFilters(allocator, plugin.defaultRegistry(), .{
		.search_ext = settings.search_ext,
		.search_type = settings.search_type,
		.search_lang = settings.search_lang,
		.primary_lang = settings.primary_lang,
		.include_docs = settings.include_docs,
		.docs_only = settings.docs_only,
	});
	defer filter_lists.deinit(allocator);

	try std.testing.expect(listContains(filter_lists.langs.items, "zig"));
	try std.testing.expect(!listContains(filter_lists.langs.items, "markdown"));
}

test "buildSearchFilters includes docs when requested" {
	const allocator = std.testing.allocator;
	const db = try storage.openMemoryWithVec(allocator);
	defer storage.close(db);

	_ = try storage.initSchema(allocator, db, .{ .embedding_dim = 2 });

	var sym1 = model.Symbol{
		.language = try allocator.dupe(u8, "zig"),
		.file_path = try allocator.dupe(u8, "src/a.zig"),
		.name = try allocator.dupe(u8, "a"),
		.signature = try allocator.dupe(u8, "fn a() void"),
		.doc_comment = null,
		.start_line = 1,
		.end_line = 1,
	};
	defer sym1.deinit(allocator);
	var sym2 = model.Symbol{
		.language = try allocator.dupe(u8, "markdown"),
		.file_path = try allocator.dupe(u8, "README.md"),
		.name = try allocator.dupe(u8, "Title"),
		.signature = try allocator.dupe(u8, "Intro"),
		.doc_comment = null,
		.start_line = 1,
		.end_line = 1,
	};
	defer sym2.deinit(allocator);

	_ = try storage.insertSymbol(db, sym1);
	_ = try storage.insertSymbol(db, sym2);

	const args = [_][]const u8{ "codescan", "search", "query" };
	var parsed = try cli.parse(std.testing.allocator, &args);
	defer parsed.deinit(std.testing.allocator);
	var cfg = config.Config{};
	defer cfg.deinit(allocator);
	var settings = try resolveSettings(allocator, parsed, cfg, ".");
	defer settings.deinit(allocator);
	settings.include_docs = true;

	var filter_lists = try filters.buildSearchFilters(allocator, plugin.defaultRegistry(), .{
		.search_ext = settings.search_ext,
		.search_type = settings.search_type,
		.search_lang = settings.search_lang,
		.primary_lang = settings.primary_lang,
		.include_docs = settings.include_docs,
		.docs_only = settings.docs_only,
	});
	defer filter_lists.deinit(allocator);

	try std.testing.expect(listContains(filter_lists.langs.items, "zig"));
	try std.testing.expect(listContains(filter_lists.langs.items, "markdown"));
}

test "resolveSettings uses discovered repo root for db path" {
	const allocator = std.testing.allocator;
	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();

	try tmp.dir.createDirPath(io_singleton.getOrInit(), "repo/.git");
	try tmp.dir.createDirPath(io_singleton.getOrInit(), "repo/.codescan");
	try tmp.dir.createDirPath(io_singleton.getOrInit(), "repo/sub/dir");

	const start = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "repo/sub/dir", allocator);
	defer allocator.free(start);

	const root = try findRepoRoot(allocator, start);
	defer if (root) |path| allocator.free(path);

	try std.testing.expect(root != null);

	const args = [_][]const u8{ "codescan", "search", "checksum" };
	var parsed = try cli.parse(std.testing.allocator, &args);
	defer parsed.deinit(std.testing.allocator);

	var cfg = config.Config{};
	defer cfg.deinit(allocator);

	var settings = try resolveSettings(allocator, parsed, cfg, root.?);
	defer settings.deinit(allocator);

	const expected_db = try std.fs.path.join(allocator, &.{ root.?, ".codescan/index.sqlite3" });
	defer allocator.free(expected_db);

	try std.testing.expectEqualStrings(root.?, settings.root_path);
	try std.testing.expectEqualStrings(expected_db, settings.db_path);
}

test "resolveSettings defaults index_type to code and doc" {
	const allocator = std.testing.allocator;
	const args = [_][]const u8{ "codescan", "index" };
	var parsed = try cli.parse(std.testing.allocator, &args);
	defer parsed.deinit(std.testing.allocator);

	var cfg = config.Config{};
	defer cfg.deinit(allocator);

	var settings = try resolveSettings(allocator, parsed, cfg, ".");
	defer settings.deinit(allocator);
	try std.testing.expect(settings.index_type != null);
	try std.testing.expectEqualStrings("code,doc", settings.index_type.?);
}

fn listContains(list: []const []const u8, value: []const u8) bool {
	for (list) |item| {
		if (std.mem.eql(u8, item, value)) return true;
	}
	return false;
}

test "chain hash cascade detects stale content after edits" {
	const allocator = std.testing.allocator;

	// Validates the hash cascade that runReplaceLines relies on for staleness
	// detection. When a line changes, all subsequent chain hashes must differ,
	// causing runReplaceLines to reject the edit with a "stale hashlines" error.
	const original_content = "fn foo() void {\n    return 42;\n}\n";

	var tmp_dir = std.testing.tmpDir(.{});
	defer tmp_dir.cleanup();
	try tmp_dir.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "test.zig", .data = original_content });

	// --- Step 1: Compute hashes from original content (simulates indexer) ---
	var orig_lines = try extract_util.splitLines(allocator, original_content);
	defer orig_lines.deinit(allocator);

	const orig_hashes = try hashline.computeChainHashes(allocator, orig_lines.items);
	defer allocator.free(orig_hashes);

	// Store "from" and "to" hashline refs for lines 1-3
	const from_hash = orig_hashes[0]; // line 1
	const to_hash = orig_hashes[2]; // line 3

	// Verify hashes match original content
	try std.testing.expect(std.mem.eql(u8, &from_hash, &orig_hashes[0]));
	try std.testing.expect(std.mem.eql(u8, &to_hash, &orig_hashes[2]));

	// --- Step 2: Modify the file (simulates user editing between index and search) ---
	const modified_content = "fn foo() void {\n    return 99;\n}\n";
	try tmp_dir.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "test.zig", .data = modified_content });

	// --- Step 3: Re-read and compute hashes for current file content ---
	var mod_lines = try extract_util.splitLines(allocator, modified_content);
	defer mod_lines.deinit(allocator);

	const new_hashes = try hashline.computeChainHashes(allocator, mod_lines.items);
	defer allocator.free(new_hashes);

	// --- Step 4: Verify stale detection ---
	// Line 1 is unchanged — hash should still match
	try std.testing.expect(std.mem.eql(u8, &from_hash, &new_hashes[0]));

	// Line 2 was edited — its hash must differ (chain breaks here)
	try std.testing.expect(!std.mem.eql(u8, &orig_hashes[1], &new_hashes[1]));

	// Line 3 content unchanged but chain input differs — hash must differ (cascade)
	try std.testing.expect(!std.mem.eql(u8, &to_hash, &new_hashes[2]));
}

test "parseHashlineRef round-trips with computed hashes" {
	const allocator = std.testing.allocator;

	const source = "line one\nline two\nline three\n";
	var lines = try extract_util.splitLines(allocator, source);
	defer lines.deinit(allocator);

	const hashes = try hashline.computeChainHashes(allocator, lines.items);
	defer allocator.free(hashes);

	// Format as "2:<hash>" and parse back
	var buf: [16]u8 = undefined;
	const ref_str = try std.fmt.bufPrint(&buf, "2:{s}", .{@as([]const u8, &hashes[1])});
	const parsed_ref = try parseHashlineRef(ref_str);

	try std.testing.expectEqual(@as(usize, 2), parsed_ref.line);
	try std.testing.expectEqualStrings(&hashes[1], &parsed_ref.hash);
}

test "findNameCol locates symbol name column in source" {
	const source =
		\\const std = @import("std");
		\\pub fn writePid(allocator: std.mem.Allocator) !void {
		\\    const x = 42;
		\\}
	;
	// "pub fn writePid" — name starts at col 7 (0-indexed) on line 2
	// Line 2 starts after the first '\n' + 1
	const line2_start = std.mem.indexOfScalar(u8, source, '\n').? + 1;
	const col = findNameCol(source, line2_start, "writePid");
	try std.testing.expectEqual(@as(u32, 7), col);

	// Test with indented method
	const source2 =
		\\pub const Foo = struct {
		\\    pub fn bar(self: *Foo) void {}
		\\};
	;
	const line2_start2 = std.mem.indexOfScalar(u8, source2, '\n').? + 1;
	const col2 = findNameCol(source2, line2_start2, "bar");
	try std.testing.expectEqual(@as(u32, 11), col2);

	// Test fallback when name not found on line — should return 0
	const col3 = findNameCol(source, 0, "nonexistent");
	try std.testing.expectEqual(@as(u32, 0), col3);
}

test "findPatternPosition locates text in source" {
	const source =
		\\source_filename = "test.c"
		\\
		\\define i32 @main() {
		\\entry:
		\\  %0 = alloca i32
		\\  ret i32 0
		\\}
	;
	// @main is on line 2, col 11 ("define i32 " = 11 chars)
	const pos1 = findPatternPosition(source, "@main").?;
	try std.testing.expectEqual(@as(u32, 2), pos1.line);
	try std.testing.expectEqual(@as(u32, 11), pos1.col);

	// %0 is on line 4, col 2
	const pos2 = findPatternPosition(source, "%0").?;
	try std.testing.expectEqual(@as(u32, 4), pos2.line);
	try std.testing.expectEqual(@as(u32, 2), pos2.col);

	// entry is on line 3, col 0
	const pos3 = findPatternPosition(source, "entry").?;
	try std.testing.expectEqual(@as(u32, 3), pos3.line);
	try std.testing.expectEqual(@as(u32, 0), pos3.col);

	// Not found
	try std.testing.expect(findPatternPosition(source, "@nonexistent") == null);
}

test "findNameCol returns correct column even when byte_offset is mid-line" {
	// Simulates LLVM IR where function_header node starts mid-line
	// "define i32 @main() {\n..."
	//  ^byte 0    ^byte 11 = @main
	//        ^byte 7 = tree-sitter function_header start (at "i32")
	const source = "define i32 @main() {\nentry:\n  %needle = add i32 1, 2\n";

	// When byte_offset is mid-line (byte 7 = "i32 @main..."),
	// findNameCol must still return column 11 (from line start), not 4 (from byte_offset)
	const col = findNameCol(source, 7, "@main");
	try std.testing.expectEqual(@as(u32, 11), col);

	// When byte_offset IS the line start, should work normally
	const col2 = findNameCol(source, 0, "define");
	try std.testing.expectEqual(@as(u32, 0), col2);

	// Mid-line on second line: "  %needle" with byte_offset pointing to %
	const line3_start = std.mem.indexOf(u8, source, "  %needle").?;
	const col3 = findNameCol(source, line3_start + 2, "%needle"); // +2 points to '%'
	try std.testing.expectEqual(@as(u32, 2), col3); // column 2 from line start
}

test "runReadFile returns JSON with hashlines and version" {
	const allocator = std.testing.allocator;

	// Create a temp file with known content
	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();
	const content = "line one\nline two\nline three\n";
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "test.txt", .data = content });
	const abs_path = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "test.txt", allocator);
	defer allocator.free(abs_path);

	// Capture output using the Allocating writer pattern (same as MCP callTool)
	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();

	// Call runReadFile — full file, JSON format
	try runReadFile(allocator, abs_path, null, null, .json, &out.writer);
	const json_output = try out.toOwnedSlice();
	defer allocator.free(json_output);

	// Parse the JSON output
	var parsed = try std.json.parseFromSlice(std.json.Value, allocator, json_output, .{});
	defer parsed.deinit();
	const root = parsed.value.object;

	// Verify file path
	try std.testing.expectEqualStrings(abs_path, root.get("file").?.string);

	// Verify version is 3 chars
	const version = root.get("version").?.string;
	try std.testing.expectEqual(@as(usize, 3), version.len);

	// Verify total_lines (content has 4 lines: "line one", "line two", "line three", "")
	const total_lines = @as(usize, @intCast(root.get("total_lines").?.integer));
	try std.testing.expectEqual(@as(usize, 4), total_lines);

	// Verify from/to default to full file
	try std.testing.expectEqual(@as(i64, 1), root.get("from").?.integer);
	try std.testing.expectEqual(@as(i64, 4), root.get("to").?.integer);

	// Verify content contains hashline annotations (line_num:hash|content)
	const out_content = root.get("content").?.string;
	try std.testing.expect(std.mem.indexOf(u8, out_content, "line one") != null);
	try std.testing.expect(std.mem.indexOf(u8, out_content, "line two") != null);
	// Check hashline format: digit(s) colon 3-char-hash pipe
	// Line 1 should start with "1:xxx|"
	try std.testing.expect(out_content[0] == '1');
	try std.testing.expect(out_content[1] == ':');
	try std.testing.expect(out_content[5] == '|');
}

test "runReadFile partial read with from/to" {
	const allocator = std.testing.allocator;

	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();
	const content = "alpha\nbeta\ngamma\ndelta\nepsilon\n";
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "partial.txt", .data = content });
	const abs_path = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "partial.txt", allocator);
	defer allocator.free(abs_path);

	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();

	// Read lines 2-4 only
	try runReadFile(allocator, abs_path, 2, 4, .json, &out.writer);
	const json_output = try out.toOwnedSlice();
	defer allocator.free(json_output);

	var parsed = try std.json.parseFromSlice(std.json.Value, allocator, json_output, .{});
	defer parsed.deinit();
	const root = parsed.value.object;

	// total_lines should be the FULL file line count (6 lines: alpha, beta, gamma, delta, epsilon, "")
	const total_lines = @as(usize, @intCast(root.get("total_lines").?.integer));
	try std.testing.expectEqual(@as(usize, 6), total_lines);

	// from/to should reflect the request
	try std.testing.expectEqual(@as(i64, 2), root.get("from").?.integer);
	try std.testing.expectEqual(@as(i64, 4), root.get("to").?.integer);

	// Content should contain beta, gamma, delta but NOT alpha or epsilon
	const out_content = root.get("content").?.string;
	try std.testing.expect(std.mem.indexOf(u8, out_content, "beta") != null);
	try std.testing.expect(std.mem.indexOf(u8, out_content, "gamma") != null);
	try std.testing.expect(std.mem.indexOf(u8, out_content, "delta") != null);
	try std.testing.expect(std.mem.indexOf(u8, out_content, "alpha") == null);
	try std.testing.expect(std.mem.indexOf(u8, out_content, "epsilon") == null);

	// Version should still be based on the LAST line of the entire file
	const version = root.get("version").?.string;
	try std.testing.expectEqual(@as(usize, 3), version.len);
}

test "resolveProjectFilePath roots relative paths and preserves absolute paths" {
	const allocator = std.testing.allocator;
	const windows = @import("builtin").os.tag == .windows;
	const project = if (windows) "C:\\project" else "/project";
	const expected = if (windows) "C:\\project\\bin/tool" else "/project/bin/tool";
	const relative = try resolveProjectFilePath(allocator, project, "bin/tool");
	defer allocator.free(relative);
	try std.testing.expectEqualStrings(expected, relative);

	const absolute = try resolveProjectFilePath(allocator, "/ignored", expected);
	defer allocator.free(absolute);
	try std.testing.expectEqualStrings(expected, absolute);
}

test "delayed discovery progress uses an injected monotonic clock" {
	const allocator = std.testing.allocator;
	var now_ns: i96 = 0;
	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();
	var reporter = DiscoveryProgress.initForTest(&out.writer, &now_ns);

	now_ns = std.time.ns_per_s;
	reporter.observe(6);
	try std.testing.expectEqual(@as(usize, 0), out.writer.buffered().len);

	now_ns += 1;
	reporter.observe(7);
	reporter.observe(106);
	reporter.observe(107);
	reporter.finish();

	const rendered = try out.toOwnedSlice();
	defer allocator.free(rendered);
	try std.testing.expectEqualStrings(
		"\rJust a moment... scanning files: 7" ++
			"\rJust a moment... scanning files: 107" ++
			"\rJust a moment... scanning files: 107\n",
		rendered,
	);
}

test "runReplaceContent rejects stale version" {
	const allocator = std.testing.allocator;

	// Create a temp file with known content
	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();
	const content = "hello world\ngoodbye world\n";
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "test.txt", .data = content });
	const abs_path = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "test.txt", allocator);
	defer allocator.free(abs_path);

	// Compute the current version
	const current_version = (try hashline.computeFileVersion(allocator, content)).?;

	// Modify the file externally (simulates concurrent edit)
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "test.txt", .data = "modified content\n" });

	// Try to replace with the old version — should be rejected
	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();
	try runReplaceContent(allocator, abs_path, "modified", false, false, "replaced", &current_version, &out.writer);
	const output_text = try out.toOwnedSlice();
	defer allocator.free(output_text);

	try std.testing.expect(std.mem.indexOf(u8, output_text, "error: file modified since last read") != null);
}

test "runReplaceContent succeeds with correct version" {
	const allocator = std.testing.allocator;

	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();
	const content = "hello world\ngoodbye world\n";
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "test.txt", .data = content });
	const abs_path = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "test.txt", allocator);
	defer allocator.free(abs_path);

	// Compute the current version
	const current_version = (try hashline.computeFileVersion(allocator, content)).?;

	// Replace with the correct version — should succeed
	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();
	try runReplaceContent(allocator, abs_path, "hello", false, false, "hi", &current_version, &out.writer);
	const output_text = try out.toOwnedSlice();
	defer allocator.free(output_text);

	// Should contain success message, not error
	try std.testing.expect(std.mem.indexOf(u8, output_text, "Replaced 1 occurrence") != null);
	// Should contain a new version
	try std.testing.expect(std.mem.indexOf(u8, output_text, "version: ") != null);
	// Should contain diff output
	try std.testing.expect(std.mem.indexOf(u8, output_text, "--- a/") != null);
	try std.testing.expect(std.mem.indexOf(u8, output_text, "+++ b/") != null);
}

test "runReplaceContent errors when no version provided" {
	const allocator = std.testing.allocator;

	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();
	const content = "hello world\n";
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "test.txt", .data = content });
	const abs_path = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "test.txt", allocator);
	defer allocator.free(abs_path);

	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();
	try runReplaceContent(allocator, abs_path, "hello", false, false, "hi", null, &out.writer);
	const output_text = try out.toOwnedSlice();
	defer allocator.free(output_text);

	// Should contain error about missing version
	try std.testing.expect(std.mem.indexOf(u8, output_text, "error: --version is required") != null);
	// File should NOT have been modified
	const after = try tmp.dir.readFileAlloc(io_singleton.getOrInit(), "test.txt", allocator, .limited(8192));
	defer allocator.free(after);
	try std.testing.expectEqualStrings(content, after);
}

test "runReplaceContent treats a whole-file regex terminal suffix as one match" {
	const allocator = std.testing.allocator;
	const cases = .{
		.{ false, "Replaced 1 occurrence" },
		.{ true, "Replaced 1 occurrence" },
	};

	inline for (cases, 0..) |case, index| {
		var tmp = std.testing.tmpDir(.{});
		defer tmp.cleanup();
		const source = "first line\nsecond line\n";
		const file_name = comptime std.fmt.comptimePrint("whole-file-{d}.txt", .{index});
		try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = file_name, .data = source });
		const abs_path = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), file_name, allocator);
		defer allocator.free(abs_path);
		const version = (try hashline.computeFileVersion(allocator, source)).?;

		var out: std.Io.Writer.Allocating = .init(allocator);
		defer out.deinit();
		try runReplaceContent(allocator, abs_path, "(?s).*", true, case[0], "replacement\n", &version, &out.writer);
		const output_text = try out.toOwnedSlice();
		defer allocator.free(output_text);
		try std.testing.expect(std.mem.indexOf(u8, output_text, case[1]) != null);

		const after = try tmp.dir.readFileAlloc(io_singleton.getOrInit(), file_name, allocator, .limited(8192));
		defer allocator.free(after);
		try std.testing.expectEqualStrings("replacement", after);
	}
}

test "runReplaceContent retains the multi-match guard for ordinary regexes" {
	const allocator = std.testing.allocator;

	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();
	const source = "alpha alpha\n";
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "ordinary.txt", .data = source });
	const abs_path = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "ordinary.txt", allocator);
	defer allocator.free(abs_path);
	const version = (try hashline.computeFileVersion(allocator, source)).?;

	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();
	try runReplaceContent(allocator, abs_path, "alpha", true, false, "beta\n", &version, &out.writer);
	const output_text = try out.toOwnedSlice();
	defer allocator.free(output_text);
	try std.testing.expect(std.mem.indexOf(u8, output_text, "error: found 2 matches; use --all") != null);

	const after = try tmp.dir.readFileAlloc(io_singleton.getOrInit(), "ordinary.txt", allocator, .limited(8192));
	defer allocator.free(after);
	try std.testing.expectEqualStrings(source, after);
}

test "runReplaceSymbol rejects stale version" {
	const allocator = std.testing.allocator;

	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();
	const content = "pub fn hello() void {}\npub fn world() void {}\n";
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "test.zig", .data = content });
	const abs_path = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "test.zig", allocator);
	defer allocator.free(abs_path);

	// Compute version from original content
	const current_version = (try hashline.computeFileVersion(allocator, content)).?;

	// Modify the file externally (simulates concurrent edit)
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "test.zig", .data = "pub fn hello() void { return; }\npub fn world() void {}\n" });

	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();
	try runReplaceSymbol(allocator, abs_path, "hello", "pub fn hello() void { @panic(\"new\"); }\n", &current_version, &out.writer);
	const output_text = try out.toOwnedSlice();
	defer allocator.free(output_text);

	try std.testing.expect(std.mem.indexOf(u8, output_text, "error: file modified since last read") != null);
}

test "runReplaceSymbol succeeds with correct version and emits new version" {
	const allocator = std.testing.allocator;

	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();
	const content = "pub fn hello() void {}\npub fn world() void {}\n";
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "test.zig", .data = content });
	const abs_path = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "test.zig", allocator);
	defer allocator.free(abs_path);

	const current_version = (try hashline.computeFileVersion(allocator, content)).?;

	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();
	try runReplaceSymbol(allocator, abs_path, "hello", "pub fn hello() void { return; }\n", &current_version, &out.writer);
	const output_text = try out.toOwnedSlice();
	defer allocator.free(output_text);

	try std.testing.expect(std.mem.indexOf(u8, output_text, "Replaced hello") != null);
	try std.testing.expect(std.mem.indexOf(u8, output_text, "version: ") != null);
}

test "runReplaceSymbol errors when no version provided" {
	const allocator = std.testing.allocator;

	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();
	const content = "pub fn hello() void {}\npub fn world() void {}\n";
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "test.zig", .data = content });
	const abs_path = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "test.zig", allocator);
	defer allocator.free(abs_path);

	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();
	try runReplaceSymbol(allocator, abs_path, "hello", "pub fn hello() void { return; }\n", null, &out.writer);
	const output_text = try out.toOwnedSlice();
	defer allocator.free(output_text);

	// Should contain error about missing version
	try std.testing.expect(std.mem.indexOf(u8, output_text, "error: --version is required") != null);
	// File should NOT have been modified
	const after = try tmp.dir.readFileAlloc(io_singleton.getOrInit(), "test.zig", allocator, .limited(8192));
	defer allocator.free(after);
	try std.testing.expectEqualStrings(content, after);
}

test "runInsertAt rejects stale version" {
	const allocator = std.testing.allocator;

	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();
	const content = "line one\nline two\nline three\n";
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "test.txt", .data = content });
	const abs_path = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "test.txt", allocator);
	defer allocator.free(abs_path);

	// Compute version and hashline ref for line 2
	const current_version = (try hashline.computeFileVersion(allocator, content)).?;
	var lines_list = try extract_util.splitLines(allocator, content);
	defer lines_list.deinit(allocator);
	const all_hashes = try hashline.computeChainHashes(allocator, lines_list.items);
	defer allocator.free(all_hashes);
	const ref_str = try std.fmt.allocPrint(allocator, "2:{s}", .{&all_hashes[1]});
	defer allocator.free(ref_str);

	// Modify the file externally
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "test.txt", .data = "modified\nline two\nline three\n" });

	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();
	try runInsertAt(allocator, abs_path, ref_str, "inserted line\n", &current_version, &out.writer);
	const output_text = try out.toOwnedSlice();
	defer allocator.free(output_text);

	try std.testing.expect(std.mem.indexOf(u8, output_text, "error: file modified since last read") != null);
}

test "runReplaceLines rejects stale version" {
	const allocator = std.testing.allocator;

	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();
	const content = "line one\nline two\nline three\n";
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "test.txt", .data = content });
	const abs_path = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "test.txt", allocator);
	defer allocator.free(abs_path);

	const current_version = (try hashline.computeFileVersion(allocator, content)).?;
	var lines_list = try extract_util.splitLines(allocator, content);
	defer lines_list.deinit(allocator);
	const all_hashes = try hashline.computeChainHashes(allocator, lines_list.items);
	defer allocator.free(all_hashes);
	const from_str = try std.fmt.allocPrint(allocator, "1:{s}", .{&all_hashes[0]});
	defer allocator.free(from_str);
	const to_str = try std.fmt.allocPrint(allocator, "2:{s}", .{&all_hashes[1]});
	defer allocator.free(to_str);

	// Modify the file externally
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "test.txt", .data = "modified\nline two\nline three\n" });

	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();
	try runReplaceLines(allocator, abs_path, from_str, to_str, "replacement\n", &current_version, &out.writer);
	const output_text = try out.toOwnedSlice();
	defer allocator.free(output_text);

	try std.testing.expect(std.mem.indexOf(u8, output_text, "error: file modified since last read") != null);
}

test "runInsertAfter rejects stale version" {
	const allocator = std.testing.allocator;

	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();
	const content = "pub fn hello() void {}\npub fn world() void {}\n";
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "test.zig", .data = content });
	const abs_path = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "test.zig", allocator);
	defer allocator.free(abs_path);

	const current_version = (try hashline.computeFileVersion(allocator, content)).?;

	// Modify the file externally
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "test.zig", .data = "pub fn hello() void { return; }\npub fn world() void {}\n" });

	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();
	try runInsertAfter(allocator, abs_path, "hello", "// inserted\n", &current_version, &out.writer);
	const output_text = try out.toOwnedSlice();
	defer allocator.free(output_text);

	try std.testing.expect(std.mem.indexOf(u8, output_text, "error: file modified since last read") != null);
}

test "runInsertAfter finds a Lean definition by qualified namespace path" {
	const allocator = std.testing.allocator;

	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();
	const content =
		"namespace Randoml.Fixed\n" ++
		"def toIntTrunc (value : Nat) : Nat := value\n" ++
		"end Randoml.Fixed\n";
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "Fixed.lean", .data = content });
	const abs_path = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "Fixed.lean", allocator);
	defer allocator.free(abs_path);
	const version = (try hashline.computeFileVersion(allocator, content)).?;

	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();
	try runInsertAfter(allocator, abs_path, "Randoml.Fixed.toIntTrunc", "def inserted : Nat := 0", &version, &out.writer);
	const output_text = try out.toOwnedSlice();
	defer allocator.free(output_text);
	try std.testing.expect(std.mem.indexOf(u8, output_text, "Inserted after Randoml.Fixed.toIntTrunc") != null);

	const after = try tmp.dir.readFileAlloc(io_singleton.getOrInit(), "Fixed.lean", allocator, .limited(8192));
	defer allocator.free(after);
	try std.testing.expectEqualStrings(
		"namespace Randoml.Fixed\n" ++
			"def toIntTrunc (value : Nat) : Nat := value\n" ++
			"def inserted : Nat := 0\n" ++
			"end Randoml.Fixed\n",
		after,
	);
}

test "matchesNamePath accepts Lean dotted qualification as a classifier" {
	const cases = .{
		.{ "toIntTrunc", "Randoml.Fixed/toIntTrunc", "toIntTrunc", true },
		.{ "Randoml.Fixed/toIntTrunc", "Randoml.Fixed/toIntTrunc", "toIntTrunc", true },
		.{ "Randoml.Fixed.toIntTrunc", "Randoml.Fixed/toIntTrunc", "toIntTrunc", true },
		.{ "Fixed.toIntTrunc", "Randoml.Fixed/toIntTrunc", "toIntTrunc", true },
		.{ "Randoml.Fixed.Value.zero", "Randoml.Fixed/Value.zero", "Value.zero", true },
		.{ "Randoml.Fixed.missing", "Randoml.Fixed/toIntTrunc", "toIntTrunc", false },
		.{ "RandomlX.Fixed.toIntTrunc", "Randoml.Fixed/toIntTrunc", "toIntTrunc", false },
		.{ "Randoml.Fixed.toIntTrunc.extra", "Randoml.Fixed/toIntTrunc", "toIntTrunc", false },
	};

	inline for (cases) |case| {
		try std.testing.expectEqual(case[3], matchesNamePath(case[0], case[1], case[2]));
	}
}

test "runInsertBefore rejects stale version" {
	const allocator = std.testing.allocator;

	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();
	const content = "pub fn hello() void {}\npub fn world() void {}\n";
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "test.zig", .data = content });
	const abs_path = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "test.zig", allocator);
	defer allocator.free(abs_path);

	const current_version = (try hashline.computeFileVersion(allocator, content)).?;

	// Modify the file externally
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "test.zig", .data = "pub fn hello() void { return; }\npub fn world() void {}\n" });

	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();
	try runInsertBefore(allocator, abs_path, "hello", "// inserted\n", &current_version, &out.writer);
	const output_text = try out.toOwnedSlice();
	defer allocator.free(output_text);

	try std.testing.expect(std.mem.indexOf(u8, output_text, "error: file modified since last read") != null);
}

test "runCreateFile creates new file with version" {
	const allocator = std.testing.allocator;

	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();
	const abs_dir = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), ".", allocator);
	defer allocator.free(abs_dir);
	const abs_path = try std.fs.path.join(allocator, &[_][]const u8{ abs_dir, "newfile.txt" });
	defer allocator.free(abs_path);

	const body = "hello world\nline two\n";
	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();
	try runCreateFile(allocator, abs_path, body, &out.writer);
	const output_text = try out.toOwnedSlice();
	defer allocator.free(output_text);

	// Should report Created with line count and version
	try std.testing.expect(std.mem.indexOf(u8, output_text, "Created") != null);
	try std.testing.expect(std.mem.indexOf(u8, output_text, "2 lines") != null);
	try std.testing.expect(std.mem.indexOf(u8, output_text, "version:") != null);

	// File should actually exist with correct content
	const written = try tmp.dir.readFileAlloc(io_singleton.getOrInit(), "newfile.txt", allocator, .limited(1024 * 1024));
	defer allocator.free(written);
	try std.testing.expectEqualStrings(body, written);
}

test "runCreateFile errors on existing file" {
	const allocator = std.testing.allocator;

	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "existing.txt", .data = "existing content\n" });
	const abs_path = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "existing.txt", allocator);
	defer allocator.free(abs_path);

	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();
	try runCreateFile(allocator, abs_path, "new content\n", &out.writer);
	const output_text = try out.toOwnedSlice();
	defer allocator.free(output_text);

	// Should report error about file already existing
	try std.testing.expect(std.mem.indexOf(u8, output_text, "error: file already exists") != null);

	// Original file should be unchanged
	const content = try tmp.dir.readFileAlloc(io_singleton.getOrInit(), "existing.txt", allocator, .limited(1024 * 1024));
	defer allocator.free(content);
	try std.testing.expectEqualStrings("existing content\n", content);
}

test "runDestroyFile rejects stale version" {
	const allocator = std.testing.allocator;

	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "doomed.zig", .data = "original content\n" });
	const abs_path = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "doomed.zig", allocator);
	defer allocator.free(abs_path);

	// Compute the correct version of the original file
	const original_source = try readFileContents(allocator, abs_path);
	defer allocator.free(original_source);
	const correct_version = try hashline.computeFileVersion(allocator, original_source) orelse
		return error.SkipZigTest;
	_ = correct_version;

	// Now modify the file so the version is stale
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "doomed.zig", .data = "modified content\n" });

	// Try to destroy with the old (now stale) version
	const stale_version = "000"; // arbitrary wrong version
	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();
	try runDestroyFile(allocator, abs_path, stale_version, &out.writer);
	const output_text = try out.toOwnedSlice();
	defer allocator.free(output_text);

	// Should print a version mismatch error
	try std.testing.expect(std.mem.indexOf(u8, output_text, "error: file modified since last read") != null);

	// File should still exist (not deleted)
	tmp.dir.access(io_singleton.getOrInit(), "doomed.zig", .{}) catch {
		return error.FileShouldStillExist;
	};
}

test "runDestroyFile moves file to trash (file no longer accessible)" {
	const allocator = std.testing.allocator;

	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();

	// Inject a writable temp HOME so the trash fallback ($HOME/.Trash on macOS,
	// $HOME/.local/share/Trash/files on Linux) lands INSIDE this test's tmp dir —
	// same filesystem as the file (so the rename can't fail with EXDEV) and writable
	// regardless of ambient HOME (/homeless-shelter under nix build) or test ordering.
	// (getEnvMapOrInit leaks the real process env into the global, so we must override.)
	const tmp_home = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), ".", allocator);
	defer allocator.free(tmp_home);
	var env_map = std.process.Environ.Map.init(allocator);
	defer env_map.deinit();
	try env_map.put("HOME", tmp_home);
	const prev_env = io_singleton.getEnvMap();
	io_singleton.setEnvMap(&env_map);
	defer io_singleton.setEnvMap(prev_env);

	const file_content = "bye bye\n";
	try tmp.dir.writeFile(io_singleton.getOrInit(), .{ .sub_path = "to_delete.txt", .data = file_content });
	const abs_path = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), "to_delete.txt", allocator);
	defer allocator.free(abs_path);

	// Compute version so --version requirement is satisfied
	const file_version = (try hashline.computeFileVersion(allocator, file_content)).?;

	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();
	try runDestroyFile(allocator, abs_path, &file_version, &out.writer);
	const output_text = try out.toOwnedSlice();
	defer allocator.free(output_text);

	// Should report success or warning (not an error)
	try std.testing.expect(std.mem.indexOf(u8, output_text, "error: cannot read file") == null);
	try std.testing.expect(std.mem.indexOf(u8, output_text, "Moved") != null or
		std.mem.indexOf(u8, output_text, "warning:") != null);

	// File should no longer be accessible at the original path
	const still_exists = if (std.Io.Dir.cwd().access(io_singleton.getOrInit(), abs_path, .{})) |_| true else |_| false;
	try std.testing.expect(!still_exists);
}

test "runDestroyFile errors when file does not exist" {
	const allocator = std.testing.allocator;

	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();
	const abs_path = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), ".", allocator);
	defer allocator.free(abs_path);
	const nonexistent = try std.fs.path.join(allocator, &.{ abs_path, "ghost.txt" });
	defer allocator.free(nonexistent);

	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();
	try runDestroyFile(allocator, nonexistent, null, &out.writer);
	const output_text = try out.toOwnedSlice();
	defer allocator.free(output_text);

	try std.testing.expect(std.mem.indexOf(u8, output_text, "error:") != null);
}

test "runRegexSearch finds matches with correct line numbers" {
	const allocator = std.testing.allocator;
	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();

	// Create a source file in the tmp dir
	{
		const f = try tmp.dir.createFile(io_singleton.getOrInit(), "hello.zig", .{});
		defer f.close(io_singleton.getOrInit());
		try f.writeStreamingAll(io_singleton.getOrInit(), "const std = @import(\"std\");\nfn hello() void {}\nfn world() void {}\n");
	}

	// Create DB
	try tmp.dir.createDirPath(io_singleton.getOrInit(), ".codescan");
	const root_path = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), ".", allocator);
	defer allocator.free(root_path);
	const db_path = try std.fmt.allocPrint(allocator, "{s}/.codescan/index.sqlite3", .{root_path});
	defer allocator.free(db_path);

	const db = try storage.openFileWithVec(allocator, db_path);
	defer storage.close(db);
	_ = try storage.initSchema(allocator, db, .{ .embedding_dim = 2 });
	try storage.upsertIndexedFile(db, "hello.zig", 0, 0);

	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();

	try runRegexSearch(
		allocator, db, "fn \\w+\\(\\)", 0, 20,
		&[_][]const u8{}, null, false,
		plugin.defaultRegistry(), root_path, .json, &out.writer, false,
	);
	const result = try out.toOwnedSlice();
	defer allocator.free(result);

	// Should find both fn declarations
	try std.testing.expect(std.mem.indexOf(u8, result, "\"total_matches\":2") != null);
	try std.testing.expect(std.mem.indexOf(u8, result, "\"line\":2") != null);
	try std.testing.expect(std.mem.indexOf(u8, result, "\"line\":3") != null);
}

test "runRegexSearch context lines shows surrounding lines" {
	const allocator = std.testing.allocator;
	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();

	{
		const f = try tmp.dir.createFile(io_singleton.getOrInit(), "ctx.zig", .{});
		defer f.close(io_singleton.getOrInit());
		try f.writeStreamingAll(io_singleton.getOrInit(), "line1\nline2\nTARGET\nline4\nline5\n");
	}

	try tmp.dir.createDirPath(io_singleton.getOrInit(), ".codescan");
	const root_path = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), ".", allocator);
	defer allocator.free(root_path);
	const db_path = try std.fmt.allocPrint(allocator, "{s}/.codescan/index.sqlite3", .{root_path});
	defer allocator.free(db_path);

	const db = try storage.openFileWithVec(allocator, db_path);
	defer storage.close(db);
	_ = try storage.initSchema(allocator, db, .{ .embedding_dim = 2 });
	try storage.upsertIndexedFile(db, "ctx.zig", 0, 0);

	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();

	// context_lines=5 means 2 before + match + 2 after
	try runRegexSearch(
		allocator, db, "TARGET", 5, 20,
		&[_][]const u8{}, null, false,
		plugin.defaultRegistry(), root_path, .json, &out.writer, false,
	);
	const result = try out.toOwnedSlice();
	defer allocator.free(result);

	// Should have context lines
	try std.testing.expect(std.mem.indexOf(u8, result, "\"context\":[") != null);
	try std.testing.expect(std.mem.indexOf(u8, result, "line1") != null);
	try std.testing.expect(std.mem.indexOf(u8, result, "line2") != null);
	try std.testing.expect(std.mem.indexOf(u8, result, "TARGET") != null);
	try std.testing.expect(std.mem.indexOf(u8, result, "line4") != null);
	try std.testing.expect(std.mem.indexOf(u8, result, "line5") != null);
	try std.testing.expect(std.mem.indexOf(u8, result, "\"is_match\":true") != null);
}

test "runRegexSearch path filter restricts files" {
	const allocator = std.testing.allocator;
	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();

	try tmp.dir.createDirPath(io_singleton.getOrInit(), "src");
	try tmp.dir.createDirPath(io_singleton.getOrInit(), "lib");

	{
		const f = try tmp.dir.createFile(io_singleton.getOrInit(), "src/a.zig", .{});
		defer f.close(io_singleton.getOrInit());
		try f.writeStreamingAll(io_singleton.getOrInit(), "fn alpha() void {}\n");
	}
	{
		const f = try tmp.dir.createFile(io_singleton.getOrInit(), "lib/b.zig", .{});
		defer f.close(io_singleton.getOrInit());
		try f.writeStreamingAll(io_singleton.getOrInit(), "fn beta() void {}\n");
	}

	try tmp.dir.createDirPath(io_singleton.getOrInit(), ".codescan");
	const root_path = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), ".", allocator);
	defer allocator.free(root_path);
	const db_path = try std.fmt.allocPrint(allocator, "{s}/.codescan/index.sqlite3", .{root_path});
	defer allocator.free(db_path);

	const db = try storage.openFileWithVec(allocator, db_path);
	defer storage.close(db);
	_ = try storage.initSchema(allocator, db, .{ .embedding_dim = 2 });
	try storage.upsertIndexedFile(db, "src/a.zig", 0, 0);
	try storage.upsertIndexedFile(db, "lib/b.zig", 0, 0);

	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();

	const path_filter: []const u8 = "src/*";
	try runRegexSearch(
		allocator, db, "fn \\w+", 0, 20,
		&[_][]const u8{path_filter}, null, false,
		plugin.defaultRegistry(), root_path, .json, &out.writer, false,
	);
	const result = try out.toOwnedSlice();
	defer allocator.free(result);

	// Should find alpha but not beta
	try std.testing.expect(std.mem.indexOf(u8, result, "alpha") != null);
	try std.testing.expect(std.mem.indexOf(u8, result, "beta") == null);
}

test "runRegexSearch invalid regex returns error message" {
	const allocator = std.testing.allocator;
	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();

	try tmp.dir.createDirPath(io_singleton.getOrInit(), ".codescan");
	const root_path = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), ".", allocator);
	defer allocator.free(root_path);
	const db_path = try std.fmt.allocPrint(allocator, "{s}/.codescan/index.sqlite3", .{root_path});
	defer allocator.free(db_path);

	const db = try storage.openFileWithVec(allocator, db_path);
	defer storage.close(db);
	_ = try storage.initSchema(allocator, db, .{ .embedding_dim = 2 });

	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();

	try runRegexSearch(
		allocator, db, "[invalid(", 0, 20,
		&[_][]const u8{}, null, false,
		plugin.defaultRegistry(), root_path, .json, &out.writer, false,
	);
	const result = try out.toOwnedSlice();
	defer allocator.free(result);

	try std.testing.expect(std.mem.indexOf(u8, result, "error") != null);
	try std.testing.expect(std.mem.indexOf(u8, result, "invalid regex") != null);
}

test "runRegexSearch include_body shows full symbol body" {
	const allocator = std.testing.allocator;
	var tmp = std.testing.tmpDir(.{});
	defer tmp.cleanup();

	// Create a source file with a clearly-delimited function
	{
		const f = try tmp.dir.createFile(io_singleton.getOrInit(), "body_test.zig", .{});
		defer f.close(io_singleton.getOrInit());
		try f.writeStreamingAll(io_singleton.getOrInit(), "// preamble\npub fn myFunc() void {\n    const x = 42;\n    _ = x;\n}\n// epilogue\n");
	}

	try tmp.dir.createDirPath(io_singleton.getOrInit(), ".codescan");
	const root_path = try tmp.dir.realPathFileAlloc(io_singleton.getOrInit(), ".", allocator);
	defer allocator.free(root_path);
	const db_path = try std.fmt.allocPrint(allocator, "{s}/.codescan/index.sqlite3", .{root_path});
	defer allocator.free(db_path);

	const db = try storage.openFileWithVec(allocator, db_path);
	defer storage.close(db);
	_ = try storage.initSchema(allocator, db, .{ .embedding_dim = 2 });
	try storage.upsertIndexedFile(db, "body_test.zig", 0, 0);

	// Insert symbol spanning lines 2-5 (1-indexed)
	var sym = model.Symbol{
		.language = try allocator.dupe(u8, "zig"),
		.file_path = try allocator.dupe(u8, "body_test.zig"),
		.name = try allocator.dupe(u8, "myFunc"),
		.signature = try allocator.dupe(u8, "pub fn myFunc() void"),
		.doc_comment = null,
		.start_line = 2,
		.end_line = 5,
	};
	defer sym.deinit(allocator);
	_ = try storage.insertSymbol(db, sym);

	var out: std.Io.Writer.Allocating = .init(allocator);
	defer out.deinit();

	// Search for something inside the function body with include_body = true
	try runRegexSearch(
		allocator, db, "const x = 42", 0, 20,
		&[_][]const u8{}, null, false,
		plugin.defaultRegistry(), root_path, .json, &out.writer, true,
	);
	const result = try out.toOwnedSlice();
	defer allocator.free(result);

	// Should include body object with symbol name and full body lines
	try std.testing.expect(std.mem.indexOf(u8, result, "\"body\"") != null);
	try std.testing.expect(std.mem.indexOf(u8, result, "\"myFunc\"") != null);
	// Body should include the function opener and closer
	try std.testing.expect(std.mem.indexOf(u8, result, "pub fn myFunc") != null);
	try std.testing.expect(std.mem.indexOf(u8, result, "}") != null);
}
