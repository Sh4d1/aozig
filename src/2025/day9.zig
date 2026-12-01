const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Coord = struct {
    x: i64,
    y: i64,

    fn area(self: Coord, other: Coord) u64 {
        return (@abs(self.x - other.x) + 1) * (@abs(self.y - other.y) + 1);
    }
};

const T = []Coord;

pub fn parse(input: []const u8) !T {
    var res: std.ArrayList(Coord) = .empty;
    var nums: [2]i64 = .{ 0, 0 };
    var k: usize = 0;
    for (input) |c| {
        switch (c) {
            '0'...'9' => nums[k] = nums[k] * 10 + (c - '0'),
            ',' => k = 1,
            '\n' => {
                try res.append(alloc, .{ .x = nums[0], .y = nums[1] });
                nums = .{ 0, 0 };
                k = 0;
            },
            else => return error.InvalidInput,
        }
    }
    if (k == 1) try res.append(alloc, .{ .x = nums[0], .y = nums[1] });
    return res.toOwnedSlice(alloc);
}

const lanes = std.simd.suggestVectorLength(f64) orelse 4;
const F = @Vector(lanes, f64);

/// Largest rectangle over all pairs, with SIMD (f64 is exact for these areas)
pub fn solve1(input: T) !u64 {
    const n = input.len;
    const xs = try alloc.alloc(f64, n);
    const ys = try alloc.alloc(f64, n);
    for (input, xs, ys) |c, *x, *y| {
        x.* = @floatFromInt(c.x);
        y.* = @floatFromInt(c.y);
    }
    const one: F = @splat(1);
    // Independent accumulators, so the max chain doesn't limit throughput.
    const unroll = 4;
    var best: [unroll]F = @splat(@splat(0));
    var scalar_best: u64 = 0;
    for (input, 0..) |c, i| {
        const cx: F = @splat(xs[i]);
        const cy: F = @splat(ys[i]);
        var j = i + 1;
        while (j + unroll * lanes <= n) : (j += unroll * lanes) {
            inline for (&best, 0..) |*acc, u| {
                const w = @abs(@as(F, xs[j + u * lanes ..][0..lanes].*) - cx) + one;
                const h = @abs(@as(F, ys[j + u * lanes ..][0..lanes].*) - cy) + one;
                const area = w * h;
                acc.* = @select(f64, area > acc.*, area, acc.*);
            }
        }
        for (input[j..]) |other| scalar_best = @max(scalar_best, c.area(other));
    }
    var vbest = best[0];
    for (best[1..]) |acc| vbest = @select(f64, acc > vbest, acc, vbest);
    return @max(scalar_best, @as(u64, @intFromFloat(@reduce(.Max, vbest))));
}

/// Sorted distinct values of `coords` (sorted in place), and each input value's index
fn compress(coords: []i64, indices: []u32) ![]i64 {
    const original = try alloc.dupe(i64, coords);
    std.mem.sort(i64, coords, {}, std.sort.asc(i64));
    var n: usize = 0;
    for (coords) |v| {
        if (n == 0 or coords[n - 1] != v) {
            coords[n] = v;
            n += 1;
        }
    }
    const values = coords[0..n];
    for (original, indices) |v, *index| {
        index.* = @intCast(std.sort.lowerBound(i64, values, v, struct {
            fn order(a: i64, b: i64) std.math.Order {
                return std.math.order(a, b);
            }
        }.order));
    }
    return values;
}

fn coordAt(values: []const i64, k: usize) f64 {
    return @floatFromInt(values[k]);
}

