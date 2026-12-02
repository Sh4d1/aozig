const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const T = struct {
    x: []i16,
    y: []i16,
    vx: []i16,
    vy: []i16,
    n: usize,
    padded: usize,
};

inline fn parseU16(ptr: [*]const u8, len: usize, pos: *usize) i16 {
    var i = pos.*;
    var v: i16 = 0;
    while (i < len) {
        const d = ptr[i] -% '0';
        if (d > 9) break;
        v = v * 10 + @as(i16, d);
        i += 1;
    }
    pos.* = i;
    return v;
}

inline fn parseI16(ptr: [*]const u8, len: usize, pos: *usize) i16 {
    var i = pos.*;
    var neg = false;
    if (i < len and ptr[i] == '-') {
        neg = true;
        i += 1;
    }
    var v: i16 = 0;
    while (i < len) {
        const d = ptr[i] -% '0';
        if (d > 9) break;
        v = v * 10 + @as(i16, d);
        i += 1;
    }
    pos.* = i;
    return if (neg) -v else v;
}

pub fn parse(input: []const u8) !T {
    const cap = ((input.len / 8 + 16) + 15) & ~@as(usize, 15);
    const buf = try alloc.alloc(i16, cap * 4);
    const xs = buf[0..cap];
    const ys = buf[cap .. 2 * cap];
    const vxs = buf[2 * cap .. 3 * cap];
    const vys = buf[3 * cap .. 4 * cap];

    var n: usize = 0;
    var i: usize = 0;
    const len = input.len;
    const ptr = input.ptr;

    while (i < len) {
        if (i + 2 <= len and ptr[i] == 'p' and ptr[i + 1] == '=') {
            i += 2;
        } else {
            while (i < len and (ptr[i] < '0' or ptr[i] > '9') and ptr[i] != '-') : (i += 1) {}
            if (i >= len) break;
        }
        const x = parseU16(ptr, len, &i);
        if (i < len and ptr[i] == ',') i += 1 else return error.InvalidInput;
        const y = parseU16(ptr, len, &i);
        if (i + 3 <= len and ptr[i] == ' ' and ptr[i + 1] == 'v' and ptr[i + 2] == '=') {
            i += 3;
        } else {
            while (i < len and (ptr[i] < '0' or ptr[i] > '9') and ptr[i] != '-') : (i += 1) {}
            if (i >= len) return error.InvalidInput;
        }
        const vx = parseI16(ptr, len, &i);
        if (i < len and ptr[i] == ',') i += 1 else return error.InvalidInput;
        const vy = parseI16(ptr, len, &i);

        while (i < len and (ptr[i] == '\n' or ptr[i] == '\r' or ptr[i] == ' ')) : (i += 1) {}

        xs[n] = x;
        ys[n] = y;
        vxs[n] = vx;
        vys[n] = vy;
        n += 1;
    }

    const padded = (n + 15) & ~@as(usize, 15);
    @memset(xs[n..padded], 0);
    @memset(ys[n..padded], 0);
    @memset(vxs[n..padded], 0);
    @memset(vys[n..padded], 0);

    return .{
        .x = xs[0..padded],
        .y = ys[0..padded],
        .vx = vxs[0..padded],
        .vy = vys[0..padded],
        .n = n,
        .padded = padded,
    };
}

pub fn solve1(robots: T) !u64 {
    const n = robots.n;
    const is_example = n <= 20;

    var q0: u64 = 0;
    var q1: u64 = 0;
    var q2: u64 = 0;
    var q3: u64 = 0;

    if (is_example) {
        const w: i32 = 11;
        const h: i32 = 7;
        const hw: i32 = 5;
        const hh: i32 = 3;
        for (0..n) |idx| {
            const fx = @mod(@as(i32, robots.x[idx]) + 100 * @as(i32, robots.vx[idx]), w);
            const fy = @mod(@as(i32, robots.y[idx]) + 100 * @as(i32, robots.vy[idx]), h);
            if (fx == hw or fy == hh) continue;
            if (fx < hw) {
                if (fy < hh) q0 += 1 else q2 += 1;
            } else {
                if (fy < hh) q1 += 1 else q3 += 1;
            }
        }
        return q0 * q1 * q2 * q3;
    }

    // Real input: w = 101 (100 = -1 mod 101), h = 103 (100 = -3 mod 103)
    for (0..n) |idx| {
        var fx = @as(i32, robots.x[idx]) - @as(i32, robots.vx[idx]);
        if (fx < 0) fx += 101 else if (fx >= 101) fx -= 101;
        var fy = @as(i32, robots.y[idx]) - 3 * @as(i32, robots.vy[idx]);
        while (fy < 0) fy += 103;
        while (fy >= 103) fy -= 103;
        if (fx == 50 or fy == 51) continue;
        if (fx < 50) {
            if (fy < 51) q0 += 1 else q2 += 1;
        } else {
            if (fy < 51) q1 += 1 else q3 += 1;
        }
    }

    return q0 * q1 * q2 * q3;
}

