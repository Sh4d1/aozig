const std = @import("std");
const aozig = @import("aozig");
const pool = aozig.pool;

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const EMPTY_ID: u16 = 0xFFFF;

const Pair = extern struct {
    n1: u16,
    n2: u16,
};

const Graph = struct {
    pairs: []Pair, // sorted by dt: [0..c1) dt=1, [c1..c2) dt=2, [c2..n) dt=3
    c1: usize,
    c2: usize,
    init_ids: []u16,
};

const T = Graph;

inline fn splitEven(v: u64) ?struct { u64, u64 } {
    if (v < 10) return null;
    if (v < 100) return .{ v / 10, v % 10 };
    if (v < 1_000) return null;
    if (v < 10_000) return .{ v / 100, v % 100 };
    if (v < 100_000) return null;
    if (v < 1_000_000) return .{ v / 1_000, v % 1_000 };
    if (v < 10_000_000) return null;
    if (v < 100_000_000) return .{ v / 10_000, v % 10_000 };
    if (v < 1_000_000_000) return null;
    if (v < 10_000_000_000) return .{ v / 100_000, v % 100_000 };
    if (v < 100_000_000_000) return null;
    if (v < 1_000_000_000_000) return .{ v / 1_000_000, v % 1_000_000 };
    if (v < 10_000_000_000_000) return null;
    if (v < 100_000_000_000_000) return .{ v / 10_000_000, v % 10_000_000 };
    if (v < 1_000_000_000_000_000) return null;
    if (v < 10_000_000_000_000_000) return .{ v / 100_000_000, v % 100_000_000 };
    if (v < 100_000_000_000_000_000) return null;
    if (v < 1_000_000_000_000_000_000) return .{ v / 1_000_000_000, v % 1_000_000_000 };
    return null;
}

inline fn nextSplit(v0: u64) struct { a: u64, b: u64, dt: u8 } {
    if (v0 < 1000) {
        if (v0 >= 100) {
            if (v0 < 495) {
                const p = v0 * 2024;
                return .{ .a = p / 1000, .b = p % 1000, .dt = 2 };
            } else {
                const p = v0 * 4_096_576;
                return .{ .a = p / 100_000, .b = p % 100_000, .dt = 3 };
            }
        }
        if (v0 >= 10) return .{ .a = v0 / 10, .b = v0 % 10, .dt = 1 };
        if (v0 == 0) return .{ .a = 20, .b = 24, .dt = 3 };
        if (v0 <= 4) {
            const p = v0 * 2024;
            return .{ .a = p / 100, .b = p % 100, .dt = 2 };
        } else {
            const p = v0 * 4_096_576;
            return .{ .a = p / 10_000, .b = p % 10_000, .dt = 3 };
        }
    }
    var v = v0;
    var dt: u8 = 0;
    while (true) {
        if (splitEven(v)) |pair| return .{ .a = pair[0], .b = pair[1], .dt = dt + 1 };
        v *= 2024;
        dt += 1;
    }
}