/// Rows of bits in u64 words
const Bits = struct {
    words: []u64,
    per_row: usize,

    fn init(rows: usize, len: usize) !Bits {
        const per_row = std.math.divCeil(usize, len, 64) catch unreachable;
        const words = try alloc.alloc(u64, rows * per_row);
        @memset(words, 0);
        return .{ .words = words, .per_row = per_row };
    }

    fn row(self: Bits, r: usize) []u64 {
        return self.words[r * self.per_row ..][0..self.per_row];
    }

    /// Flip bits [from, to) of row `r`
    fn flip(self: Bits, r: usize, from: usize, to: usize) void {
        const words = self.row(r);
        for (from..to) |b| words[b / 64] ^= @as(u64, 1) << @intCast(b % 64);
    }

    /// Turn each row into the running XOR of the rows up to it.
    fn accumulate(self: Bits) void {
        for (1..self.words.len / self.per_row) |r| {
            for (self.row(r), self.row(r - 1)) |*w, prev| w.* ^= prev;
        }
    }

    /// First clear bit at or after `start`, or `len`
    fn firstClearFrom(self: Bits, r: usize, start: usize, len: usize) usize {
        if (start >= len) return start;
        const words = self.row(r);
        var w = start / 64;
        var word = ~words[w] & (~@as(u64, 0) << @intCast(start % 64));
        while (true) {
            if (word != 0) return @min(w * 64 + @ctz(word), len);
            w += 1;
            if (w == words.len) return len;
            word = ~words[w];
        }
    }

    /// One past the last clear bit before `end`, or 0
    fn lastClearBefore(self: Bits, r: usize, end: usize) usize {
        if (end == 0) return 0;
        const words = self.row(r);
        var w = (end - 1) / 64;
        var word = ~words[w] & (~@as(u64, 0) >> @intCast(63 - (end - 1) % 64));
        while (true) {
            if (word != 0) return w * 64 + 64 - @clz(word);
            if (w == 0) return 0;
            w -= 1;
            word = ~words[w];
        }
    }
};

