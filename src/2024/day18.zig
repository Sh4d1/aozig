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

inline fn parseLineFast(input: []const u8, idx: *usize, pts: [*]Point, len: *usize, max_c: *u8) void {
    var i = idx.*;
    const x0 = input[i] - '0';
    const x1 = input[i + 1];
    const xtwo: usize = @intFromBool(x1 >= '0');
    const x: u8 = if (xtwo != 0) x0 * 10 + (x1 - '0') else x0;
    i += 2 + xtwo;

    const y0 = input[i] - '0';
    const y1 = input[i + 1];
    const ytwo: usize = @intFromBool(y1 >= '0');
    const y: u8 = if (ytwo != 0) y0 * 10 + (y1 - '0') else y0;
    i += 2 + ytwo;

    max_c.* = @max(max_c.*, @max(x, y));
    pts[len.*] = .{ .x = x, .y = y };
    len.* += 1;
    idx.* = i;
}

fn findLineStart(input: []const u8, from: usize) usize {
    var p = from;
    while (p < input.len and input[p] != '\n') : (p += 1) {}
    if (p < input.len) p += 1;
    return p;
}

pub fn parse(input: []const u8) !T {
    const pts = try alloc.alloc(Point, input.len / 3 + 16);
    var len: usize = 0;
    var max_coord: u8 = 0;

    // Fast 4-way ILP path for LF-separated inputs >= 256 bytes
    const has_cr = std.mem.indexOfScalar(u8, input[0..@min(input.len, 64)], '\r') != null;
    if (!has_cr and input.len >= 256) {
        const s1 = findLineStart(input, input.len / 4);
        const s2 = findLineStart(input, input.len / 2);
        const s3 = findLineStart(input, (input.len * 3) / 4);
        if (s1 > 0 and s1 < s2 and s2 < s3 and s3 < input.len) {
            const off1 = s1 / 3 + 2;
            const off2 = s2 / 3 + 4;
            const off3 = s3 / 3 + 6;

            var c0: usize = 0;
            var c1: usize = s1;
            var c2: usize = s2;
            var c3: usize = s3;

            var l0: usize = 0;
            var l1: usize = 0;
            var l2: usize = 0;
            var l3: usize = 0;

            var or_coord: u8 = 0;

            const p0 = pts.ptr;
            const p1 = pts.ptr + off1;
            const p2 = pts.ptr + off2;
            const p3 = pts.ptr + off3;

            while (c0 + 6 <= s1 and c1 + 6 <= s2 and c2 + 6 <= s3 and c3 + 6 <= input.len) {
                inline for (.{
                    .{ &c0, p0, &l0 },
                    .{ &c1, p1, &l1 },
                    .{ &c2, p2, &l2 },
                    .{ &c3, p3, &l3 },
                }) |tup| {
                    var idx = tup[0].*;
                    const x0 = input[idx] - '0';
                    const x1 = input[idx + 1];
                    const xtwo: usize = @intFromBool(x1 >= '0');
                    const x: u8 = if (xtwo != 0) x0 * 10 + (x1 - '0') else x0;
                    idx += 2 + xtwo;

                    const y0 = input[idx] - '0';
                    const y1 = input[idx + 1];
                    const ytwo: usize = @intFromBool(y1 >= '0');
                    const y: u8 = if (ytwo != 0) y0 * 10 + (y1 - '0') else y0;
                    idx += 2 + ytwo;

                    or_coord |= x | y;
                    const l = tup[2].*;
                    tup[1][l] = .{ .x = x, .y = y };
                    tup[2].* = l + 1;
                    tup[0].* = idx;
                }
            }

            var m0: u8 = 0;
            var m1: u8 = 0;
            var m2: u8 = 0;
            var m3: u8 = 0;

            while (c0 < s1) {
                if (input[c0] < '0') {
                    c0 += 1;
                    continue;
                }
                if (c0 + 5 < s1) {
                    parseLineFast(input, &c0, p0, &l0, &m0);
                } else {
                    const x = parseU8(input, &c0);
                    c0 += 1;
                    const y = parseU8(input, &c0);
                    m0 = @max(m0, @max(x, y));
                    p0[l0] = .{ .x = x, .y = y };
                    l0 += 1;
                }
            }
            while (c1 < s2) {
                if (input[c1] < '0') {
                    c1 += 1;
                    continue;
                }
                if (c1 + 5 < s2) {
                    parseLineFast(input, &c1, p1, &l1, &m1);
                } else {
                    const x = parseU8(input, &c1);
                    c1 += 1;
                    const y = parseU8(input, &c1);
                    m1 = @max(m1, @max(x, y));
                    p1[l1] = .{ .x = x, .y = y };
                    l1 += 1;
                }
            }
            while (c2 < s3) {
                if (input[c2] < '0') {
                    c2 += 1;
                    continue;
                }
                if (c2 + 5 < s3) {
                    parseLineFast(input, &c2, p2, &l2, &m2);
                } else {
                    const x = parseU8(input, &c2);
                    c2 += 1;
                    const y = parseU8(input, &c2);
                    m2 = @max(m2, @max(x, y));
                    p2[l2] = .{ .x = x, .y = y };
                    l2 += 1;
                }
            }
            while (c3 < input.len) {
                if (input[c3] < '0') {
                    c3 += 1;
                    continue;
                }
                if (c3 + 5 < input.len) {
                    parseLineFast(input, &c3, p3, &l3, &m3);
                } else {
                    const x = parseU8(input, &c3);
                    if (c3 >= input.len or input[c3] != ',') return error.InvalidInput;
                    c3 += 1;
                    const y = parseU8(input, &c3);
                    m3 = @max(m3, @max(x, y));
                    p3[l3] = .{ .x = x, .y = y };
                    l3 += 1;
                }
            }

            @memmove(pts[l0 .. l0 + l1], p1[0..l1]);
            @memmove(pts[l0 + l1 .. l0 + l1 + l2], p2[0..l2]);
            @memmove(pts[l0 + l1 + l2 .. l0 + l1 + l2 + l3], p3[0..l3]);
            len = l0 + l1 + l2 + l3;
            or_coord |= m0 | m1 | m2 | m3;
            var is_example = false;
            if (or_coord <= 7) {
                var mc: u8 = 0;
                for (pts[0..len]) |pt| mc = @max(mc, @max(pt.x, pt.y));
                is_example = mc <= 6;
            }
            return .{
                .pts = pts[0..len],
                .dim = if (is_example) 7 else 71,
                .p1_limit = if (is_example) 12 else 1024,
            };
        }
    }

    var i: usize = 0;
    while (i + 5 < input.len) {
        const ch = input[i];
        if (ch < '0') {
            i += 1;
            continue;
        }
        parseLineFast(input, &i, pts.ptr, &len, &max_coord);
    }

    while (i < input.len) {
        const ch = input[i];
        if (ch < '0' or ch > '9') {
            i += 1;
            continue;
        }
        const x = parseU8(input, &i);
        if (i >= input.len or input[i] != ',') return error.InvalidInput;
        i += 1;
        if (i >= input.len or input[i] < '0' or input[i] > '9') return error.InvalidInput;
        const y = parseU8(input, &i);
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
    if (dim == 1) return 0;

    const V4 = @Vector(4, u64);
    const zero4: V4 = @splat(0);

    // 73-bit rows split into lo (bits 0..63) and hi (bits 64..72),
    // stored as 20 chunks of 4 rows (rows 0..79; row 0 and rows dim+1..79 are 0).
    var open_lo: [20]V4 = @splat(zero4);
    var open_hi: [20]V4 = @splat(zero4);
    const open_lo_s: *[80]u64 = @ptrCast(&open_lo);
    const open_hi_s: *[80]u64 = @ptrCast(&open_hi);

    if (dim <= 62) {
        const lo_mask: u64 = ((@as(u64, 1) << @intCast(dim)) - 1) << 1;
        for (1..dim + 1) |y| {
            open_lo_s[y] = lo_mask;
        }
    } else {
        const lo_mask: u64 = ~@as(u64, 1); // bits 1..63
        const hi_bits: u6 = @intCast(dim - 63);
        const hi_mask: u64 = (@as(u64, 1) << hi_bits) - 1; // bits 0..dim-64
        for (1..dim + 1) |y| {
            open_lo_s[y] = lo_mask;
            open_hi_s[y] = hi_mask;
        }
    }

    const limit = @min(p.p1_limit, p.pts.len);
    for (p.pts[0..limit]) |pt| {
        const x1: usize = @as(usize, pt.x) + 1;
        const y1: usize = @as(usize, pt.y) + 1;
        if (x1 < 64) {
            open_lo_s[y1] &= ~(@as(u64, 1) << @intCast(x1));
        } else {
            open_hi_s[y1] &= ~(@as(u64, 1) << @intCast(x1 - 64));
        }
    }

    const end_in_hi = dim >= 64;
    const end_bit: u64 = if (end_in_hi) @as(u64, 1) << @intCast(dim - 64) else @as(u64, 1) << @intCast(dim);
    if ((open_lo_s[1] & 2) == 0) return error.NoPath;
    if (end_in_hi) {
        if ((open_hi_s[dim] & end_bit) == 0) return error.NoPath;
    } else {
        if ((open_lo_s[dim] & end_bit) == 0) return error.NoPath;
    }

    var vis_f_lo: [20]V4 = @splat(zero4);
    var vis_f_hi: [20]V4 = @splat(zero4);
    var fr_f_lo: [20]V4 = @splat(zero4);
    var fr_f_hi: [20]V4 = @splat(zero4);
    const vis_f_lo_s: *[80]u64 = @ptrCast(&vis_f_lo);
    const fr_f_lo_s: *[80]u64 = @ptrCast(&fr_f_lo);
    vis_f_lo_s[1] = 2;
    fr_f_lo_s[1] = 2;

    var vis_b_lo: [20]V4 = @splat(zero4);
    var vis_b_hi: [20]V4 = @splat(zero4);
    var fr_b_lo: [20]V4 = @splat(zero4);
    var fr_b_hi: [20]V4 = @splat(zero4);
    const vis_b_lo_s: *[80]u64 = @ptrCast(&vis_b_lo);
    const vis_b_hi_s: *[80]u64 = @ptrCast(&vis_b_hi);
    const fr_b_lo_s: *[80]u64 = @ptrCast(&fr_b_lo);
    const fr_b_hi_s: *[80]u64 = @ptrCast(&fr_b_hi);
    if (end_in_hi) {
        vis_b_hi_s[dim] = end_bit;
        fr_b_hi_s[dim] = end_bit;
    } else {
        vis_b_lo_s[dim] = end_bit;
        fr_b_lo_s[dim] = end_bit;
    }

    const max_c: usize = dim / 4;
    var lo_f_c: usize = 0;
    var hi_f_c: usize = 0;
    var lo_b_c: usize = max_c;
    var hi_b_c: usize = max_c;

    const V4u6 = @Vector(4, u6);
    const sh1: V4u6 = @splat(1);
    const sh63: V4u6 = @splat(63);
    const prev_mask = [4]i32{ 3, -1, -2, -3 };
    const next_mask = [4]i32{ 1, 2, 3, -1 };

    var steps: u32 = 0;
    while (lo_f_c <= hi_f_c and lo_b_c <= hi_b_c) {
        steps += 1;
        if ((hi_f_c - lo_f_c) <= (hi_b_c - lo_b_c)) {
            const c_start = if (lo_f_c > 0) lo_f_c - 1 else 0;
            const c_end = @min(max_c, hi_f_c + 1);
            var prev_chunk_lo: V4 = if (c_start > 0) fr_f_lo[c_start - 1] else zero4;
            var prev_chunk_hi: V4 = if (c_start > 0) fr_f_hi[c_start - 1] else zero4;
            var cur_lo: V4 = fr_f_lo[c_start];
            var cur_hi: V4 = fr_f_hi[c_start];
            var hit: V4 = zero4;
            var new_lo: usize = max_c + 1;
            var new_hi: usize = 0;

            for (c_start..c_end + 1) |c| {
                const next_chunk_lo: V4 = fr_f_lo[c + 1];
                const next_chunk_hi: V4 = fr_f_hi[c + 1];
                const prev_lo = @shuffle(u64, prev_chunk_lo, cur_lo, prev_mask);
                const prev_hi = @shuffle(u64, prev_chunk_hi, cur_hi, prev_mask);
                const next_lo = @shuffle(u64, cur_lo, next_chunk_lo, next_mask);
                const next_hi = @shuffle(u64, cur_hi, next_chunk_hi, next_mask);

                const horiz_lo = (cur_lo << sh1) | (cur_lo >> sh1) | (cur_hi << sh63);
                const horiz_hi = (cur_hi << sh1) | (cur_hi >> sh1) | (cur_lo >> sh63);

                const vf_lo = vis_f_lo[c];
                const vf_hi = vis_f_hi[c];
                const nf_lo = (horiz_lo | prev_lo | next_lo) & open_lo[c] & ~vf_lo;
                const nf_hi = (horiz_hi | prev_hi | next_hi) & open_hi[c] & ~vf_hi;

                vis_f_lo[c] = vf_lo | nf_lo;
                vis_f_hi[c] = vf_hi | nf_hi;
                fr_f_lo[c] = nf_lo;
                fr_f_hi[c] = nf_hi;

                hit |= (nf_lo & vis_b_lo[c]) | (nf_hi & vis_b_hi[c]);

                if (@reduce(.Or, nf_lo | nf_hi) != 0) {
                    if (new_lo > max_c) new_lo = c;
                    new_hi = c;
                }

                prev_chunk_lo = cur_lo;
                prev_chunk_hi = cur_hi;
                cur_lo = next_chunk_lo;
                cur_hi = next_chunk_hi;
            }
            if (@reduce(.Or, hit) != 0) return steps;
            lo_f_c = new_lo;
            hi_f_c = new_hi;
        } else {
            const c_start = if (lo_b_c > 0) lo_b_c - 1 else 0;
            const c_end = @min(max_c, hi_b_c + 1);
            var prev_chunk_lo: V4 = if (c_start > 0) fr_b_lo[c_start - 1] else zero4;
            var prev_chunk_hi: V4 = if (c_start > 0) fr_b_hi[c_start - 1] else zero4;
            var cur_lo: V4 = fr_b_lo[c_start];
            var cur_hi: V4 = fr_b_hi[c_start];
            var hit: V4 = zero4;
            var new_lo: usize = max_c + 1;
            var new_hi: usize = 0;

            for (c_start..c_end + 1) |c| {
                const next_chunk_lo: V4 = fr_b_lo[c + 1];
                const next_chunk_hi: V4 = fr_b_hi[c + 1];
                const prev_lo = @shuffle(u64, prev_chunk_lo, cur_lo, prev_mask);
                const prev_hi = @shuffle(u64, prev_chunk_hi, cur_hi, prev_mask);
                const next_lo = @shuffle(u64, cur_lo, next_chunk_lo, next_mask);
                const next_hi = @shuffle(u64, cur_hi, next_chunk_hi, next_mask);

                const horiz_lo = (cur_lo << sh1) | (cur_lo >> sh1) | (cur_hi << sh63);
                const horiz_hi = (cur_hi << sh1) | (cur_hi >> sh1) | (cur_lo >> sh63);

                const vb_lo = vis_b_lo[c];
                const vb_hi = vis_b_hi[c];
                const nf_lo = (horiz_lo | prev_lo | next_lo) & open_lo[c] & ~vb_lo;
                const nf_hi = (horiz_hi | prev_hi | next_hi) & open_hi[c] & ~vb_hi;

                vis_b_lo[c] = vb_lo | nf_lo;
                vis_b_hi[c] = vb_hi | nf_hi;
                fr_b_lo[c] = nf_lo;
                fr_b_hi[c] = nf_hi;

                hit |= (nf_lo & vis_f_lo[c]) | (nf_hi & vis_f_hi[c]);

                if (@reduce(.Or, nf_lo | nf_hi) != 0) {
                    if (new_lo > max_c) new_lo = c;
                    new_hi = c;
                }

                prev_chunk_lo = cur_lo;
                prev_chunk_hi = cur_hi;
                cur_lo = next_chunk_lo;
                cur_hi = next_chunk_hi;
            }
            if (@reduce(.Or, hit) != 0) return steps;
            lo_b_c = new_lo;
            hi_b_c = new_hi;
        }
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

    var stack_first: [73 * 73]u16 = undefined;
    var stack_parent: [73 * 73]u16 = undefined;
    const first_fall = if (n_cells <= stack_first.len) stack_first[0..n_cells] else try alloc.alloc(u16, n_cells);
    const parent = if (n_cells <= stack_parent.len) stack_parent[0..n_cells] else try alloc.alloc(u16, n_cells);

    @memset(first_fall, wall);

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
