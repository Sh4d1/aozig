const std = @import("std");
const aozig = @import("aozig");
const pool = aozig.pool;

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

/// 192-bit row/col/diag bitmask stored in 6 u64 words (3 data + 3 zero padding)
/// so shifting right by any sh <= 191 is a branchless u128 funnel shift (shrdq).
const Words = [6]u64;

inline fn setBit(w: *Words, bit: usize) void {
    w[bit >> 6] |= @as(u64, 1) << @intCast(bit & 63);
}

inline fn shrWord(w: *const Words, word_off: usize, bit_off: u6) u64 {
    const lo = w[word_off];
    const hi = w[word_off + 1];
    const pair: u128 = @as(u128, lo) | (@as(u128, hi) << 64);
    return @truncate(pair >> bit_off);
}

const Grid = struct {
    w: usize,
    h: usize,
    rows: []Words,
    cols: []Words,
    diags: []Words,
    tr: []u16,
    tc: []u16,
};

pub fn parse(input: []const u8) !Grid {
    const trimmed = std.mem.trimEnd(u8, input, " \r\n\t");
    if (trimmed.len == 0) {
        return .{ .w = 0, .h = 0, .rows = &.{}, .cols = &.{}, .diags = &.{}, .tr = &.{}, .tc = &.{} };
    }

    var w: usize = 0;
    while (w < trimmed.len and trimmed[w] != '\n' and trimmed[w] != '\r') : (w += 1) {}
    var stride = w;
    if (stride < trimmed.len and trimmed[stride] == '\r') stride += 1;
    if (stride < trimmed.len and trimmed[stride] == '\n') stride += 1;

    const h = (trimmed.len + stride - w) / stride;
    std.debug.assert(w <= 191 and h <= 191);

    const rows = try alloc.alloc(Words, h);
    const cols = try alloc.alloc(Words, w);
    const diags = try alloc.alloc(Words, h + w - 1);
    @memset(rows, @splat(0));
    @memset(cols, @splat(0));
    @memset(diags, @splat(0));

    const tr = try alloc.alloc(u16, h * w);
    const tc = try alloc.alloc(u16, h * w);
    var n_trees: usize = 0;

    var off: usize = 0;
    for (0..h) |r| {
        const line = trimmed[off .. off + w];
        const r_w = r >> 6;
        const r_bit = @as(u64, 1) << @intCast(r & 63);
        const row_ptr = &rows[r];
        for (line, 0..) |c, x| {
            if (c == '#') {
                setBit(row_ptr, x);
                cols[x][r_w] |= r_bit;
                diags[r + w - 1 - x][r_w] |= r_bit;
                tr[n_trees] = @intCast(r);
                tc[n_trees] = @intCast(x);
                n_trees += 1;
            }
        }
        off += stride;
    }

    return .{
        .w = w,
        .h = h,
        .rows = rows,
        .cols = cols,
        .diags = diags,
        .tr = tr[0..n_trees],
        .tc = tc[0..n_trees],
    };
}

pub fn solve1(g: Grid) !usize {
    const h = g.h;
    const rows = g.rows;
    var count: usize = 0;
    for (0..h) |r1| {
        const a = rows[r1];
        if ((a[0] | a[1] | a[2]) == 0) continue;
        var r2 = r1 + 1;
        while (r2 < h) : (r2 += 1) {
            const b = rows[r2];
            const both = Words{ a[0] & b[0], a[1] & b[1], a[2] & b[2], 0, 0, 0 };
            if ((both[0] | both[1] | both[2]) == 0) continue;
            const d = r2 - r1;
            const dw = d >> 6;
            const db: u6 = @intCast(d & 63);
            count += @popCount(both[0] & shrWord(&both, dw, db));
            count += @popCount(both[1] & shrWord(&both, dw + 1, db));
            count += @popCount(both[2] & shrWord(&both, dw + 2, db));
        }
    }
    return count;
}

