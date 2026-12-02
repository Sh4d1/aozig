const std = @import("std");
const aozig = @import("aozig");
pub var alloc: std.mem.Allocator = std.heap.page_allocator;

/// Bitboard with one zero border row above and below, and bit 0 kept zero as
/// the left border so bit shifts never cross rows or wrap.
const Grid = struct {
    words: []u64,
    height: usize,
    wpr: usize, // u64 words per row
};

const V32 = @Vector(32, u8);

pub fn parse(input: []const u8) !Grid {
    const width = std.mem.indexOfScalar(u8, input, '\n') orelse input.len;
    const height = (input.len + 1) / (width + 1);
    const wpr = (width + 2 + 63) / 64;
    const words = try alloc.alloc(u64, (height + 2) * wpr);
    @memset(words, 0);

    const stride = width + 1;
    const at_v: V32 = @splat('@');
    for (0..height) |y| {
        const row = input[y * stride ..][0..width];
        const dst = words[(y + 1) * wpr ..][0..wpr];
        var x: usize = 0;
        // Pack 32 bytes at a time into bit positions x+1 .. x+32.
        while (x + 32 <= width) : (x += 32) {
            const v: V32 = row[x..][0..32].*;
            const bits: u64 = @as(u32, @bitCast(v == at_v));
            const bit = x + 1;
            const w = bit >> 6;
            const shift: u6 = @intCast(bit & 63);
            dst[w] |= bits << shift;
            if (shift > 32) {
                dst[w + 1] |= bits >> @intCast(64 - @as(u7, shift));
            }
        }
        while (x < width) : (x += 1) {
            if (row[x] == '@') {
                const bit = x + 1;
                dst[bit >> 6] |= @as(u64, 1) << @intCast(bit & 63);
            }
        }
    }
    return .{ .words = words, .height = height, .wpr = wpr };
}

/// Bit-sliced 8-neighbor threshold: bit i is 1 iff at least 4 of n0..n7 have bit i set.
inline fn ge4(n0: u64, n1: u64, n2: u64, n3: u64, n4: u64, n5: u64, n6: u64, n7: u64) u64 {
    const x0 = n0 ^ n1;
    const s0 = x0 ^ n2;
    const c0 = (n0 & n1) | (n2 & x0);

    const x1 = n3 ^ n4;
    const s1 = x1 ^ n5;
    const c1 = (n3 & n4) | (n5 & x1);

    const s2 = n6 ^ n7;
    const c2 = n6 & n7;

    const c3 = (s0 & s1) | (s2 & (s0 | s1));
    return (c0 & c1) | (c2 & c3) | ((c0 | c1) & (c2 | c3));
}

inline fn stepRow3(up: *const [3]u64, cur: *[3]u64, dn: *const [3]u64) usize {
    const up0 = up[0];
    const up1 = up[1];
    const up2 = up[2];
    const c0 = cur[0];
    const c1 = cur[1];
    const c2 = cur[2];
    const d0 = dn[0];
    const d1 = dn[1];
    const d2 = dn[2];

    const k0 = c0 & ge4(up0 << 1, up0, (up0 >> 1) | (up1 << 63), c0 << 1, (c0 >> 1) | (c1 << 63), d0 << 1, d0, (d0 >> 1) | (d1 << 63));
    const k1 = c1 & ge4((up1 << 1) | (up0 >> 63), up1, (up1 >> 1) | (up2 << 63), (c1 << 1) | (c0 >> 63), (c1 >> 1) | (c2 << 63), (d1 << 1) | (d0 >> 63), d1, (d1 >> 1) | (d2 << 63));
    const k2 = c2 & ge4((up2 << 1) | (up1 >> 63), up2, up2 >> 1, (c2 << 1) | (c1 >> 63), c2 >> 1, (d2 << 1) | (d1 >> 63), d2, d2 >> 1);

    const r0 = c0 ^ k0;
    const r1 = c1 ^ k1;
    const r2 = c2 ^ k2;
    if ((r0 | r1 | r2) == 0) return 0;
    cur[0] = k0;
    cur[1] = k1;
    cur[2] = k2;
    return @as(usize, @popCount(r0)) + @popCount(r1) + @popCount(r2);
}

