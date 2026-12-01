const std = @import("std");
const aozig = @import("aozig");
pub var alloc: std.mem.Allocator = std.heap.page_allocator;

/// The grid as flat bytes with a one-cell border of '.', so every cell of the
/// original grid has all 8 neighbors and no bounds checks are needed.
const Padded = struct {
    cells: []u8,
    stride: usize,
    /// Rolls around each roll (only meaningful where cells[i] == '@')
    counts: []u8,

    fn neighborOffsets(self: Padded) [8]isize {
        const s: isize = @intCast(self.stride);
        return .{ -s - 1, -s, -s + 1, -1, 1, s - 1, s, s + 1 };
    }

    fn rolls(self: Padded, i: usize) u8 {
        var count: u8 = 0;
        for (self.neighborOffsets()) |o| count += @intFromBool(self.cells[offset(i, o)] == '@');
        return count;
    }
};

fn offset(i: usize, o: isize) usize {
    return @intCast(@as(isize, @intCast(i)) + o);
}

pub fn parse(input: []const u8) !Padded {
    const width = std.mem.indexOfScalar(u8, input, '\n') orelse input.len;
    const height = (input.len + 1) / (width + 1);
    const stride = width + 2;
    const cells = try alloc.alloc(u8, stride * (height + 2));
    @memset(cells, '.');
    for (0..height) |y| {
        @memcpy(cells[(y + 1) * stride + 1 ..][0..width], input[y * (width + 1) ..][0..width]);
    }
    var grid: Padded = .{ .cells = cells, .stride = stride, .counts = try alloc.alloc(u8, cells.len) };
    for (cells, 0..) |c, i| {
        if (c == '@') grid.counts[i] = grid.rolls(i);
    }
    return grid;
}

pub fn solve1(grid: Padded) usize {
    var res: usize = 0;
    for (grid.cells, grid.counts) |c, count| {
        if (c == '@' and count < 4) res += 1;
    }
    return res;
}

/// Removing a roll only lowers its neighbors' counts, so the final set doesn't
/// depend on the order: peel rolls off with a stack, pushing a roll once, when
/// its count drops below 4.
pub fn solve2(input: Padded) !usize {
    const grid: Padded = .{
        .cells = try alloc.dupe(u8, input.cells),
        .stride = input.stride,
        .counts = try alloc.dupe(u8, input.counts),
    };
    const counts = grid.counts;
    var stack: std.ArrayList(u32) = .empty;

    for (grid.cells, counts, 0..) |c, count, i| {
        if (c == '@' and count < 4) try stack.append(alloc, @intCast(i));
    }

    const offsets = grid.neighborOffsets();
    var res: usize = 0;
    while (stack.pop()) |i| {
        grid.cells[i] = '.';
        res += 1;
        for (offsets) |o| {
            const n = offset(i, o);
            if (grid.cells[n] != '@') continue;
            counts[n] -= 1;
            if (counts[n] == 3) try stack.append(alloc, @intCast(n));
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