/// Every edge lies on a line between compressed coordinates, so each open
/// block between them is entirely inside or outside the polygon. The outside
/// is connected to infinity, so a rectangle is inside the polygon exactly when
/// its four sides are: when the blocks along each side, on its inner side, are
/// all inside. Each side starts at a corner, so with the vertices sorted by x,
/// the check is how far the strips of blocks from each corner stay inside
/// (their "reach"), compared for all pairs at once with SIMD.
/// Flat rectangles cover no block and use the direct edge test.
pub fn solve2(input: T) !u64 {
    const n = input.len;
    const cx = try alloc.alloc(u32, n);
    const cy = try alloc.alloc(u32, n);
    const xs_buf = try alloc.alloc(i64, n);
    const ys_buf = try alloc.alloc(i64, n);
    for (input, xs_buf, ys_buf) |c, *x, *y| {
        x.* = c.x;
        y.* = c.y;
    }
    const xs = try compress(xs_buf, cx);
    const ys = try compress(ys_buf, cy);
    const bw = xs.len - 1;
    const bh = ys.len - 1;

    // Inside blocks, as rows (bit x of row y) and as columns (bit y of column x):
    // flip each edge's crossings, then a running XOR gives the inside parity.
    const rows = try Bits.init(bh, bw);
    const cols = try Bits.init(bw, bh);
    for (0..n) |i| {
        const j = (i + 1) % n;
        if (cy[i] == cy[j] and cy[i] < bh) rows.flip(cy[i], @min(cx[i], cx[j]), @max(cx[i], cx[j]));
        if (cx[i] == cx[j] and cx[i] < bw) cols.flip(cx[i], @min(cy[i], cy[j]), @max(cy[i], cy[j]));
    }
    rows.accumulate();
    cols.accumulate();

    // Vertices in x order (edges above needed the polygon's order).
    const order = try alloc.alloc(u32, n);
    for (order, 0..) |*o, i| o.* = @intCast(i);
    std.mem.sort(u32, order, input, struct {
        fn lessThan(pts: T, a: u32, b: u32) bool {
            return pts[a].x < pts[b].x;
        }
    }.lessThan);

    // Reaches, as real coordinates. Pairs are (i, j) with j to the right of i:
    // i's sides go right and up or down, j's go left and up or down.
    // Padded with infinity for the vector loads past the end: those pairs fail.
    const cap = n + lanes;
    var cols_f: [10][]f64 = undefined;
    for (&cols_f) |*c| {
        c.* = try alloc.alloc(f64, cap);
        @memset(c.*, std.math.inf(f64));
    }
    const fx, const fy, const right_up, const right_down, const up_right, const down_right, const left_up, const left_down, const up_left, const down_left = cols_f;
    for (order, 0..) |v, i| {
        const c = input[v];
        const x = cx[v];
        const y = cy[v];
        fx[i] = @floatFromInt(c.x);
        fy[i] = @floatFromInt(c.y);
        // Along the block row above (y) or below (y - 1) the vertex.
        right_up[i] = coordAt(xs, if (y < bh) rows.firstClearFrom(y, x, bw) else x);
        right_down[i] = coordAt(xs, if (y > 0) rows.firstClearFrom(y - 1, x, bw) else x);
        left_up[i] = coordAt(xs, if (y < bh) rows.lastClearBefore(y, x) else x);
        left_down[i] = coordAt(xs, if (y > 0) rows.lastClearBefore(y - 1, x) else x);
        // Along the block column right (x) or left (x - 1) of the vertex.
        up_right[i] = coordAt(ys, if (x < bw) cols.firstClearFrom(x, y, bh) else y);
        down_right[i] = coordAt(ys, if (x < bw) cols.lastClearBefore(x, y) else y);
        up_left[i] = coordAt(ys, if (x > 0) cols.firstClearFrom(x - 1, y, bh) else y);
        down_left[i] = coordAt(ys, if (x > 0) cols.lastClearBefore(x - 1, y) else y);
    }

    const one: F = @splat(1);
    const zero: F = @splat(0);
    var best: F = @splat(0);
    for (0..n) |i| {
        const px: F = @splat(fx[i]);
        const py: F = @splat(fy[i]);
        const i_right_up: F = @splat(right_up[i]);
        const i_right_down: F = @splat(right_down[i]);
        const i_up: F = @splat(up_right[i]);
        const i_down: F = @splat(down_right[i]);
        // j is sorted by x: past i's reach to the right, nothing is valid.
        const reach = @max(right_up[i], right_down[i]);
        var end = i + 1;
        while (end < n and fx[end] <= reach) end += 1;
        var j = i + 1;
        while (j < end) : (j += lanes) {
            const qx: F = fx[j..][0..lanes].*;
            const qy: F = fy[j..][0..lanes].*;
            const above = qy > py;
            const dy = @abs(qy - py);
            // Each condition as a slack that must be >= 0. Sides from i: along
            // x on the row facing j, along y; sides from j: back along x on
            // the row facing i, along y. Not flat: dx, dy >= 1.
            const slacks = [_]F{
                @select(f64, above, i_right_up, i_right_down) - qx,
                i_up - qy,
                qy - i_down,
                px - @select(f64, above, @as(F, left_down[j..][0..lanes].*), @as(F, left_up[j..][0..lanes].*)),
                @as(F, up_left[j..][0..lanes].*) - py,
                py - @as(F, down_left[j..][0..lanes].*),
                @min(qx - px, dy) - one,
            };
            // Not @min: that also handles NaN, which costs two more instructions.
            var slack = slacks[0];
            inline for (slacks[1..]) |sl| slack = @select(f64, sl < slack, sl, slack);
            const area = (qx - px + one) * (dy + one);
            best = @select(f64, (slack >= zero) & (area > best), area, best);
        }
    }
    var res: u64 = @intFromFloat(@reduce(.Max, best));

    // A flat rectangle can only win when every real one is thinner than it.
    const flat_max: u64 = @intCast(@max(xs[xs.len - 1] - xs[0], ys[ys.len - 1] - ys[0]) + 1);
    if (res < flat_max) {
        for (input, 0..) |c1, i| {
            for (input[i + 1 ..]) |c2| {
                if (c1.x != c2.x and c1.y != c2.y) continue;
                const a = c1.area(c2);
                if (a > res and isValid(c1, c2, input)) res = a;
            }
        }
    }
    return res;
}

/// Direct test: no polygon edge passes through the rectangle's interior
fn isValid(c1: Coord, c2: Coord, points: []const Coord) bool {
    const min_x = @min(c1.x, c2.x);
    const max_x = @max(c1.x, c2.x);
    const min_y = @min(c1.y, c2.y);
    const max_y = @max(c1.y, c2.y);

    for (0..points.len) |i| {
        const curr = points[i];
        const next = points[(i + 1) % points.len];

        if (curr.x == next.x) {
            if (curr.x > min_x and curr.x < max_x) {
                const y1 = @min(curr.y, next.y);
                const y2 = @max(curr.y, next.y);
                if (y1 < max_y and y2 > min_y) return false;
            }
        } else {
            if (curr.y > min_y and curr.y < max_y) {
                const x1 = @min(curr.x, next.x);
                const x2 = @max(curr.x, next.x);
                if (x1 < max_x and x2 > min_x) return false;
            }
        }
    }
    return true;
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
