const std = @import("std");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Input = struct {
    grid: []u8,
    w: usize,
    h: usize,
    start_pos: usize,
    moves: []u8,
    deltas_i8: ?[]i8,
};

const T = Input;

pub fn parse(input: []const u8) !T {
    var w: usize = 0;
    while (w < input.len and input[w] != '\n' and input[w] != '\r') : (w += 1) {}
    if (w == 0) return error.InvalidInput;

    var i: usize = 0;
    var h: usize = 0;
    while (i < input.len) {
        if (input[i] == '\r') {
            i += 1;
            continue;
        }
        if (input[i] == '\n') {
            i += 1;
            break;
        }
        h += 1;
        i += w;
        if (i < input.len and input[i] == '\r') i += 1;
        if (i < input.len and input[i] == '\n') i += 1;
    }

    const grid_lut: [256]u8 = comptime blk: {
        var lut: [256]u8 = @splat(0);
        lut['#'] = 1;
        lut['O'] = 2;
        lut['@'] = 3;
        break :blk lut;
    };

    const grid = try alloc.alloc(u8, w * h);
    var start_pos: usize = 0;
    var r: usize = 0;
    var gi: usize = 0;
    while (r < h) : (r += 1) {
        while (gi < input.len and (input[gi] == '\r' or input[gi] == '\n')) : (gi += 1) {}
        const src = input[gi .. gi + w];
        const dst = grid[r * w ..][0..w];
        for (src, 0..) |ch, c| {
            const v = grid_lut[ch];
            if (v == 3) {
                start_pos = r * w + c;
                dst[c] = 0;
            } else {
                dst[c] = v;
            }
        }
        gi += w;
    }

    if (w <= 63) {
        var lut: [256]i8 = @splat(0);
        const wi: i8 = @intCast(w);
        lut['^'] = -wi;
        lut['v'] = wi;
        lut['<'] = -1;
        lut['>'] = 1;

        const deltas = try alloc.alloc(i8, input.len - i);
        var m_len: usize = 0;
        for (input[i..]) |ch| {
            const d = lut[ch];
            if (d != 0) {
                deltas[m_len] = d;
                m_len += 1;
            }
        }
        return .{
            .grid = grid,
            .w = w,
            .h = h,
            .start_pos = start_pos,
            .moves = &.{},
            .deltas_i8 = deltas[0..m_len],
        };
    } else {
        const char_lut: [256]u8 = comptime blk: {
            var lut: [256]u8 = @splat(255);
            lut['^'] = 0;
            lut['v'] = 1;
            lut['<'] = 2;
            lut['>'] = 3;
            break :blk lut;
        };

        const moves = try alloc.alloc(u8, input.len - i);
        var m_len: usize = 0;
        for (input[i..]) |ch| {
            const m = char_lut[ch];
            if (m < 4) {
                moves[m_len] = m;
                m_len += 1;
            }
        }
        return .{
            .grid = grid,
            .w = w,
            .h = h,
            .start_pos = start_pos,
            .moves = moves[0..m_len],
            .deltas_i8 = null,
        };
    }
}

inline fn gpsScore(gp: [*]const u8, w: usize, h: usize) u64 {
    const V = @Vector(32, u8);
    const two_v: V = @splat(2);
    const c_offs: @Vector(32, u16) = comptime blk: {
        var a: [32]u16 = undefined;
        for (0..32) |k| a[k] = @intCast(k);
        break :blk a;
    };
    const zero_u16: @Vector(32, u16) = @splat(0);

    var total: u64 = 0;
    for (0..h) |r| {
        const row = gp + r * w;
        var row_sum: u64 = 0;
        var row_cnt: u64 = 0;
        var c: usize = 0;
        while (c + 32 <= w) : (c += 32) {
            const chunk: V = row[c..][0..32].*;
            const mask = chunk == two_v;
            const bits: u32 = @bitCast(mask);
            const cnt: u64 = @popCount(bits);
            row_cnt += cnt;
            row_sum += cnt * c + @reduce(.Add, @select(u16, mask, c_offs, zero_u16));
        }
        while (c < w) : (c += 1) {
            if (row[c] == 2) {
                row_cnt += 1;
                row_sum += c;
            }
        }
        total += row_cnt * (100 * r) + row_sum;
    }
    return total;
}

