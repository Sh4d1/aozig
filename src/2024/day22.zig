const std = @import("std");
const aozig = @import("aozig");
const pool = aozig.pool;

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const T = []const u32;
const V8 = @Vector(8, u32);
const V8u5 = @Vector(8, u5);
const V8u64 = @Vector(8, u64);
const V16u16 = @Vector(16, u16);

// Canonical base-10 window key: (p0*10000 + p1*1000 + p2*100 + p3*10 + p4) - min(p0..p4)*11111.
// Max valid key is 99990 (at least one digit is 0); 100000 is a multiple of 32 u16s (64B cache line).
const TABLE_SIZE: usize = 100000;
const TAIL_THRESHOLD: usize = 128;
const P2_BLOCK_ELEMS: usize = 1024;

// Persistent per-worker packed tables: 5-bit epoch (1..31 << 11) | 11-bit running total (0..2047).
// Zeroed in-place during Phase 2 SIMD reduction so subsequent calls start clean.
var worker_packed: [pool.max_workers][TABLE_SIZE]u16 align(64) = std.mem.zeroes([pool.max_workers][TABLE_SIZE]u16);

pub fn parse(input: []const u8) !T {
    const out = try alloc.alloc(u32, input.len / 2 + 16);
    var n: usize = 0;
    const ptr = input.ptr;
    const len = input.len;
    var i: usize = 0;
    while (i < len) {
        var c = ptr[i];
        if (c < '0') {
            i += 1;
            continue;
        }
        var v: u32 = c - '0';
        i += 1;
        while (i < len) {
            c = ptr[i];
            if (c < '0') break;
            v = v * 10 + (c - '0');
            i += 1;
        }
        out[n] = v;
        n += 1;
    }
    return out[0..n];
}

inline fn stepScalar(s_in: u32) u32 {
    var s = s_in;
    s ^= (s << 6) & 0xFFFFFF;
    s ^= s >> 5;
    s ^= (s << 11) & 0xFFFFFF;
    return s;
}

inline fn stepSimd(s_in: V8) V8 {
    const mask: V8 = @splat(0xFFFFFF);
    const sh6: V8u5 = @splat(6);
    const sh5: V8u5 = @splat(5);
    const sh11: V8u5 = @splat(11);
    var s = s_in;
    s ^= (s << sh6) & mask;
    s ^= s >> sh5;
    s ^= (s << sh11) & mask;
    return s;
}

const Mat24 = [24]u32;

fn matApply(m: Mat24, x: u32) u32 {
    var res: u32 = 0;
    var v = x;
    while (v != 0) {
        const b: u5 = @intCast(@ctz(v));
        res ^= m[b];
        v &= v - 1;
    }
    return res;
}

fn matMul(a: Mat24, b: Mat24) Mat24 {
    var out: Mat24 = undefined;
    for (0..24) |i| {
        out[i] = matApply(a, b[i]);
    }
    return out;
}

const Lut2x12 = struct {
    t0: [4096]u32,
    t1: [4096]u32,
};

const lut2x12: Lut2x12 = blk: {
    @setEvalBranchQuota(200_000);
    var base: Mat24 = undefined;
    for (0..24) |b| {
        base[b] = stepScalar(@as(u32, 1) << @intCast(b));
    }
    var pow: Mat24 = undefined;
    for (0..24) |b| pow[b] = @as(u32, 1) << @intCast(b);

    var e: u32 = 2000;
    while (e > 0) : (e >>= 1) {
        if ((e & 1) != 0) pow = matMul(base, pow);
        if (e > 1) base = matMul(base, base);
    }

    var res: Lut2x12 = undefined;
    for (0..4096) |x| {
        var v0: u32 = 0;
        var v1: u32 = 0;
        for (0..12) |b| {
            if (((x >> @intCast(b)) & 1) != 0) {
                v0 ^= pow[b];
                v1 ^= pow[12 + b];
            }
        }
        res.t0[x] = v0;
        res.t1[x] = v1;
    }
    break :blk res;
};

