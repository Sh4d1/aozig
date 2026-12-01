const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Coord = struct {
    x: isize,
    y: isize,

    fn parse(line: []const u8) !Coord {
        var parts = std.mem.tokenizeScalar(u8, line, ',');
        const x = try std.fmt.parseInt(isize, parts.next().?, 10);
        const y = try std.fmt.parseInt(isize, parts.next().?, 10);
        return Coord{ .x = x, .y = y };
    }

    fn area(self: Coord, other: Coord) usize {
        const width = @max(self.x, other.x) - @min(self.x, other.x) + 1;
        const height = @max(self.y, other.y) - @min(self.y, other.y) + 1;
        return @intCast(width * height);
    }
};

const T = []Coord;

pub fn parse(input: []const u8) !T {
    var lines = std.mem.tokenizeScalar(u8, input, '\n');
    var res: std.array_list.Aligned(Coord, null) = .empty;

    while (lines.next()) |line| {
        try res.append(alloc, try Coord.parse(line));
    }
    return res.toOwnedSlice(alloc);
}

pub fn solve1(input: T) !usize {
    var res: usize = 0;
    for (input, 0..) |c1, i| {
        for (input[i + 1 ..]) |c2| {
            const a = c1.area(c2);
            if (a > res) res = a;
        }
    }
    return res;
}

/// Compressed axis: sorted distinct coordinates, each with its cell index.
/// Cells alternate between a coordinate and the open gap after it (only when
/// that gap holds at least one tile), with an outside cell at both ends.
const Axis = struct {
    values: []isize,
    cells: []u32,
    len: u32,

    fn init(coords: []isize) !Axis {
        std.mem.sort(isize, coords, {}, std.sort.asc(isize));
        var n: usize = 0;
        for (coords) |v| {
            if (n == 0 or coords[n - 1] != v) {
                coords[n] = v;
                n += 1;
            }
        }
        const values = coords[0..n];
        const cells = try alloc.alloc(u32, n);
        var cell: u32 = 1;
        for (values, 0..) |v, i| {
            cells[i] = cell;
            cell += 1;
            if (i + 1 < n and values[i + 1] > v + 1) cell += 1;
        }
        return .{ .values = values, .cells = cells, .len = cell + 1 };
    }

    fn cellOf(self: Axis, v: isize) u32 {
        const i = std.sort.lowerBound(isize, self.values, v, struct {
            fn order(a: isize, b: isize) std.math.Order {
                return std.math.order(a, b);
            }
        }.order);
        return self.cells[i];
    }
};

/// Compress the polygon to a grid where each cell is uniformly inside or
/// outside, flood the outside, and answer "is this rectangle fully inside"
/// with a prefix sum of outside cells.
pub fn solve2(input: T) !usize {
    const n = input.len;
    const xs = try alloc.alloc(isize, n);
    const ys = try alloc.alloc(isize, n);
    for (input, 0..) |c, i| {
        xs[i] = c.x;
        ys[i] = c.y;
    }
    const ax = try Axis.init(xs);
    const ay = try Axis.init(ys);
    const w: usize = ax.len;
    const h: usize = ay.len;

    const cx = try alloc.alloc(u32, n);
    const cy = try alloc.alloc(u32, n);
    for (input, 0..) |c, i| {
        cx[i] = ax.cellOf(c.x);
        cy[i] = ay.cellOf(c.y);
    }

    // Bit 0: on the boundary. Bit 1: a vertical edge crosses this row here,
    // counting rows [min, max) so that vertices are counted once (ray casting).
    const boundary = 1;
    const crossing = 2;
    const grid = try alloc.alloc(u8, w * h);
    @memset(grid, 0);
    for (0..n) |i| {
        const j = (i + 1) % n;
        const y0 = @min(cy[i], cy[j]);
        const y1 = @max(cy[i], cy[j]);
        for (y0..y1 + 1) |y| {
            for (@min(cx[i], cx[j])..@max(cx[i], cx[j]) + 1) |x| grid[y * w + x] |= boundary;
        }
        if (cx[i] == cx[j]) {
            for (y0..y1) |y| grid[y * w + cx[i]] ^= crossing;
        }
    }

    // outside[y][x]: outside cells in [0, x) × [0, y). A cell off the boundary
    // is outside when an even number of edges cross its row to its left.
    const stride = w + 1;
    const outside = try alloc.alloc(u32, stride * (h + 1));
    @memset(outside[0..stride], 0);
    for (0..h) |y| {
        const row = outside[(y + 1) * stride ..][0..stride];
        const above = outside[y * stride ..][0..stride];
        const cells = grid[y * w ..][0..w];
        row[0] = 0;
        var run: u32 = 0;
        var inside = false;
        for (cells, 0..) |cell, x| {
            inside = inside != (cell & crossing != 0);
            run += @intFromBool(cell & boundary == 0 and !inside);
            row[x + 1] = above[x + 1] + run;
        }
    }

    var res: usize = 0;
    for (input, 0..) |c1, i| {
        for (input[i + 1 ..], i + 1..) |c2, j| {
            const a = c1.area(c2);
            if (a <= res) continue;
            const x0 = @min(cx[i], cx[j]);
            const x1 = @max(cx[i], cx[j]) + 1;
            const y0 = @min(cy[i], cy[j]);
            const y1 = @max(cy[i], cy[j]) + 1;
            const count = outside[y1 * stride + x1] + outside[y0 * stride + x0] -
                outside[y0 * stride + x1] - outside[y1 * stride + x0];
            if (count == 0) res = a;
        }
    }
    return res;
}

test "example" {
    const input =
        \\7,1
        \\11,1
        \\11,7
        \\9,7
        \\9,5
        \\2,5
        \\2,3
        \\7,3
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(usize, 50), try solve1(parsed));
    try std.testing.expectEqual(@as(usize, 24), try solve2(parsed));
}