pub fn solve1(input: T) !u64 {
    const w = input.w;
    const h = input.h;
    var stack_g: [4096]u8 = undefined;
    const g: []u8 = if (w * h <= stack_g.len) stack_g[0 .. w * h] else try alloc.alloc(u8, w * h);
    @memcpy(g, input.grid);

    const gp = g.ptr;
    var pos: usize = input.start_pos;

    if (input.deltas_i8) |deltas| {
        for (deltas) |ds| {
            const d: usize = @bitCast(@as(isize, ds));
            const np = pos +% d;
            const cell = gp[np];
            if (cell == 0) {
                pos = np;
            } else if (cell == 2) {
                var end = np +% d;
                while (gp[end] == 2) end +%= d;
                const end_val = gp[end];
                const ok: u8 = @intFromBool(end_val == 0);
                gp[end] = end_val + (ok << 1);
                gp[np] = 2 - (ok << 1);
                pos = if (end_val == 0) np else pos;
            }
        }
    } else {
        const iw: isize = @intCast(w);
        const deltas = [4]usize{ @bitCast(-iw), @bitCast(iw), @bitCast(@as(isize, -1)), 1 };
        for (input.moves) |m| {
            const d = deltas[m];
            const np = pos +% d;
            const cell = gp[np];
            if (cell == 0) {
                pos = np;
            } else if (cell == 2) {
                var end = np +% d;
                while (gp[end] == 2) end +%= d;
                const end_val = gp[end];
                const ok: u8 = @intFromBool(end_val == 0);
                gp[end] = end_val + (ok << 1);
                gp[np] = 2 - (ok << 1);
                pos = if (end_val == 0) np else pos;
            }
        }
    }

    return gpsScore(gp, w, h);
}

noinline fn pushVerticalMulti(
    gp: [*]u8,
    seen: [*]u8,
    queue: [*]u16,
    gen_ptr: *u8,
    n_cells: usize,
    bl: usize,
    d: usize,
) bool {
    var gen = gen_ptr.*;
    if (gen == 255) {
        @memset(seen[0..n_cells], 0);
        gen = 0;
    }
    gen += 1;
    gen_ptr.* = gen;

    queue[0] = @intCast(bl);
    seen[bl] = gen;
    var q_head: usize = 0;
    var q_tail: usize = 1;

    while (q_head < q_tail) : (q_head += 1) {
        const cur: usize = queue[q_head];
        const t: usize = cur +% d;
        const c0 = gp[t];
        const c1 = gp[t + 1];
        if (c0 == 1 or c1 == 1) return false;
        if (c0 == 2) {
            if (seen[t] != gen) {
                seen[t] = gen;
                queue[q_tail] = @intCast(t);
                q_tail += 1;
            }
            continue;
        }
        if (c0 == 3) {
            const nbl = t - 1;
            if (seen[nbl] != gen) {
                seen[nbl] = gen;
                queue[q_tail] = @intCast(nbl);
                q_tail += 1;
            }
        }
        if (c1 == 2) {
            const nbl = t + 1;
            if (seen[nbl] != gen) {
                seen[nbl] = gen;
                queue[q_tail] = @intCast(nbl);
                q_tail += 1;
            }
        }
    }

    var k = q_tail;
    while (k > 0) {
        k -= 1;
        const c_bl: usize = queue[k];
        const t: usize = c_bl +% d;
        @as(*align(1) u16, @ptrCast(gp + t)).* = 0x0302;
        @as(*align(1) u16, @ptrCast(gp + c_bl)).* = 0;
    }
    return true;
}