pub fn solve1(buyers: T) !u64 {
    var s0: u64 = 0;
    var s1: u64 = 0;
    var s2: u64 = 0;
    var s3: u64 = 0;
    var i: usize = 0;
    while (i + 4 <= buyers.len) : (i += 4) {
        const b0 = buyers[i];
        const b1 = buyers[i + 1];
        const b2 = buyers[i + 2];
        const b3 = buyers[i + 3];
        s0 += lut2x12.t0[b0 & 0xFFF] ^ lut2x12.t1[(b0 >> 12) & 0xFFF];
        s1 += lut2x12.t0[b1 & 0xFFF] ^ lut2x12.t1[(b1 >> 12) & 0xFFF];
        s2 += lut2x12.t0[b2 & 0xFFF] ^ lut2x12.t1[(b2 >> 12) & 0xFFF];
        s3 += lut2x12.t0[b3 & 0xFFF] ^ lut2x12.t1[(b3 >> 12) & 0xFFF];
    }
    var total = s0 + s1 + s2 + s3;
    while (i < buyers.len) : (i += 1) {
        const b = buyers[i];
        total += lut2x12.t0[b & 0xFFF] ^ lut2x12.t1[(b >> 12) & 0xFFF];
    }
    return total;
}

inline fn mod10Simd(s: V8) V8 {
    const magic: V8u64 = @splat(429496730);
    const sh32: @Vector(8, u6) = @splat(32);
    const sh3: V8u5 = @splat(3);
    const sh1: V8u5 = @splat(1);
    const q: V8 = @truncate((@as(V8u64, s) * magic) >> sh32);
    return s - ((q << sh3) + (q << sh1));
}

inline fn mul10Shift(x: V8) V8 {
    const sh3: V8u5 = @splat(3);
    const sh1: V8u5 = @splat(1);
    return (x << sh3) + (x << sh1);
}

inline fn transpose8x8(rows: [8]V8) [8]V8 {
    const t0 = @shuffle(u32, rows[0], rows[1], [8]i32{ 0, ~@as(i32, 0), 1, ~@as(i32, 1), 4, ~@as(i32, 4), 5, ~@as(i32, 5) });
    const t1 = @shuffle(u32, rows[0], rows[1], [8]i32{ 2, ~@as(i32, 2), 3, ~@as(i32, 3), 6, ~@as(i32, 6), 7, ~@as(i32, 7) });
    const t2 = @shuffle(u32, rows[2], rows[3], [8]i32{ 0, ~@as(i32, 0), 1, ~@as(i32, 1), 4, ~@as(i32, 4), 5, ~@as(i32, 5) });
    const t3 = @shuffle(u32, rows[2], rows[3], [8]i32{ 2, ~@as(i32, 2), 3, ~@as(i32, 3), 6, ~@as(i32, 6), 7, ~@as(i32, 7) });
    const t4 = @shuffle(u32, rows[4], rows[5], [8]i32{ 0, ~@as(i32, 0), 1, ~@as(i32, 1), 4, ~@as(i32, 4), 5, ~@as(i32, 5) });
    const t5 = @shuffle(u32, rows[4], rows[5], [8]i32{ 2, ~@as(i32, 2), 3, ~@as(i32, 3), 6, ~@as(i32, 6), 7, ~@as(i32, 7) });
    const t6 = @shuffle(u32, rows[6], rows[7], [8]i32{ 0, ~@as(i32, 0), 1, ~@as(i32, 1), 4, ~@as(i32, 4), 5, ~@as(i32, 5) });
    const t7 = @shuffle(u32, rows[6], rows[7], [8]i32{ 2, ~@as(i32, 2), 3, ~@as(i32, 3), 6, ~@as(i32, 6), 7, ~@as(i32, 7) });

    const m0 = @shuffle(u32, t0, t2, [8]i32{ 0, 1, ~@as(i32, 0), ~@as(i32, 1), 4, 5, ~@as(i32, 4), ~@as(i32, 5) });
    const m1 = @shuffle(u32, t0, t2, [8]i32{ 2, 3, ~@as(i32, 2), ~@as(i32, 3), 6, 7, ~@as(i32, 6), ~@as(i32, 7) });
    const m2 = @shuffle(u32, t1, t3, [8]i32{ 0, 1, ~@as(i32, 0), ~@as(i32, 1), 4, 5, ~@as(i32, 4), ~@as(i32, 5) });
    const m3 = @shuffle(u32, t1, t3, [8]i32{ 2, 3, ~@as(i32, 2), ~@as(i32, 3), 6, 7, ~@as(i32, 6), ~@as(i32, 7) });
    const m4 = @shuffle(u32, t4, t6, [8]i32{ 0, 1, ~@as(i32, 0), ~@as(i32, 1), 4, 5, ~@as(i32, 4), ~@as(i32, 5) });
    const m5 = @shuffle(u32, t4, t6, [8]i32{ 2, 3, ~@as(i32, 2), ~@as(i32, 3), 6, 7, ~@as(i32, 6), ~@as(i32, 7) });
    const m6 = @shuffle(u32, t5, t7, [8]i32{ 0, 1, ~@as(i32, 0), ~@as(i32, 1), 4, 5, ~@as(i32, 4), ~@as(i32, 5) });
    const m7 = @shuffle(u32, t5, t7, [8]i32{ 2, 3, ~@as(i32, 2), ~@as(i32, 3), 6, 7, ~@as(i32, 6), ~@as(i32, 7) });

    return .{
        @shuffle(u32, m0, m4, [8]i32{ 0, 1, 2, 3, ~@as(i32, 0), ~@as(i32, 1), ~@as(i32, 2), ~@as(i32, 3) }),
        @shuffle(u32, m1, m5, [8]i32{ 0, 1, 2, 3, ~@as(i32, 0), ~@as(i32, 1), ~@as(i32, 2), ~@as(i32, 3) }),
        @shuffle(u32, m2, m6, [8]i32{ 0, 1, 2, 3, ~@as(i32, 0), ~@as(i32, 1), ~@as(i32, 2), ~@as(i32, 3) }),
        @shuffle(u32, m3, m7, [8]i32{ 0, 1, 2, 3, ~@as(i32, 0), ~@as(i32, 1), ~@as(i32, 2), ~@as(i32, 3) }),
        @shuffle(u32, m0, m4, [8]i32{ 4, 5, 6, 7, ~@as(i32, 4), ~@as(i32, 5), ~@as(i32, 6), ~@as(i32, 7) }),
        @shuffle(u32, m1, m5, [8]i32{ 4, 5, 6, 7, ~@as(i32, 4), ~@as(i32, 5), ~@as(i32, 6), ~@as(i32, 7) }),
        @shuffle(u32, m2, m6, [8]i32{ 4, 5, 6, 7, ~@as(i32, 4), ~@as(i32, 5), ~@as(i32, 6), ~@as(i32, 7) }),
        @shuffle(u32, m3, m7, [8]i32{ 4, 5, 6, 7, ~@as(i32, 4), ~@as(i32, 5), ~@as(i32, 6), ~@as(i32, 7) }),
    };
}

