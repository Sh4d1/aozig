const std = @import("std");
const Io = std.Io;

/// Configuration for aozig build system
pub const Config = struct {
    default_year: usize,
    src_root: []const u8 = "src",
    binary_name: []const u8 = "main",
    runtime_dependency: ?*std.Build.Dependency = null,
    runtime_module: ?*std.Build.Module = null,
};

/// Metadata for a single day's source file and inputs
pub const DaySource = struct {
    day: usize,
    zig_path: []const u8,
    input_abs: []const u8,
    module_name: []const u8,
    module: ?*std.Build.Module = null,
};

/// Build context managing day discovery, input fetching, and module wiring
pub const Context = struct {
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    config: Config,
    year: usize,
    day: ?usize,
    /// Absolute path of the directory containing build.zig
    root_abs: []const u8,
    day_sources: std.ArrayList(DaySource),
    fail_msg: ?[]const u8 = null,
    generated_module: ?*std.Build.Module = null,
    main_source: ?std.Build.LazyPath = null,

    /// Initialize build context and discover day solutions
    pub fn init(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, config: Config) !Context {
        var ctx = Context{
            .b = b,
            .target = target,
            .optimize = optimize,
            .config = config,
            .year = b.option(usize, "year", "Year to target") orelse config.default_year,
            .day = b.option(usize, "day", "Day to target"),
            .root_abs = try rootAbs(b),
            .day_sources = .empty,
        };
        try ctx.discoverDays();
        return ctx;
    }

    /// Clean up allocated resources
    pub fn deinit(ctx: *Context) void {
        ctx.day_sources.deinit(ctx.b.allocator);
    }

    /// Scan filesystem for dayN.zig files and collect metadata
    fn discoverDays(ctx: *Context) !void {
        const b = ctx.b;
        const io = b.graph.io;
        const year_dir = b.fmt("{s}/{d}", .{ ctx.config.src_root, ctx.year });

        // Re-run the configure phase when days (or years) are added or removed.
        b.dependOnDirectoryContents(b.path(ctx.config.src_root));

        const root = b.root.root_dir.handle;
        const year_sub = try b.root.join(b.allocator, year_dir);
        var dir = root.openDir(io, year_sub.sub_path, .{ .iterate = true }) catch |err| switch (err) {
            error.FileNotFound => {
                ctx.fail_msg = b.fmt("No Advent of Code solutions found for year {d}. Pass -Dyear=<available year>.", .{ctx.year});
                return;
            },
            else => return err,
        };
        defer dir.close(io);
        b.dependOnDirectoryContents(b.path(year_dir));

        var it = dir.iterate();
        while (try it.next(io)) |entry| {
            if (entry.kind != .file) continue;
            if (!std.mem.endsWith(u8, entry.name, ".zig")) continue;
            if (!std.mem.startsWith(u8, entry.name, "day")) continue;

            const number_slice = entry.name[3 .. entry.name.len - 4];
            const parsed_day = std.fmt.parseInt(usize, number_slice, 10) catch continue;

            try ctx.day_sources.append(b.allocator, .{
                .day = parsed_day,
                .zig_path = b.fmt("{s}/{s}", .{ year_dir, entry.name }),
                .input_abs = b.fmt("{s}/{s}/day{d}.txt", .{ ctx.root_abs, year_dir, parsed_day }),
                .module_name = b.fmt("day{d}", .{parsed_day}),
            });
        }

        std.mem.sort(DaySource, ctx.day_sources.items, {}, struct {
            fn lessThan(_: void, lhs: DaySource, rhs: DaySource) bool {
                return lhs.day < rhs.day;
            }
        }.lessThan);

        if (ctx.day) |requested| {
            var selected: usize = 0;
            for (ctx.day_sources.items) |source| {
                if (source.day != requested) continue;
                ctx.day_sources.items[selected] = source;
                selected += 1;
            }
            ctx.day_sources.items.len = selected;
            if (selected == 0) {
                ctx.fail_msg = b.fmt("No solution for day {d} of {d}. Create it with -Dnew={d}.", .{ requested, ctx.year, requested });
            }
        } else if (ctx.day_sources.items.len == 0) {
            ctx.fail_msg = b.fmt("No Advent of Code solutions found for year {d}. Pass -Dyear=<available year>.", .{ctx.year});
        }
    }

    /// Check if any valid days were discovered
    pub fn hasDays(ctx: *Context) bool {
        return ctx.fail_msg == null;
    }

    /// Add failure step when no days found for requested year
    pub fn addMissingYearFail(ctx: *Context, step: *std.Build.Step) void {
        if (ctx.fail_msg) |msg| {
            const fail = ctx.b.addFail(msg);
            step.dependOn(&fail.step);
        }
    }

    /// Queue steps that download missing inputs via the fetcher executable.
    /// The fetcher does nothing when the input already exists.
    pub fn ensureInputs(
        ctx: *Context,
        fetch_exe: *std.Build.Step.Compile,
        dependents: []const *std.Build.Step,
    ) void {
        const token_path = ctx.tokenPath();
        for (ctx.day_sources.items) |source| {
            const fetch_cmd = ctx.b.addRunArtifact(fetch_exe);
            fetch_cmd.has_side_effects = true;
            fetch_cmd.addArgs(&.{
                ctx.b.fmt("{d}", .{ctx.year}),
                ctx.b.fmt("{d}", .{source.day}),
                source.input_abs,
                token_path,
            });
            for (dependents) |step| step.dependOn(&fetch_cmd.step);
        }
    }

    /// The session cookie file, next to build.zig
    pub fn tokenPath(ctx: *Context) []const u8 {
        return ctx.b.fmt("{s}/.token", .{ctx.root_abs});
    }

    /// Generate days_generated.zig and wire up all day modules
    pub fn installDayModules(ctx: *Context, root_module: *std.Build.Module, runtime_module: *std.Build.Module, generated_import: []const u8) !*std.Build.Module {
        if (ctx.generated_module) |gm| {
            root_module.addImport(generated_import, gm);
            return gm;
        }

        const gpa = ctx.b.allocator;
        var generated: Io.Writer.Allocating = .init(gpa);
        defer generated.deinit();
        const w = &generated.writer;
        try w.writeAll(
            \\pub const Day = struct {
            \\    day: usize,
            \\    input_path: []const u8,
            \\    module: type,
            \\};
            \\pub const days = [_]Day{
            \\
        );
        for (ctx.day_sources.items) |source| {
            try w.print(
                "    .{{ .day = {d}, .input_path = \"{f}\", .module = @import(\"{s}\") }},\n",
                .{ source.day, std.zig.fmtString(source.input_abs), source.module_name },
            );
        }
        try w.writeAll(
            \\};
            \\
        );
        const write_files = ctx.b.addWriteFiles();
        const generated_lazy_path = write_files.add("days_generated.zig", generated.written());
        const days_module = ctx.b.createModule(.{
            .root_source_file = generated_lazy_path,
        });
        ctx.generated_module = days_module;
        root_module.addImport(generated_import, days_module);

        for (ctx.day_sources.items) |*source| {
            const module = ctx.b.createModule(.{ .root_source_file = ctx.b.path(source.zig_path) });
            module.addImport("aozig", runtime_module);
            source.module = module;
            root_module.addImport(source.module_name, module);
            days_module.addImport(source.module_name, module);
        }

        return days_module;
    }

    /// Register test steps for all discovered days
    pub fn addDayTests(ctx: *Context, step: *std.Build.Step, runtime_module: *std.Build.Module) void {
        for (ctx.day_sources.items) |source| {
            const test_module = ctx.b.createModule(.{
                .optimize = ctx.optimize,
                .target = ctx.target,
                .root_source_file = ctx.b.path(source.zig_path),
            });
            test_module.addImport("aozig", runtime_module);

            const unit_tests = ctx.b.addTest(.{
                .name = source.module_name,
                .root_module = test_module,
            });
            const run_unit_tests = ctx.b.addRunArtifact(unit_tests);
            step.dependOn(&run_unit_tests.step);
        }
    }

    /// Generate main.zig that calls aozig.run() with discovered days
    pub fn generatedMain(ctx: *Context) std.Build.LazyPath {
        if (ctx.main_source) |lp| return lp;
        const wf = ctx.b.addWriteFiles();
        const lp = wf.add("aozig_main.zig",
            \\const std = @import("std");
            \\const aozig = @import("aozig");
            \\const days = @import("days_generated").days;
            \\
            \\pub fn main(init: std.process.Init) !void {
            \\    return aozig.run(init, days);
            \\}
            \\
        );
        ctx.main_source = lp;
        return lp;
    }
};

