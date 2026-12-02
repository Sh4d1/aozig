const std = @import("std");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

pub fn parse(input: []const u8) ![][]const u8 {
    var res: std.ArrayList([]const u8) = .empty;
    var start: usize = 0;
    for (input, 0..) |c, i| {
        if (c == '\n') {
            if (i > start) try res.append(alloc, input[start..i]);
            start = i + 1;
        }
    }
    if (start < input.len) try res.append(alloc, input[start..]);
    return res.toOwnedSlice(alloc);
}

const lanes = std.simd.suggestVectorLength(u8) orelse 32;
const V = @Vector(lanes, u8);

inline fn indexOfMax(slice: []const u8) usize {
    var best: u8 = 0;
    var i: usize = 0;
    while (i + lanes <= slice.len) : (i += lanes) {
        const v: V = slice[i..][0..lanes].*;
        const m = @reduce(.Max, v);
        if (m > best) {
            best = m;
            if (best == '9') break;
        }
    }
    while (i < slice.len) : (i += 1) {
        if (slice[i] > best) {
            best = slice[i];
            if (best == '9') break;
        }
    }
    return std.mem.indexOfScalar(u8, slice, best).?;
}

pub fn solve1(input: [][]const u8) usize {
    var res: usize = 0;
    for (input) |bat| {
        const first = indexOfMax(bat[0 .. bat.len - 1]);
        const second = first + 1 + indexOfMax(bat[first + 1 ..]);
        res += @as(usize, bat[first] - '0') * 10 + (bat[second] - '0');
    }
    return res;
}

pub fn solve2(input: [][]const u8) usize {
    const size = 12;
    var res: usize = 0;
    for (input) |bat| {
        var start: usize = 0;
        var value: usize = 0;
        for (0..size) |pos| {
            const remaining = size - pos;
            const end = bat.len - remaining + 1;
            const off = indexOfMax(bat[start..end]);
            const idx = start + off;
            value = value * 10 + (bat[idx] - '0');
            start = idx + 1;
        }
        res += value;
    }
    return res;
}

test "example" {
    const input =
        \\987654321111111
        \\811111111111119
        \\234234234234278
        \\818181911112111
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(usize, 357), solve1(parsed));
    try std.testing.expectEqual(@as(usize, 3121910778619), solve2(parsed));
}
