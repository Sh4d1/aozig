const std = @import("std");
const pool = @import("pool.zig");
const Io = std.Io;
const A = std.mem.Allocator;

/// Default heap size for day solutions (100MB)
pub const default_heap_size: usize = 100 * 1024 * 1024;

/// Executes Advent of Code day solutions with timing information.
pub fn run(init: std.process.Init, comptime days: anytype) !void {
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());

    var day: ?usize = null;
    if (args.len > 1) {
        if (std.mem.eql(u8, args[1], "bench")) {
            var nruns: usize = 10;
            if (args.len > 2) {
                nruns = try std.fmt.parseInt(usize, args[2], 10);
            }
            const buffer = try std.heap.page_allocator.alloc(u8, default_heap_size);
            defer std.heap.page_allocator.free(buffer);
            var fba = std.heap.FixedBufferAllocator.init(buffer);

            return bench(io, days, fba.allocator(), nruns);
        }
        if (std.mem.eql(u8, args[1], "heap")) {
            return heap(io, days);
        }
        if (std.mem.eql(u8, args[1], "answers")) {
            if (args.len < 3) return error.MissingDay;
            return answers(io, days, try std.fmt.parseInt(usize, args[2], 10));
        }
        day = try std.fmt.parseInt(usize, args[1], 10);
    }

    var total: i128 = 0;
    inline for (days) |info| {
        var should_run = true;
        if (day) |requested| {
            should_run = requested == info.day;
        }
        if (should_run) {
            const input_data = try readInput(io, info.input_path);
            defer std.heap.page_allocator.free(input_data);

            const buffer = try std.heap.page_allocator.alloc(u8, default_heap_size);
            defer std.heap.page_allocator.free(buffer);
            var fba = std.heap.FixedBufferAllocator.init(buffer);

            if (day) |_| {
                _ = try runDay(io, fba.allocator(), info.module, info.day, input_data, true);
            } else {
                total += (try runDay(io, fba.allocator(), info.module, info.day, input_data, true)).total();
            }
        }
    }

    if (args.len == 1) {
        std.debug.print("Finished {any} days in {d:.5}ms\n", .{ days.len, @as(f64, @floatFromInt(total)) / 1000000.0 });
    }
}

/// Prints a day's two answers to stdout, one per line, for the submit step.
pub fn answers(io: Io, comptime days: anytype, day: usize) !void {
    inline for (days) |info| {
        if (info.day == day) {
            const data = try readInput(io, info.input_path);
            defer std.heap.page_allocator.free(data);

            const buffer = try std.heap.page_allocator.alloc(u8, default_heap_size);
            defer std.heap.page_allocator.free(buffer);
            var fba = std.heap.FixedBufferAllocator.init(buffer);
            const module = info.module;
            if (@hasDecl(module, "alloc")) module.alloc = fba.allocator();

            var out_buf: [256]u8 = undefined;
            var out: Io.File.Writer = .init(.stdout(), io, &out_buf);
            const w = &out.interface;

            const input = try module.parse(data);
            try writeAnswer(w, module.solve1(input));
            if (@hasDecl(module, "parse2")) {
                try writeAnswer(w, module.solve2(try module.parse2(data)));
            } else {
                try writeAnswer(w, module.solve2(input));
            }
            return w.flush();
        }
    }
    return error.DayNotFound;
}

fn writeAnswer(w: *Io.Writer, value: anytype) !void {
    switch (@typeInfo(@TypeOf(value))) {
        .error_union => return writeAnswer(w, try value),
        .pointer => |p| {
            const is_string = switch (p.size) {
                .slice => p.child == u8,
                .one => switch (@typeInfo(p.child)) {
                    .array => |arr| arr.child == u8,
                    else => false,
                },
                else => false,
            };
            if (is_string) return w.print("{s}\n", .{value});
            return w.print("{any}\n", .{value});
        },
        else => return w.print("{any}\n", .{value}),
    }
}

/// Nanoseconds spent in each stage of a day (`parse` includes `parse2`)
const Timings = struct {
    parse: i128 = 0,
    p1: i128 = 0,
    p2: i128 = 0,

    fn total(t: Timings) i128 {
        return t.parse + t.p1 + t.p2;
    }
};

