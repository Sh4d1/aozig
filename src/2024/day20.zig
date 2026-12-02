const std = @import("std");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Input = struct {
    dist_grid: []align(32) i16,
    path_dg: []u32,
    pw: usize,
};

const T = Input;

const PAD_X: usize = 32;
const PAD_TOP: usize = 20;
const PAD_BOTTOM: usize = 20;

pub fn parse(input: []const u8) !T {
    const w = std.mem.indexOfAny(u8, input, "\r\n") orelse input.len;
    if (w == 0) return error.InvalidInput;

    var stride = w;
    while (stride < input.len and (input[stride] == '\r' or input[stride] == '\n')) : (stride += 1) {}
    const h = (input.len + (stride - w)) / stride;

    const s_pos = std.mem.indexOfScalar(u8, input, 'S') orelse return error.InvalidInput;
    const sx = s_pos % stride;
    const sy = s_pos / stride;

    const vec_cols = ((w + 15) / 16) * 16;
    const pw = PAD_X + vec_cols + PAD_X;
    const ph = PAD_TOP + h + PAD_BOTTOM;
    const dist_grid = try alloc.alignedAlloc(i16, .@"32", pw * ph);
    @memset(dist_grid, -1);

    const path_dg = try alloc.alloc(u32, w * h);

    const in_offs = [4]isize{ 1, @intCast(stride), -1, -@as(isize, @intCast(stride)) };
    const dg_offs = [4]isize{ 1, @intCast(pw), -1, -@as(isize, @intCast(pw)) };

    var in_idx: isize = @intCast(s_pos);
    var dg_idx: isize = @intCast((sy + PAD_TOP) * pw + sx + PAD_X);
    var step: usize = 0;
    dist_grid[@intCast(dg_idx)] = 0;
    path_dg[0] = @intCast(dg_idx);

    // Find initial direction from S
    var dir: usize = 0;
    for (0..4) |d| {
        const ni = in_idx + in_offs[d];
        if (ni >= 0 and ni < @as(isize, @intCast(input.len)) and input[@intCast(ni)] != '#') {
            dir = d;
            in_idx = ni;
            dg_idx += dg_offs[d];
            step = 1;
            dist_grid[@intCast(dg_idx)] = 1;
            path_dg[1] = @intCast(dg_idx);
            break;
        }
    }

    if (input[@intCast(in_idx)] != 'E') {
        while (true) {
            const try_dirs = [3]usize{ dir, (dir + 1) & 3, (dir + 3) & 3 };
            for (try_dirs) |nd| {
                const ni = in_idx + in_offs[nd];
                if (ni >= 0 and ni < @as(isize, @intCast(input.len))) {
                    const ch = input[@intCast(ni)];
                    if (ch != '#') {
                        dir = nd;
                        in_idx = ni;
                        dg_idx += dg_offs[nd];
                        step += 1;
                        dist_grid[@intCast(dg_idx)] = @intCast(step);
                        path_dg[step] = @intCast(dg_idx);
                        break;
                    }
                }
            }
            if (input[@intCast(in_idx)] == 'E') break;
        }
    }

    return .{
        .dist_grid = dist_grid,
        .path_dg = path_dg[0 .. step + 1],
        .pw = pw,
    };
}

fn solve1WithMinSave(p: T, min_save: i16) u64 {
    const ms_u: usize = @intCast(min_save);
    if (p.path_dg.len <= ms_u + 2) return 0;
    const end = p.path_dg.len - ms_u - 2;
    const pw_i: isize = @intCast(p.pw);
    const dg = p.dist_grid.ptr;
    const offs = [8]isize{ 2, -2, 2 * pw_i, -2 * pw_i, pw_i + 1, pw_i - 1, -pw_i + 1, -pw_i - 1 };

    var count: u64 = 0;
    for (p.path_dg[0..end], 0..) |pos, d| {
        const pos_i: isize = @intCast(pos);
        const need: i16 = @as(i16, @intCast(d)) + min_save + 2;
        inline for (offs) |off| {
            if (dg[@intCast(pos_i + off)] >= need) count += 1;
        }
    }
    return count;
}

const V16 = @Vector(16, i16);
const VU16 = @Vector(16, u16);

fn makeTm1(comptime rx: usize, comptime ady: i16, comptime start_k: usize, comptime min_save: i16) V16 {
    var arr: [16]i16 = @splat(20000);
    const rx_i: isize = @intCast(rx);
    const rem = @min(16, 2 * rx + 1 - start_k);
    for (0..rem) |k| {
        const dx: isize = @as(isize, @intCast(start_k + k)) - rx_i;
        const adx: i16 = @intCast(if (dx < 0) -dx else dx);
        arr[k] = min_save + ady + adx - 1;
    }
    return arr;
}

