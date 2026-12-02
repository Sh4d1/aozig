const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

pub fn parse(input: []const u8) ![]i32 {
    var rotations: std.ArrayList(i32) = .empty;
    try rotations.ensureTotalCapacity(alloc, input.len / 3);
    var i: usize = 0;
    while (i < input.len) {
        const c = input[i];
        if (c == '\n' or c == '\r') {
            i += 1;
            continue;
        }
        const neg = switch (c) {
            'L' => true,
            'R' => false,
            else => return error.InvalidInput,
        };
        i += 1;
        var dist: i32 = 0;
        while (i < input.len) {
            const d = input[i] -% '0';
            if (d > 9) break;
            dist = dist * 10 + d;
            i += 1;
        }
        rotations.appendAssumeCapacity(if (neg) -dist else dist);
    }
    return rotations.toOwnedSlice(alloc);
}

pub fn solve1(rotations: []i32) usize {
    var pos: i32 = 50;
    var res: usize = 0;
    for (rotations) |rot| {
        if (rot < 0) {
            const rem: i32 = @intCast(@as(u32, @intCast(-rot)) % 100);
            pos -= rem;
            if (pos < 0) pos += 100;
        } else {
            const rem: i32 = @intCast(@as(u32, @intCast(rot)) % 100);
            pos += rem;
            if (pos >= 100) pos -= 100;
        }
        res += @intFromBool(pos == 0);
    }
    return res;
}

pub fn solve2(rotations: []i32) usize {
    var pos: i32 = 50;
    var res: usize = 0;
    for (rotations) |rot| {
        if (rot < 0) {
            const dist: u32 = @intCast(-rot);
            res += dist / 100;
            const rem: i32 = @intCast(dist % 100);
            if (pos != 0 and pos < rem) res += 1;
            pos -= rem;
            if (pos < 0) pos += 100;
        } else {
            const dist: u32 = @intCast(rot);
            res += dist / 100;
            const rem: i32 = @intCast(dist % 100);
            if (100 - pos < rem) res += 1;
            pos += rem;
            if (pos >= 100) pos -= 100;
        }
        res += @intFromBool(pos == 0);
    }
    return res;
}

test "example" {
    const input =
        \\L68
        \\L30
        \\R48
        \\L5
        \\R60
        \\L55
        \\L1
        \\L99
        \\R14
        \\L82
    ;
    const res = try parse(input);
    try std.testing.expectEqual(@as(usize, 3), solve1(res));
    try std.testing.expectEqual(@as(usize, 6), solve2(res));
}
