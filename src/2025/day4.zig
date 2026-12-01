const std = @import("std");
const aozig = @import("aozig");
pub var alloc: std.mem.Allocator = std.heap.page_allocator;

/// Count for cells without a roll: it stays far above 3 however many times
/// neighbors decrement it (at most 8), so cells need no separate check.
const empty = 64;

/// The grid as flat bytes with a one-cell border, so every cell of the
/// original grid has all 8 neighbors and no bounds checks are needed. Each
/// roll holds how many rolls are around it, other cells `empty`.
const Padded = struct {
    counts: []u8,
    stride: usize,

    fn neighborOffsets(self: Padded) [8]isize {
        const s: isize = @intCast(self.stride);
        return .{ -s - 1, -s, -s + 1, -1, 1, s - 1, s, s + 1 };
    }
};

fn offset(i: usize, o: isize) usize {
    return @intCast(@as(isize, @intCast(i)) + o);
}

const lanes = std.simd.suggestVectorLength(u8) orelse 16;
const V = @Vector(lanes, u8);

pub fn parse(input: []const u8) !Padded {
    const width = std.mem.indexOfScalar(u8, input, '\n') orelse input.len;
    const height = (input.len + 1) / (width + 1);
    const stride = width + 2;
    const len = stride * (height + 2);
    // 1 for a roll, 0 otherwise, with room for vector loads past the end.
    const rolls = try alloc.alloc(u8, len + lanes + stride + 1);
    @memset(rolls, 0);
    for (0..height) |y| {
        const row = input[y * (width + 1) ..][0..width];
        for (rolls[(y + 1) * stride + 1 ..][0..width], row) |*r, c| r.* = @intFromBool(c == '@');
    }

    const counts = try alloc.alloc(u8, len + lanes);
    @memset(counts, empty);
    const grid: Padded = .{ .counts = counts, .stride = stride };
    const offsets = grid.neighborOffsets();
    var i = stride + 1;
    while (i < len - stride - 1) : (i += lanes) {
        var sum: V = @splat(0);
        inline for (0..8) |k| sum += rolls[offset(i, offsets[k])..][0..lanes].*;
        const here: V = rolls[i..][0..lanes].*;
        counts[i..][0..lanes].* = @select(u8, here != @as(V, @splat(0)), sum, @as(V, @splat(empty)));
    }
    // The last vector may run into the bottom border: put it back.
    @memset(counts[len - stride - 1 ..], empty);
    return grid;
}

pub fn solve1(grid: Padded) usize {
    var res: usize = 0;
    for (grid.counts) |count| res += @intFromBool(count < 4);
    return res;
}

/// Removing a roll only lowers its neighbors' counts, so the final set doesn't
/// depend on the order: peel rolls off with a stack, pushing a roll once, when
/// its count drops to 3 (rolls below 4 from the start are pushed first). The
/// push is branchless: always written, kept only when it counts.
pub fn solve2(input: Padded) !usize {
    const counts = try alloc.dupe(u8, input.counts);
    const stack = try alloc.alloc(u32, counts.len + 8);
    var top: usize = 0;
    for (counts, 0..) |count, i| {
        stack[top] = @intCast(i);
        top += @intFromBool(count < 4);
    }

    const offsets = input.neighborOffsets();
    var res: usize = 0;
    while (top > 0) {
        top -= 1;
        const i = stack[top];
        counts[i] = empty;
        res += 1;
        inline for (offsets) |o| {
            const n = offset(i, o);
            counts[n] -= 1;
            stack[top] = @intCast(n);
            top += @intFromBool(counts[n] == 3);
        }
    }
    return res;
}

test "example" {
    const input =
        \\..@@.@@@@.
        \\@@@.@.@.@@
        \\@@@@@.@.@@
        \\@.@@@@..@.
        \\@@.@@@@.@@
        \\.@@@@@@@.@
        \\.@.@.@.@@@
        \\@.@@@.@@@@
        \\.@@@@@@@@.
        \\@.@.@@@.@.
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(usize, 13), solve1(parsed));
    try std.testing.expectEqual(@as(usize, 43), try solve2(parsed));
}
