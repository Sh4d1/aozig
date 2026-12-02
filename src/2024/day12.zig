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

    const stride = w + 2;
    const data = try alloc.alloc(u8, stride * (h + 2) + 64);
    @memset(data[0..stride], 0);
    @memset(data[(h + 1) * stride ..][0 .. stride + 64], 0);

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
        row[1 + w] = 0;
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

fn processStrip1(
    grid: T,
    r_start: usize,
    r_end: usize,
    id_base: u16,
    parent: [*]u16,
    area: [*]u16,
    perim: [*]u16,
    top_out: ?[*]u16,
    bot_out: ?[*]u16,
    prev_buf: [*]u16,
    cur_buf: [*]u16,
) u16 {
    const w = grid.w;
    const stride = grid.stride;
    const data = grid.data.ptr;

    var prev_run = prev_buf;
    var cur_run = cur_buf;
    var num_runs: u16 = id_base;

    for (r_start..r_end) |r| {
        const is_first = (r == r_start);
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
                var starts = if (is_first) @as(u64, 0) else (overlap & ~(overlap << 1));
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

        if (is_first) {
            if (top_out) |tout| @memcpy(tout[0..w], cur_run[0..w]);
        }
        const tmp = prev_run;
        prev_run = cur_run;
        cur_run = tmp;
    }

    if (bot_out) |bout| @memcpy(bout[0..w], prev_run[0..w]);
    return num_runs - id_base;
}

pub fn solve1(grid: T) !u64 {
    const w = grid.w;
    const h = grid.h;
    const max_runs = w * h;

    const parent_buf = try alloc.alloc(u16, max_runs);
    const area_buf = try alloc.alloc(u16, max_runs);
    const perim_buf = try alloc.alloc(u16, max_runs);

    if (h < 32 or w > 512) {
        const prev_run_buf = try alloc.alloc(u16, w);
        const cur_run_buf = try alloc.alloc(u16, w);
        const n_runs = processStrip1(
            grid,
            1,
            h + 1,
            0,
            parent_buf.ptr,
            area_buf.ptr,
            perim_buf.ptr,
            null,
            null,
            prev_run_buf.ptr,
            cur_run_buf.ptr,
        );
        var total: u64 = 0;
        for (area_buf[0..n_runs], perim_buf[0..n_runs]) |a, p| {
            total += @as(u64, a) * @as(u64, p);
        }
        return total;
    }

    const K: usize = 8;
    const seam_buf = try alloc.alloc(u16, 2 * K * w);
    var strip_counts: [K]u16 = @splat(0);
    var actual_nw: usize = 1;

    const Ctx = struct {
        grid: T,
        parent: [*]u16,
        area: [*]u16,
        perim: [*]u16,
        seam_buf: [*]u16,
        strip_counts: *[K]u16,
        actual_nw: *usize,
    };
    const ctx = Ctx{
        .grid = grid,
        .parent = parent_buf.ptr,
        .area = area_buf.ptr,
        .perim = perim_buf.ptr,
        .seam_buf = seam_buf.ptr,
        .strip_counts = &strip_counts,
        .actual_nw = &actual_nw,
    };

    aozig.pool.runLimited(K, ctx, struct {
        fn work(c: Ctx, tid: usize, nw: usize) void {
            if (tid == 0) c.actual_nw.* = nw;
            const gh = c.grid.h;
            const gw = c.grid.w;
            const r_start = 1 + (tid * gh) / nw;
            const r_end = 1 + ((tid + 1) * gh) / nw;
            const id_base: u16 = @intCast((r_start - 1) * gw);
            var prev_stack: [512]u16 = undefined;
            var cur_stack: [512]u16 = undefined;
            const top_ptr = c.seam_buf + tid * 2 * gw;
            const bot_ptr = top_ptr + gw;
            c.strip_counts[tid] = processStrip1(
                c.grid,
                r_start,
                r_end,
                id_base,
                c.parent,
                c.area,
                c.perim,
                if (tid > 0) top_ptr else null,
                if (tid + 1 < nw) bot_ptr else null,
                &prev_stack,
                &cur_stack,
            );
        }
    }.work);

    const parent = parent_buf.ptr;
    const area = area_buf.ptr;
    const perim = perim_buf.ptr;
    const data = grid.data.ptr;
    const stride = grid.stride;
    const nw = actual_nw;

    // Merge seams serially
    for (0..nw - 1) |s| {
        const r_seam = 1 + ((s + 1) * h) / nw;
        const cur_row = data + r_seam * stride + 1;
        const up_row = cur_row - stride;
        const bot_runs = seam_buf.ptr + (s * 2 + 1) * w;
        const top_runs = seam_buf.ptr + (s + 1) * 2 * w;

        var c_base: usize = 0;
        while (c_base < w) : (c_base += 64) {
            const rem = w - c_base;
            const valid_mask: u64 = if (rem >= 64) std.math.maxInt(u64) else (@as(u64, 1) << @intCast(rem)) - 1;
            const eq = eqMask64(cur_row + c_base, up_row + c_base) & valid_mask;
            if (eq == 0) continue;
            const same_left = eqMask64(cur_row + c_base, cur_row + c_base - 1) & valid_mask;
            const skip = (eq << 1) & eq & same_left;
            var check = eq & ~skip;
            while (check != 0) {
                const j = @ctz(check);
                check &= check - 1;
                const col = c_base + j;
                const r_top = findRoot(parent, top_runs[col]);
                const r_bot = findRoot(parent, bot_runs[col]);
                if (r_top != r_bot) {
                    parent[r_bot] = r_top;
                    area[r_top] += area[r_bot];
                    perim[r_top] += perim[r_bot];
                    area[r_bot] = 0;
                }
            }
        }
    }

    var total: u64 = 0;
    for (0..nw) |s| {
        const r_start = 1 + (s * h) / nw;
        const id_base: usize = (r_start - 1) * w;
        const cnt: usize = strip_counts[s];
        for (area_buf[id_base .. id_base + cnt], perim_buf[id_base .. id_base + cnt]) |a, p| {
            total += @as(u64, a) * @as(u64, p);
        }
    }
    return total;
}