fn gen16Transposed(sa: V8, sb: V8, out: *[16][2000]u32) void {
    const sh4: V8u5 = @splat(4);
    const c10000: V8 = @splat(10000);
    const c11111: V8 = @splat(11111);
    const c1000: V8 = @splat(1000);
    const c100: V8 = @splat(100);
    const c10: V8 = @splat(10);

    var s0 = sa;
    var s1 = sb;
    var a0 = mod10Simd(s0);
    var b0 = mod10Simd(s1);
    s0 = stepSimd(s0);
    s1 = stepSimd(s1);
    var a1 = mod10Simd(s0);
    var b1 = mod10Simd(s1);
    s0 = stepSimd(s0);
    s1 = stepSimd(s1);
    var a2 = mod10Simd(s0);
    var b2 = mod10Simd(s1);
    s0 = stepSimd(s0);
    s1 = stepSimd(s1);
    var a3 = mod10Simd(s0);
    var b3 = mod10Simd(s1);
    var rka = a0 * c1000 + a1 * c100 + a2 * c10 + a3;
    var rkb = b0 * c1000 + b1 * c100 + b2 * c10 + b3;

    var rows_a: [8]V8 = undefined;
    var rows_b: [8]V8 = undefined;
    var out_col: usize = 0;
    for (0..249) |_| {
        inline for (0..8) |u| {
            s0 = stepSimd(s0);
            s1 = stepSimd(s1);
            const na = mod10Simd(s0);
            const nb = mod10Simd(s1);
            rka = mul10Shift(rka) + na;
            rkb = mul10Shift(rkb) + nb;
            const ma = @min(@min(a0, a1), @min(a2, @min(a3, na)));
            const mb = @min(@min(b0, b1), @min(b2, @min(b3, nb)));
            rows_a[u] = ((rka - ma * c11111) << sh4) | na;
            rows_b[u] = ((rkb - mb * c11111) << sh4) | nb;
            rka -= a0 * c10000;
            rkb -= b0 * c10000;
            a0 = a1;
            a1 = a2;
            a2 = a3;
            a3 = na;
            b0 = b1;
            b1 = b2;
            b2 = b3;
            b3 = nb;
        }
        const ca = transpose8x8(rows_a);
        const cb = transpose8x8(rows_b);
        inline for (0..8) |lane| {
            out[lane][out_col..][0..8].* = ca[lane];
            out[lane + 8][out_col..][0..8].* = cb[lane];
        }
        out_col += 8;
    }
    inline for (0..5) |_| {
        s0 = stepSimd(s0);
        s1 = stepSimd(s1);
        const na = mod10Simd(s0);
        const nb = mod10Simd(s1);
        rka = mul10Shift(rka) + na;
        rkb = mul10Shift(rkb) + nb;
        const ma = @min(@min(a0, a1), @min(a2, @min(a3, na)));
        const mb = @min(@min(b0, b1), @min(b2, @min(b3, nb)));
        const va: [8]u32 = ((rka - ma * c11111) << sh4) | na;
        const vb: [8]u32 = ((rkb - mb * c11111) << sh4) | nb;
        inline for (0..8) |lane| {
            out[lane][out_col] = va[lane];
            out[lane + 8][out_col] = vb[lane];
        }
        out_col += 1;
        rka -= a0 * c10000;
        rkb -= b0 * c10000;
        a0 = a1;
        a1 = a2;
        a2 = a3;
        a3 = na;
        b0 = b1;
        b1 = b2;
        b2 = b3;
        b3 = nb;
    }
}

