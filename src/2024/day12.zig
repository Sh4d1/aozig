const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Grid = struct {
    data: []u8,
    w: usize,
    h: usize,
    stride: usize,
};

const T = Grid;

pub fn parse(input: []const u8) !T {
    var w: usize = 0;
    while (w < input.len and input[w] != '\n' and input[w] != '\r') : (w += 1) {}
    if (w == 0) return error.InvalidInput;

    var h: usize = 0;
    var i: usize = 0;
    while (i < input.len) {
        if (input[i] == '\r' or input[i] == '\n') {
            i += 1;
            continue;
        }
        h += 1;
        i += w;
    }

    const stride = w + 66;
    const data = try alloc.alloc(u8, stride * (h + 2));
    @memset(data[0..stride], 0);
    @memset(data[(h + 1) * stride ..][0..stride], 0);

    var r: usize = 1;
    i = 0;
    while (i < input.len) {
        if (input[i] == '\r' or input[i] == '\n') {
            i += 1;
            continue;
        }
        const row = data[r * stride ..][0..stride];
        row[0] = 0;
        @memcpy(row[1 .. 1 + w], input[i .. i + w]);
        @memset(row[1 + w .. stride], 0);
        r += 1;
        i += w;
    }

    return .{
        .data = data,
        .w = w,
        .h = h,
        .stride = stride,
    };
}

inline fn eqMask64(a: [*]const u8, b: [*]const u8) u64 {
    const V = @Vector(32, u8);
    const a0: V = a[0..32].*;
    const b0: V = b[0..32].*;
    const m0: u32 = @bitCast(a0 == b0);
    const a1: V = a[32..64].*;
    const b1: V = b[32..64].*;
    const m1: u32 = @bitCast(a1 == b1);
    return @as(u64, m0) | (@as(u64, m1) << 32);
}

inline fn findRoot(parent: [*]u16, x0: u16) u16 {
    var x = x0;
    while (parent[x] != x) {
        const p = parent[x];
        parent[x] = parent[p];
        x = p;
    }
    return x;
}

pub fn solve1(grid: T) !u64 {
    const w = grid.w;
    const h = grid.h;
    const stride = grid.stride;
    const max_runs = w * h;

    const parent_buf = try alloc.alloc(u16, max_runs);
    const area_buf = try alloc.alloc(u16, max_runs);
    const perim_buf = try alloc.alloc(u16, max_runs);
    const parent = parent_buf.ptr;
    const area = area_buf.ptr;
    const perim = perim_buf.ptr;

    const prev_run_buf = try alloc.alloc(u16, w);
    const cur_run_buf = try alloc.alloc(u16, w);
    var prev_run = prev_run_buf.ptr;
    var cur_run = cur_run_buf.ptr;

    const data = grid.data.ptr;
    var num_runs: u16 = 0;

    for (1..h + 1) |r| {
        const cur_row = data + r * stride + 1;
        const up_row = cur_row - stride;

        var c_base: usize = 0;
        var prev_rid: u16 = 0;
        while (c_base < w) : (c_base += 64) {
            const rem = w - c_base;
            const valid_mask: u64 = if (rem >= 64) std.math.maxInt(u64) else (@as(u64, 1) << @intCast(rem)) - 1;
            const same_left = eqMask64(cur_row + c_base, cur_row + c_base - 1) & valid_mask;
            const same_up = eqMask64(cur_row + c_base, up_row + c_base) & valid_mask;
            const diff_left = (~same_left) & valid_mask;

            var bit_pos: u64 = diff_left;
            var s: usize = 0;
            var cont = (same_left & 1) != 0;
            if (!cont) {
                bit_pos &= bit_pos - 1;
            }

            while (s < 64 and s < rem) {
                const e: usize = if (bit_pos != 0) @ctz(bit_pos) else @min(64, rem);
                const len_u = e - s;
                const len: u16 = @intCast(len_u);
                const run_mask: u64 = (if (len_u == 64) std.math.maxInt(u64) else (@as(u64, 1) << @intCast(len_u)) - 1) << @intCast(s);
                const overlap = same_up & run_mask;
                const top_matches: u16 = @intCast(@popCount(overlap));

                var rid: u16 = undefined;
                var starts = overlap & ~(overlap << 1);
                if (cont) {
                    rid = findRoot(parent, prev_rid);
                    area[rid] += len;
                    perim[rid] += 2 * len - 2 * top_matches;
                } else if (starts != 0) {
                    const j0 = @ctz(starts);
                    starts &= starts - 1;
                    rid = findRoot(parent, prev_run[c_base + j0]);
                    area[rid] += len;
                    perim[rid] += 2 * len + 2 - 2 * top_matches;
                } else {
                    rid = num_runs;
                    num_runs += 1;
                    parent[rid] = rid;
                    area[rid] = len;
                    perim[rid] = 2 * len + 2 - 2 * top_matches;
                }

                while (starts != 0) {
                    const j = @ctz(starts);
                    starts &= starts - 1;
                    const up_root = findRoot(parent, prev_run[c_base + j]);
                    if (up_root != rid) {
                        parent[up_root] = rid;
                        area[rid] += area[up_root];
                        perim[rid] += perim[up_root];
                        area[up_root] = 0;
                    }
                }

                for (cur_run[c_base + s .. c_base + e]) |*cr| cr.* = rid;
                prev_rid = rid;
                cont = false;
                if (bit_pos == 0) break;
                s = e;
                bit_pos &= bit_pos - 1;
            }
        }

        const tmp = prev_run;
        prev_run = cur_run;
        cur_run = tmp;
    }

    var total: u64 = 0;
    for (area_buf[0..num_runs], perim_buf[0..num_runs]) |a, p| {
        total += @as(u64, a) * @as(u64, p);
    }
    return total;
}