fn runDay(io: Io, alloc: A, comptime module: type, comptime day: usize, data: []const u8, comptime print: bool) !Timings {
    if (@hasDecl(module, "alloc")) {
        module.alloc = alloc;
    }

    if (print) std.debug.print("day{any}:", .{day});

    const start = now(io);
    const input = try module.parse(data);
    const parse = elapsed(io, start);
    if (print) std.debug.print(" parsing:{d:.5}ms", .{@as(f64, @floatFromInt(parse)) / 1000000.0});

    const startp1 = now(io);
    const s1 = module.solve1(input);
    // Without a use of the answers, release builds may skip computing them.
    std.mem.doNotOptimizeAway(s1);
    const p1 = elapsed(io, startp1);
    if (print) std.debug.print(" p1:{d:.5}ms", .{@as(f64, @floatFromInt(p1)) / 1000000.0});

    if (@hasDecl(module, "parse2")) {
        const startparse2 = now(io);
        const input2 = try module.parse2(data);
        const parse2 = elapsed(io, startparse2);
        if (print) std.debug.print(" parsing2:{d:.5}ms", .{@as(f64, @floatFromInt(parse2)) / 1000000.0});
        const startp2 = now(io);
        const s2 = module.solve2(input2);
        std.mem.doNotOptimizeAway(s2);
        const p2 = elapsed(io, startp2);
        if (print) std.debug.print(" p2:{d:.5}ms\n", .{@as(f64, @floatFromInt(p2)) / 1000000.0});
        if (print) std.debug.print("day{any}: p1: {any} p2: {any}\n", .{ day, s1, s2 });
        return .{ .parse = parse + parse2, .p1 = p1, .p2 = p2 };
    } else {
        const startp2 = now(io);
        const s2 = module.solve2(input);
        std.mem.doNotOptimizeAway(s2);
        const p2 = elapsed(io, startp2);
        if (print) std.debug.print(" p2:{d:.5}ms\n", .{@as(f64, @floatFromInt(p2)) / 1000000.0});
        if (print) std.debug.print("day{any}: p1: {any} p2: {any}\n", .{ day, s1, s2 });
        return .{ .parse = parse, .p1 = p1, .p2 = p2 };
    }
}

/// Summary of a series of timings, in nanoseconds
const Stats = struct {
    min: i128,
    max: i128,
    mean: i128,
    median: i128,
    stddev: i128,

    /// Sorts `samples` in place.
    fn of(samples: []i128) Stats {
        std.mem.sort(i128, samples, {}, std.sort.asc(i128));
        var sum: i128 = 0;
        for (samples) |t| sum += t;
        const mean = @divFloor(sum, @as(i128, @intCast(samples.len)));
        var variance: i128 = 0;
        for (samples) |t| variance += (t - mean) * (t - mean);
        variance = @divFloor(variance, @as(i128, @intCast(@max(samples.len - 1, 1))));
        return .{
            .min = samples[0],
            .max = samples[samples.len - 1],
            .mean = mean,
            .median = samples[samples.len / 2],
            .stddev = @intFromFloat(@sqrt(@as(f64, @floatFromInt(variance)))),
        };
    }
};

/// Statistical benchmark results for a single day
const DayBench = struct {
    total: Stats,
    parse: i128,
    p1: i128,
    p2: i128,
};

fn ms(ns: i128) f64 {
    return @as(f64, @floatFromInt(ns)) / 1000000.0;
}

const separator = "├────────┼──────────┼──────────┼──────────┼──────────┼──────────┼──────────┼──────────┼──────────┤\n";

