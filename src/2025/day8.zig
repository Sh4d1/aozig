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
};

const T = []Coord3;

pub fn parse(input: []const u8) !T {
    var res: std.ArrayList(Coord3) = .empty;
    var v: [3]i64 = .{ 0, 0, 0 };
    var k: usize = 0;
    for (input) |c| {
        switch (c) {
            '0'...'9' => v[k] = v[k] * 10 + (c - '0'),
            ',' => k += 1,
            '\n' => {
                try res.append(alloc, .{ .x = v[0], .y = v[1], .z = v[2] });
                v = .{ 0, 0, 0 };
                k = 0;
            },
            else => return error.InvalidInput,
        }
    }
    if (k == 2) try res.append(alloc, .{ .x = v[0], .y = v[1], .z = v[2] });
    return res.toOwnedSlice(alloc);
}

const lanes = std.simd.suggestVectorLength(f64) orelse 4;
const F = @Vector(lanes, f64);
const index_bits = 10;
const index_mask = (1 << index_bits) - 1;

fn lessV(a: F, b: F) F {
    // Not @min: that also handles NaN, which costs two more instructions.
    return @select(f64, a < b, a, b);
}

/// LSD radix sort, a byte per pass, over the bytes `keys` actually use
fn radixSort(keys: []u64) !void {
    var max: u64 = 0;
    for (keys) |k| max |= k;
    const passes = (64 - @clz(max) + 7) / 8;
    var src = keys;
    var dst = try alloc.alloc(u64, keys.len);
    for (0..passes) |pass| {
        const shift: u6 = @intCast(pass * 8);
        var counts: [257]usize = @splat(0);
        for (src) |k| counts[((k >> shift) & 0xff) + 1] += 1;
        for (1..257) |b| counts[b] += counts[b - 1];
        for (src) |k| {
            const b = (k >> shift) & 0xff;
            dst[counts[b]] = k;
            counts[b] += 1;
        }
        std.mem.swap([]u64, &src, &dst);
    }
    if (src.ptr != keys.ptr) @memcpy(keys, src);
}

/// Reorder `keys` so that its first `k` are the `k` smallest (quickselect)
fn selectSmallest(keys: []u64, k: usize) void {
    var lo: usize = 0;
    var hi: usize = keys.len;
    while (hi - lo > 1) {
        // Median of three as pivot, then a three-way partition.
        const a = keys[lo];
        const b = keys[lo + (hi - lo) / 2];
        const c = keys[hi - 1];
        const pivot = @max(@min(a, b), @min(@max(a, b), c));
        var lt = lo;
        var i = lo;
        var gt = hi;
        while (i < gt) {
            if (keys[i] < pivot) {
                std.mem.swap(u64, &keys[i], &keys[lt]);
                lt += 1;
                i += 1;
            } else if (keys[i] > pivot) {
                gt -= 1;
                std.mem.swap(u64, &keys[i], &keys[gt]);
            } else i += 1;
        }
        if (k <= lt) {
            hi = lt;
        } else if (k >= gt) {
            lo = gt;
        } else return;
    }
}

/// Boxes as f64 columns sorted by x, padded with infinity to whole vectors
const Columns = struct {
    xs: []f64,
    ys: []f64,
    zs: []f64,
    n: usize,

    fn init(input: []const Coord3) !Columns {
        // Sort by x through keys: x << index_bits | index.
        const keys = try alloc.alloc(u64, input.len);
        for (input, keys, 0..) |b, *key, i| key.* = @as(u64, @intCast(b.x)) << index_bits | i;
        try radixSort(keys);

        const cap = std.mem.alignForward(usize, input.len + 1, lanes);
        const inf = std.math.inf(f64);
        const cols: Columns = .{
            .xs = try alloc.alloc(f64, cap),
            .ys = try alloc.alloc(f64, cap),
            .zs = try alloc.alloc(f64, cap),
            .n = input.len,
        };
        @memset(cols.xs[input.len..], inf);
        @memset(cols.ys[input.len..], inf);
        @memset(cols.zs[input.len..], inf);
        for (keys, 0..) |key, i| {
            const b = input[key & index_mask];
            cols.xs[i] = @floatFromInt(b.x);
            cols.ys[i] = @floatFromInt(b.y);
            cols.zs[i] = @floatFromInt(b.z);
        }
        return cols;
    }

    /// Every pair at squared distance <= `limit`, as dist << 20 | i << 10 | j
    fn pairsWithin(cols: Columns, limit: f64, out: *std.ArrayList(u64)) !void {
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
                    if (within[l]) {
                        const dist: u64 = @intFromFloat(d[l]);
                        try out.append(alloc, dist << (2 * index_bits) | i << index_bits | (j + l));
                    }
                }
            }
        }
    }
};

