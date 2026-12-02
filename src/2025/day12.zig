const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const max_shapes = 8;

const Orient = struct {
    n_cells: u8,
    dr: [9]u8,
    dc: [9]i8,
    max_dr: u8,
    min_dc: i8,
    max_dc: i8,
};

const Shape = struct {
    area: u8,
    n_orients: u8,
    orients: [8]Orient,
};

const Region = struct {
    w: u16,
    h: u16,
    counts: [max_shapes]u16,
};

const Puzzle = struct {
    n_shapes: u8,
    shape_bits: [max_shapes]u9,
    shape_area: [max_shapes]u8,
    regions: []Region,
};

const T = Puzzle;

fn buildShape(bits: u9) Shape {
    var s: Shape = .{
        .area = @popCount(bits),
        .n_orients = 0,
        .orients = undefined,
    };
    var seen: [8]u9 = undefined;
    var cur = bits;
    for (0..2) |_| {
        for (0..4) |_| {
            // Normalize top-left of bounding box inside 3x3 to deduplicate orientations.
            var norm: u9 = cur;
            while ((norm & 0b000_000_111) == 0 and norm != 0) norm >>= 3;
            while ((norm & 0b001_001_001) == 0 and norm != 0) norm >>= 1;

            var dup = false;
            for (seen[0..s.n_orients]) |prev| {
                if (prev == norm) {
                    dup = true;
                    break;
                }
            }
            if (!dup) {
                seen[s.n_orients] = norm;
                var o: Orient = .{
                    .n_cells = 0,
                    .dr = @splat(0),
                    .dc = @splat(0),
                    .max_dr = 0,
                    .min_dc = 0,
                    .max_dc = 0,
                };
                var anchor_r: i8 = -1;
                var anchor_c: i8 = -1;
                for (0..3) |r| {
                    for (0..3) |c| {
                        if ((norm & (@as(u9, 1) << @intCast(r * 3 + c))) != 0) {
                            if (anchor_r < 0) {
                                anchor_r = @intCast(r);
                                anchor_c = @intCast(c);
                            }
                            const dr: u8 = @intCast(@as(i8, @intCast(r)) - anchor_r);
                            const dc: i8 = @as(i8, @intCast(c)) - anchor_c;
                            o.dr[o.n_cells] = dr;
                            o.dc[o.n_cells] = dc;
                            o.n_cells += 1;
                            if (dr > o.max_dr) o.max_dr = dr;
                            if (dc < o.min_dc) o.min_dc = dc;
                            if (dc > o.max_dc) o.max_dc = dc;
                        }
                    }
                }
                s.orients[s.n_orients] = o;
                s.n_orients += 1;
            }

            // Rotate 90 degrees clockwise: (r, c) -> (c, 2 - r).
            var rot: u9 = 0;
            for (0..3) |r| {
                for (0..3) |c| {
                    if ((cur & (@as(u9, 1) << @intCast(r * 3 + c))) != 0) {
                        rot |= @as(u9, 1) << @intCast(c * 3 + (2 - r));
                    }
                }
            }
            cur = rot;
        }
        // Flip horizontally: (r, c) -> (r, 2 - c).
        var flip: u9 = 0;
        for (0..3) |r| {
            for (0..3) |c| {
                if ((cur & (@as(u9, 1) << @intCast(r * 3 + c))) != 0) {
                    flip |= @as(u9, 1) << @intCast(r * 3 + (2 - c));
                }
            }
        }
        cur = flip;
    }
    return s;
}

fn parseUint(input: []const u8, idx: *usize) u16 {
    var v: u16 = 0;
    while (idx.* < input.len and input[idx.*] >= '0' and input[idx.*] <= '9') : (idx.* += 1) {
        v = v * 10 + (input[idx.*] - '0');
    }
    return v;
}

pub fn parse(input: []const u8) !T {
    var shape_bits: [max_shapes]u9 = @splat(0);
    var shape_area: [max_shapes]u8 = @splat(0);
    var n_shapes: u8 = 0;
    var regions: std.ArrayList(Region) = .empty;

    var i: usize = 0;
    while (i < input.len) {
        while (i < input.len and (input[i] == '\n' or input[i] == '\r' or input[i] == ' ')) : (i += 1) {}
        if (i >= input.len) break;

        const first = parseUint(input, &i);
        if (i < input.len and input[i] == ':') {
            i += 1;
            while (i < input.len and (input[i] == '\r' or input[i] == '\n')) : (i += 1) {}
            var bits: u9 = 0;
            var bit_idx: u4 = 0;
            for (0..3) |_| {
                for (0..3) |_| {
                    if (input[i] == '#') bits |= @as(u9, 1) << bit_idx;
                    bit_idx += 1;
                    i += 1;
                }
                while (i < input.len and (input[i] == '\r' or input[i] == '\n')) : (i += 1) {}
            }
            shape_bits[first] = bits;
            shape_area[first] = @popCount(bits);
            if (first + 1 > n_shapes) n_shapes = @intCast(first + 1);
        } else if (i < input.len and input[i] == 'x') {
            i += 1;
            const h = parseUint(input, &i);
            while (i < input.len and (input[i] == ':' or input[i] == ' ')) : (i += 1) {}
            var counts: [max_shapes]u16 = @splat(0);
            var k: usize = 0;
            while (i < input.len and input[i] != '\n' and input[i] != '\r') {
                while (i < input.len and input[i] == ' ') : (i += 1) {}
                if (i >= input.len or input[i] == '\n' or input[i] == '\r') break;
                counts[k] = parseUint(input, &i);
                k += 1;
            }
            try regions.append(alloc, .{ .w = first, .h = h, .counts = counts });
        } else {
            return error.InvalidInput;
        }
    }

    return .{
        .n_shapes = n_shapes,
        .shape_bits = shape_bits,
        .shape_area = shape_area,
        .regions = try regions.toOwnedSlice(alloc),
    };
}

