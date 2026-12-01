const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const UnionFind = struct {
    parent: []usize,
    size: []usize,

    fn init(allocator: std.mem.Allocator, n: usize) !UnionFind {
        const parent = try allocator.alloc(usize, n);
        const size = try allocator.alloc(usize, n);
        @memset(size, 1);
        for (0..n) |i| parent[i] = i;
        return .{ .parent = parent, .size = size };
    }

    fn find(self: *UnionFind, x: usize) usize {
        if (self.parent[x] != x) {
            self.parent[x] = self.find(self.parent[x]);
        }
        return self.parent[x];
    }

    fn merge(self: *UnionFind, x: usize, y: usize) bool {
        const xf = self.find(x);
        const yf = self.find(y);
        if (xf == yf) return false;

        if (self.size[xf] < self.size[yf]) {
            self.parent[xf] = yf;
            self.size[yf] += self.size[xf];
        } else {
            self.parent[yf] = xf;
            self.size[xf] += self.size[yf];
        }

        return true;
    }
};

const Coord3 = struct {
    x: i64,
    y: i64,
    z: i64,

    fn distSquared(self: Coord3, other: Coord3) i64 {
        const dx = self.x - other.x;
        const dy = self.y - other.y;
        const dz = self.z - other.z;
        return dx * dx + dy * dy + dz * dz;
    }
};

const T = []Coord3;

pub fn parse(input: []const u8) !T {
    var lines = std.mem.tokenizeScalar(u8, input, '\n');
    var res: std.array_list.Aligned(Coord3, null) = .empty;
    while (lines.next()) |line| {
        var split = std.mem.splitScalar(u8, line, ',');
        try res.append(alloc, .{
            .x = try std.fmt.parseInt(i64, split.next().?, 10),
            .y = try std.fmt.parseInt(i64, split.next().?, 10),
            .z = try std.fmt.parseInt(i64, split.next().?, 10),
        });
    }
    return res.toOwnedSlice(alloc);
}

/// A pair of boxes packed as distance << 20 | i << 10 | j, so pairs sort by distance.
const Pair = u64;
const index_bits = 10;

fn pack(dist: i64, i: usize, j: usize) Pair {
    return @as(u64, @intCast(dist)) << (2 * index_bits) | @as(u64, i) << index_bits | j;
}

fn pairDist(p: Pair) u64 {
    return p >> (2 * index_bits);
}

/// Columns of the boxes sorted by x, padded with infinity to whole vectors
const Columns = struct {
    xs: []f64,
    ys: []f64,
    zs: []f64,
    n: usize,

    fn init(boxes: []const Coord3) !Columns {
        const cap = std.mem.alignForward(usize, boxes.len + 1, lanes);
        const inf = std.math.inf(f64);
        const cols: Columns = .{
            .xs = try alloc.alloc(f64, cap),
            .ys = try alloc.alloc(f64, cap),
            .zs = try alloc.alloc(f64, cap),
            .n = boxes.len,
        };
        for (0..cap) |i| {
            cols.xs[i] = if (i < boxes.len) @floatFromInt(boxes[i].x) else inf;
            cols.ys[i] = if (i < boxes.len) @floatFromInt(boxes[i].y) else inf;
            cols.zs[i] = if (i < boxes.len) @floatFromInt(boxes[i].z) else inf;
        }
        return cols;
    }

    /// Every pair at squared distance <= `limit`
    fn pairsWithin(cols: Columns, limit: f64, out: *std.ArrayList(Pair)) !void {
        out.clearRetainingCapacity();
        const limit_v: F = @splat(limit);
        for (0..cols.n) |i| {
            const c: [3]F = .{ @splat(cols.xs[i]), @splat(cols.ys[i]), @splat(cols.zs[i]) };
            var j = i + 1;
            while (j < cols.n) : (j += lanes) {
                // Sorted by x: once dx alone is too far, so is everything after.
                const first_dx = cols.xs[j] - cols.xs[i];
                if (first_dx * first_dx > limit) break;
                const dx = @as(F, cols.xs[j..][0..lanes].*) - c[0];
                const dy = @as(F, cols.ys[j..][0..lanes].*) - c[1];
                const dz = @as(F, cols.zs[j..][0..lanes].*) - c[2];
                const d = dx * dx + dy * dy + dz * dz;
                const within = d <= limit_v;
                if (!@reduce(.Or, within)) continue;
                inline for (0..lanes) |l| {
                    if (within[l]) try out.append(alloc, pack(@intFromFloat(d[l]), i, j + l));
                }
            }
        }
    }
};