pub fn solve2(grid: T) !u64 {
    const w = grid.w;
    const h = grid.h;
    const stride = grid.stride;
    const max_runs = w * h;

    const parent_buf = try alloc.alloc(u16, max_runs);
    const area_buf = try alloc.alloc(u16, max_runs);
    const corners_buf = try alloc.alloc(u16, max_runs);
    const parent = parent_buf.ptr;
    const area = area_buf.ptr;
    const corners = corners_buf.ptr;

    const prev_run_buf = try alloc.alloc(u16, w);
    const cur_run_buf = try alloc.alloc(u16, w);
    var prev_run = prev_run_buf.ptr;
    var cur_run = cur_run_buf.ptr;

    const data = grid.data.ptr;
    var num_runs: u16 = 0;

    for (1..h + 1) |r| {
        const cur_row = data + r * stride + 1;
        const up_row = cur_row - stride;
        const dn_row = cur_row + stride;

        var c_base: usize = 0;
        var prev_rid: u16 = 0;
        while (c_base < w) : (c_base += 64) {
            const rem = w - c_base;
            const valid_mask: u64 = if (rem >= 64) std.math.maxInt(u64) else (@as(u64, 1) << @intCast(rem)) - 1;
            const L = eqMask64(cur_row + c_base, cur_row + c_base - 1) & valid_mask;
            const R = eqMask64(cur_row + c_base, cur_row + c_base + 1) & valid_mask;
            const U = eqMask64(cur_row + c_base, up_row + c_base) & valid_mask;
            const D = eqMask64(cur_row + c_base, dn_row + c_base) & valid_mask;
            const UL = eqMask64(cur_row + c_base, up_row + c_base - 1) & valid_mask;
            const UR = eqMask64(cur_row + c_base, up_row + c_base + 1) & valid_mask;
            const DL = eqMask64(cur_row + c_base, dn_row + c_base - 1) & valid_mask;
            const DR = eqMask64(cur_row + c_base, dn_row + c_base + 1) & valid_mask;

            const c_ul = ((~U & ~L) | (U & L & ~UL)) & valid_mask;
            const c_ur = ((~U & ~R) | (U & R & ~UR)) & valid_mask;
            const c_dl = ((~D & ~L) | (D & L & ~DL)) & valid_mask;
            const c_dr = ((~D & ~R) | (D & R & ~DR)) & valid_mask;

            const diff_left = (~L) & valid_mask;
            var bit_pos: u64 = diff_left;
            var s: usize = 0;
            var cont = (L & 1) != 0;
            if (!cont) {
                bit_pos &= bit_pos - 1;
            }

            while (s < 64 and s < rem) {
                const e: usize = if (bit_pos != 0) @ctz(bit_pos) else @min(64, rem);
                const len_u = e - s;
                const len: u16 = @intCast(len_u);
                const run_mask: u64 = (if (len_u == 64) std.math.maxInt(u64) else (@as(u64, 1) << @intCast(len_u)) - 1) << @intCast(s);
                const overlap = U & run_mask;
                const cn: u16 = @intCast(
                    @popCount(c_ul & run_mask) +
                        @popCount(c_ur & run_mask) +
                        @popCount(c_dl & run_mask) +
                        @popCount(c_dr & run_mask),
                );

                var rid: u16 = undefined;
                var starts = overlap & ~(overlap << 1);
                if (cont) {
                    rid = findRoot(parent, prev_rid);
                    area[rid] += len;
                    corners[rid] += cn;
                } else if (starts != 0) {
                    const j0 = @ctz(starts);
                    starts &= starts - 1;
                    rid = findRoot(parent, prev_run[c_base + j0]);
                    area[rid] += len;
                    corners[rid] += cn;
                } else {
                    rid = num_runs;
                    num_runs += 1;
                    parent[rid] = rid;
                    area[rid] = len;
                    corners[rid] = cn;
                }

                while (starts != 0) {
                    const j = @ctz(starts);
                    starts &= starts - 1;
                    const up_root = findRoot(parent, prev_run[c_base + j]);
                    if (up_root != rid) {
                        parent[up_root] = rid;
                        area[rid] += area[up_root];
                        corners[rid] += corners[up_root];
                        area[up_root] = 0;
                    }
                }

                for (cur_run[c_base + s .. c_base + e]) |*cr| cr.* = rid;
                prev_rid = rid;
                cont = false;
                if (bit_pos == 0) break;
                s = e;
                bit_pos &= bit_pos - 1;
            }
        }

        const tmp = prev_run;
        prev_run = cur_run;
        cur_run = tmp;
    }

    var total: u64 = 0;
    for (area_buf[0..num_runs], corners_buf[0..num_runs]) |a, cn| {
        total += @as(u64, a) * @as(u64, cn);
    }
    return total;
}

