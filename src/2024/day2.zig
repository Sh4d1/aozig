const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

pub const Input = struct {
    vals: []i16,
    lens: []u16,
};

pub fn parse(input: []const u8) !Input {
    const vals = try alloc.alloc(i16, input.len / 2 + 2);
    const lens = try alloc.alloc(u16, input.len / 2 + 2);

    var n_vals: usize = 0;
    var n_lines: usize = 0;
    var i: usize = 0;
    var start: usize = 0;

    // SIMD separator-mask parser: finds all ' ' / '\n' / '\r' in 64-byte chunks
    const zero_v: @Vector(64, u8) = @splat('0');
    const nl_v: @Vector(64, u8) = @splat('\n');
    while (i + 64 <= input.len) {
        const chunk: @Vector(64, u8) = input[i..][0..64].*;
        var sep_mask: u64 = @bitCast(chunk < zero_v);
        const nl_mask: u64 = @bitCast(chunk == nl_v);
        if (sep_mask == 0) break;
        var cur: usize = 0;
        while (sep_mask != 0) {
            const sep_idx: usize = @ctz(sep_mask);
            sep_mask &= sep_mask - 1;
            const nlen = sep_idx - cur;
            if (nlen == 2) {
                vals[n_vals] = @as(i16, input[i + cur] - '0') * 10 + (input[i + cur + 1] - '0');
                n_vals += 1;
            } else if (nlen == 1) {
                vals[n_vals] = input[i + cur] - '0';
                n_vals += 1;
            } else if (nlen > 2) {
                var v: i16 = 0;
                for (input[i + cur .. i + sep_idx]) |ch| {
                    v = v * 10 + (ch - '0');
                }
                vals[n_vals] = v;
                n_vals += 1;
            }
            if ((nl_mask & (@as(u64, 1) << @intCast(sep_idx))) != 0) {
                lens[n_lines] = @intCast(n_vals - start);
                n_lines += 1;
                start = n_vals;
            }
            cur = sep_idx + 1;
        }
        i += cur;
    }

    // General tail / fallback for EOF or 32+ digit tokens
    while (i < input.len) {
        const c = input[i];
        if (c == '\n' or c == '\r') {
            if (n_vals > start) {
                lens[n_lines] = @intCast(n_vals - start);
                n_lines += 1;
                start = n_vals;
            }
            i += 1;
            continue;
        }
        if (c == ' ') {
            i += 1;
            continue;
        }
        var v: i16 = 0;
        while (i < input.len) {
            const d = input[i] -% '0';
            if (d > 9) break;
            v = v * 10 + d;
            i += 1;
        }
        vals[n_vals] = v;
        n_vals += 1;
    }
    if (n_vals > start) {
        lens[n_lines] = @intCast(n_vals - start);
        n_lines += 1;
    }

    return .{
        .vals = vals[0..n_vals],
        .lens = lens[0..n_lines],
    };
}

inline fn validDiff(a: i16, b: i16, comptime inc: bool) bool {
    const d = if (inc) b - a else a - b;
    return @as(u16, @bitCast(d -% 1)) < 3;
}

fn isSafe(r: []const i16) bool {
    if (r.len < 2) return true;
    if (r[1] > r[0]) {
        for (0..r.len - 1) |k| {
            if (!validDiff(r[k], r[k + 1], true)) return false;
        }
        return true;
    } else {
        for (0..r.len - 1) |k| {
            if (!validDiff(r[k], r[k + 1], false)) return false;
        }
        return true;
    }
}

inline fn checkDirWithDampener(r: []const i16, comptime inc: bool) bool {
    var k: usize = 0;
    while (k < r.len - 1) : (k += 1) {
        if (!validDiff(r[k], r[k + 1], inc)) {
            // Try removing k (pairs before k-1 are already valid)
            var ok_k = true;
            if (k > 0 and k + 1 < r.len) {
                if (!validDiff(r[k - 1], r[k + 1], inc)) ok_k = false;
            }
            if (ok_k) {
                var m = k + 1;
                while (m + 1 < r.len) : (m += 1) {
                    if (!validDiff(r[m], r[m + 1], inc)) {
                        ok_k = false;
                        break;
                    }
                }
                if (ok_k) return true;
            }

            // Try removing k + 1 (pairs up to k are already valid)
            if (k + 2 >= r.len) return true;
            if (!validDiff(r[k], r[k + 2], inc)) return false;
            var m = k + 2;
            while (m + 1 < r.len) : (m += 1) {
                if (!validDiff(r[m], r[m + 1], inc)) return false;
            }
            return true;
        }
    }
    return true;
}

fn isSafeDampened(r: []const i16) bool {
    if (r.len <= 2) return true;
    if (r[r.len - 1] > r[0]) {
        return checkDirWithDampener(r, true) or checkDirWithDampener(r, false);
    } else {
        return checkDirWithDampener(r, false) or checkDirWithDampener(r, true);
    }
}

pub fn solve1(parsed: Input) usize {
    var count: usize = 0;
    var off: usize = 0;
    for (parsed.lens) |len| {
        const r = parsed.vals[off..][0..len];
        off += len;
        count += @intFromBool(isSafe(r));
    }
    return count;
}

pub fn solve2(parsed: Input) usize {
    var count: usize = 0;
    var off: usize = 0;
    for (parsed.lens) |len| {
        const r = parsed.vals[off..][0..len];
        off += len;
        count += @intFromBool(isSafeDampened(r));
    }
    return count;
}

test "example" {
    const input =
        \\7 6 4 2 1
        \\1 2 7 8 9
        \\9 7 6 2 1
        \\1 3 2 4 5
        \\8 6 4 4 1
        \\1 3 6 7 9
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(usize, 2), solve1(parsed));
    try std.testing.expectEqual(@as(usize, 4), solve2(parsed));
}
