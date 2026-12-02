const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Robot = struct {
    x: i32,
    y: i32,
    vx: i32,
    vy: i32,
};

const T = []Robot;

inline fn nextInt(input: []const u8, i: *usize) ?i32 {
    while (i.* < input.len) {
        const ch = input[i.*];
        if ((ch >= '0' and ch <= '9') or ch == '-') break;
        i.* += 1;
    }
    if (i.* >= input.len) return null;

    var neg = false;
    if (input[i.*] == '-') {
        neg = true;
        i.* += 1;
    }
    var val: i32 = 0;
    while (i.* < input.len) {
        const d = input[i.*] -% '0';
        if (d > 9) break;
        val = val * 10 + d;
        i.* += 1;
    }
    return if (neg) -val else val;
}

pub fn parse(input: []const u8) !T {
    var list: std.ArrayList(Robot) = .empty;
    var i: usize = 0;
    while (nextInt(input, &i)) |x| {
        const y = nextInt(input, &i) orelse return error.InvalidInput;
        const vx = nextInt(input, &i) orelse return error.InvalidInput;
        const vy = nextInt(input, &i) orelse return error.InvalidInput;
        try list.append(alloc, .{ .x = x, .y = y, .vx = vx, .vy = vy });
    }
    return list.toOwnedSlice(alloc);
}

pub fn solve1(robots: T) !u64 {
    const is_example = robots.len <= 20;
    const w: i32 = if (is_example) 11 else 101;
    const h: i32 = if (is_example) 7 else 103;
    const hw: i32 = @divTrunc(w, 2);
    const hh: i32 = @divTrunc(h, 2);

    var q0: u64 = 0;
    var q1: u64 = 0;
    var q2: u64 = 0;
    var q3: u64 = 0;

    for (robots) |r| {
        const fx = @mod(r.x + 100 * r.vx, w);
        const fy = @mod(r.y + 100 * r.vy, h);
        if (fx == hw or fy == hh) continue;
        if (fx < hw) {
            if (fy < hh) q0 += 1 else q2 += 1;
        } else {
            if (fy < hh) q1 += 1 else q3 += 1;
        }
    }

    return q0 * q1 * q2 * q3;
}

fn bestTime1D(pos: []u32, vel: []const u32, mod: u32) usize {
    const n: u64 = pos.len;
    var best_t: usize = 0;
    var best_var: u64 = std.math.maxInt(u64);

    for (0..mod) |t| {
        var sum: u64 = 0;
        var sum2: u64 = 0;
        for (pos, vel) |*p, v| {
            const x = p.*;
            sum += x;
            sum2 += x * x;
            const nx = x + v;
            p.* = if (nx >= mod) nx - mod else nx;
        }
        const variance = n * sum2 - sum * sum;
        if (variance < best_var) {
            best_var = variance;
            best_t = t;
        }
    }
    return best_t;
}

pub fn solve2(robots: T) !u64 {
    const n = robots.len;
    const W: i32 = 101;
    const H: i32 = 103;

    const xs = try alloc.alloc(u32, n);
    const vxs = try alloc.alloc(u32, n);
    const ys = try alloc.alloc(u32, n);
    const vys = try alloc.alloc(u32, n);

    for (robots, 0..) |r, idx| {
        xs[idx] = @intCast(@mod(r.x, W));
        vxs[idx] = @intCast(@mod(r.vx, W));
        ys[idx] = @intCast(@mod(r.y, H));
        vys[idx] = @intCast(@mod(r.vy, H));
    }

    const tx = bestTime1D(xs, vxs, 101);
    const ty = bestTime1D(ys, vys, 103);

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