test "example" {
    const ex1 =
        \\AAAA
        \\BBCD
        \\BBCC
        \\EEEC
    ;
    const p1 = try parse(ex1);
    try std.testing.expectEqual(@as(u64, 140), try solve1(p1));
    try std.testing.expectEqual(@as(u64, 80), try solve2(p1));

    const ex2 =
        \\OOOOO
        \\OXOXO
        \\OOOOO
        \\OXOXO
        \\OOOOO
    ;
    const p2 = try parse(ex2);
    try std.testing.expectEqual(@as(u64, 772), try solve1(p2));
    try std.testing.expectEqual(@as(u64, 436), try solve2(p2));

    const ex3 =
        \\AAAAAA
        \\AAABBA
        \\AAABBA
        \\ABBAAA
        \\ABBAAA
        \\AAAAAA
    ;
    try std.testing.expectEqual(@as(u64, 368), try solve2(try parse(ex3)));

    const ex4 =
        \\RRRRIICCFF
        \\RRRRIICCCF
        \\VVRRRCCFFF
        \\VVRCCCJFFF
        \\VVVVCJJCFE
        \\VVIVCCJJEE
        \\VVIIICJJEE
        \\MIIIIIJJEE
        \\MIIISIJEEE
        \\MMMISSJEEE
    ;
    const p4 = try parse(ex4);
    try std.testing.expectEqual(@as(u64, 1930), try solve1(p4));
    try std.testing.expectEqual(@as(u64, 1206), try solve2(p4));
}