pub fn solve2(input: T) !u64 {
    const w = input.w;
    const h = input.h;
    const ww = w * 2;
    const n_cells = ww * h;

    var stack_g: [8192]u8 = undefined;
    var stack_seen: [8192]u8 = undefined;
    const g: []u8 = if (n_cells <= stack_g.len) stack_g[0..n_cells] else try alloc.alloc(u8, n_cells);
    const seen: []u8 = if (n_cells <= stack_seen.len) stack_seen[0..n_cells] else try alloc.alloc(u8, n_cells);

    const gp = g.ptr;
    const src = input.grid;
    {
        const V16 = @Vector(16, u8);
        const two16: V16 = @splat(2);
        const three16: V16 = @splat(3);
        const interleave_mask: [32]i32 = comptime blk: {
            var m: [32]i32 = undefined;
            for (0..16) |k| {
                m[k * 2] = @intCast(k);
                m[k * 2 + 1] = ~@as(i32, @intCast(k));
            }
            break :blk m;
        };
        var idx: usize = 0;
        while (idx + 16 <= src.len) : (idx += 16) {
            const left: V16 = src[idx..][0..16].*;
            const right: V16 = @select(u8, left == two16, three16, left);
            gp[idx * 2 ..][0..32].* = @shuffle(u8, left, right, interleave_mask);
        }
        const lut = [4]u16{ 0x0000, 0x0101, 0x0302, 0x0000 };
        while (idx < src.len) : (idx += 1) {
            @as(*align(1) u16, @ptrCast(gp + idx * 2)).* = lut[src[idx]];
        }
    }

    @memset(seen, 0);
    var queue_stack: [512]u16 = undefined;
    const queue: []u16 = if (n_cells <= 8192) &queue_stack else try alloc.alloc(u16, n_cells);

    const start_r = input.start_pos / w;
    const start_c = input.start_pos % w;
    var pos: usize = start_r * ww + start_c * 2;
    var gen: u8 = 0;

    if (input.deltas_i8) |deltas1| {
        var stack_d2: [24576]i8 = undefined;
        const deltas2: []i8 = if (deltas1.len <= stack_d2.len) stack_d2[0..deltas1.len] else try alloc.alloc(i8, deltas1.len);
        {
            const V32 = @Vector(32, i8);
            const VU32 = @Vector(32, u8);
            const one_v: V32 = @splat(1);
            const two_u: VU32 = @splat(2);
            var j: usize = 0;
            while (j + 32 <= deltas1.len) : (j += 32) {
                const v: V32 = deltas1[j..][0..32].*;
                const u: VU32 = @bitCast(v +% one_v);
                deltas2[j..][0..32].* = @select(i8, u > two_u, v +% v, v);
            }
            while (j < deltas1.len) : (j += 1) {
                const v = deltas1[j];
                deltas2[j] = if (v == -1 or v == 1) v else v +% v;
            }
        }

        for (deltas2) |ds| {
            const d: usize = @bitCast(@as(isize, ds));
            const np = pos +% d;
            const cell = gp[np];
            if (cell == 0) {
                pos = np;
                continue;
            }
            if (cell == 1) continue;

            if (ds == -1) {
                if (gp[np - 2] == 0) {
                    gp[np - 2] = 2;
                    gp[np - 1] = 3;
                    gp[np] = 0;
                    pos = np;
                } else {
                    var p = np - 2;
                    while (gp[p] == 3) p -= 2;
                    if (gp[p] == 0) {
                        var k = p;
                        while (k < np) : (k += 2) {
                            @as(*align(1) u16, @ptrCast(gp + k)).* = 0x0302;
                        }
                        gp[np] = 0;
                        pos = np;
                    }
                }
            } else if (ds == 1) {
                if (gp[np + 2] == 0) {
                    gp[np] = 0;
                    gp[np + 1] = 2;
                    gp[np + 2] = 3;
                    pos = np;
                } else {
                    var p = np + 2;
                    while (gp[p] == 2) p += 2;
                    if (gp[p] == 0) {
                        var k = np + 1;
                        while (k < p) : (k += 2) {
                            @as(*align(1) u16, @ptrCast(gp + k)).* = 0x0302;
                        }
                        gp[np] = 0;
                        pos = np;
                    }
                }
            } else {
                const bl: usize = np - (cell - 2);
                const t1: usize = bl +% d;
                const a = gp[t1];
                const b = gp[t1 + 1];
                if (a == 1 or b == 1) continue;
                if ((a | b) == 0) {
                    @as(*align(1) u16, @ptrCast(gp + t1)).* = 0x0302;
                    @as(*align(1) u16, @ptrCast(gp + bl)).* = 0;
                    pos = np;
                    continue;
                }
                if (pushVerticalMulti(gp, seen.ptr, queue.ptr, &gen, n_cells, bl, d)) pos = np;
            }
        }
    } else {
        const iww: isize = @intCast(ww);
        const deltas = [4]usize{ @bitCast(-iww), @bitCast(iww), @bitCast(@as(isize, -1)), 1 };
        for (input.moves) |m| {
            const d = deltas[m];
            const np = pos +% d;
            const cell = gp[np];
            if (cell == 0) {
                pos = np;
                continue;
            }
            if (cell == 1) continue;

            if (m == 2) {
                if (gp[np - 2] == 0) {
                    gp[np - 2] = 2;
                    gp[np - 1] = 3;
                    gp[np] = 0;
                    pos = np;
                } else {
                    var p = np - 2;
                    while (gp[p] == 3) p -= 2;
                    if (gp[p] == 0) {
                        var k = p;
                        while (k < np) : (k += 2) {
                            @as(*align(1) u16, @ptrCast(gp + k)).* = 0x0302;
                        }
                        gp[np] = 0;
                        pos = np;
                    }
                }
            } else if (m == 3) {
                if (gp[np + 2] == 0) {
                    gp[np] = 0;
                    gp[np + 1] = 2;
                    gp[np + 2] = 3;
                    pos = np;
                } else {
                    var p = np + 2;
                    while (gp[p] == 2) p += 2;
                    if (gp[p] == 0) {
                        var k = np + 1;
                        while (k < p) : (k += 2) {
                            @as(*align(1) u16, @ptrCast(gp + k)).* = 0x0302;
                        }
                        gp[np] = 0;
                        pos = np;
                    }
                }
            } else {
                const bl: usize = np - (cell - 2);
                const t1: usize = bl +% d;
                const a = gp[t1];
                const b = gp[t1 + 1];
                if (a == 1 or b == 1) continue;
                if ((a | b) == 0) {
                    @as(*align(1) u16, @ptrCast(gp + t1)).* = 0x0302;
                    @as(*align(1) u16, @ptrCast(gp + bl)).* = 0;
                    pos = np;
                    continue;
                }
                if (pushVerticalMulti(gp, seen.ptr, queue.ptr, &gen, n_cells, bl, d)) pos = np;
            }
        }
    }

    return gpsScore(gp, ww, h);
}

