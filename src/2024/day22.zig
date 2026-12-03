const std = @import("std");
const builtin = @import("builtin");
const aozig = @import("aozig");
const pool = aozig.pool;

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const T = []const u32;
const V8 = @Vector(8, u32);
const V8u5 = @Vector(8, u5);
const V8u64 = @Vector(8, u64);
const V16u16 = @Vector(16, u16);

const has_avx2 = builtin.cpu.arch == .x86_64 and
    builtin.zig_backend == .stage2_llvm and
    std.Target.x86.featureSetHas(builtin.cpu.features, .avx2);

// Exact bijection from the 40,951 realizable 4-diff windows (d0, d1, d2, d3) onto 0..40,950.
// Rounded to 40,960 (1280 * 32 u16s) for 64B cache-line / AVX2 alignment (81.9 KB per worker).
const TABLE_SIZE: usize = 40960;
const P2_BLOCK_ELEMS: usize = 1024;
const MAX_WORKERS: usize = 19;
const MAX_BUYERS_PER_WORKER: usize = 220; // 220 * 9 = 1980 <= 2047 (u11 max)

const triple_base32: [6859]u32 align(64) = blk: {
    @setEvalBranchQuota(50_000);
    var base: [6859]u32 = @splat(0);
    var offset: u32 = 0;
    for (0..19) |d0s| {
        const d0: i32 = @as(i32, @intCast(d0s)) - 9;
        for (0..19) |d1s| {
            const d1: i32 = @as(i32, @intCast(d1s)) - 9;
            for (0..19) |d2s| {
                const d2: i32 = @as(i32, @intCast(d2s)) - 9;
                const s1: i32 = d0;
                const s2: i32 = d0 + d1;
                const s3: i32 = s2 + d2;
                const mn3: i32 = @min(@min(@as(i32, 0), s1), @min(s2, s3));
                const mx3: i32 = @max(@max(@as(i32, 0), s1), @max(s2, s3));
                if (mx3 - mn3 <= 9) {
                    const lo: u32 = @intCast(mx3 - s3);
                    const count: u32 = @intCast(19 - (mx3 - mn3));
                    const t = (d0s * 19 + d1s) * 19 + d2s;
                    base[t] = offset -% lo;
                    offset += count;
                }
            }
        }
    }
    if (offset != 40951) @compileError("expected exactly 40951 valid 4-diff tuples");
    break :blk base;
};

const triple_base16: [6859]u16 align(64) = blk: {
    @setEvalBranchQuota(10_000);
    var b: [6859]u16 = undefined;
    for (0..6859) |i| b[i] = @truncate(triple_base32[i]);
    break :blk b;
};

// Persistent per-worker packed tables: 5-bit epoch (1..31 << 11) | 11-bit running total (0..2047).
// Zeroed in-place during Phase 2 SIMD reduction so subsequent calls start clean.
var worker_packed: [pool.max_workers][TABLE_SIZE]u16 align(64) = std.mem.zeroes([pool.max_workers][TABLE_SIZE]u16);

pub fn parse(input: []const u8) !T {
    const out = try alloc.alloc(u32, input.len / 2 + 16);
    var p = input.ptr;
    const end = p + input.len;
    var dst = out.ptr;
    while (@intFromPtr(p) < @intFromPtr(end)) {
        const c = p[0];
        if (c < '0') {
            p += 1;
            continue;
        }
        var v: u32 = c - '0';
        p += 1;
        while (@intFromPtr(p) < @intFromPtr(end) and p[0] >= '0') : (p += 1) {
            v = v * 10 + (p[0] - '0');
        }
        dst[0] = v;
        dst += 1;
    }
    return out[0 .. dst - out.ptr];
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
    const sh3: V8u5 = @splat(3);
    const sh1: V8u5 = @splat(1);
    if (comptime has_avx2) {
        const magic: V8 = @splat(429496730);
        const q: V8 = asm (
            \\vpmuludq %[magic], %[s], %%ymm0
            \\vpsrldq $4, %[s], %%ymm1
            \\vpmuludq %[magic], %%ymm1, %%ymm1
            \\vpsrldq $4, %%ymm0, %%ymm0
            \\vpblendd $0xAA, %%ymm1, %%ymm0, %[q]
            : [q] "=x" (-> V8),
            : [s] "x" (s),
              [magic] "x" (magic),
            : .{ .ymm0 = true, .ymm1 = true });
        return s - ((q << sh3) + (q << sh1));
    }
    const magic: V8u64 = @splat(429496730);
    const sh32: @Vector(8, u6) = @splat(32);
    const q: V8 = @truncate((@as(V8u64, s) * magic) >> sh32);
    return s - ((q << sh3) + (q << sh1));
}

