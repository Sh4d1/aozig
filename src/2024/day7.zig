const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Eq = struct {
    target: u64,
    start: u32,
    len: u16,
};

const Input = struct {
    eqs: []Eq,
    nums: []u16,
};

const T = Input;

inline fn lineStartAfter(input: []const u8, b: usize) usize {
    if (b == 0) return 0;
    if (b >= input.len) return input.len;
    if (input[b - 1] == '\n') return b;
    return if (std.mem.indexOfScalarPos(u8, input, b, '\n')) |nl| nl + 1 else input.len;
}

fn parseRange(input: []const u8, start: usize, end: usize, eqs_out: []Eq, nums_out: []u16, num_base: usize) !usize {
    var i = start;
    var n_eqs: usize = 0;
    var n_nums: usize = 0;
    const ptr = input.ptr;

    while (i < end) {
        while (i < end and (ptr[i] == '\n' or ptr[i] == '\r' or ptr[i] == ' ')) : (i += 1) {}
        if (i >= end) break;

        var target: u64 = 0;
        while (i < end) {
            const d = ptr[i] -% '0';
            if (d > 9) break;
            target = target * 10 + d;
            i += 1;
        }
        if (i >= end or ptr[i] != ':') return error.InvalidInput;
        i += 1;

        const eq_start: u32 = @intCast(num_base + n_nums);
        while (i < end and ptr[i] != '\n' and ptr[i] != '\r') {
            if (ptr[i] == ' ') {
                i += 1;
                continue;
            }
            var v: u16 = 0;
            while (i < end) {
                const d = ptr[i] -% '0';
                if (d > 9) break;
                v = v * 10 + d;
                i += 1;
            }
            nums_out[n_nums] = v;
            n_nums += 1;
        }
        const len: u16 = @intCast((num_base + n_nums) - eq_start);
        if (len == 0) return error.InvalidInput;
        eqs_out[n_eqs] = .{
            .target = target,
            .start = eq_start,
            .len = len,
        };
        n_eqs += 1;
    }
    return n_eqs;
}

const ChunkMeta = struct {
    eq_base: usize align(64) = 0,
    count: usize = 0,
};

const ParseCtx = struct {
    input: []const u8,
    eqs_buf: []Eq,
    nums_buf: []u16,
    chunks: *[aozig.pool.max_workers]ChunkMeta,
    has_err: *std.atomic.Value(bool),
};

fn parseWorker(ctx: ParseCtx, tid: usize, n_workers: usize) void {
    const len = ctx.input.len;
    const start = if (tid == 0) 0 else lineStartAfter(ctx.input, (len * tid) / n_workers);
    const end = if (tid + 1 == n_workers) len else lineStartAfter(ctx.input, (len * (tid + 1)) / n_workers);
    if (start >= end) {
        ctx.chunks[tid] = .{ .eq_base = 0, .count = 0 };
        return;
    }
    const eq_base = start / 3 + tid * 4;
    const num_base = start / 2 + tid * 4;
    const count = parseRange(
        ctx.input,
        start,
        end,
        ctx.eqs_buf[eq_base..],
        ctx.nums_buf[num_base..],
        num_base,
    ) catch {
        ctx.has_err.store(true, .release);
        ctx.chunks[tid] = .{ .eq_base = eq_base, .count = 0 };
        return;
    };
    ctx.chunks[tid] = .{ .eq_base = eq_base, .count = count };
}

pub fn parse(input: []const u8) !T {
    if (input.len < 4096) {
        const eq_cap = @max(@as(usize, 64), input.len / 3 + 16);
        const num_cap = @max(@as(usize, 128), input.len / 2 + 16);
        const eqs = try alloc.alloc(Eq, eq_cap);
        const nums = try alloc.alloc(u16, num_cap);
        const n_eqs = try parseRange(input, 0, input.len, eqs, nums, 0);
        return .{
            .eqs = eqs[0..n_eqs],
            .nums = nums,
        };
    }

    const eq_cap = input.len / 3 + aozig.pool.max_workers * 4 + 16;
    const num_cap = input.len / 2 + aozig.pool.max_workers * 4 + 16;
    const eqs_buf = try alloc.alloc(Eq, eq_cap);
    const nums_buf = try alloc.alloc(u16, num_cap);
    var chunks: [aozig.pool.max_workers]ChunkMeta = @splat(.{});
    var has_err: std.atomic.Value(bool) = .init(false);

    aozig.pool.run(ParseCtx{
        .input = input,
        .eqs_buf = eqs_buf,
        .nums_buf = nums_buf,
        .chunks = &chunks,
        .has_err = &has_err,
    }, parseWorker);

    if (has_err.load(.acquire)) return error.InvalidInput;

    const nw = aozig.pool.workerCount();
    var total_eqs: usize = 0;
    for (0..nw) |tid| {
        const c = chunks[tid];
        if (c.count == 0) continue;
        if (total_eqs != c.eq_base) {
            std.mem.copyForwards(Eq, eqs_buf[total_eqs .. total_eqs + c.count], eqs_buf[c.eq_base .. c.eq_base + c.count]);
        }
        total_eqs += c.count;
    }

    return .{
        .eqs = eqs_buf[0..total_eqs],
        .nums = nums_buf,
    };
}

