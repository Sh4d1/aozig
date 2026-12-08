const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Input = struct {
    seed: []const u8,
    start: u64,
    length: usize,
};

const T = Input;

pub fn parse(input: []const u8) !T {
    var seed: []const u8 = "";
    var start: u64 = 0;
    var length: usize = 0;

    var it = std.mem.tokenizeAny(u8, input, "\r\n");
    while (it.next()) |line| {
        if (std.mem.startsWith(u8, line, "Seed: ")) {
            seed = line["Seed: ".len..];
        } else if (std.mem.startsWith(u8, line, "Password start: ")) {
            start = try std.fmt.parseInt(u64, line["Password start: ".len..], 10);
        } else if (std.mem.startsWith(u8, line, "Password length: ")) {
            length = try std.fmt.parseInt(usize, line["Password length: ".len..], 10);
        }
    }

    return .{
        .seed = seed,
        .start = start,
        .length = length,
    };
}

inline fn isqrt64(x: u64) u64 {
    var r: u64 = @intFromFloat(@sqrt(@as(f64, @floatFromInt(x))));
    while ((r + 1) * (r + 1) <= x) : (r += 1) {}
    while (r * r > x) : (r -= 1) {}
    return r;
}

inline fn charAt(seed: []const u8, pos0: u64) u8 {
    const l: u64 = seed.len;
    var p = pos0;
    while (p >= l) {
        const d = p - l;
        const r = isqrt64(8 * d + 1);
        const n = (r + 1) >> 1;
        const k = d - ((n * (n - 1)) >> 1);
        p = 2 * n - 2 - k;
    }
    return seed[@intCast(p)];
}

fn solveRange(seed: []const u8, start1: u64, length: usize) ![]const u8 {
    const out = try alloc.alloc(u8, length);
    const base = start1 - 1;
    for (0..length) |i| {
        out[i] = charAt(seed, base + i);
    }
    return out;
}

pub fn solve1(input: T) ![]const u8 {
    return solveRange(input.seed, input.start, input.length);
}

pub fn solve2(input: T) ![]const u8 {
    return solveRange(input.seed, input.start + 100_000_000_000_000, input.length);
}

test "example" {
    const input =
        \\Seed: abcde
        \\Password start: 60
        \\Password length: 8
    ;
    const parsed = try parse(input);
    try std.testing.expectEqualStrings("dceacbed", try solve1(parsed));
    try std.testing.expectEqualStrings("edebcaac", try solve2(parsed));
}