fn packDfs(
    shapes: *const [max_shapes]Shape,
    n_shapes: u8,
    w: usize,
    h: usize,
    grid: []u64,
    rem: *[max_shapes]u16,
    pieces_left: usize,
    start_pos: usize,
    slack: usize,
) bool {
    if (pieces_left == 0) return true;

    const total = w * h;
    var pos = start_pos;
    while (pos < total) : (pos += 1) {
        const r = pos / w;
        const c = pos % w;
        if ((grid[r] & (@as(u64, 1) << @intCast(c))) == 0) break;
    }
    if (pos == total) return false;

    const r = pos / w;
    const c = pos % w;
    const ci: isize = @intCast(c);
    const wi: isize = @intCast(w);

    for (0..n_shapes) |s_idx| {
        if (rem[s_idx] == 0) continue;
        const shape = shapes[s_idx];
        for (shape.orients[0..shape.n_orients]) |o| {
            if (r + o.max_dr >= h) continue;
            if (ci + o.min_dc < 0 or ci + o.max_dc >= wi) continue;

            var ok = true;
            for (0..o.n_cells) |k| {
                const rr = r + o.dr[k];
                const cc: usize = @intCast(ci + o.dc[k]);
                if ((grid[rr] & (@as(u64, 1) << @intCast(cc))) != 0) {
                    ok = false;
                    break;
                }
            }
            if (!ok) continue;

            for (0..o.n_cells) |k| {
                const rr = r + o.dr[k];
                const cc: usize = @intCast(ci + o.dc[k]);
                grid[rr] |= @as(u64, 1) << @intCast(cc);
            }
            rem[s_idx] -= 1;

            if (packDfs(shapes, n_shapes, w, h, grid, rem, pieces_left - 1, pos + 1, slack)) {
                return true;
            }

            rem[s_idx] += 1;
            for (0..o.n_cells) |k| {
                const rr = r + o.dr[k];
                const cc: usize = @intCast(ci + o.dc[k]);
                grid[rr] ^= @as(u64, 1) << @intCast(cc);
            }
        }
    }

    if (slack > 0) {
        return packDfs(shapes, n_shapes, w, h, grid, rem, pieces_left, pos + 1, slack - 1);
    }
    return false;
}

fn canFit(p: Puzzle, reg: Region, shapes_cache: *?[max_shapes]Shape) !bool {
    var need_area: usize = 0;
    var total_pieces: usize = 0;
    for (0..p.n_shapes) |s| {
        const cnt: usize = reg.counts[s];
        total_pieces += cnt;
        need_area += cnt * p.shape_area[s];
    }
    const grid_area: usize = @as(usize, reg.w) * @as(usize, reg.h);
    if (need_area > grid_area) return false;
    if (total_pieces <= @as(usize, reg.w / 3) * @as(usize, reg.h / 3)) return true;

    if (shapes_cache.* == null) {
        var built: [max_shapes]Shape = undefined;
        for (0..p.n_shapes) |s| built[s] = buildShape(p.shape_bits[s]);
        shapes_cache.* = built;
    }
    const grid = try alloc.alloc(u64, reg.h);
    @memset(grid, 0);
    var rem = reg.counts;
    return packDfs(&shapes_cache.*.?, p.n_shapes, reg.w, reg.h, grid, &rem, total_pieces, 0, grid_area - need_area);
}

pub fn solve1(p: T) !usize {
    var shapes_cache: ?[max_shapes]Shape = null;
    var fit: usize = 0;
    for (p.regions) |reg| {
        if (try canFit(p, reg, &shapes_cache)) fit += 1;
    }
    return fit;
}

pub fn solve2(p: T) !usize {
    _ = p;
    return 0;
}

test "example" {
    const input =
        \\0:
        \\###
        \\##.
        \\##.
        \\
        \\1:
        \\###
        \\##.
        \\.##
        \\
        \\2:
        \\.##
        \\###
        \\##.
        \\
        \\3:
        \\##.
        \\###
        \\##.
        \\
        \\4:
        \\###
        \\#..
        \\###
        \\
        \\5:
        \\###
        \\.#.
        \\###
        \\
        \\4x4: 0 0 0 0 2 0
        \\12x5: 1 0 1 0 2 2
        \\12x5: 1 0 1 0 3 2
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(usize, 2), try solve1(parsed));
}