test "example" {
    const small =
        \\########
        \\#..O.O.#
        \\##@.O..#
        \\#...O..#
        \\#.#.O..#
        \\#...O..#
        \\#......#
        \\########
        \\
        \\<^^>>>vv<v>>v<<
    ;
    try std.testing.expectEqual(@as(u64, 2028), try solve1(try parse(small)));

    const large =
        \\##########
        \\#..O..O.O#
        \\#......O.#
        \\#.OO..O.O#
        \\#..O@..O.#
        \\#O#..O...#
        \\#O..O..O.#
        \\#.OO.O.OO#
        \\#....O...#
        \\##########
        \\
        \\<vv>^<v^>v>^vv^v>v<>v^v<v<^vv<<<^><<><>>v<vvv<>^v^>^<<<><<v<<<v^vv^v>^
        \\vvv<<^>^v^^><<>>><>^<<><^vv^^<>vvv<>><^^v>^>vv<>v<<<<v<^v>^<^^>>>^<v<v
        \\><>vv>v^v^<>><>>>><^^>vv>v<^^^>>v^v^<^^>v^^>v^<^v>v<>>v^v^<v>v^^<^^vv<
        \\<<v<^>>^^^^>>>v^<>vvv^><v<<<>^^^vv^<vvv>^>v<^^^^v<>^>vvvv><>>v^<<^^^^^
        \\^><^><>>><>^^<<^^v>>><^<v>^<vv>>v>>>^v><>^v><<<<v>>v<v<v>vvv>^<><<>^><
        \\^>><>^v<><^vvv<^^<><v<<<<<><^v<<<><<<^^<v<^^^><^>>^<v^><<<^>>^v<v^v<v^
        \\>^>>^v>vv>^<<^v<>><<><<v<<v><>v<^vv<<<>^^v^>^^>>><<^v>>v^v><^^>>^<>vv^
        \\<><^^>^^^<><vvvvv^v<v<<>^v<v>v<<^><<><<><<<^^<<<^<<>><<><^^^>^^<>^>v<>
        \\^^>vv<^v^v<vv>^<><v<^v>^^^>>>^^vvv^>vvv<>>>^<^>>>>>^<<^v>^vvv<>^<><<v>
        \\v^^>>><<^^<>>^v^<v^vv<>v^<<>^<^v^v><^<<<><<^<v><v<>vv>>v><v^<vv<>v^<<^
    ;
    const p_large = try parse(large);
    try std.testing.expectEqual(@as(u64, 10092), try solve1(p_large));
    try std.testing.expectEqual(@as(u64, 9021), try solve2(p_large));
}
