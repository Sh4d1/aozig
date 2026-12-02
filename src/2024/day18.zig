const std = @import("std");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Point = struct {
    x: u8,
    y: u8,
};

const Input = struct {
    pts: []Point,
    dim: usize,
    p1_limit: usize,
};

const T = Input;

inline fn parseU8(input: []const u8, i: *usize) u8 {
    var v: u8 = 0;
    while (i.* < input.len) {
        const d = input[i.*] -% '0';
        if (d > 9) break;
        v = v * 10 + d;
        i.* += 1;
    }
    return v;
}

pub fn parse(input: []const u8) !T {
    const pts = try alloc.alloc(Point, input.len / 3 + 1);
    var len: usize = 0;
    var max_coord: u8 = 0;
    var i: usize = 0;

    while (i + 5 < input.len) {
        const ch = input[i];
        if (ch < '0') {
            i += 1;
            continue;
        }
        const x0 = ch - '0';
        const x1 = input[i + 1];
        const xtwo: usize = @intFromBool(x1 >= '0');
        const x: u8 = if (xtwo != 0) x0 * 10 + (x1 - '0') else x0;
        i += 2 + xtwo;

        const y0 = input[i] - '0';
        const y1 = input[i + 1];
        const ytwo: usize = @intFromBool(y1 >= '0');
        const y: u8 = if (ytwo != 0) y0 * 10 + (y1 - '0') else y0;
        i += 2 + ytwo;

        max_coord = @max(max_coord, @max(x, y));
        pts[len] = .{ .x = x, .y = y };
        len += 1;
    }

    while (i < input.len) {
        const ch = input[i];
        if (ch < '0' or ch > '9') {
            i += 1;
            continue;
        }
        var x: u8 = ch - '0';
        i += 1;
        while (i < input.len) {
            const d = input[i] -% '0';
            if (d > 9) break;
            x = x * 10 + d;
            i += 1;
        }
        if (i >= input.len or input[i] != ',') return error.InvalidInput;
        i += 1;
        if (i >= input.len or input[i] < '0' or input[i] > '9') return error.InvalidInput;
        var y: u8 = input[i] - '0';
        i += 1;
        while (i < input.len) {
            const d = input[i] -% '0';
            if (d > 9) break;
            y = y * 10 + d;
            i += 1;
        }
        max_coord = @max(max_coord, @max(x, y));
        pts[len] = .{ .x = x, .y = y };
        len += 1;
    }

    const is_example = max_coord <= 6;
    return .{
        .pts = pts[0..len],
        .dim = if (is_example) 7 else 71,
        .p1_limit = if (is_example) 12 else 1024,
    };
}

pub fn solve1(p: T) !u32 {
    const dim = p.dim;
    var open: [73]u128 = @splat(0);
    const row_mask: u128 = ((@as(u128, 1) << @intCast(dim)) - 1) << 1;
    for (1..dim + 1) |y| {
        open[y] = row_mask;
    }

    const limit = @min(p.p1_limit, p.pts.len);
    for (p.pts[0..limit]) |pt| {
        open[@as(usize, pt.y) + 1] &= ~(@as(u128, 1) << @intCast(@as(usize, pt.x) + 1));
    }

    if ((open[1] & 2) == 0) return error.NoPath;
    if (dim == 1) return 0;

    var visited: [73]u128 = @splat(0);
    var frontier: [73]u128 = @splat(0);
    visited[1] = 2;
    frontier[1] = 2;

    const target_bit: u128 = @as(u128, 1) << @intCast(dim);
    var lo: usize = 1;
    var hi: usize = 1;
    var steps: u32 = 0;

    while (lo <= hi) {
        steps += 1;
        var prev_f: u128 = 0;
        var cur_f: u128 = frontier[lo];
        const y_start = if (lo > 1) lo - 1 else 1;
        const y_end = @min(dim, hi + 1);
        if (y_start < lo) {
            prev_f = 0;
            cur_f = 0;
        }
        var new_lo: usize = dim + 1;
        var new_hi: usize = 0;

        for (y_start..y_end + 1) |y| {
            const next_f = frontier[y + 1];
            const nf = ((cur_f << 1) | (cur_f >> 1) | prev_f | next_f) & open[y] & ~visited[y];
            visited[y] |= nf;
            frontier[y] = nf;
            if (nf != 0) {
                if (y < new_lo) new_lo = y;
                new_hi = y;
            }
            prev_f = cur_f;
            cur_f = next_f;
        }
        if ((frontier[dim] & target_bit) != 0) return steps;
        lo = new_lo;
        hi = new_hi;
    }
    return error.NoPath;
}

