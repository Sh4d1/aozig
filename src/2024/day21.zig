const std = @import("std");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Code = struct {
    keys: [4]u8,
    len: u8,
    num: u64,
};

const T = []const Code;

// Directional keys: 0 = ^, 1 = A, 2 = <, 3 = v, 4 = >
const DIR_POS = [5][2]i8{
    .{ 0, 1 }, // ^
    .{ 0, 2 }, // A
    .{ 1, 0 }, // <
    .{ 1, 1 }, // v
    .{ 1, 2 }, // >
};

// Numeric keys: 0..9 -> '0'..'9', 10 -> 'A'
const NUM_POS = [11][2]i8{
    .{ 3, 1 }, // 0
    .{ 2, 0 }, // 1
    .{ 2, 1 }, // 2
    .{ 2, 2 }, // 3
    .{ 1, 0 }, // 4
    .{ 1, 1 }, // 5
    .{ 1, 2 }, // 6
    .{ 0, 0 }, // 7
    .{ 0, 1 }, // 8
    .{ 0, 2 }, // 9
    .{ 3, 2 }, // A
};

const DIR_COSTS: [26][5][5]u64 = blk: {
    @setEvalBranchQuota(100_000);
    var c: [26][5][5]u64 = undefined;
    for (0..5) |i| {
        for (0..5) |j| {
            c[0][i][j] = 1;
        }
    }
    for (1..26) |d| {
        const prev = c[d - 1];
        for (0..5) |from| {
            for (0..5) |to| {
                const r1 = DIR_POS[from][0];
                const c1 = DIR_POS[from][1];
                const r2 = DIR_POS[to][0];
                const c2 = DIR_POS[to][1];
                const dr = r2 - r1;
                const dc = c2 - c1;
                const v_cnt: u64 = @intCast(if (dr < 0) -dr else dr);
                const h_cnt: u64 = @intCast(if (dc < 0) -dc else dc);
                const v_key: usize = if (dr < 0) 0 else 3; // ^ or v
                const h_key: usize = if (dc < 0) 2 else 4; // < or >

                if (h_cnt == 0 and v_cnt == 0) {
                    c[d][from][to] = prev[1][1];
                } else if (h_cnt == 0) {
                    c[d][from][to] = prev[1][v_key] + (v_cnt - 1) + prev[v_key][1];
                } else if (v_cnt == 0) {
                    c[d][from][to] = prev[1][h_key] + (h_cnt - 1) + prev[h_key][1];
                } else {
                    var best: u64 = std.math.maxInt(u64);
                    // Horizontal first: forbidden if r1 == 0 and c2 == 0
                    if (!(r1 == 0 and c2 == 0)) {
                        const cost_h = prev[1][h_key] + (h_cnt - 1) + prev[h_key][v_key] + (v_cnt - 1) + prev[v_key][1];
                        if (cost_h < best) best = cost_h;
                    }
                    // Vertical first: forbidden if c1 == 0 and r2 == 0
                    if (!(c1 == 0 and r2 == 0)) {
                        const cost_v = prev[1][v_key] + (v_cnt - 1) + prev[v_key][h_key] + (h_cnt - 1) + prev[h_key][1];
                        if (cost_v < best) best = cost_v;
                    }
                    c[d][from][to] = best;
                }
            }
        }
    }
    break :blk c;
};

fn buildNumCosts(comptime depth: usize) [11][11]u64 {
    @setEvalBranchQuota(100_000);
    const prev = DIR_COSTS[depth];
    var out: [11][11]u64 = undefined;
    for (0..11) |from| {
        for (0..11) |to| {
            const r1 = NUM_POS[from][0];
            const c1 = NUM_POS[from][1];
            const r2 = NUM_POS[to][0];
            const c2 = NUM_POS[to][1];
            const dr = r2 - r1;
            const dc = c2 - c1;
            const v_cnt: u64 = @intCast(if (dr < 0) -dr else dr);
            const h_cnt: u64 = @intCast(if (dc < 0) -dc else dc);
            const v_key: usize = if (dr < 0) 0 else 3; // ^ or v
            const h_key: usize = if (dc < 0) 2 else 4; // < or >

            if (h_cnt == 0 and v_cnt == 0) {
                out[from][to] = prev[1][1];
            } else if (h_cnt == 0) {
                out[from][to] = prev[1][v_key] + (v_cnt - 1) + prev[v_key][1];
            } else if (v_cnt == 0) {
                out[from][to] = prev[1][h_key] + (h_cnt - 1) + prev[h_key][1];
            } else {
                var best: u64 = std.math.maxInt(u64);
                // Horizontal first: forbidden if r1 == 3 and c2 == 0
                if (!(r1 == 3 and c2 == 0)) {
                    const cost_h = prev[1][h_key] + (h_cnt - 1) + prev[h_key][v_key] + (v_cnt - 1) + prev[v_key][1];
                    if (cost_h < best) best = cost_h;
                }
                // Vertical first: forbidden if c1 == 0 and r2 == 3
                if (!(c1 == 0 and r2 == 3)) {
                    const cost_v = prev[1][v_key] + (v_cnt - 1) + prev[v_key][h_key] + (h_cnt - 1) + prev[h_key][1];
                    if (cost_v < best) best = cost_v;
                }
                out[from][to] = best;
            }
        }
    }
    return out;
}

const NUM_COSTS_P1: [11][11]u64 = buildNumCosts(2);
const NUM_COSTS_P2: [11][11]u64 = buildNumCosts(25);

pub fn parse(input: []const u8) !T {
    var codes: std.ArrayList(Code) = .empty;
    var i: usize = 0;
    while (i < input.len) {
        while (i < input.len and (input[i] == '\n' or input[i] == '\r')) : (i += 1) {}
        if (i >= input.len) break;
        var code = Code{ .keys = undefined, .len = 0, .num = 0 };
        while (i < input.len and input[i] != '\n' and input[i] != '\r') : (i += 1) {
            const ch = input[i];
            if (ch == 'A') {
                code.keys[code.len] = 10;
            } else {
                const d = ch - '0';
                code.keys[code.len] = d;
                code.num = code.num * 10 + d;
            }
            code.len += 1;
        }
        try codes.append(alloc, code);
    }
    return try codes.toOwnedSlice(alloc);
}

fn solveWithTable(codes: T, comptime table: *const [11][11]u64) u64 {
    var total: u64 = 0;
    for (codes) |code| {
        var len: u64 = 0;
        var cur: usize = 10; // 'A'
        for (code.keys[0..code.len]) |nxt| {
            len += table[cur][nxt];
            cur = nxt;
        }
        total += len * code.num;
    }
    return total;
}

pub fn solve1(codes: T) !u64 {
    return solveWithTable(codes, &NUM_COSTS_P1);
}

pub fn solve2(codes: T) !u64 {
    return solveWithTable(codes, &NUM_COSTS_P2);
}

test "example" {
    const input =
        \\029A
        \\980A
        \\179A
        \\456A
        \\379A
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(u64, 126384), try solve1(parsed));
}