pub fn solve1(input: T) !usize {
    if (input.len > 1 << index_bits) return error.TooManyBoxes;
    const connections: usize = if (input.len == 20) 10 else 1000;
    if (input.len * (input.len - 1) / 2 < connections) return error.NotEnoughPairs;

    const boxes = try alloc.dupe(Coord3, input);
    std.mem.sort(Coord3, boxes, {}, struct {
        fn lessThan(_: void, a: Coord3, b: Coord3) bool {
            return a.x < b.x;
        }
    }.lessThan);
    const cols = try Columns.init(boxes);

    // Guess the distance of the `connections`-th closest pair from the density
    // of boxes in their bounding box, with some margin. Pairs within it are
    // exactly the closest ones as long as there are enough of them; if not,
    // widen and scan again.
    var lo: [3]i64 = .{ boxes[0].x, boxes[0].y, boxes[0].z };
    var hi = lo;
    for (boxes) |b| {
        inline for (.{ b.x, b.y, b.z }, 0..) |v, axis| {
            lo[axis] = @min(lo[axis], v);
            hi[axis] = @max(hi[axis], v);
        }
    }
    var volume: f64 = 1;
    for (lo, hi) |l, h| volume *= @floatFromInt(h - l + 1);
    const n: f64 = @floatFromInt(boxes.len);
    const k: f64 = @floatFromInt(connections);
    const radius = std.math.cbrt(k * volume / (n * (n - 1) / 2 * (4.0 / 3.0 * std.math.pi))) * 1.25;
    var limit = radius * radius;

    var pairs: std.ArrayList(Pair) = .empty;
    while (true) : (limit *= 2) {
        try cols.pairsWithin(limit, &pairs);
        if (pairs.items.len >= connections) break;
    }
    std.mem.sort(Pair, pairs.items, {}, std.sort.asc(Pair));

    var uf = try UnionFind.init(alloc, boxes.len);
    const mask = (1 << index_bits) - 1;
    for (pairs.items[0..connections]) |p| {
        _ = uf.merge((p >> index_bits) & mask, p & mask);
    }

    var max: [3]usize = .{ 0, 0, 0 };
    for (uf.parent, 0..) |p, i| {
        if (p != i) continue;
        var size = uf.size[i];
        for (&max) |*m| {
            if (size > m.*) std.mem.swap(usize, m, &size);
        }
    }
    return max[0] * max[1] * max[2];
}

const lanes = std.simd.suggestVectorLength(f64) orelse 4;
const F = @Vector(lanes, f64);
const U = @Vector(lanes, u32);

/// Kruskal's last useful connection is the longest edge of the minimum
/// spanning tree: find it with Prim's algorithm on the dense graph, O(n²).
/// Boxes not yet in the tree are kept packed at the front of struct-of-arrays
/// columns, scanned with SIMD (f64 is exact for these squared distances).
/// Slots past the end hold infinity, so they never win the minimum.
pub fn solve2(input: T) !usize {
    const n = input.len;
    const cap = std.mem.alignForward(usize, n, lanes);
    const inf = std.math.inf(f64);
    const xs = try alloc.alloc(f64, cap);
    const ys = try alloc.alloc(f64, cap);
    const zs = try alloc.alloc(f64, cap);
    const best = try alloc.alloc(f64, cap);
    const from = try alloc.alloc(u32, cap);
    const ids = try alloc.alloc(u32, cap);
    for (xs, ys, zs, ids, 0..) |*x, *y, *z, *id, i| {
        x.* = if (i < n) @floatFromInt(input[i].x) else inf;
        y.* = if (i < n) @floatFromInt(input[i].y) else inf;
        z.* = if (i < n) @floatFromInt(input[i].z) else inf;
        id.* = @intCast(i);
    }
    @memset(best, inf);
    @memset(from, 0);

    var remaining = n;
    var k: usize = 0; // box 0 starts the tree
    var longest: f64 = -1;
    var longest_edge: [2]u32 = .{ 0, 0 };
    while (true) {
        const current = ids[k];
        if (best[k] != inf and best[k] > longest) {
            longest = best[k];
            longest_edge = .{ from[k], current };
        }
        const c: [3]F = .{ @splat(xs[k]), @splat(ys[k]), @splat(zs[k]) };

        // Move the last box into the slot of the one joining the tree.
        remaining -= 1;
        if (remaining == 0) break;
        inline for (.{ xs, ys, zs, best }) |col| {
            col[k] = col[remaining];
            col[remaining] = inf;
        }
        from[k] = from[remaining];
        ids[k] = ids[remaining];

        var min_dist: F = @splat(inf);
        var min_index: U = @splat(0);
        const current_v: U = @splat(current);
        var i: usize = 0;
        while (i < remaining) : (i += lanes) {
            const dx = @as(F, xs[i..][0..lanes].*) - c[0];
            const dy = @as(F, ys[i..][0..lanes].*) - c[1];
            const dz = @as(F, zs[i..][0..lanes].*) - c[2];
            const d = dx * dx + dy * dy + dz * dz;
            const b: F = best[i..][0..lanes].*;
            const closer = d < b;
            const nb = @select(f64, closer, d, b);
            best[i..][0..lanes].* = nb;
            from[i..][0..lanes].* = @select(u32, closer, current_v, @as(U, from[i..][0..lanes].*));
            const lower = nb < min_dist;
            min_dist = @select(f64, lower, nb, min_dist);
            min_index = @select(u32, lower, std.simd.iota(u32, lanes) + @as(U, @splat(@intCast(i))), min_index);
        }
        k = min_index[0];
        inline for (1..lanes) |l| {
            if (min_dist[l] < best[k]) k = min_index[l];
        }
    }

    return @intCast(input[longest_edge[0]].x * input[longest_edge[1]].x);
}

test "example" {
    const input =
        \\162,817,812
        \\57,618,57
        \\906,360,560
        \\592,479,940
        \\352,342,300
        \\466,668,158
        \\542,29,236
        \\431,825,988
        \\739,650,466
        \\52,470,668
        \\216,146,977
        \\819,987,18
        \\117,168,530
        \\805,96,715
        \\346,949,466
        \\970,615,88
        \\941,993,340
        \\862,61,35
        \\984,92,344
        \\425,690,689
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(usize, 40), try solve1(parsed));
    try std.testing.expectEqual(@as(usize, 25272), try solve2(parsed));
}