fn solve2Range(g: Grid, start: usize, end: usize) usize {
    const h = g.h;
    const w = g.w;
    const rows = g.rows;
    const cols = g.cols;
    const diags = g.diags;
    const tr = g.tr;
    const tc = g.tc;
    var count: usize = 0;

    for (start..end) |idx| {
        const ra: usize = tr[idx];
        const ca: usize = tc[idx];
        if (ca + 1 >= w or ra + 1 >= h) continue;
        const sh_ca = ca + 1;
        const ca_w = sh_ca >> 6;
        const ca_b: u6 = @intCast(sh_ca & 63);
        const sh_ra = ra + 1;
        const ra_w = sh_ra >> 6;
        const ra_b: u6 = @intCast(sh_ra & 63);
        const max_rb = @min(h - 1, ra + ca);
        var rb = ra;
        var col_idx = ca;
        var diag_idx = ra + w - 1 - ca;
        while (rb <= max_rb) : ({
            rb += 1;
            col_idx -%= 1;
            diag_idx += 2;
        }) {
            const sh_rb = rb + 1;
            const rb_w = sh_rb >> 6;
            const rb_b: u6 = @intCast(sh_rb & 63);
            const rp = &rows[rb];
            const cp = &cols[col_idx];
            const dp = &diags[diag_idx];

            const m0 = shrWord(rp, ca_w, ca_b) & shrWord(cp, ra_w, ra_b) & shrWord(dp, rb_w, rb_b);
            const m1 = shrWord(rp, ca_w + 1, ca_b) & shrWord(cp, ra_w + 1, ra_b) & shrWord(dp, rb_w + 1, rb_b);
            const m2 = shrWord(rp, ca_w + 2, ca_b) & shrWord(cp, ra_w + 2, ra_b) & shrWord(dp, rb_w + 2, rb_b);
            count += @popCount(m0) + @popCount(m1) + @popCount(m2);
        }
    }
    return count;
}

const ParallelCtx = struct {
    g: Grid,
    next: std.atomic.Value(usize) align(64) = .init(0),
    partials: [pool.max_workers]usize align(64) = @splat(0),

    fn work(self: *ParallelCtx, tid: usize, _: usize) void {
        const n = self.g.tr.len;
        var acc: usize = 0;
        while (true) {
            const s = self.next.fetchAdd(32, .monotonic);
            if (s >= n) break;
            acc += solve2Range(self.g, s, @min(s + 32, n));
        }
        self.partials[tid] = acc;
    }
};

pub fn solve2(g: Grid) !usize {
    if (g.h < 2 or g.w < 2 or g.tr.len < 4) return 0;
    if (g.tr.len < 256) return solve2Range(g, 0, g.tr.len);

    var ctx = ParallelCtx{ .g = g };
    const n_workers: usize = 6;
    pool.runLimited(n_workers, &ctx, ParallelCtx.work);
    const used = @min(n_workers, pool.workerCount());
    var total: usize = 0;
    for (0..used) |i| total += ctx.partials[i];
    return total;
}

test "example" {
    const ex1 =
        \\#...#
        \\.....
        \\.....
        \\.....
        \\#...#
    ;
    const p1 = try parse(ex1);
    try std.testing.expectEqual(@as(usize, 1), try solve1(p1));
    try std.testing.expectEqual(@as(usize, 1), try solve2(p1));

    const ex2 =
        \\#..#
        \\.##.
        \\.##.
        \\#..#
    ;
    try std.testing.expectEqual(@as(usize, 2), try solve1(try parse(ex2)));

    const ex3 =
        \\#.#.#
        \\.....
        \\#.#.#
        \\.....
        \\#.#.#
    ;
    try std.testing.expectEqual(@as(usize, 5), try solve1(try parse(ex3)));

    const ex4 =
        \\#####
        \\#####
        \\#####
        \\#####
        \\#####
    ;
    try std.testing.expectEqual(@as(usize, 30), try solve1(try parse(ex4)));

    const ex_rot1 =
        \\.#...
        \\....#
        \\.....
        \\#....
        \\...#.
    ;
    try std.testing.expectEqual(@as(usize, 1), try solve2(try parse(ex_rot1)));

    const ex_rot5 =
        \\#.###
        \\.##.#
        \\##.##
        \\.#.#.
        \\.##.#
    ;
    const p_rot5 = try parse(ex_rot5);
    try std.testing.expectEqual(@as(usize, 1), try solve1(p_rot5));
    try std.testing.expectEqual(@as(usize, 5), try solve2(p_rot5));

    const ex_rot6 =
        \\..#....
        \\....#..
        \\.#....#
        \\...#...
        \\#....#.
        \\..#....
        \\....#..
    ;
    try std.testing.expectEqual(@as(usize, 6), try solve2(try parse(ex_rot6)));

    const ex_rot196 =
        \\#######
        \\#######
        \\#######
        \\#######
        \\#######
        \\#######
        \\#######
    ;
    try std.testing.expectEqual(@as(usize, 196), try solve2(try parse(ex_rot196)));
}
