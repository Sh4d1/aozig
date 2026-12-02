const std = @import("std");
const aozig = @import("aozig");

const T = []const u8;

const color_lut: [256]u8 = blk: {
    var lut: [256]u8 = @splat(0);
    lut['r'] = 0;
    lut['o'] = 1;
    lut['y'] = 2;
    lut['g'] = 3;
    lut['b'] = 4;
    lut['v'] = 5;
    break :blk lut;
};

pub fn parse(input: []const u8) !T {
    return std.mem.trim(u8, input, " \t\r\n");
}

/// Each step adds `next - prev` plus 6 whenever `next <= prev` (wrapping to the
/// next cycle). The `next - prev` terms telescope to `last - 0 = last`.
pub fn solve1(input: T) !usize {
    if (input.len == 0) return 0;
    var prev: u8 = 0; // starts at red
    var wraps: usize = 0;
    for (input) |c| {
        const next = color_lut[c];
        wraps += @intFromBool(next <= prev);
        prev = next;
    }
    return wraps * 6 + prev;
}

/// Rearranging greedily drains all copies of the current color (distance 6),
/// then steps backwards through present colors (v -> b -> g -> y -> o). The
/// deficits below 6 across all transitions telescope to `6 - min_nonzero_color`
/// (or 0 if only red / empty).
pub fn solve2(input: T) !usize {
    const order = "oygbv";
    for (order, 1..) |c, idx| {
        if (std.mem.indexOfScalar(u8, input, c) != null) {
            return input.len * 6 - (6 - idx);
        }
    }
    return input.len * 6;
}

test "example" {
    try std.testing.expectEqual(@as(usize, 16), try solve1(try parse("obbvb")));
    try std.testing.expectEqual(@as(usize, 11), try solve1(try parse("roygbv")));
    try std.testing.expectEqual(@as(usize, 30), try solve1(try parse("vbgyor")));
    try std.testing.expectEqual(@as(usize, 35), try solve1(try parse("vvvvvv")));
    try std.testing.expectEqual(@as(usize, 0), try solve1(try parse("")));

    try std.testing.expectEqual(@as(usize, 32), try solve2(try parse("rybryb")));
    try std.testing.expectEqual(@as(usize, 33), try solve2(try parse("vrvbvg")));
    try std.testing.expectEqual(@as(usize, 55), try solve2(try parse("groovyyoyo")));
    try std.testing.expectEqual(@as(usize, 103), try solve2(try parse("roygbvroygbvroygbv")));
    try std.testing.expectEqual(@as(usize, 18), try solve2(try parse("rrr")));
    try std.testing.expectEqual(@as(usize, 0), try solve2(try parse("")));
}