pub fn parse(input: []const u8) !T {
    var small_id: [1000]u16 = @splat(EMPTY_ID);
    const HT_CAP: usize = 4096;
    const HT_MASK: usize = HT_CAP - 1;
    var ht_keys: [HT_CAP]u64 = undefined;
    var ht_vals: [HT_CAP]u16 = @splat(EMPTY_ID);

    var vals: [4096]u64 = undefined;
    var raw_pairs: [4096]Pair = undefined;
    var raw_dt: [4096]u8 = undefined;
    var raw_init: [32]u16 = undefined;
    var n_init: usize = 0;

    const Helper = struct {
        inline fn intern(
            v: u64,
            s_id: *[1000]u16,
            hk: *[HT_CAP]u64,
            hv: *[HT_CAP]u16,
            vs: *[4096]u64,
            count: *usize,
        ) u16 {
            if (v < 1000) {
                const cur = s_id[v];
                if (cur != EMPTY_ID) return cur;
                const id: u16 = @intCast(count.*);
                count.* += 1;
                s_id[v] = id;
                vs[id] = v;
                return id;
            }
            var slot: usize = @truncate((v *% 0x9e3779b97f4a7c15) >> 52);
            while (true) {
                const cur = hv[slot];
                if (cur == EMPTY_ID) {
                    const id: u16 = @intCast(count.*);
                    count.* += 1;
                    hk[slot] = v;
                    hv[slot] = id;
                    vs[id] = v;
                    return id;
                }
                if (hk[slot] == v) return cur;
                slot = (slot + 1) & HT_MASK;
            }
        }
    };

    var count: usize = 0;
    var i: usize = 0;
    while (i < input.len) {
        while (i < input.len and (input[i] < '0' or input[i] > '9')) : (i += 1) {}
        if (i >= input.len) break;
        var v: u64 = 0;
        while (i < input.len) {
            const d = input[i] -% '0';
            if (d > 9) break;
            v = v * 10 + d;
            i += 1;
        }
        raw_init[n_init] = Helper.intern(v, &small_id, &ht_keys, &ht_vals, &vals, &count);
        n_init += 1;
    }

    var cnt: [4]usize = .{ 0, 0, 0, 0 };
    var q_idx: usize = 0;
    while (q_idx < count) : (q_idx += 1) {
        const sp = nextSplit(vals[q_idx]);
        const id1 = Helper.intern(sp.a, &small_id, &ht_keys, &ht_vals, &vals, &count);
        const id2 = Helper.intern(sp.b, &small_id, &ht_keys, &ht_vals, &vals, &count);
        raw_pairs[q_idx] = .{ .n1 = id1, .n2 = id2 };
        raw_dt[q_idx] = sp.dt;
        cnt[sp.dt] += 1;
    }

    const c1 = cnt[1];
    const c2 = c1 + cnt[2];
    var off: [4]usize = .{ 0, 0, c1, c2 };
    var remap: [4096]u16 = undefined;
    for (0..count) |id| {
        const dt = raw_dt[id];
        remap[id] = @intCast(off[dt]);
        off[dt] += 1;
    }

    const pairs = try alloc.alloc(Pair, count);
    for (0..count) |id| {
        const rp = raw_pairs[id];
        pairs[remap[id]] = .{ .n1 = remap[rp.n1], .n2 = remap[rp.n2] };
    }
    const init_ids = try alloc.alloc(u16, n_init);
    for (0..n_init) |k| init_ids[k] = remap[raw_init[k]];

    return .{
        .pairs = pairs,
        .c1 = c1,
        .c2 = c2,
        .init_ids = init_ids,
    };
}