fn top3Product(uf: UnionFind) usize {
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

pub fn solve1(input: T) !usize {
    if (input.len > 1 << index_bits) return error.TooManyBoxes;
    const connections: usize = if (input.len == 20) 10 else 1000;
    if (input.len * (input.len - 1) / 2 < connections) return error.NotEnoughPairs;
    const cols = try Columns.init(input);

    // Guess the distance of the `connections`-th closest pair from the density
    // of boxes in their bounding box, with some margin. Pairs within it are
    // exactly the closest ones as long as there are enough of them; if not,
    // widen and scan again.
    var lo: [3]i64 = .{ input[0].x, input[0].y, input[0].z };
    var hi = lo;
    for (input) |b| {
        inline for (.{ b.x, b.y, b.z }, 0..) |v, axis| {
            lo[axis] = @min(lo[axis], v);
            hi[axis] = @max(hi[axis], v);
        }
    }
    var volume: f64 = 1;
    for (lo, hi) |l, h| volume *= @floatFromInt(h - l + 1);
    const n: f64 = @floatFromInt(input.len);
    const k: f64 = @floatFromInt(connections);
    const radius = std.math.cbrt(k * volume / (n * (n - 1) / 2 * (4.0 / 3.0 * std.math.pi))) * 1.25;
    var limit = radius * radius;

    var pairs: std.ArrayList(u64) = .empty;
    while (true) : (limit *= 2) {
        try cols.pairsWithin(limit, &pairs);
        if (pairs.items.len >= connections) break;
    }
    // Which pairs are the closest matters, not their order.
    selectSmallest(pairs.items, connections);

    var uf = try UnionFind.init(alloc, input.len);
    for (pairs.items[0..connections]) |p| {
        _ = uf.merge((p >> index_bits) & index_mask, p & index_mask);
    }
    return top3Product(uf);
}

/// Kruskal's last useful connection is the longest edge of the minimum
/// spanning tree: find it with Prim's algorithm on the dense graph, O(n²).
/// Boxes not yet in the tree are kept packed at the front of f64 columns,
/// padded with infinity. Each box's best key is its squared distance to the
/// tree with its id in the low bits (exact in f64), so a plain vector minimum
/// finds both the closest box and its distance.
pub fn solve2(input: T) !usize {
    if (input.len > 1 << index_bits) return error.TooManyBoxes;
    const n = input.len;
    const step = 2 * lanes;
    const cap = std.mem.alignForward(usize, n, step);
    const inf = std.math.inf(f64);
    const scale: F = @splat(1 << index_bits);
    const xs = try alloc.alloc(f64, cap);
    const ys = try alloc.alloc(f64, cap);
    const zs = try alloc.alloc(f64, cap);
    const ids = try alloc.alloc(f64, cap);
    const best = try alloc.alloc(f64, cap);
    const slot_of = try alloc.alloc(u32, n);
    const added = try alloc.alloc(u32, n);
    for (0..cap) |i| {
        xs[i] = if (i < n) @floatFromInt(input[i].x) else inf;
        ys[i] = if (i < n) @floatFromInt(input[i].y) else inf;
        zs[i] = if (i < n) @floatFromInt(input[i].z) else inf;
        ids[i] = @floatFromInt(i);
        if (i < n) slot_of[i] = @intCast(i);
    }
    @memset(best, inf);

    var remaining = n;
    var id: usize = 0; // box 0 starts the tree
    var longest: u64 = 0;
    var longest_id: usize = 0;
    for (added) |*a| {
        a.* = @intCast(id);
        const slot = slot_of[id];
        const c: [3]F = .{ @splat(xs[slot]), @splat(ys[slot]), @splat(zs[slot]) };

        // Move the last box into the slot of the one joining the tree.
        remaining -= 1;
        if (remaining == 0) break;
        if (slot != remaining) {
            inline for (.{ xs, ys, zs, ids, best }) |col| col[slot] = col[remaining];
            slot_of[@intFromFloat(ids[slot])] = slot;
        }
        inline for (.{ xs, ys, zs, best }) |col| col[remaining] = inf;

        var acc: [2]F = .{ @splat(inf), @splat(inf) };
        var i: usize = 0;
        while (i < remaining) : (i += step) {
            inline for (&acc, 0..) |*m, u| {
                const at = i + u * lanes;
                const dx = @as(F, xs[at..][0..lanes].*) - c[0];
                const dy = @as(F, ys[at..][0..lanes].*) - c[1];
                const dz = @as(F, zs[at..][0..lanes].*) - c[2];
                const key = (dx * dx + dy * dy + dz * dz) * scale + @as(F, ids[at..][0..lanes].*);
                const b = lessV(@as(F, best[at..][0..lanes].*), key);
                best[at..][0..lanes].* = b;
                m.* = lessV(m.*, b);
            }
        }
        const min_key: u64 = @intFromFloat(@reduce(.Min, lessV(acc[0], acc[1])));
        id = min_key & index_mask;
        const dist = min_key >> index_bits;
        if (dist > longest) {
            longest = dist;
            longest_id = id;
        }
    }

    // The other end of the longest edge: the box already in the tree at that distance.
    const a = input[longest_id];
    for (added) |other_id| {
        const b = input[other_id];
        const dx = a.x - b.x;
        const dy = a.y - b.y;
        const dz = a.z - b.z;
        if (@as(u64, @intCast(dx * dx + dy * dy + dz * dz)) == longest) return @intCast(a.x * b.x);
    }
    unreachable;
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