inline fn gen8Transposed(seeds: V8, out: *[8][2000]u32) void {
    const c10000: V8 = @splat(10000);
    const c11111: V8 = @splat(11111);
    const sh4: V8u5 = @splat(4);

    var s = seeds;
    var p0 = mod10Simd(s);
    s = stepSimd(s);
    var p1 = mod10Simd(s);
    s = stepSimd(s);
    var p2 = mod10Simd(s);
    s = stepSimd(s);
    var p3 = mod10Simd(s);
    s = stepSimd(s);
    var p4 = mod10Simd(s);

    var raw_key = p0 * c10000 + p1 * @as(V8, @splat(1000)) + p2 * @as(V8, @splat(100)) + p3 * @as(V8, @splat(10)) + p4;
    var rows: [8]V8 = undefined;
    {
        const m = @min(@min(p0, p1), @min(p2, @min(p3, p4)));
        rows[0] = ((raw_key - m * c11111) << sh4) | p4;
    }

    inline for (0..7) |u| {
        s = stepSimd(s);
        const np = mod10Simd(s);
        raw_key = mul10Shift(raw_key - p0 * c10000) + np;
        p0 = p1;
        p1 = p2;
        p2 = p3;
        p3 = p4;
        p4 = np;
        const m = @min(@min(p0, p1), @min(p2, @min(p3, p4)));
        rows[u + 1] = ((raw_key - m * c11111) << sh4) | np;
    }
    {
        const cols = transpose8x8(rows);
        inline for (0..8) |lane| {
            out[lane][0..8].* = cols[lane];
        }
    }

    var out_col: usize = 8;
    for (0..248) |_| {
        inline for (0..8) |u| {
            s = stepSimd(s);
            const np = mod10Simd(s);
            raw_key = mul10Shift(raw_key - p0 * c10000) + np;
            p0 = p1;
            p1 = p2;
            p2 = p3;
            p3 = p4;
            p4 = np;
            const m = @min(@min(p0, p1), @min(p2, @min(p3, p4)));
            rows[u] = ((raw_key - m * c11111) << sh4) | np;
        }
        const cols = transpose8x8(rows);
        inline for (0..8) |lane| {
            out[lane][out_col..][0..8].* = cols[lane];
        }
        out_col += 8;
    }

    inline for (0..5) |_| {
        s = stepSimd(s);
        const np = mod10Simd(s);
        raw_key = mul10Shift(raw_key - p0 * c10000) + np;
        p0 = p1;
        p1 = p2;
        p2 = p3;
        p3 = p4;
        p4 = np;
        const m = @min(@min(p0, p1), @min(p2, @min(p3, p4)));
        const val: [8]u32 = ((raw_key - m * c11111) << sh4) | np;
        inline for (0..8) |lane| {
            out[lane][out_col] = val[lane];
        }
        out_col += 1;
    }
}

inline fn updateTableScalar(table: []u32, key: usize, price: u32, buyer_id: u32) void {
    const entry = table[key];
    if ((entry >> 16) != buyer_id) {
        table[key] = (buyer_id << 16) | ((entry & 0xFFFF) + price);
    }
}