inline fn stepRow(up: []const u64, cur: []u64, dn: []const u64, wpr: usize) usize {
    var removed_cnt: usize = 0;
    var prev_u: u64 = 0;
    var prev_c: u64 = 0;
    var prev_d: u64 = 0;
    for (0..wpr) |w| {
        const u = up[w];
        const c = cur[w];
        const d = dn[w];
        if (c != 0) {
            const next_u: u64 = if (w + 1 < wpr) up[w + 1] else 0;
            const next_c: u64 = if (w + 1 < wpr) cur[w + 1] else 0;
            const next_d: u64 = if (w + 1 < wpr) dn[w + 1] else 0;

            const ul = (u << 1) | (prev_u >> 63);
            const ur = (u >> 1) | (next_u << 63);
            const cl = (c << 1) | (prev_c >> 63);
            const cr = (c >> 1) | (next_c << 63);
            const dl = (d << 1) | (prev_d >> 63);
            const dr = (d >> 1) | (next_d << 63);

            const keep = c & ge4(ul, u, ur, cl, cr, dl, d, dr);
            const rem = c ^ keep;
            if (rem != 0) {
                cur[w] = keep;
                removed_cnt += @popCount(rem);
            }
        }
        prev_u = u;
        prev_c = c;
        prev_d = d;
    }
    return removed_cnt;
}

pub fn solve1(grid: Grid) usize {
    const wpr = grid.wpr;
    var res: usize = 0;
    for (1..grid.height + 1) |r| {
        const up = grid.words[(r - 1) * wpr ..][0..wpr];
        const cur = grid.words[r * wpr ..][0..wpr];
        const dn = grid.words[(r + 1) * wpr ..][0..wpr];
        var prev_u: u64 = 0;
        var prev_c: u64 = 0;
        var prev_d: u64 = 0;
        for (0..wpr) |w| {
            const u = up[w];
            const c = cur[w];
            const d = dn[w];
            if (c != 0) {
                const next_u: u64 = if (w + 1 < wpr) up[w + 1] else 0;
                const next_c: u64 = if (w + 1 < wpr) cur[w + 1] else 0;
                const next_d: u64 = if (w + 1 < wpr) dn[w + 1] else 0;

                const ul = (u << 1) | (prev_u >> 63);
                const ur = (u >> 1) | (next_u << 63);
                const cl = (c << 1) | (prev_c >> 63);
                const cr = (c >> 1) | (next_c << 63);
                const dl = (d << 1) | (prev_d >> 63);
                const dr = (d >> 1) | (next_d << 63);

                res += @popCount(c & ~ge4(ul, u, ur, cl, cr, dl, d, dr));
            }
            prev_u = u;
            prev_c = c;
            prev_d = d;
        }
    }
    return res;
}

/// Peeling order does not change the final fixed point: sweep rows in-place
/// alternating top-to-bottom and bottom-to-top until no rolls are removed.
pub fn solve2(grid: Grid) !usize {
    const wpr = grid.wpr;
    const words = try alloc.dupe(u64, grid.words);
    var total: usize = 0;

    if (wpr == 3) {
        while (true) {
            var pass_removed: usize = 0;
            for (1..grid.height + 1) |r| {
                pass_removed += stepRow3(
                    words[(r - 1) * 3 ..][0..3],
                    words[r * 3 ..][0..3],
                    words[(r + 1) * 3 ..][0..3],
                );
            }
            if (pass_removed == 0) break;
            total += pass_removed;

            pass_removed = 0;
            var r = grid.height;
            while (r >= 1) : (r -= 1) {
                pass_removed += stepRow3(
                    words[(r - 1) * 3 ..][0..3],
                    words[r * 3 ..][0..3],
                    words[(r + 1) * 3 ..][0..3],
                );
            }
            if (pass_removed == 0) break;
            total += pass_removed;
        }
        return total;
    }

    while (true) {
        var pass_removed: usize = 0;
        for (1..grid.height + 1) |r| {
            pass_removed += stepRow(
                words[(r - 1) * wpr ..][0..wpr],
                words[r * wpr ..][0..wpr],
                words[(r + 1) * wpr ..][0..wpr],
                wpr,
            );
        }
        if (pass_removed == 0) break;
        total += pass_removed;

        pass_removed = 0;
        var r = grid.height;
        while (r >= 1) : (r -= 1) {
            pass_removed += stepRow(
                words[(r - 1) * wpr ..][0..wpr],
                words[r * wpr ..][0..wpr],
                words[(r + 1) * wpr ..][0..wpr],
                wpr,
            );
        }
        if (pass_removed == 0) break;
        total += pass_removed;
    }
    return total;
}

test "example" {
    const input =
        \\..@@.@@@@.
        \\@@@.@.@.@@
        \\@@@@@.@.@@
        \\@.@@@@..@.
        \\@@.@@@@.@@
        \\.@@@@@@@.@
        \\.@.@.@.@@@
        \\@.@@@.@@@@
        \\.@@@@@@@@.
        \\@.@.@@@.@.
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(usize, 13), solve1(parsed));
    try std.testing.expectEqual(@as(usize, 43), try solve2(parsed));
}