const V16 = @Vector(16, u16);
const VI16 = @Vector(16, i16);
const V16u32 = @Vector(16, u32);

fn bestTime1D(pos_in: []const i16, vel_in: []const i16, n: usize, padded: usize, comptime mod: u16) usize {
    const chunks = padded / 16;
    var stack_pos: [64]V16 = undefined;
    var stack_vel: [64]V16 = undefined;
    var pos_vecs: [*]V16 = &stack_pos;
    var vel_vecs: [*]V16 = &stack_vel;

    var heap_buf: []V16 = &.{};
    if (chunks > 64) {
        heap_buf = alloc.alignedAlloc(V16, .@"32", chunks * 2) catch unreachable;
        pos_vecs = heap_buf.ptr;
        vel_vecs = heap_buf.ptr + chunks;
    }

    const zero_i: VI16 = @splat(0);
    const mod_i: VI16 = @splat(@intCast(mod));
    for (0..chunks) |k| {
        const off = k * 16;
        const p_i: VI16 = @as(*align(1) const VI16, @ptrCast(pos_in.ptr + off)).*;
        const v_i: VI16 = @as(*align(1) const VI16, @ptrCast(vel_in.ptr + off)).*;
        const pw = p_i +% mod_i;
        const vw = v_i +% mod_i;
        pos_vecs[k] = @bitCast(@select(i16, p_i < zero_i, pw, p_i));
        vel_vecs[k] = @bitCast(@select(i16, v_i < zero_i, vw, v_i));
    }

    const mod_v: V16 = @splat(mod);
    var best_t: usize = 0;
    var best_var: u64 = std.math.maxInt(u64);
    const n64: u64 = n;

    for (0..mod) |t| {
        var sum_v: V16 = @splat(0);
        var sum2_v: V16u32 = @splat(0);

        var k: usize = 0;
        while (k + 4 <= chunks) : (k += 4) {
            const x0 = pos_vecs[k];
            const x1 = pos_vecs[k + 1];
            const x2 = pos_vecs[k + 2];
            const x3 = pos_vecs[k + 3];

            sum_v +%= (x0 +% x1) +% (x2 +% x3);
            const sq01 = (x0 *% x0) +% (x1 *% x1);
            const sq23 = (x2 *% x2) +% (x3 *% x3);
            sum2_v +%= @as(V16u32, sq01 +% sq23);

            const nx0 = x0 +% vel_vecs[k];
            const nx1 = x1 +% vel_vecs[k + 1];
            const nx2 = x2 +% vel_vecs[k + 2];
            const nx3 = x3 +% vel_vecs[k + 3];
            pos_vecs[k] = @min(nx0, nx0 -% mod_v);
            pos_vecs[k + 1] = @min(nx1, nx1 -% mod_v);
            pos_vecs[k + 2] = @min(nx2, nx2 -% mod_v);
            pos_vecs[k + 3] = @min(nx3, nx3 -% mod_v);
        }
        while (k < chunks) : (k += 1) {
            const x = pos_vecs[k];
            sum_v +%= x;
            sum2_v +%= @as(V16u32, x *% x);
            const nx = x +% vel_vecs[k];
            pos_vecs[k] = @min(nx, nx -% mod_v);
        }

        const sum: u64 = @reduce(.Add, @as(V16u32, sum_v));
        const sum2: u64 = @reduce(.Add, sum2_v);
        const variance = n64 * sum2 - sum * sum;
        if (variance < best_var) {
            best_var = variance;
            best_t = t;
        }
    }
    return best_t;
}

pub fn solve2(robots: T) !u64 {
    const tx = bestTime1D(robots.x, robots.vx, robots.n, robots.padded, 101);
    const ty = bestTime1D(robots.y, robots.vy, robots.n, robots.padded, 103);

    // CRT: inv(101, 103) = 51
    const diff = (ty + 103 - (tx % 103)) % 103;
    return tx + 101 * ((diff * 51) % 103);
}

test "example" {
    const input =
        \\p=0,4 v=3,-3
        \\p=6,3 v=-1,-3
        \\p=10,3 v=-1,2
        \\p=2,0 v=2,-1
        \\p=0,0 v=1,3
        \\p=3,0 v=-2,-2
        \\p=7,6 v=-1,-3
        \\p=3,0 v=-1,-2
        \\p=9,3 v=2,3
        \\p=7,3 v=-1,2
        \\p=2,4 v=2,-3
        \\p=9,5 v=-3,-3
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(u64, 12), try solve1(parsed));
}