/// Runs statistical benchmarks on all day solutions.
pub fn bench(io: Io, comptime days: anytype, alloc: A, n: usize) !void {
    if (n == 0) return error.NoRuns;
    pool.pinMain();
    var res: [days.len]DayBench = undefined;
    const totals = try alloc.alloc(i128, n);
    defer alloc.free(totals);
    @memset(totals, 0);

    const samples = try alloc.alloc(i128, 4 * n);
    defer alloc.free(samples);
    const day_totals = samples[0..n];
    const parses = samples[n .. 2 * n];
    const p1s = samples[2 * n .. 3 * n];
    const p2s = samples[3 * n .. 4 * n];

    inline for (days, 0..) |info, idx| {
        const input_data = try readInput(io, info.input_path);
        defer std.heap.page_allocator.free(input_data);

        for (0..n) |j| {
            var arena = std.heap.ArenaAllocator.init(alloc);
            const t = try runDay(io, arena.allocator(), info.module, info.day, input_data, false);
            arena.deinit();
            day_totals[j] = t.total();
            parses[j] = t.parse;
            p1s[j] = t.p1;
            p2s[j] = t.p2;
            totals[j] += t.total();
        }
        res[idx] = .{
            .total = Stats.of(day_totals),
            .parse = Stats.of(parses).median,
            .p1 = Stats.of(p1s).median,
            .p2 = Stats.of(p2s).median,
        };
    }

    std.debug.print("Ran with {} runs (ms; parse, p1 and p2 are medians)\n", .{n});
    std.debug.print("┌────────┬──────────┬──────────┬──────────┬──────────┬──────────┬──────────┬──────────┬──────────┐\n", .{});
    std.debug.print("│  Days  │   Min    │   Max    │   Mean   │  Median  │  Stddev  │  Parse   │    P1    │    P2    │\n", .{});
    std.debug.print(separator, .{});
    inline for (days, 0..) |info, idx| {
        const b = res[idx];
        std.debug.print("│{d: ^8}│{d: >9.3} │{d: >9.3} │{d: >9.3} │{d: >9.3} │{d: >9.3} │{d: >9.3} │{d: >9.3} │{d: >9.3} │\n", .{
            info.day,           ms(b.total.min), ms(b.total.max), ms(b.total.mean), ms(b.total.median),
            ms(b.total.stddev), ms(b.parse),     ms(b.p1),        ms(b.p2),
        });
        std.debug.print(separator, .{});
    }
    const t = Stats.of(totals);
    std.debug.print("│  Total │{d: >9.3} │{d: >9.3} │{d: >9.3} │{d: >9.3} │{d: >9.3} │          │          │          │\n", .{
        ms(t.min), ms(t.max), ms(t.mean), ms(t.median), ms(t.stddev),
    });
    std.debug.print("└────────┴──────────┴──────────┴──────────┴──────────┴──────────┴──────────┴──────────┴──────────┘\n", .{});
}

/// Analyzes minimum heap requirements for each day solution.
/// Uses binary search to find the smallest buffer size that allows successful execution.
pub fn heap(io: Io, comptime days: anytype) !void {
    const start_heap = 5000000;
    var good_heap: usize = start_heap;
    var bad_heap: usize = 0;
    var h: usize = start_heap;
    var total: usize = 0;

    inline for (days) |info| {
        if (!@hasDecl(info.module, "alloc")) {
            std.debug.print("day{}: no heap\n", .{info.day});
            continue;
        }
        h = start_heap;
        good_heap = h;
        bad_heap = 0;
        const input_data = try readInput(io, info.input_path);
        defer std.heap.page_allocator.free(input_data);

        const heap_size = while (true) {
            const buffer = try std.heap.page_allocator.alloc(u8, h);
            defer std.heap.page_allocator.free(buffer);
            var fba = std.heap.FixedBufferAllocator.init(buffer);
            const alloc = fba.allocator();

            if (runDay(io, alloc, info.module, info.day, input_data, false)) |_| {
                good_heap = h;
                h -= (good_heap - bad_heap) / 2;
            } else |_| {
                bad_heap = h;
                h += (good_heap - bad_heap) / 2;
            }
            if (good_heap == bad_heap + 1 or good_heap == bad_heap) {
                break good_heap;
            }
        };
        std.debug.print("day{}: {d:.3}KB\n", .{ info.day, @as(f64, @floatFromInt(heap_size)) / 1000.0 });
        total += heap_size;
    }
    std.debug.print("total: {d:.3}MB\n", .{@as(f64, @floatFromInt(total)) / 1000000.0});
}

fn readInput(io: Io, path: []const u8) ![]u8 {
    return Io.Dir.cwd().readFileAlloc(io, path, std.heap.page_allocator, .unlimited) catch |err| {
        std.debug.print("cannot read input {s}: {t}\n", .{ path, err });
        return err;
    };
}

fn now(io: Io) Io.Timestamp {
    return Io.Timestamp.now(io, .awake);
}

/// Nanoseconds elapsed since `start`
fn elapsed(io: Io, start: Io.Timestamp) i128 {
    return start.untilNow(io, .awake).nanoseconds;
}