fn forwardSteps(comptime Int: type, g: T, steps: usize, ring: *[4][]Int) void {
    const n = g.pairs.len;
    for (0..4) |r| @memset(ring[r][0..n], 0);
    var act1: [4][4096]u16 = undefined;
    var act2: [4][4096]u16 = undefined;
    var act3: [4][4096]u16 = undefined;
    var len1: [4]usize = .{ 0, 0, 0, 0 };
    var len2: [4]usize = .{ 0, 0, 0, 0 };
    var len3: [4]usize = .{ 0, 0, 0, 0 };

    const pairs = g.pairs;
    const c1 = g.c1;
    const c2 = g.c2;

    for (g.init_ids) |id| {
        if (ring[0][id] == 0) {
            if (id < c1) {
                act1[0][len1[0]] = id;
                len1[0] += 1;
            } else if (id < c2) {
                act2[0][len2[0]] = id;
                len2[0] += 1;
            } else {
                act3[0][len3[0]] = id;
                len3[0] += 1;
            }
        }
        ring[0][id] += 1;
    }

    for (0..steps) |t| {
        const s0 = t & 3;
        const cur = ring[s0];
        if (t < 28) {
            const ds1 = (t + 1) & 3;
            const ds2 = (t + 2) & 3;
            const ds3 = (t + 3) & 3;
            const r1 = ring[ds1];
            const r2 = ring[ds2];
            const r3 = ring[ds3];

            for (act1[s0][0..len1[s0]]) |id| {
                const c = cur[id];
                cur[id] = 0;
                const p = pairs[id];
                if (r1[p.n1] == 0) {
                    if (p.n1 < c1) {
                        act1[ds1][len1[ds1]] = p.n1;
                        len1[ds1] += 1;
                    } else if (p.n1 < c2) {
                        act2[ds1][len2[ds1]] = p.n1;
                        len2[ds1] += 1;
                    } else {
                        act3[ds1][len3[ds1]] = p.n1;
                        len3[ds1] += 1;
                    }
                }
                r1[p.n1] += c;
                if (r1[p.n2] == 0) {
                    if (p.n2 < c1) {
                        act1[ds1][len1[ds1]] = p.n2;
                        len1[ds1] += 1;
                    } else if (p.n2 < c2) {
                        act2[ds1][len2[ds1]] = p.n2;
                        len2[ds1] += 1;
                    } else {
                        act3[ds1][len3[ds1]] = p.n2;
                        len3[ds1] += 1;
                    }
                }
                r1[p.n2] += c;
            }
            len1[s0] = 0;

            for (act2[s0][0..len2[s0]]) |id| {
                const c = cur[id];
                cur[id] = 0;
                const p = pairs[id];
                if (r2[p.n1] == 0) {
                    if (p.n1 < c1) {
                        act1[ds2][len1[ds2]] = p.n1;
                        len1[ds2] += 1;
                    } else if (p.n1 < c2) {
                        act2[ds2][len2[ds2]] = p.n1;
                        len2[ds2] += 1;
                    } else {
                        act3[ds2][len3[ds2]] = p.n1;
                        len3[ds2] += 1;
                    }
                }
                r2[p.n1] += c;
                if (r2[p.n2] == 0) {
                    if (p.n2 < c1) {
                        act1[ds2][len1[ds2]] = p.n2;
                        len1[ds2] += 1;
                    } else if (p.n2 < c2) {
                        act2[ds2][len2[ds2]] = p.n2;
                        len2[ds2] += 1;
                    } else {
                        act3[ds2][len3[ds2]] = p.n2;
                        len3[ds2] += 1;
                    }
                }
                r2[p.n2] += c;
            }
            len2[s0] = 0;

            for (act3[s0][0..len3[s0]]) |id| {
                const c = cur[id];
                cur[id] = 0;
                const p = pairs[id];
                if (r3[p.n1] == 0) {
                    if (p.n1 < c1) {
                        act1[ds3][len1[ds3]] = p.n1;
                        len1[ds3] += 1;
                    } else if (p.n1 < c2) {
                        act2[ds3][len2[ds3]] = p.n1;
                        len2[ds3] += 1;
                    } else {
                        act3[ds3][len3[ds3]] = p.n1;
                        len3[ds3] += 1;
                    }
                }
                r3[p.n1] += c;
                if (r3[p.n2] == 0) {
                    if (p.n2 < c1) {
                        act1[ds3][len1[ds3]] = p.n2;
                        len1[ds3] += 1;
                    } else if (p.n2 < c2) {
                        act2[ds3][len2[ds3]] = p.n2;
                        len2[ds3] += 1;
                    } else {
                        act3[ds3][len3[ds3]] = p.n2;
                        len3[ds3] += 1;
                    }
                }
                r3[p.n2] += c;
            }
            len3[s0] = 0;
        } else {
            const r1 = ring[(t + 1) & 3];
            const r2 = ring[(t + 2) & 3];
            const r3 = ring[(t + 3) & 3];
            for (0..c1) |id| {
                const c = cur[id];
                const p = pairs[id];
                r1[p.n1] += c;
                r1[p.n2] += c;
            }
            for (c1..c2) |id| {
                const c = cur[id];
                const p = pairs[id];
                r2[p.n1] += c;
                r2[p.n2] += c;
            }
            for (c2..n) |id| {
                const c = cur[id];
                const p = pairs[id];
                r3[p.n1] += c;
                r3[p.n2] += c;
            }
            @memset(cur[0..n], 0);
        }
    }
}

