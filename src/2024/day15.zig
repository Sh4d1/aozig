const std = @import("std");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Input = struct {
    grid: []u8,
    w: usize,
    h: usize,
    start_pos: usize,
    moves: []u8,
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
    };
}

pub fn solve1(input: T) !u64 {
    const w = input.w;
    const h = input.h;
    var stack_g: [4096]u8 = undefined;
    const g: []u8 = if (w * h <= stack_g.len) stack_g[0 .. w * h] else try alloc.alloc(u8, w * h);
    @memcpy(g, input.grid);

    const gp = g.ptr;
    const iw: isize = @intCast(w);
    const deltas = [4]isize{ -iw, iw, -1, 1 };
    var pos: isize = @intCast(input.start_pos);

    for (input.moves) |m| {
        const d = deltas[m];
        const np = pos + d;
        const npi: usize = @intCast(np);
        const cell = gp[npi];
        if (cell == 0) {
            pos = np;
        } else if (cell == 2) {
            var end = np + d;
            while (gp[@intCast(end)] == 2) {
                end += d;
            }
            const endi: usize = @intCast(end);
            if (gp[endi] == 0) {
                gp[endi] = 2;
                gp[npi] = 0;
                pos = np;
            }
        }
    }

    var total: u64 = 0;
    for (0..h) |r| {
        const row = gp[r * w ..][0..w];
        var row_sum: u64 = 0;
        var row_cnt: u64 = 0;
        for (row, 0..) |ch, c| {
            if (ch == 2) {
                row_cnt += 1;
                row_sum += c;
            }
        }
        total += row_cnt * (100 * r) + row_sum;
    }
    return total;
}

pub fn solve2(input: T) !u64 {
    const w = input.w;
    const h = input.h;
    const ww = w * 2;
    const n_cells = ww * h;

    var stack_g: [8192]u8 = undefined;
    var stack_seen: [8192]u16 = undefined;
    const g: []u8 = if (n_cells <= stack_g.len) stack_g[0..n_cells] else try alloc.alloc(u8, n_cells);
    const seen: []u16 = if (n_cells <= stack_seen.len) stack_seen[0..n_cells] else try alloc.alloc(u16, n_cells);

    const gp = g.ptr;
    for (input.grid, 0..) |ch, idx| {
        const p = idx * 2;
        if (ch == 0) {
            gp[p] = 0;
            gp[p + 1] = 0;
        } else if (ch == 1) {
            gp[p] = 1;
            gp[p + 1] = 1;
        } else {
            gp[p] = 2;
            gp[p + 1] = 3;
        }
    }

    @memset(seen, 0);
    var queue_stack: [512]u16 = undefined;
    const queue: []u16 = if (n_cells <= 8192) &queue_stack else try alloc.alloc(u16, n_cells);

    const start_r = input.start_pos / w;
    const start_c = input.start_pos % w;
    var pos: isize = @intCast(start_r * ww + start_c * 2);

    const iww: isize = @intCast(ww);
    const deltas = [4]isize{ -iww, iww, -1, 1 };
    var gen: u16 = 0;

    for (input.moves) |m| {
        const d = deltas[m];
        const np_s = pos + d;
        const np: usize = @intCast(np_s);
        const cell = gp[np];
        if (cell == 0) {
            pos = np_s;
            continue;
        }
        if (cell == 1) continue;

        if (m == 2) {
            if (gp[np - 2] == 0) {
                gp[np - 2] = 2;
                gp[np - 1] = 3;
                gp[np] = 0;
                pos = np_s;
            } else {
                var p = np - 2;
                while (gp[p] == 3) p -= 2;
                if (gp[p] == 0) {
                    var k = p;
                    while (k < np) : (k += 2) {
                        gp[k] = 2;
                        gp[k + 1] = 3;
                    }
                    gp[np] = 0;
                    pos = np_s;
                }
            }
        } else if (m == 3) {
            if (gp[np + 2] == 0) {
                gp[np] = 0;
                gp[np + 1] = 2;
                gp[np + 2] = 3;
                pos = np_s;
            } else {
                var p = np + 2;
                while (gp[p] == 2) p += 2;
                if (gp[p] == 0) {
                    var k = np + 1;
                    while (k < p) : (k += 2) {
                        gp[k] = 2;
                        gp[k + 1] = 3;
                    }
                    gp[np] = 0;
                    pos = np_s;
                }
            }
        } else {
            const bl: usize = np - (cell - 2);
            const t1: usize = @intCast(@as(isize, @intCast(bl)) + d);
            const a = gp[t1];
            const b = gp[t1 + 1];
            if (a == 1 or b == 1) continue;
            if ((a | b) == 0) {
                gp[t1] = 2;
                gp[t1 + 1] = 3;
                gp[bl] = 0;
                gp[bl + 1] = 0;
                pos = np_s;
                continue;
            }

            gen += 1;
            queue[0] = @intCast(bl);
            seen[bl] = gen;
            var q_head: usize = 0;
            var q_tail: usize = 1;
            var can_move = true;

            while (q_head < q_tail) : (q_head += 1) {
                const cur: usize = queue[q_head];
                const t: usize = @intCast(@as(isize, @intCast(cur)) + d);
                const c0 = gp[t];
                const c1 = gp[t + 1];
                if (c0 == 1 or c1 == 1) {
                    can_move = false;
                    break;
                }
                if (c0 >= 2) {
                    const nbl = t - (c0 - 2);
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

            if (can_move) {
                var k = q_tail;
                while (k > 0) {
                    k -= 1;
                    const c_bl: usize = queue[k];
                    const t: usize = @intCast(@as(isize, @intCast(c_bl)) + d);
                    gp[t] = 2;
                    gp[t + 1] = 3;
                    gp[c_bl] = 0;
                    gp[c_bl + 1] = 0;
                }
                pos = np_s;
            }
        }
    }

    var total: u64 = 0;
    for (0..h) |r| {
        const row = gp[r * ww ..][0..ww];
        var row_sum: u64 = 0;
        var row_cnt: u64 = 0;
        for (row, 0..) |ch, c| {
            if (ch == 2) {
                row_cnt += 1;
                row_sum += c;
            }
        }
        total += row_cnt * (100 * r) + row_sum;
    }
    return total;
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