fn solve2Scalar(buyers: T) !u32 {
    const table = try alloc.alloc(u32, TABLE_SIZE);
    @memset(table, 0);

    for (buyers, 0..) |b, i| {
        const buyer_id: u32 = @intCast(i + 1);
        var s = b;
        var p0 = s % 10;
        s = stepScalar(s);
        var p1 = s % 10;
        s = stepScalar(s);
        var p2 = s % 10;
        s = stepScalar(s);
        var p3 = s % 10;
        s = stepScalar(s);
        var p4 = s % 10;

        var raw_key = p0 * 10000 + p1 * 1000 + p2 * 100 + p3 * 10 + p4;
        {
            const m = @min(@min(p0, p1), @min(p2, @min(p3, p4)));
            updateTableScalar(table, raw_key - m * 11111, p4, buyer_id);
        }

        for (0..1996) |_| {
            s = stepScalar(s);
            const np = s % 10;
            raw_key = (raw_key - p0 * 10000) * 10 + np;
            p0 = p1;
            p1 = p2;
            p2 = p3;
            p3 = p4;
            p4 = np;
            const m = @min(@min(p0, p1), @min(p2, @min(p3, p4)));
            updateTableScalar(table, raw_key - m * 11111, np, buyer_id);
        }
    }

    var best_v: V8 = @splat(0);
    const low16: V8 = @splat(0xFFFF);
    var k: usize = 0;
    while (k + 8 <= TABLE_SIZE) : (k += 8) {
        const chunk: V8 = table[k..][0..8].*;
        best_v = @max(best_v, chunk & low16);
    }
    var best: u32 = @reduce(.Max, best_v);
    while (k < TABLE_SIZE) : (k += 1) {
        const val = table[k] & 0xFFFF;
        if (val > best) best = val;
    }
    return best;
}

inline fn clearEpoch(table: *[TABLE_SIZE]u16) void {
    const low11: V16u16 = @splat(0x07FF);
    var k: usize = 0;
    while (k < TABLE_SIZE) : (k += 32) {
        const p0: *[16]u16 = @ptrCast(&table[k]);
        const p1: *[16]u16 = @ptrCast(&table[k + 16]);
        p0.* = @as(V16u16, p0.*) & low11;
        p1.* = @as(V16u16, p1.*) & low11;
    }
}

inline fn updateTableU16(table: *[TABLE_SIZE]u16, key: usize, price: u16, buyer_hi: u16) void {
    const entry = table[key];
    const mask: u16 = -%@as(u16, @intFromBool(entry < buyer_hi));
    table[key] = buyer_hi | ((entry & 0x07FF) + (price & mask));
}

inline fn processScalarBuyer(table: *[TABLE_SIZE]u16, seed: u32, buyer_hi: u16) void {
    var s = seed;
    var p0 = s % 10;
    s = stepScalar(s);
    var p1 = s % 10;
    s = stepScalar(s);
    var p2 = s % 10;
    s = stepScalar(s);
    var p3 = s % 10;
    s = stepScalar(s);
    var p4 = s % 10;

    var raw_key = p0 * 10000 + p1 * 1000 + p2 * 100 + p3 * 10 + p4;
    {
        const m = @min(@min(p0, p1), @min(p2, @min(p3, p4)));
        updateTableU16(table, raw_key - m * 11111, @intCast(p4), buyer_hi);
    }

    for (0..1996) |_| {
        s = stepScalar(s);
        const np = s % 10;
        raw_key = (raw_key - p0 * 10000) * 10 + np;
        p0 = p1;
        p1 = p2;
        p2 = p3;
        p3 = p4;
        p4 = np;
        const m = @min(@min(p0, p1), @min(p2, @min(p3, p4)));
        updateTableU16(table, raw_key - m * 11111, @intCast(np), buyer_hi);
    }
}