inline fn countChunk2(dg: [*]const i16, idx_up: usize, idx_dn: usize, dv: V16, tm1: V16, acc0: *VU16, acc1: *VU16) void {
    const bu: V16 = dg[idx_up..][0..16].*;
    const bd: V16 = dg[idx_dn..][0..16].*;
    const thr = dv +% tm1;
    acc0.* +%= @as(VU16, @intFromBool(bu > thr));
    acc1.* +%= @as(VU16, @intFromBool(bd > thr));
}

fn solve2WithMinSave(p: T, comptime min_save: i16) u64 {
    @setEvalBranchQuota(20000);
    const ms_u: usize = @intCast(min_save);
    if (p.path_dg.len <= ms_u + 1) return 0;
    const end = p.path_dg.len - ms_u - 1;
    const path = p.path_dg[0..end];
    const dg = p.dist_grid.ptr;
    const pw_i: isize = @intCast(p.pw);

    var total: u64 = 0;
    const ones: V16 = @splat(1);
    const fours: V16 = @splat(4);

    // dy = 0
    {
        const tm0 = comptime makeTm1(20, 0, 0, min_save);
        const tm1 = comptime makeTm1(20, 0, 16, min_save);
        const tm2 = comptime makeTm1(20, 0, 32, min_save);
        var a0: VU16 = @splat(0);
        var a1: VU16 = @splat(0);
        var a2: VU16 = @splat(0);
        var dv: V16 = @splat(0);
        for (path) |pos| {
            const idx = pos - 20;
            a0 +%= @as(VU16, @intFromBool(@as(V16, dg[idx..][0..16].*) > (dv +% tm0)));
            a1 +%= @as(VU16, @intFromBool(@as(V16, dg[idx + 16 ..][0..16].*) > (dv +% tm1)));
            a2 +%= @as(VU16, @intFromBool(@as(V16, dg[idx + 32 ..][0..16].*) > (dv +% tm2)));
            dv +%= ones;
        }
        const a = a0 +% a1 +% a2;
        inline for (0..16) |m| total += a[m];
    }

    // dy = 1..19 paired (+dy and -dy)
    inline for (1..20) |dy_u| {
        const dy: isize = @intCast(dy_u);
        const rx: usize = 20 - dy_u;
        const off_dn: isize = dy * pw_i - @as(isize, @intCast(rx));
        const off_up: isize = -dy * pw_i - @as(isize, @intCast(rx));
        const len = 2 * rx + 1;

        var acc0: VU16 = @splat(0);
        var acc1: VU16 = @splat(0);
        var acc2: VU16 = @splat(0);
        var acc3: VU16 = @splat(0);

        var dv0: V16 = @splat(0);
        var dv1: V16 = @splat(1);
        var dv2: V16 = @splat(2);
        var dv3: V16 = @splat(3);

        var i: usize = 0;
        if (len <= 16) {
            const tm0 = comptime makeTm1(rx, @intCast(dy), 0, min_save);
            while (i + 4 <= path.len) : (i += 4) {
                inline for (.{ .{ 0, &dv0, &acc0, &acc1 }, .{ 1, &dv1, &acc2, &acc3 }, .{ 2, &dv2, &acc0, &acc1 }, .{ 3, &dv3, &acc2, &acc3 } }) |cfg| {
                    const p_i: isize = @intCast(path[i + cfg[0]]);
                    const thr = cfg[1].* +% tm0;
                    cfg[2].* +%= @as(VU16, @intFromBool(@as(V16, dg[@intCast(p_i + off_up)..][0..16].*) > thr));
                    cfg[3].* +%= @as(VU16, @intFromBool(@as(V16, dg[@intCast(p_i + off_dn)..][0..16].*) > thr));
                    cfg[1].* +%= fours;
                }
            }
            while (i < path.len) : (i += 1) {
                const p_i: isize = @intCast(path[i]);
                const thr = dv0 +% tm0;
                acc0 +%= @as(VU16, @intFromBool(@as(V16, dg[@intCast(p_i + off_up)..][0..16].*) > thr));
                acc1 +%= @as(VU16, @intFromBool(@as(V16, dg[@intCast(p_i + off_dn)..][0..16].*) > thr));
                dv0 +%= ones;
            }
        } else if (len <= 32) {
            const tm0 = comptime makeTm1(rx, @intCast(dy), 0, min_save);
            const tm1 = comptime makeTm1(rx, @intCast(dy), 16, min_save);
            while (i + 2 <= path.len) : (i += 2) {
                inline for (.{ .{ 0, &dv0, &acc0, &acc1 }, .{ 1, &dv1, &acc2, &acc3 } }) |cfg| {
                    const p_i: isize = @intCast(path[i + cfg[0]]);
                    const iu: usize = @intCast(p_i + off_up);
                    const id: usize = @intCast(p_i + off_dn);
                    const thr0 = cfg[1].* +% tm0;
                    const thr1 = cfg[1].* +% tm1;
                    cfg[2].* +%= @as(VU16, @intFromBool(@as(V16, dg[iu..][0..16].*) > thr0));
                    cfg[3].* +%= @as(VU16, @intFromBool(@as(V16, dg[id..][0..16].*) > thr0));
                    cfg[2].* +%= @as(VU16, @intFromBool(@as(V16, dg[iu + 16 ..][0..16].*) > thr1));
                    cfg[3].* +%= @as(VU16, @intFromBool(@as(V16, dg[id + 16 ..][0..16].*) > thr1));
                }
                dv0 +%= @splat(2);
                dv1 +%= @splat(2);
            }
            while (i < path.len) : (i += 1) {
                const p_i: isize = @intCast(path[i]);
                const iu: usize = @intCast(p_i + off_up);
                const id: usize = @intCast(p_i + off_dn);
                const thr0 = dv0 +% tm0;
                const thr1 = dv0 +% tm1;
                acc0 +%= @as(VU16, @intFromBool(@as(V16, dg[iu..][0..16].*) > thr0));
                acc1 +%= @as(VU16, @intFromBool(@as(V16, dg[id..][0..16].*) > thr0));
                acc2 +%= @as(VU16, @intFromBool(@as(V16, dg[iu + 16 ..][0..16].*) > thr1));
                acc3 +%= @as(VU16, @intFromBool(@as(V16, dg[id + 16 ..][0..16].*) > thr1));
                dv0 +%= ones;
            }
        } else {
            const tm0 = comptime makeTm1(rx, @intCast(dy), 0, min_save);
            const tm1 = comptime makeTm1(rx, @intCast(dy), 16, min_save);
            const tm2 = comptime makeTm1(rx, @intCast(dy), 32, min_save);
            while (i < path.len) : (i += 1) {
                const p_i: isize = @intCast(path[i]);
                const iu: usize = @intCast(p_i + off_up);
                const id: usize = @intCast(p_i + off_dn);
                const thr0 = dv0 +% tm0;
                const thr1 = dv0 +% tm1;
                const thr2 = dv0 +% tm2;
                countChunk2(dg, iu, id, dv0, tm0, &acc0, &acc1);
                countChunk2(dg, iu + 16, id + 16, dv0, tm1, &acc2, &acc3);
                acc0 +%= @as(VU16, @intFromBool(@as(V16, dg[iu + 32 ..][0..16].*) > thr2));
                acc1 +%= @as(VU16, @intFromBool(@as(V16, dg[id + 32 ..][0..16].*) > thr2));
                _ = thr0;
                _ = thr1;
                dv0 +%= ones;
            }
        }
        const a = (acc0 +% acc1) +% (acc2 +% acc3);
        inline for (0..16) |m| total += a[m];
    }

    // dy = 20 and -20
    {
        const off20 = 20 * pw_i;
        for (path, 0..) |pos, d| {
            const p_i: isize = @intCast(pos);
            const need: i16 = @as(i16, @intCast(d)) + min_save + 19;
            if (dg[@intCast(p_i - off20)] > need) total += 1;
            if (dg[@intCast(p_i + off20)] > need) total += 1;
        }
    }

    return total;
}

pub fn solve1(p: T) !u64 {
    return solve1WithMinSave(p, 100);
}

pub fn solve2(p: T) !u64 {
    return solve2WithMinSave(p, 100);
}

test "example" {
    const input =
        \\###############
        \\#...#...#.....#
        \\#.#.#.#.#.###.#
        \\#S#...#.#.#...#
        \\#######.#.#.###
        \\#######.#.#...#
        \\#######.#.###.#
        \\###..E#...#...#
        \\###.#######.###
        \\#...###...#...#
        \\#.#####.#.###.#
        \\#.#...#.#.#...#
        \\#.#.#.#.#.#.###
        \\#...#...#...###
        \\###############
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(u64, 44), solve1WithMinSave(parsed, 2));
    try std.testing.expectEqual(@as(u64, 5), solve1WithMinSave(parsed, 20));
    try std.testing.expectEqual(@as(u64, 1), solve1WithMinSave(parsed, 64));

    try std.testing.expectEqual(@as(u64, 285), solve2WithMinSave(parsed, 50));
    try std.testing.expectEqual(@as(u64, 7), solve2WithMinSave(parsed, 74));
    try std.testing.expectEqual(@as(u64, 3), solve2WithMinSave(parsed, 76));
}