fn canMake1U32(nums: []const u16, idx: usize, rem: u32) bool {
    if (idx == 0) return rem == nums[0];
    if (idx == 1) {
        const n0: u32 = nums[0];
        const n1: u32 = nums[1];
        return rem == n0 + n1 or rem == n0 * n1;
    }
    const a: u32 = nums[idx];
    if (a == 0) {
        if (rem == 0) return true;
        return canMake1U32(nums, idx - 1, rem);
    }
    if (rem < a) return false;
    if (rem % a == 0 and canMake1U32(nums, idx - 1, rem / a)) return true;
    return canMake1U32(nums, idx - 1, rem - a);
}

fn canMake1(nums: []const u16, idx: usize, rem: u64) bool {
    if (rem <= std.math.maxInt(u32)) {
        return canMake1U32(nums, idx, @intCast(rem));
    }
    if (idx == 0) return false;
    if (idx == 1) {
        const n0: u64 = nums[0];
        const n1: u64 = nums[1];
        return rem == n0 + n1 or rem == n0 * n1;
    }
    const a: u64 = nums[idx];
    if (a == 0) return canMake1(nums, idx - 1, rem);
    if (rem < a) return false;
    if (rem % a == 0 and canMake1(nums, idx - 1, rem / a)) return true;
    return canMake1(nums, idx - 1, rem - a);
}

inline fn pow10Of(v: u16) u32 {
    if (v < 10) return 10;
    if (v < 100) return 100;
    if (v < 1000) return 1000;
    if (v < 10000) return 10000;
    return 100000;
}

fn canMake2U32(nums: []const u16, idx: usize, rem: u32) bool {
    if (idx == 0) return rem == nums[0];
    if (idx == 1) {
        const n0: u64 = nums[0];
        const n1: u16 = nums[1];
        const p: u64 = pow10Of(n1);
        return rem == n0 + n1 or rem == n0 * n1 or rem == n0 * p + n1;
    }
    const a: u32 = nums[idx];
    if (a == 0) {
        if (rem == 0) return true;
        if (rem % 10 == 0 and canMake2U32(nums, idx - 1, rem / 10)) return true;
        return canMake2U32(nums, idx - 1, rem);
    }
    if (rem < a) return false;
    if (a < 10) {
        if (rem % 10 == a and canMake2U32(nums, idx - 1, rem / 10)) return true;
    } else if (a < 100) {
        if (rem % 100 == a and canMake2U32(nums, idx - 1, rem / 100)) return true;
    } else if (a < 1000) {
        if (rem % 1000 == a and canMake2U32(nums, idx - 1, rem / 1000)) return true;
    } else {
        const p = pow10Of(@intCast(a));
        if (rem % p == a and canMake2U32(nums, idx - 1, rem / p)) return true;
    }
    if (rem % a == 0 and canMake2U32(nums, idx - 1, rem / a)) return true;
    return canMake2U32(nums, idx - 1, rem - a);
}