const ParallelCtx = struct {
    buyers: T,
    next_buyer: std.atomic.Value(usize) align(64) = .init(0),
    next_p2: std.atomic.Value(usize) align(64) = .init(0),
    barrier_done: std.atomic.Value(u32) align(64) = .init(0),
    worker_max: [pool.max_workers]u32 align(64) = @splat(0),

    fn work(self: *ParallelCtx, tid: usize, n: usize) void {
        const table = &worker_packed[tid];
        var buf: [16][2000]u32 align(32) = undefined;
        var epoch: u32 = 1;

        while (true) {
            const cur = self.next_buyer.load(.monotonic);
            if (cur >= self.buyers.len) break;
            const rem = self.buyers.len - cur;
            const ch: usize = if (rem > 224 and tid < 6) 16 else if (rem > 64) 8 else 4;
            const start = self.next_buyer.fetchAdd(ch, .monotonic);
            if (start >= self.buyers.len) break;
            const end = @min(start + ch, self.buyers.len);
            const count = end - start;

            if (count > 8) {
                var sa: [8]u32 = @splat(0);
                var sb: [8]u32 = @splat(0);
                @memcpy(sa[0..8], self.buyers[start .. start + 8]);
                @memcpy(sb[0 .. count - 8], self.buyers[start + 8 .. end]);
                gen16Transposed(sa, sb, &buf);
            } else {
                var sa: [8]u32 = @splat(0);
                @memcpy(sa[0..count], self.buyers[start..end]);
                gen8Transposed(sa, @ptrCast(&buf));
            }

            for (0..count) |lane| {
                if (epoch == 32) {
                    clearEpoch(table);
                    epoch = 1;
                }
                const buyer_hi: u16 = @intCast(epoch << 11);
                epoch += 1;

                const entries = buf[lane][0..1997];
                var idx: usize = 0;
                while (idx + 4 <= 1997) : (idx += 4) {
                    inline for (0..4) |u| {
                        const pv = entries[idx + u];
                        updateTableU16(table, pv >> 4, @intCast(pv & 0xF), buyer_hi);
                    }
                }
                while (idx < 1997) : (idx += 1) {
                    const pv = entries[idx];
                    updateTableU16(table, pv >> 4, @intCast(pv & 0xF), buyer_hi);
                }
            }
        }

        // Phase 1 -> Phase 2 barrier within single pool dispatch
        const prev = self.barrier_done.fetchAdd(1, .acq_rel);
        if (prev + 1 < n) {
            while (self.barrier_done.load(.acquire) < n) {
                std.atomic.spinLoopHint();
            }
        }

        // Phase 2: dynamic work-stealing SIMD reduction + immediate zeroing of worker_packed
        const zero16: V16u16 = @splat(0);
        const low11: V16u16 = @splat(0x07FF);
        var best_v0: V16u16 = @splat(0);
        var best_v1: V16u16 = @splat(0);
        while (true) {
            const k_start = self.next_p2.fetchAdd(P2_BLOCK_ELEMS, .monotonic);
            if (k_start >= TABLE_SIZE) break;
            const k_end = @min(k_start + P2_BLOCK_ELEMS, TABLE_SIZE);
            var k = k_start;
            while (k < k_end) : (k += 32) {
                var sum_v0: V16u16 = @splat(0);
                var sum_v1: V16u16 = @splat(0);
                for (0..n) |w| {
                    const p0: *[16]u16 = @ptrCast(&worker_packed[w][k]);
                    const p1: *[16]u16 = @ptrCast(&worker_packed[w][k + 16]);
                    sum_v0 += @as(V16u16, p0.*) & low11;
                    sum_v1 += @as(V16u16, p1.*) & low11;
                    p0.* = zero16;
                    p1.* = zero16;
                }
                best_v0 = @max(best_v0, sum_v0);
                best_v1 = @max(best_v1, sum_v1);
            }
        }
        self.worker_max[tid] = @reduce(.Max, @max(best_v0, best_v1));
    }
};

pub fn solve2(buyers: T) !u32 {
    if (buyers.len < 64 or buyers.len > 2500) {
        return solve2Scalar(buyers);
    }

    var ctx = ParallelCtx{ .buyers = buyers };
    pool.runLimited(18, &ctx, ParallelCtx.work);

    const used = @min(@as(usize, 18), pool.workerCount());
    var best: u32 = 0;
    for (0..used) |w| {
        if (ctx.worker_max[w] > best) best = ctx.worker_max[w];
    }
    return best;
}

test "example" {
    const input1 =
        \\1
        \\10
        \\100
        \\2024
    ;
    const parsed1 = try parse(input1);
    try std.testing.expectEqual(@as(u64, 37327623), try solve1(parsed1));

    const input2 =
        \\1
        \\2
        \\3
        \\2024
    ;
    const parsed2 = try parse(input2);
    try std.testing.expectEqual(@as(u32, 23), try solve2(parsed2));
}