/// A helper executable from aozig's sources, built for the host
fn hostTool(b: *std.Build, config: Config, name: []const u8, sub_path: []const u8) *std.Build.Step.Compile {
    const source = if (config.runtime_dependency) |dep| dep.path(sub_path) else b.path(sub_path);
    return b.addExecutable(.{
        .name = name,
        .root_module = b.createModule(.{
            .root_source_file = source,
            .target = b.graph.host,
            .optimize = .Debug,
        }),
    });
}

/// Absolute path of the build root, for paths baked into the executable
fn rootAbs(b: *std.Build) ![]const u8 {
    const io = b.graph.io;
    const dir = b.root.root_dir.handle;
    const sub = if (b.root.sub_path.len == 0) "." else b.root.sub_path;
    return dir.realPathFileAlloc(io, sub, b.allocator);
}

/// Template for a new day solution
const day_template =
    \\const std = @import("std");
    \\const aozig = @import("aozig");
    \\
    \\pub var alloc: std.mem.Allocator = std.heap.page_allocator;
    \\
    \\const T = []const u8;
    \\
    \\pub fn parse(input: []const u8) !T {
    \\    return input;
    \\}
    \\
    \\pub fn solve1(input: T) !usize {
    \\    _ = input;
    \\    return 0;
    \\}
    \\
    \\pub fn solve2(input: T) !usize {
    \\    _ = input;
    \\    return 0;
    \\}
    \\
    \\test "example" {
    \\    const input =
    \\        \\
    \\    ;
    \\    const parsed = try parse(input);
    \\    try std.testing.expectEqual(@as(usize, 0), try solve1(parsed));
    \\    try std.testing.expectEqual(@as(usize, 0), try solve2(parsed));
    \\}
    \\
