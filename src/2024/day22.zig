const std = @import("std");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const T = []const u32;
const V8 = @Vector(8, u32);
const V8u5 = @Vector(8, u5);
const V8u64 = @Vector(8, u64);

const TABLE_SIZE: usize = 19 * 19 * 19 * 19; // 130321

pub fn parse(input: []const u8) !T {
    var list: std.ArrayList(u32) = .empty;
    var i: usize = 0;
    while (i < input.len) {
        while (i < input.len and (input[i] == '\n' or input[i] == '\r')) : (i += 1) {}
        if (i >= input.len) break;
        var v: u32 = 0;
        while (i < input.len) {
            const d = input[i] -% '0';
            if (d > 9) break;
            v = v * 10 + d;
            i += 1;
        }
        try list.append(alloc, v);
    }
    return try list.toOwnedSlice(alloc);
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

inline fn updateTableLane(table: []u32, key: u32, price: u32, buyer_id: u32) void {
    const idx: usize = key;
    const entry = table[idx];
    if ((entry >> 16) != buyer_id) {
        table[idx] = (buyer_id << 16) | ((entry & 0xFFFF) + price);
    }
}

inline fn flushBatch8(table: []u32, buf: []const [8]u32, base_id: u32) void {
    for (0..8) |lane| {
        const buyer_hi = (base_id + @as(u32, @intCast(lane))) << 16;
        var idx: usize = 0;
        while (idx + 4 <= buf.len) : (idx += 4) {
            inline for (0..4) |u| {
                const pv = buf[idx + u][lane];
                const k: usize = pv >> 4;
                const entry = table[k];
                const mask: u32 = -%@as(u32, @intFromBool(entry < buyer_hi));
                table[k] = buyer_hi | ((entry & 0xFFFF) + (pv & 0xF & mask));
            }
        }
        while (idx < buf.len) : (idx += 1) {
            const pv = buf[idx][lane];
            const k: usize = pv >> 4;
            const entry = table[k];
            const mask: u32 = -%@as(u32, @intFromBool(entry < buyer_hi));
            table[k] = buyer_hi | ((entry & 0xFFFF) + (pv & 0xF & mask));
        }
    }
}

pub fn solve2(buyers: T) !u32 {
    const table = try alloc.alloc(u32, TABLE_SIZE);
    @memset(table, 0);

    const bufs = try alloc.alloc([1997][8]u32, 4);

    const nine: V8 = @splat(9);
    const base19: V8 = @splat(19);
    const pow3: V8 = @splat(6859);
    const sh4: V8u5 = @splat(4);

    var i: usize = 0;
    while (i + 32 <= buyers.len) : (i += 32) {
        var s: [4]V8 = undefined;
        var p_prev: [4]V8 = undefined;
        var d: [4][4]V8 = undefined;
        var key: [4]V8 = undefined;

        inline for (0..4) |c| {
            s[c] = buyers[i + c * 8 ..][0..8].*;
            p_prev[c] = mod10Simd(s[c]);
        }
        inline for (0..4) |t| {
            inline for (0..4) |c| {
                s[c] = stepSimd(s[c]);
                const p = mod10Simd(s[c]);
                d[c][t] = p + nine - p_prev[c];
                p_prev[c] = p;
            }
        }
        inline for (0..4) |c| {
            key[c] = ((d[c][0] * base19 + d[c][1]) * base19 + d[c][2]) * base19 + d[c][3];
            bufs[c][0] = (key[c] << sh4) | p_prev[c];
        }

        var out_idx: usize = 1;
        for (0..499) |_| {
            inline for (0..4) |t| {
                inline for (0..4) |c| {
                    s[c] = stepSimd(s[c]);
                    const p = mod10Simd(s[c]);
                    const nd = p + nine - p_prev[c];
                    p_prev[c] = p;
                    key[c] = (key[c] - d[c][t] * pow3) * base19 + nd;
                    d[c][t] = nd;
                    bufs[c][out_idx] = (key[c] << sh4) | p;
                }
                out_idx += 1;
            }
        }

        const base_id: u32 = @intCast(i + 1);
        for (0..4) |b| {
            flushBatch8(table, &bufs[b], base_id + @as(u32, @intCast(b * 8)));
        }
    }

    while (i + 8 <= buyers.len) : (i += 8) {
        var s: V8 = buyers[i..][0..8].*;
        var prev_p = mod10Simd(s);
        var d: [4]V8 = undefined;
        inline for (0..4) |t| {
            s = stepSimd(s);
            const p = mod10Simd(s);
            d[t] = p + nine - prev_p;
            prev_p = p;
        }

        var key = ((d[0] * base19 + d[1]) * base19 + d[2]) * base19 + d[3];
        bufs[0][0] = (key << sh4) | prev_p;
        var out_idx: usize = 1;
        for (0..499) |_| {
            inline for (0..4) |t| {
                s = stepSimd(s);
                const p = mod10Simd(s);
                const nd = p + nine - prev_p;
                prev_p = p;
                key = (key - d[t] * pow3) * base19 + nd;
                d[t] = nd;
                bufs[0][out_idx] = (key << sh4) | p;
                out_idx += 1;
            }
        }
        flushBatch8(table, &bufs[0], @intCast(i + 1));
    }

    while (i < buyers.len) : (i += 1) {
        const buyer_id: u32 = @intCast(i + 1);
        var s = buyers[i];
        var prev_p = s % 10;

        s = stepScalar(s);
        var p = s % 10;
        var d0 = p + 9 - prev_p;
        prev_p = p;

        s = stepScalar(s);
        p = s % 10;
        var d1 = p + 9 - prev_p;
        prev_p = p;

        s = stepScalar(s);
        p = s % 10;
        var d2 = p + 9 - prev_p;
        prev_p = p;

        s = stepScalar(s);
        p = s % 10;
        var d3 = p + 9 - prev_p;
        prev_p = p;

        var key = ((d0 * 19 + d1) * 19 + d2) * 19 + d3;
        updateTableLane(table, key, p, buyer_id);

        for (0..499) |_| {
            inline for (.{ &d0, &d1, &d2, &d3 }) |dp| {
                s = stepScalar(s);
                p = s % 10;
                const nd = p + 9 - prev_p;
                prev_p = p;
                key = (key - dp.* * 6859) * 19 + nd;
                dp.* = nd;
                updateTableLane(table, key, p, buyer_id);
            }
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
