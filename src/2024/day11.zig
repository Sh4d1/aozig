const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const EMPTY_ID: u16 = 0xFFFF;

const SplitEdge = packed struct(u32) {
    s1: u14,
    lag1: u2,
    s2: u14,
    lag2: u2,
};

const Pair16 = extern struct {
    s1: u16,
    s2: u16,
};

const InitItem = struct {
    id: u16,
    delay: u8,
};

const Graph = struct {
    pairs: []Pair16,
    bucket_off: [10]u16,
    bfs_edges: []SplitEdge,
    bfs_to_bkt: []u16,
    depth_hi: [29]u16,
    init_items: []InitItem,
    num_splits: u16,
};

const T = Graph;

const pow10_table = [_]u64{
    1,
    10,
    100,
    1000,
    10_000,
    100_000,
    1_000_000,
    10_000_000,
    100_000_000,
    1_000_000_000,
    10_000_000_000,
    100_000_000_000,
    1_000_000_000_000,
    10_000_000_000_000,
    100_000_000_000_000,
    1_000_000_000_000_000,
    10_000_000_000_000_000,
    100_000_000_000_000_000,
    1_000_000_000_000_000_000,
    10_000_000_000_000_000_000,
};

const log2_to_log10 = blk: {
    @setEvalBranchQuota(10000);
    var t: [64]u8 = undefined;
    for (0..64) |b| {
        const val: u64 = @as(u64, 1) << @intCast(b);
        var d: u8 = 0;
        for (pow10_table, 0..) |p, i| {
            if (val >= p) d = @intCast(i);
        }
        t[b] = d;
    }
    break :blk t;
};

inline fn numDigitsMinus1(v: u64) usize {
    if (v < 10) return 0;
    const msb: usize = 63 - @clz(v);
    var d: usize = log2_to_log10[msb];
    if (d + 1 < pow10_table.len and v >= pow10_table[d + 1]) d += 1;
    return d;
}

inline fn divModPow10(v: u64, half_digits: usize) struct { u64, u64 } {
    switch (half_digits) {
        1 => return .{ v / 10, v % 10 },
        2 => return .{ v / 100, v % 100 },
        3 => return .{ v / 1000, v % 1000 },
        4 => return .{ v / 10_000, v % 10_000 },
        5 => return .{ v / 100_000, v % 100_000 },
        6 => return .{ v / 1_000_000, v % 1_000_000 },
        7 => return .{ v / 10_000_000, v % 10_000_000 },
        8 => return .{ v / 100_000_000, v % 100_000_000 },
        9 => return .{ v / 1_000_000_000, v % 1_000_000_000 },
        10 => return .{ v / 10_000_000_000, v % 10_000_000_000 },
        else => unreachable,
    }
}

const small_split_val = [10]u64{ 2024, 2024, 4048, 6072, 8096, 20482880, 24579456, 28676032, 32772608, 36869184 };
const small_split_d = [10]u8{ 2, 1, 1, 1, 1, 2, 2, 2, 2, 2 };

inline fn toSplit(v0: u64) struct { u64, u8 } {
    if (v0 < 10) return .{ small_split_val[v0], small_split_d[v0] };
    var v = v0;
    var d: u8 = 0;
    while (true) {
        const dm1 = numDigitsMinus1(v);
        if ((dm1 & 1) == 1) return .{ v, d };
        v *= 2024;
        d += 1;
    }
}