;

/// Default build entry point with automatic day discovery and input fetching
pub fn defaultBuild(b: *std.Build, config: Config) !void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // Check for 'new' command to generate a template
    if (b.option(usize, "new", "Create a new day from template (e.g., -Dnew=5)")) |day_num| {
        const year = b.option(usize, "year", "Year to target") orelse config.default_year;
        try generateDayTemplate(b, config.src_root, year, day_num);
        return;
    }

    var ctx = try Context.init(b, target, optimize, config);
    defer ctx.deinit();

    const runtime_module: *std.Build.Module = blk: {
        if (config.runtime_module) |m| break :blk m;
        if (config.runtime_dependency) |dep| break :blk dep.module("aozig");
        break :blk b.createModule(.{ .root_source_file = b.path("src/aozig/aozig.zig") });
    };
    const fetch_inputs_exe = hostTool(b, config, "aozig_fetch_inputs", "src/aozig/fetch_inputs.zig");
    const submit_exe = hostTool(b, config, "aozig_submit", "src/aozig/submit.zig");

    const root_module = b.createModule(.{
        .root_source_file = ctx.generatedMain(),
        .target = target,
        .optimize = optimize,
    });
    root_module.addImport("aozig", runtime_module);

    const exe = b.addExecutable(.{
        .name = config.binary_name,
        .root_module = root_module,
    });

    const run_step = b.step("run", "Run");
    const test_step = b.step("test", "Test");
    const submit_step = b.step("submit", "Submit the answers of -Dday=N, or check them against the accepted ones");
    const install_step = b.getInstallStep();

    if (!ctx.hasDays()) {
        ctx.addMissingYearFail(run_step);
        ctx.addMissingYearFail(test_step);
        ctx.addMissingYearFail(submit_step);
        ctx.addMissingYearFail(install_step);
        return;
    }

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.addPassthruArgs();

    var fetch_dependents: std.ArrayList(*std.Build.Step) = .empty;
    try fetch_dependents.appendSlice(b.allocator, &.{ install_step, &run_cmd.step });

    if (ctx.day) |day| {
        const source = ctx.day_sources.items[0];
        const answers_cmd = b.addRunArtifact(exe);
        answers_cmd.addArgs(&.{ "answers", b.fmt("{d}", .{day}) });
        answers_cmd.addFileInput(.{ .cwd_relative = source.input_abs });
        const answers = answers_cmd.captureStdOut(.{ .basename = "answers.txt" });
        try fetch_dependents.append(b.allocator, &answers_cmd.step);

        const submit_cmd = b.addRunArtifact(submit_exe);
        submit_cmd.has_side_effects = true;
        submit_cmd.addArgs(&.{ b.fmt("{d}", .{ctx.year}), b.fmt("{d}", .{day}) });
        submit_cmd.addFileArg(answers);
        submit_cmd.addArg(ctx.tokenPath());
        submit_step.dependOn(&submit_cmd.step);
    } else {
        submit_step.dependOn(&b.addFail("zig build submit needs a day: -Dday=N").step);
    }

    b.installArtifact(exe);
    ctx.ensureInputs(fetch_inputs_exe, fetch_dependents.items);
    _ = try ctx.installDayModules(root_module, runtime_module, "days_generated");

    run_step.dependOn(&run_cmd.step);

    ctx.addDayTests(test_step, runtime_module);
}

/// Generate a new day file from template
fn generateDayTemplate(b: *std.Build, src_root: []const u8, year: usize, day: usize) !void {
    // Writing files is a side effect of the configure phase: never cache it.
    b.graph.poisonCache();

    const io = b.graph.io;
    const root = b.root.root_dir.handle;
    const year_dir = (try b.root.join(b.allocator, b.fmt("{s}/{d}", .{ src_root, year }))).sub_path;
    const day_file = b.fmt("{s}/day{d}.zig", .{ year_dir, day });

    try root.createDirPath(io, year_dir);

    const file = root.createFile(io, day_file, .{ .exclusive = true }) catch |err| switch (err) {
        error.PathAlreadyExists => {
            std.log.err("File {s} already exists. Not overwriting.", .{day_file});
            return error.FileExists;
        },
        else => return err,
    };
    defer file.close(io);
    try file.writeStreamingAll(io, day_template);

    std.log.info("Created {s}", .{day_file});
    std.log.info("Next steps:", .{});
    std.log.info("  1. Edit {s} and implement your solution", .{day_file});
    std.log.info("  2. Run with: zig build run -Dday={d}", .{day});
    std.log.info("  3. Test with: zig build test -Dday={d}", .{day});
    std.log.info("  4. Benchmark with: zig build run -Doptimize=ReleaseFast -- bench", .{});
}