fn backwardSteps(g: T, steps: usize, ring: *[4][]u32) void {
    const n = g.pairs.len;
    @memset(ring[0][0..n], 1);
    const pairs = g.pairs;
    const c1 = g.c1;
    const c2 = g.c2;

    for (1..steps + 1) |t| {
        const dst = ring[t & 3];
        const s1 = ring[(t - 1) & 3];
        var id: usize = 0;
        while (id + 4 <= c1) : (id += 4) {
            inline for (0..4) |u| {
                const p = pairs[id + u];
                dst[id + u] = s1[p.n1] + s1[p.n2];
            }
        }
        while (id < c1) : (id += 1) {
            const p = pairs[id];
            dst[id] = s1[p.n1] + s1[p.n2];
        }

        if (t >= 2) {
            const s2 = ring[(t - 2) & 3];
            id = c1;
            while (id + 4 <= c2) : (id += 4) {
                inline for (0..4) |u| {
                    const p = pairs[id + u];
                    dst[id + u] = s2[p.n1] + s2[p.n2];
                }
            }
            while (id < c2) : (id += 1) {
                const p = pairs[id];
                dst[id] = s2[p.n1] + s2[p.n2];
            }
        } else {
            @memset(dst[c1..c2], 1);
        }

        if (t >= 3) {
            const s3 = ring[(t - 3) & 3];
            id = c2;
            while (id + 4 <= n) : (id += 4) {
                inline for (0..4) |u| {
                    const p = pairs[id + u];
                    dst[id + u] = s3[p.n1] + s3[p.n2];
                }
            }
            while (id < n) : (id += 1) {
                const p = pairs[id];
                dst[id] = s3[p.n1] + s3[p.n2];
            }
        } else {
            @memset(dst[c2..n], 1);
        }
    }
}

pub fn solve1(g: T) !u64 {
    const n = g.pairs.len;
    const buf = try alloc.alloc(u32, 4 * n);
    var f_ring: [4][]u32 = undefined;
    for (0..4) |r| f_ring[r] = buf[r * n ..][0..n];

    forwardSteps(u32, g, 25, &f_ring);

    const f0 = f_ring[25 & 3];
    const f1 = f_ring[26 & 3];
    const f2 = f_ring[27 & 3];
    var s0: u64 = 0;
    var s12: u64 = 0;
    for (0..n) |i| {
        s0 += f0[i];
        s12 += @as(u64, f1[i]) + f2[i];
    }
    return s0 + (s12 >> 1);
}

const P2Ctx = struct {
    g: T,
    f_ring: *[4][]u32,
    w_ring: *[4][]u32,
};

fn p2Worker(ctx: P2Ctx, tid: usize, _: usize) void {
    if (tid == 0) {
        backwardSteps(ctx.g, 36, ctx.w_ring);
    } else {
        forwardSteps(u32, ctx.g, 39, ctx.f_ring);
    }
}

pub fn solve2(g: T) !u64 {
    const n = g.pairs.len;
    const buf = try alloc.alloc(u32, 8 * n);
    var f_ring: [4][]u32 = undefined;
    var w_ring: [4][]u32 = undefined;
    for (0..4) |r| {
        f_ring[r] = buf[r * n ..][0..n];
        w_ring[r] = buf[(4 + r) * n ..][0..n];
    }

    if (n >= 256) {
        pool.runLimited(2, P2Ctx{ .g = g, .f_ring = &f_ring, .w_ring = &w_ring }, p2Worker);
    } else {
        forwardSteps(u32, g, 39, &f_ring);
        backwardSteps(g, 36, &w_ring);
    }

    const f0 = f_ring[39 & 3];
    const f1 = f_ring[40 & 3];
    const f2 = f_ring[41 & 3];
    const w0 = w_ring[36 & 3];
    const w1 = w_ring[35 & 3];
    const w2 = w_ring[34 & 3];

    var total: u64 = 0;
    for (0..n) |i| {
        total += @as(u64, f0[i]) * w0[i] + @as(u64, f1[i]) * w1[i] + @as(u64, f2[i]) * w2[i];
    }
    return total;
}

test "example" {
    const input = "125 17";
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(u64, 55312), try solve1(parsed));
}