fn processStrip2(
    grid: T,
    r_start: usize,
    r_end: usize,
    id_base: u16,
    parent: [*]u16,
    area: [*]u16,
    corners: [*]u16,
    top_out: ?[*]u16,
    bot_out: ?[*]u16,
    prev_buf: [*]u16,
    cur_buf: [*]u16,
) u16 {
    const w = grid.w;
    const stride = grid.stride;
    const data = grid.data.ptr;

    var prev_run = prev_buf;
    var cur_run = cur_buf;
    var num_runs: u16 = id_base;

    for (r_start..r_end) |r| {
        const is_first = (r == r_start);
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
                var starts = if (is_first) @as(u64, 0) else (overlap & ~(overlap << 1));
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

        if (is_first) {
            if (top_out) |tout| @memcpy(tout[0..w], cur_run[0..w]);
        }
        const tmp = prev_run;
        prev_run = cur_run;
        cur_run = tmp;
    }

    if (bot_out) |bout| @memcpy(bout[0..w], prev_run[0..w]);
    return num_runs - id_base;
}

pub fn solve2(grid: T) !u64 {
    const w = grid.w;
    const h = grid.h;
    const max_runs = w * h;

    const parent_buf = try alloc.alloc(u16, max_runs);
    const area_buf = try alloc.alloc(u16, max_runs);
    const corners_buf = try alloc.alloc(u16, max_runs);

    if (h < 32 or w > 512) {
        const prev_run_buf = try alloc.alloc(u16, w);
        const cur_run_buf = try alloc.alloc(u16, w);
        const n_runs = processStrip2(
            grid,
            1,
            h + 1,
            0,
            parent_buf.ptr,
            area_buf.ptr,
            corners_buf.ptr,
            null,
            null,
            prev_run_buf.ptr,
            cur_run_buf.ptr,
        );
        var total: u64 = 0;
        for (area_buf[0..n_runs], corners_buf[0..n_runs]) |a, cn| {
            total += @as(u64, a) * @as(u64, cn);
        }
        return total;
    }

    const K: usize = 8;
    const seam_buf = try alloc.alloc(u16, 2 * K * w);
    var strip_counts: [K]u16 = @splat(0);
    var actual_nw: usize = 1;

    const Ctx = struct {
        grid: T,
        parent: [*]u16,
        area: [*]u16,
        corners: [*]u16,
        seam_buf: [*]u16,
        strip_counts: *[K]u16,
        actual_nw: *usize,
    };
    const ctx = Ctx{
        .grid = grid,
        .parent = parent_buf.ptr,
        .area = area_buf.ptr,
        .corners = corners_buf.ptr,
        .seam_buf = seam_buf.ptr,
        .strip_counts = &strip_counts,
        .actual_nw = &actual_nw,
    };

    aozig.pool.runLimited(K, ctx, struct {
        fn work(c: Ctx, tid: usize, nw: usize) void {
            if (tid == 0) c.actual_nw.* = nw;
            const gh = c.grid.h;
            const gw = c.grid.w;
            const r_start = 1 + (tid * gh) / nw;
            const r_end = 1 + ((tid + 1) * gh) / nw;
            const id_base: u16 = @intCast((r_start - 1) * gw);
            var prev_stack: [512]u16 = undefined;
            var cur_stack: [512]u16 = undefined;
            const top_ptr = c.seam_buf + tid * 2 * gw;
            const bot_ptr = top_ptr + gw;
            c.strip_counts[tid] = processStrip2(
                c.grid,
                r_start,
                r_end,
                id_base,
                c.parent,
                c.area,
                c.corners,
                if (tid > 0) top_ptr else null,
                if (tid + 1 < nw) bot_ptr else null,
                &prev_stack,
                &cur_stack,
            );
        }
    }.work);

    const parent = parent_buf.ptr;
    const area = area_buf.ptr;
    const corners = corners_buf.ptr;
    const data = grid.data.ptr;
    const stride = grid.stride;
    const nw = actual_nw;

    for (0..nw - 1) |s| {
        const r_seam = 1 + ((s + 1) * h) / nw;
        const cur_row = data + r_seam * stride + 1;
        const up_row = cur_row - stride;
        const bot_runs = seam_buf.ptr + (s * 2 + 1) * w;
        const top_runs = seam_buf.ptr + (s + 1) * 2 * w;

        var c_base: usize = 0;
        while (c_base < w) : (c_base += 64) {
            const rem = w - c_base;
            const valid_mask: u64 = if (rem >= 64) std.math.maxInt(u64) else (@as(u64, 1) << @intCast(rem)) - 1;
            const eq = eqMask64(cur_row + c_base, up_row + c_base) & valid_mask;
            if (eq == 0) continue;
            const same_left = eqMask64(cur_row + c_base, cur_row + c_base - 1) & valid_mask;
            const skip = (eq << 1) & eq & same_left;
            var check = eq & ~skip;
            while (check != 0) {
                const j = @ctz(check);
                check &= check - 1;
                const col = c_base + j;
                const r_top = findRoot(parent, top_runs[col]);
                const r_bot = findRoot(parent, bot_runs[col]);
                if (r_top != r_bot) {
                    parent[r_bot] = r_top;
                    area[r_top] += area[r_bot];
                    corners[r_top] += corners[r_bot];
                    area[r_bot] = 0;
                }
            }
        }
    }

    var total: u64 = 0;
    for (0..nw) |s| {
        const r_start = 1 + (s * h) / nw;
        const id_base: usize = (r_start - 1) * w;
        const cnt: usize = strip_counts[s];
        for (area_buf[id_base .. id_base + cnt], corners_buf[id_base .. id_base + cnt]) |a, cn| {
            total += @as(u64, a) * @as(u64, cn);
        }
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
