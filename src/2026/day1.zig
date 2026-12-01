const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const T = []const u8;

pub fn parse(input: []const u8) !T {
    return input;
}

pub fn solve1(input: T) !usize {
    _ = input;
    return 0;
}

pub fn solve2(input: T) !usize {
    _ = input;
    return 0;
}

test "example" {
    const input =
        \\
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(usize, 0), try solve1(parsed));
    try std.testing.expectEqual(@as(usize, 0), try solve2(parsed));
}