inline fn fmtPoint(pt: Point) ![]const u8 {
    var buf: [8]u8 = undefined;
    var n: usize = 0;
    if (pt.x >= 10) {
        buf[n] = '0' + pt.x / 10;
        n += 1;
    }
    buf[n] = '0' + pt.x % 10;
    n += 1;
    buf[n] = ',';
    n += 1;
    if (pt.y >= 10) {
        buf[n] = '0' + pt.y / 10;
        n += 1;
    }
    buf[n] = '0' + pt.y % 10;
    n += 1;
    return alloc.dupe(u8, buf[0..n]);
}

inline fn findRoot(parent: []u16, x: u16) u16 {
    var r = x;
    while (parent[r] != r) {
        parent[r] = parent[parent[r]];
        r = parent[r];
    }
    return r;
}

pub fn solve2(p: T) ![]const u8 {
    const dim = p.dim;
    const stride = dim + 2;
    const n_cells = stride * stride;
    const wall: u16 = 0xFFFF;
    const perm_wall: u16 = 0xFFFE;

    var stack_first: [73 * 73]u16 = undefined;
    var stack_parent: [73 * 73]u16 = undefined;
    const first_fall = if (n_cells <= stack_first.len) stack_first[0..n_cells] else try alloc.alloc(u16, n_cells);
    const parent = if (n_cells <= stack_parent.len) stack_parent[0..n_cells] else try alloc.alloc(u16, n_cells);

    @memset(first_fall, wall);
    @memset(first_fall[0..stride], perm_wall);
    @memset(first_fall[n_cells - stride .. n_cells], perm_wall);
    for (1..dim + 1) |y| {
        first_fall[y * stride] = perm_wall;
        first_fall[y * stride + dim + 1] = perm_wall;
    }

    var k: usize = p.pts.len;
    while (k > 0) {
        k -= 1;
        const pt = p.pts[k];
        const pos = (@as(usize, pt.y) + 1) * stride + (@as(usize, pt.x) + 1);
        first_fall[pos] = @intCast(k);
    }

    @memset(parent, wall);
    for (1..dim + 1) |y| {
        var left_root: u16 = wall;
        const row_off = y * stride;
        for (1..dim + 1) |x| {
            const pos: u16 = @intCast(row_off + x);
            if (first_fall[pos] == wall) {
                var r = if (left_root != wall) left_root else pos;
                parent[pos] = r;
                const up_p = parent[pos - @as(u16, @intCast(stride))];
                if (up_p != wall) {
                    const ru = findRoot(parent, up_p);
                    if (ru != r) {
                        parent[r] = ru;
                        r = ru;
                    }
                }
                left_root = r;
            } else {
                left_root = wall;
            }
        }
    }

    const start: u16 = @intCast(stride + 1);
    const end: u16 = @intCast(dim * stride + dim);
    const s_i: isize = @intCast(stride);
    const offs: [4]isize = .{ 1, -1, s_i, -s_i };

    k = p.pts.len;
    while (k > 0) {
        k -= 1;
        const pt = p.pts[k];
        const pos: u16 = @intCast((@as(usize, pt.y) + 1) * stride + (@as(usize, pt.x) + 1));
        if (first_fall[pos] != @as(u16, @intCast(k))) continue;

        parent[pos] = pos;
        var r: u16 = pos;
        var merged = false;

        inline for (offs) |off| {
            const nb: usize = @intCast(@as(isize, pos) + off);
            const pnb = parent[nb];
            if (pnb != wall) {
                const rb = findRoot(parent, pnb);
                if (rb != r) {
                    parent[r] = rb;
                    r = rb;
                    merged = true;
                }
            }
        }

        if (merged and parent[start] != wall and parent[end] != wall) {
            if (findRoot(parent, start) == findRoot(parent, end)) {
                return fmtPoint(pt);
            }
        }
    }

    return error.NoSolution;
}

test "example" {
    const input =
        \\5,4
        \\4,2
        \\4,5
        \\3,0
        \\2,1
        \\6,3
        \\2,4
        \\1,5
        \\0,6
        \\3,3
        \\2,6
        \\5,1
        \\1,2
        \\5,5
        \\2,5
        \\6,5
        \\1,4
        \\0,4
        \\6,4
        \\1,1
        \\6,1
        \\1,0
        \\0,5
        \\1,6
        \\2,0
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(u32, 22), try solve1(parsed));
    try std.testing.expectEqualStrings("6,1", try solve2(parsed));
}