fn canMake2(nums: []const u16, idx: usize, rem: u64) bool {
    if (rem <= std.math.maxInt(u32)) {
        return canMake2U32(nums, idx, @intCast(rem));
    }
    if (idx == 0) return false;
    if (idx == 1) {
        const n0: u64 = nums[0];
        const n1: u16 = nums[1];
        const p: u64 = pow10Of(n1);
        return rem == n0 + n1 or rem == n0 * n1 or rem == n0 * p + n1;
    }
    const a: u64 = nums[idx];
    if (a == 0) {
        if (rem % 10 == 0 and canMake2(nums, idx - 1, rem / 10)) return true;
        return canMake2(nums, idx - 1, rem);
    }
    if (rem < a) return false;
    if (a < 10) {
        if (rem % 10 == a and canMake2(nums, idx - 1, rem / 10)) return true;
    } else if (a < 100) {
        if (rem % 100 == a and canMake2(nums, idx - 1, rem / 100)) return true;
    } else if (a < 1000) {
        if (rem % 1000 == a and canMake2(nums, idx - 1, rem / 1000)) return true;
    } else {
        const p: u64 = pow10Of(@intCast(a));
        if (rem % p == a and canMake2(nums, idx - 1, rem / p)) return true;
    }
    if (rem % a == 0 and canMake2(nums, idx - 1, rem / a)) return true;
    return canMake2(nums, idx - 1, rem - a);
}

const PaddedSum = struct {
    val: u64 align(64) = 0,
};

const SolveCtx = struct {
    eqs: []const Eq,
    nums: []const u16,
    next_idx: *std.atomic.Value(usize),
    results: *[aozig.pool.max_workers]PaddedSum,
};

fn solve1Worker(ctx: SolveCtx, tid: usize, _: usize) void {
    var local: u64 = 0;
    const n = ctx.eqs.len;
    const chunk: usize = 8;
    while (true) {
        const start = ctx.next_idx.fetchAdd(chunk, .monotonic);
        if (start >= n) break;
        const end = @min(start + chunk, n);
        for (ctx.eqs[start..end]) |eq| {
            const slice = ctx.nums[eq.start .. eq.start + eq.len];
            if (canMake1(slice, eq.len - 1, eq.target)) {
                local += eq.target;
            }
        }
    }
    ctx.results[tid].val = local;
}

fn solve2Worker(ctx: SolveCtx, tid: usize, _: usize) void {
    var local: u64 = 0;
    const n = ctx.eqs.len;
    const chunk: usize = 8;
    while (true) {
        const start = ctx.next_idx.fetchAdd(chunk, .monotonic);
        if (start >= n) break;
        const end = @min(start + chunk, n);
        for (ctx.eqs[start..end]) |eq| {
            const slice = ctx.nums[eq.start .. eq.start + eq.len];
            if (canMake2(slice, eq.len - 1, eq.target)) {
                local += eq.target;
            }
        }
    }
    ctx.results[tid].val = local;
}

pub fn solve1(input: T) u64 {
    if (input.eqs.len < 64) {
        var total: u64 = 0;
        for (input.eqs) |eq| {
            const slice = input.nums[eq.start .. eq.start + eq.len];
            if (canMake1(slice, eq.len - 1, eq.target)) {
                total += eq.target;
            }
        }
        return total;
    }

    var next_idx: std.atomic.Value(usize) = .init(0);
    var results: [aozig.pool.max_workers]PaddedSum = @splat(.{});
    aozig.pool.run(SolveCtx{
        .eqs = input.eqs,
        .nums = input.nums,
        .next_idx = &next_idx,
        .results = &results,
    }, solve1Worker);

    var total: u64 = 0;
    const nw = aozig.pool.workerCount();
    for (0..nw) |tid| total += results[tid].val;
    return total;
}

pub fn solve2(input: T) u64 {
    if (input.eqs.len < 64) {
        var total: u64 = 0;
        for (input.eqs) |eq| {
            const slice = input.nums[eq.start .. eq.start + eq.len];
            if (canMake2(slice, eq.len - 1, eq.target)) {
                total += eq.target;
            }
        }
        return total;
    }

    var next_idx: std.atomic.Value(usize) = .init(0);
    var results: [aozig.pool.max_workers]PaddedSum = @splat(.{});
    aozig.pool.run(SolveCtx{
        .eqs = input.eqs,
        .nums = input.nums,
        .next_idx = &next_idx,
        .results = &results,
    }, solve2Worker);

    var total: u64 = 0;
    const nw = aozig.pool.workerCount();
    for (0..nw) |tid| total += results[tid].val;
    return total;
}

test "example" {
    const input =
        \\190: 10 19
        \\3267: 81 40 27
        \\83: 17 5
        \\156: 15 6
        \\7290: 6 8 6 15
        \\161011: 16 10 13
        \\192: 17 8 14
        \\21037: 9 7 18 13
        \\292: 11 6 16 20
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(u64, 3749), solve1(parsed));
    try std.testing.expectEqual(@as(u64, 11387), solve2(parsed));
}
