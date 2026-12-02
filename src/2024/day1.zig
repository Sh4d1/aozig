const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

pub const Input = struct {
    left: []u32,
    right: []u32,
};

fn radixSort(arr: []u32, tmp: []u32, max_or: u32) void {
    const n = arr.len;
    if (n <= 32) {
        for (1..n) |idx| {
            const key = arr[idx];
            var j = idx;
            while (j > 0 and arr[j - 1] > key) : (j -= 1) {
                arr[j] = arr[j - 1];
            }
            arr[j] = key;
        }
        return;
    }

    if (n >= 65535) {
        std.mem.sortUnstable(u32, arr, {}, std.sort.asc(u32));
        return;
    }

    var counts: [512]u16 = undefined;

    // Pass 0: bits 0..8 (arr -> tmp)
    @memset(&counts, 0);
    for (arr) |v| counts[v & 511] += 1;
    var acc: u16 = 0;
    for (&counts) |*c| {
        const cur = c.*;
        c.* = acc;
        acc += cur;
    }
    for (arr) |v| {
        const b = v & 511;
        tmp[counts[b]] = v;
        counts[b] += 1;
    }

    // Pass 1: bits 9..17 (tmp -> arr)
    @memset(&counts, 0);
    for (tmp) |v| counts[(v >> 9) & 511] += 1;
    acc = 0;
    for (&counts) |*c| {
        const cur = c.*;
        c.* = acc;
        acc += cur;
    }
    for (tmp) |v| {
        const b = (v >> 9) & 511;
        arr[counts[b]] = v;
        counts[b] += 1;
    }

    if (max_or >= (1 << 18)) {
        // Pass 2: bits 18..26 (arr -> tmp)
        @memset(&counts, 0);
        for (arr) |v| counts[(v >> 18) & 511] += 1;
        acc = 0;
        for (&counts) |*c| {
            const cur = c.*;
            c.* = acc;
            acc += cur;
        }
        for (arr) |v| {
            const b = (v >> 18) & 511;
            tmp[counts[b]] = v;
            counts[b] += 1;
        }

        // Pass 3: bits 27..31 (tmp -> arr)
        @memset(&counts, 0);
        for (tmp) |v| counts[v >> 27] += 1;
        acc = 0;
        for (&counts) |*c| {
            const cur = c.*;
            c.* = acc;
            acc += cur;
        }
        for (tmp) |v| {
            const b = v >> 27;
            arr[counts[b]] = v;
            counts[b] += 1;
        }
    }
}

inline fn parseU32(input: []const u8, i: *usize) u32 {
    var v: u32 = 0;
    while (i.* < input.len) {
        const d = input[i.*] -% '0';
        if (d > 9) break;
        v = v * 10 + d;
        i.* += 1;
    }
    return v;
}

pub fn parse(input: []const u8) !Input {
    const cap = input.len / 3 + 2;
    const left = try alloc.alloc(u32, cap);
    const right = try alloc.alloc(u32, cap);

    var n: usize = 0;
    var i: usize = 0;
    var or_all: u32 = 0;

    // Fast path for standard 5-digit AoC lines: "XXXXX   YYYYY\n" (14 bytes)
    while (i + 14 <= input.len and input[i + 5] == ' ' and input[i + 7] == ' ' and input[i + 13] == '\n') {
        const d0 = input[i] -% '0';
        const d1 = input[i + 1] -% '0';
        const d2 = input[i + 2] -% '0';
        const d3 = input[i + 3] -% '0';
        const d4 = input[i + 4] -% '0';
        const e0 = input[i + 8] -% '0';
        const e1 = input[i + 9] -% '0';
        const e2 = input[i + 10] -% '0';
        const e3 = input[i + 11] -% '0';
        const e4 = input[i + 12] -% '0';
        if (d0 > 9 or d1 > 9 or d2 > 9 or d3 > 9 or d4 > 9 or
            e0 > 9 or e1 > 9 or e2 > 9 or e3 > 9 or e4 > 9) break;
        const l: u32 = @as(u32, d0) * 10000 + @as(u32, d1) * 1000 + @as(u32, d2) * 100 + @as(u32, d3) * 10 + d4;
        const r: u32 = @as(u32, e0) * 10000 + @as(u32, e1) * 1000 + @as(u32, e2) * 100 + @as(u32, e3) * 10 + e4;
        left[n] = l;
        right[n] = r;
        or_all |= l | r;
        n += 1;
        i += 14;
    }

    while (i < input.len) {
        while (i < input.len and (input[i] == ' ' or input[i] == '\n' or input[i] == '\r')) i += 1;
        if (i >= input.len) break;
        const l = parseU32(input, &i);
        while (i < input.len and input[i] == ' ') i += 1;
        const r = parseU32(input, &i);
        left[n] = l;
        right[n] = r;
        or_all |= l | r;
        n += 1;
    }

    const ls = left[0..n];
    const rs = right[0..n];
    const tmp = try alloc.alloc(u32, n);
    radixSort(ls, tmp, or_all);
    radixSort(rs, tmp, or_all);

    return .{ .left = ls, .right = rs };
}

pub fn solve1(parsed: Input) u64 {
    const left = parsed.left;
    const right = parsed.right;
    var sum: u64 = 0;
    var i: usize = 0;
    const V8 = @Vector(8, u32);
    var acc: @Vector(8, u64) = @splat(0);
    while (i + 8 <= left.len) : (i += 8) {
        const a: V8 = left[i..][0..8].*;
        const b: V8 = right[i..][0..8].*;
        const diff = @max(a, b) - @min(a, b);
        acc += @as(@Vector(8, u64), diff);
    }
    sum += @reduce(.Add, acc);
    while (i < left.len) : (i += 1) {
        const a = left[i];
        const b = right[i];
        sum += if (a >= b) a - b else b - a;
    }
    return sum;
}

pub fn solve2(parsed: Input) u64 {
    const left = parsed.left;
    const right = parsed.right;
    var total: u64 = 0;
    var i: usize = 0;
    var j: usize = 0;
    while (i < left.len and j < right.len) {
        const v = left[i];
        var cnt_l: u64 = 1;
        i += 1;
        while (i < left.len and left[i] == v) : (i += 1) cnt_l += 1;
        while (j < right.len and right[j] < v) : (j += 1) {}
        var cnt_r: u64 = 0;
        while (j < right.len and right[j] == v) : (j += 1) cnt_r += 1;
        total += @as(u64, v) * cnt_l * cnt_r;
    }
    return total;
}

test "example" {
    const input =
        \\3   4
        \\4   3
        \\2   5
        \\1   3
        \\3   9
        \\3   3
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(u64, 11), solve1(parsed));
    try std.testing.expectEqual(@as(u64, 31), solve2(parsed));
}