pub fn parse(input: []const u8) !T {
    const hash_cap: usize = 4096;
    const max_ids: usize = 3584;
    const mask: usize = hash_cap - 1;
    const shift: u6 = @intCast(64 - @ctz(hash_cap));

    var table_key: [hash_cap]u64 = undefined;
    var table_id: [hash_cap]u16 = @splat(EMPTY_ID);
    var vals: [max_ids]u64 = undefined;
    var raw_edges: [max_ids]SplitEdge = undefined;
    var min_depth: [max_ids]u8 = @splat(255);
    var num_ids: usize = 0;

    const Helper = struct {
        inline fn getOrInsert(
            v: u64,
            tk: *[hash_cap]u64,
            ti: *[hash_cap]u16,
            vs: *[max_ids]u64,
            n_ids: *usize,
        ) !u16 {
            var idx: usize = @intCast((v *% 0x9e3779b97f4a7c15) >> shift);
            while (true) {
                const id = ti[idx];
                if (id == EMPTY_ID) {
                    if (n_ids.* >= max_ids) return error.OutOfMemory;
                    const new_id: u16 = @intCast(n_ids.*);
                    n_ids.* += 1;
                    tk[idx] = v;
                    ti[idx] = new_id;
                    vs[new_id] = v;
                    return new_id;
                }
                if (tk[idx] == v) return id;
                idx = (idx + 1) & mask;
            }
        }
    };

    var init_buf: [64]InitItem = undefined;
    var init_len: usize = 0;
    var i: usize = 0;
    while (i < input.len) {
        while (i < input.len and (input[i] < '0' or input[i] > '9')) : (i += 1) {}
        if (i >= input.len) break;
        var val: u64 = 0;
        while (i < input.len) {
            const d = input[i] -% '0';
            if (d > 9) break;
            val = val * 10 + d;
            i += 1;
        }
        const sp = toSplit(val);
        const id = try Helper.getOrInsert(sp[0], &table_key, &table_id, &vals, &num_ids);
        if (sp[1] < min_depth[id]) min_depth[id] = sp[1];
        init_buf[init_len] = .{ .id = id, .delay = sp[1] };
        init_len += 1;
    }

    var counts: [9]u16 = @splat(0);
    var exp: usize = 0;
    while (exp < num_ids) : (exp += 1) {
        const v = vals[exp];
        const dm1 = numDigitsMinus1(v);
        const parts = divModPow10(v, (dm1 + 1) >> 1);
        const c1 = toSplit(parts[0]);
        const c2 = toSplit(parts[1]);
        const s1 = try Helper.getOrInsert(c1[0], &table_key, &table_id, &vals, &num_ids);
        const s2 = try Helper.getOrInsert(c2[0], &table_key, &table_id, &vals, &num_ids);
        const lag1: u2 = @intCast(1 + c1[1]);
        const lag2: u2 = @intCast(1 + c2[1]);
        const d_exp = min_depth[exp];
        if (d_exp < 29) {
            const nd1 = d_exp +| lag1;
            const nd2 = d_exp +| lag2;
            if (nd1 < min_depth[s1]) min_depth[s1] = nd1;
            if (nd2 < min_depth[s2]) min_depth[s2] = nd2;
        }
        raw_edges[exp] = .{
            .s1 = @intCast(s1),
            .lag1 = lag1,
            .s2 = @intCast(s2),
            .lag2 = lag2,
        };
        const b: usize = @as(usize, lag1 - 1) * 3 + (lag2 - 1);
        counts[b] += 1;
    }

    var bucket_off: [10]u16 = undefined;
    bucket_off[0] = 0;
    for (0..9) |b| bucket_off[b + 1] = bucket_off[b] + counts[b];

    var depth_hi: [29]u16 = @splat(0);
    for (min_depth[0..num_ids], 0..) |d, idx| {
        if (d < 29) {
            const id1: u16 = @intCast(idx + 1);
            if (id1 > depth_hi[d]) depth_hi[d] = id1;
        }
    }
    for (1..29) |d| {
        if (depth_hi[d - 1] > depth_hi[d]) depth_hi[d] = depth_hi[d - 1];
    }
    const n27: usize = depth_hi[27];

    const init_items = try alloc.alloc(InitItem, init_len);
    @memcpy(init_items, init_buf[0..init_len]);

    var full_remap: [max_ids]u16 = undefined;
    var cur_off = bucket_off;
    for (raw_edges[0..num_ids], 0..) |e, idx| {
        const b: usize = @as(usize, e.lag1 - 1) * 3 + (e.lag2 - 1);
        full_remap[idx] = cur_off[b];
        cur_off[b] += 1;
    }

    const bfs_to_bkt = try alloc.alloc(u16, n27);
    @memcpy(bfs_to_bkt, full_remap[0..n27]);

    const pairs = try alloc.alloc(Pair16, num_ids);
    for (raw_edges[0..num_ids], 0..) |e, idx| {
        pairs[full_remap[idx]] = .{ .s1 = full_remap[e.s1], .s2 = full_remap[e.s2] };
    }

    const n25: usize = depth_hi[25];
    const bfs_edges = try alloc.alloc(SplitEdge, n25);
    @memcpy(bfs_edges, raw_edges[0..n25]);

    return .{
        .pairs = pairs,
        .bucket_off = bucket_off,
        .bfs_edges = bfs_edges,
        .bfs_to_bkt = bfs_to_bkt,
        .depth_hi = depth_hi,
        .init_items = init_items,
        .num_splits = @intCast(num_ids),
    };
}