inline fn mul19Shift(x: V8) V8 {
    const sh4: V8u5 = @splat(4);
    const sh1: V8u5 = @splat(1);
    return (x << sh4) + (x << sh1) + x;
}

inline fn gatherTripleBase(idx: V8) V8 {
    var mask: V8 = @splat(@as(u32, 0x80000000));
    var out: V8 = undefined;
    asm volatile ("vpgatherdd %[mask], (%[base], %[idx], 4), %[out]"
        : [out] "=&x" (out),
          [mask] "+&x" (mask),
        : [base] "r" (&triple_base32),
          [idx] "x" (idx),
        : .{ .memory = true });
    return out;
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

fn gen16Dense(sa: V8, sb: V8, out: *[16][2000]u32) void {
    const c9: V8 = @splat(9);
    const sh4: V8u5 = @splat(4);
    const sh9: V8u5 = @splat(9);
    const mask16: V8 = @splat(0xFFFF);

    var s0 = sa;
    var s1 = sb;
    const a0 = mod10Simd(s0);
    const b0 = mod10Simd(s1);
    s0 = stepSimd(s0);
    s1 = stepSimd(s1);
    const a1 = mod10Simd(s0);
    const b1 = mod10Simd(s1);
    s0 = stepSimd(s0);
    s1 = stepSimd(s1);
    const a2 = mod10Simd(s0);
    const b2 = mod10Simd(s1);
    s0 = stepSimd(s0);
    s1 = stepSimd(s1);
    var ap = mod10Simd(s0);
    var bp = mod10Simd(s1);

    const ad0 = a1 + c9 - a0;
    const ad1 = a2 + c9 - a1;
    var ad2 = ap + c9 - a2;
    var apair = mul19Shift(ad1) + ad2;
    var at = mul19Shift(mul19Shift(ad0) + ad1) + ad2;

    const bd0 = b1 + c9 - b0;
    const bd1 = b2 + c9 - b1;
    var bd2 = bp + c9 - b2;
    var bpair = mul19Shift(bd1) + bd2;
    var bt = mul19Shift(mul19Shift(bd0) + bd1) + bd2;

    var rows_a: [8]V8 = undefined;
    var rows_b: [8]V8 = undefined;
    var out_col: usize = 0;
    for (0..249) |_| {
        inline for (0..8) |u| {
            s0 = stepSimd(s0);
            s1 = stepSimd(s1);
            const na = mod10Simd(s0);
            const nb = mod10Simd(s1);
            const ad3 = na + c9 - ap;
            const bd3 = nb + c9 - bp;
            ap = na;
            bp = nb;
            if (comptime has_avx2) {
                const ka = (gatherTripleBase(at) +% ad3) & mask16;
                const kb = (gatherTripleBase(bt) +% bd3) & mask16;
                rows_a[u] = (ka << sh4) | na;
                rows_b[u] = (kb << sh4) | nb;
            } else {
                rows_a[u] = (at << sh9) | (ad3 << sh4) | na;
                rows_b[u] = (bt << sh9) | (bd3 << sh4) | nb;
            }
            at = mul19Shift(apair) + ad3;
            bt = mul19Shift(bpair) + bd3;
            apair = mul19Shift(ad2) + ad3;
            bpair = mul19Shift(bd2) + bd3;
            ad2 = ad3;
            bd2 = bd3;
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
        const ad3 = na + c9 - ap;
        const bd3 = nb + c9 - bp;
        ap = na;
        bp = nb;
        const va: [8]u32 = if (comptime has_avx2)
            (((gatherTripleBase(at) +% ad3) & mask16) << sh4) | na
        else
            (at << sh9) | (ad3 << sh4) | na;
        const vb: [8]u32 = if (comptime has_avx2)
            (((gatherTripleBase(bt) +% bd3) & mask16) << sh4) | nb
        else
            (bt << sh9) | (bd3 << sh4) | nb;
        inline for (0..8) |lane| {
            out[lane][out_col] = va[lane];
            out[lane + 8][out_col] = vb[lane];
        }
        out_col += 1;
        at = mul19Shift(apair) + ad3;
        bt = mul19Shift(bpair) + bd3;
        apair = mul19Shift(ad2) + ad3;
        bpair = mul19Shift(bd2) + bd3;
        ad2 = ad3;
        bd2 = bd3;
    }
}

fn gen8Dense(seeds: V8, out: *[8][2000]u32) void {
    const c9: V8 = @splat(9);
    const sh4: V8u5 = @splat(4);
    const sh9: V8u5 = @splat(9);
    const mask16: V8 = @splat(0xFFFF);

    var s = seeds;
    const p0 = mod10Simd(s);
    s = stepSimd(s);
    const p1 = mod10Simd(s);
    s = stepSimd(s);
    const p2 = mod10Simd(s);
    s = stepSimd(s);
    var prev_p = mod10Simd(s);

    const d0s = p1 + c9 - p0;
    const d1s = p2 + c9 - p1;
    var d2s = prev_p + c9 - p2;
    var pair = mul19Shift(d1s) + d2s;
    var t = mul19Shift(mul19Shift(d0s) + d1s) + d2s;

    var rows: [8]V8 = undefined;
    var out_col: usize = 0;
    for (0..249) |_| {
        inline for (0..8) |u| {
            s = stepSimd(s);
            const np = mod10Simd(s);
            const d3s = np + c9 - prev_p;
            prev_p = np;
            if (comptime has_avx2) {
                const k = (gatherTripleBase(t) +% d3s) & mask16;
                rows[u] = (k << sh4) | np;
            } else {
                rows[u] = (t << sh9) | (d3s << sh4) | np;
            }
            t = mul19Shift(pair) + d3s;
            pair = mul19Shift(d2s) + d3s;
            d2s = d3s;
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
        const d3s = np + c9 - prev_p;
        prev_p = np;
        const val: [8]u32 = if (comptime has_avx2)
            (((gatherTripleBase(t) +% d3s) & mask16) << sh4) | np
        else
            (t << sh9) | (d3s << sh4) | np;
        inline for (0..8) |lane| {
            out[lane][out_col] = val[lane];
        }
        out_col += 1;
        t = mul19Shift(pair) + d3s;
        pair = mul19Shift(d2s) + d3s;
        d2s = d3s;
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
        const p0 = s % 10;
        s = stepScalar(s);
        const p1 = s % 10;
        s = stepScalar(s);
        const p2 = s % 10;
        s = stepScalar(s);
        var prev_p = s % 10;

        const d0s = p1 + 9 - p0;
        const d1s = p2 + 9 - p1;
        var d2s = prev_p + 9 - p2;
        var pair = d1s * 19 + d2s;
        var t = (d0s * 19 + d1s) * 19 + d2s;

        for (0..1997) |_| {
            s = stepScalar(s);
            const np = s % 10;
            const d3s = np + 9 - prev_p;
            prev_p = np;
            const key: usize = triple_base16[t] +% @as(u16, @intCast(d3s));
            updateTableScalar(table, key, np, buyer_id);
            t = pair * 19 + d3s;
            pair = d2s * 19 + d3s;
            d2s = d3s;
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
        var buyers_done: usize = 0;

        while (buyers_done < MAX_BUYERS_PER_WORKER) {
            const cur = self.next_buyer.load(.monotonic);
            if (cur >= self.buyers.len) break;
            const rem = self.buyers.len - cur;
            const want: usize = if (rem > 224 and tid < 6) 16 else if (rem > 64) 8 else 4;
            const ch = @min(want, MAX_BUYERS_PER_WORKER - buyers_done);
            const start = self.next_buyer.fetchAdd(ch, .monotonic);
            if (start >= self.buyers.len) break;
            const end = @min(start + ch, self.buyers.len);
            const count = end - start;
            buyers_done += count;

            if (count > 8) {
                var sa: [8]u32 = @splat(0);
                var sb: [8]u32 = @splat(0);
                @memcpy(sa[0..8], self.buyers[start .. start + 8]);
                @memcpy(sb[0 .. count - 8], self.buyers[start + 8 .. end]);
                gen16Dense(sa, sb, &buf);
            } else {
                var sa: [8]u32 = @splat(0);
                @memcpy(sa[0..count], self.buyers[start..end]);
                gen8Dense(sa, @ptrCast(&buf));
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
                        const key: usize = if (comptime has_avx2)
                            pv >> 4
                        else
                            triple_base16[pv >> 9] +% @as(u16, @intCast((pv >> 4) & 0x1F));
                        updateTableU16(table, key, @intCast(pv & 0xF), buyer_hi);
                    }
                }
                while (idx < 1997) : (idx += 1) {
                    const pv = entries[idx];
                    const key: usize = if (comptime has_avx2)
                        pv >> 4
                    else
                        triple_base16[pv >> 9] +% @as(u16, @intCast((pv >> 4) & 0x1F));
                    updateTableU16(table, key, @intCast(pv & 0xF), buyer_hi);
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
    const used_workers = @min(MAX_WORKERS, pool.workerCount());
    if (buyers.len < 64 or buyers.len > 2500 or buyers.len > used_workers * MAX_BUYERS_PER_WORKER) {
        return solve2Scalar(buyers);
    }

    var ctx = ParallelCtx{ .buyers = buyers };
    pool.runLimited(MAX_WORKERS, &ctx, ParallelCtx.work);

    var best: u32 = 0;
    for (0..used_workers) |w| {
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