pub fn solve1(g: T) !u64 {
    const n27: usize = g.depth_hi[27];
    const f0 = try alloc.alloc(u32, n27);
    const f1 = try alloc.alloc(u32, n27);
    const f2 = try alloc.alloc(u32, n27);
    const f3 = try alloc.alloc(u32, n27);
    @memset(f0, 0);
    @memset(f1, 0);
    @memset(f2, 0);
    @memset(f3, 0);
    var f_ring = [4][*]u32{ f0.ptr, f1.ptr, f2.ptr, f3.ptr };
    var extra: u64 = 0;
    for (g.init_items) |it| {
        if (it.delay <= 25) {
            f_ring[it.delay][it.id] += 1;
        } else {
            extra += 1;
        }
    }
    const edges = g.bfs_edges.ptr;
    for (0..25) |step| {
        const cur = f_ring[0];
        const q1 = f_ring[1];
        const q2 = f_ring[2];
        const q3 = f_ring[3];
        const q_ptrs = [4][*]u32{ q1, q1, q2, q3 };
        const lim: usize = g.depth_hi[step];
        for (0..lim) |idx| {
            const c = cur[idx];
            if (c == 0) continue;
            cur[idx] = 0;
            const e = edges[idx];
            q_ptrs[e.lag1][e.s1] += c;
            q_ptrs[e.lag2][e.s2] += c;
        }
        f_ring = .{ q1, q2, q3, cur };
    }
    var total: u64 = extra;
    for (0..n27) |idx| {
        total += f_ring[0][idx];
        total += f_ring[1][idx];
        total += f_ring[2][idx];
    }
    return total;
}

pub fn solve2(g: T) !u64 {
    const n: usize = g.num_splits;
    const n27: usize = g.depth_hi[27];
    const f0 = try alloc.alloc(u32, n27);
    const f1 = try alloc.alloc(u32, n27);
    const f2 = try alloc.alloc(u32, n27);
    const f3 = try alloc.alloc(u32, n27);
    @memset(f0, 0);
    @memset(f1, 0);
    @memset(f2, 0);
    @memset(f3, 0);
    var f_ring = [4][*]u32{ f0.ptr, f1.ptr, f2.ptr, f3.ptr };
    for (g.init_items) |it| {
        f_ring[it.delay][it.id] += 1;
    }
    const edges = g.bfs_edges.ptr;
    for (0..25) |step| {
        const cur = f_ring[0];
        const q1 = f_ring[1];
        const q2 = f_ring[2];
        const q3 = f_ring[3];
        const q_ptrs = [4][*]u32{ q1, q1, q2, q3 };
        const lim: usize = g.depth_hi[step];
        for (0..lim) |idx| {
            const c = cur[idx];
            if (c == 0) continue;
            cur[idx] = 0;
            const e = edges[idx];
            q_ptrs[e.lag1][e.s1] += c;
            q_ptrs[e.lag2][e.s2] += c;
        }
        f_ring = .{ q1, q2, q3, cur };
    }

    const w0 = try alloc.alloc(u32, n);
    const w1 = try alloc.alloc(u32, n);
    const w2 = try alloc.alloc(u32, n);
    const w3 = try alloc.alloc(u32, n);
    @memset(w0, 1);
    @memset(w1, 1);
    @memset(w2, 1);
    @memset(w3, 1);
    var w_ring = [4][*]u32{ w0.ptr, w1.ptr, w2.ptr, w3.ptr };
    const pairs = g.pairs.ptr;
    const bo = g.bucket_off;
    for (0..50) |_| {
        const dst = w_ring[3];
        const p1 = w_ring[0];
        const p2 = w_ring[1];
        const p3 = w_ring[2];
        inline for (0..3) |l1| {
            const src1 = switch (l1) {
                0 => p1,
                1 => p2,
                2 => p3,
                else => unreachable,
            };
            inline for (0..3) |l2| {
                const src2 = switch (l2) {
                    0 => p1,
                    1 => p2,
                    2 => p3,
                    else => unreachable,
                };
                const b = l1 * 3 + l2;
                var idx: usize = bo[b];
                const end: usize = bo[b + 1];
                while (idx + 4 <= end) : (idx += 4) {
                    const pr0 = pairs[idx];
                    const pr1 = pairs[idx + 1];
                    const pr2 = pairs[idx + 2];
                    const pr3 = pairs[idx + 3];
                    dst[idx] = src1[pr0.s1] + src2[pr0.s2];
                    dst[idx + 1] = src1[pr1.s1] + src2[pr1.s2];
                    dst[idx + 2] = src1[pr2.s1] + src2[pr2.s2];
                    dst[idx + 3] = src1[pr3.s1] + src2[pr3.s2];
                }
                while (idx < end) : (idx += 1) {
                    const pr = pairs[idx];
                    dst[idx] = src1[pr.s1] + src2[pr.s2];
                }
            }
        }
        w_ring = .{ dst, p1, p2, p3 };
    }

    var total: u64 = 0;
    for (0..n27) |idx| {
        const bi = g.bfs_to_bkt[idx];
        total += @as(u64, f_ring[0][idx]) * @as(u64, w_ring[0][bi]);
        total += @as(u64, f_ring[1][idx]) * @as(u64, w_ring[1][bi]);
        total += @as(u64, f_ring[2][idx]) * @as(u64, w_ring[2][bi]);
    }
    return total;
}

test "example" {
    const input = "125 17";
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(u64, 55312), try solve1(parsed));
}
