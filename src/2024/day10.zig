const std = @import("std");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Input = struct {
    stride: u32,
    grid: []u8,
    zeros: []u32,
};

const T = Input;

pub fn parse(input: []const u8) !T {
    var w: usize = 0;
    while (w < input.len and input[w] != '\n' and input[w] != '\r') : (w += 1) {}
    if (w == 0) return error.InvalidInput;

    // Count lines to size padded grid cleanly
    var h: usize = 0;
    var col: usize = 0;
    for (input) |ch| {
        if (ch == '\r') continue;
        if (ch == '\n') {
            if (col > 0) {
                if (col != w) return error.InvalidInput;
                h += 1;
                col = 0;
            }
            continue;
        }
        col += 1;
    }
    if (col > 0) {
        if (col != w) return error.InvalidInput;
        h += 1;
    }

    const stride: usize = w + 2;
    const grid = try alloc.alloc(u8, stride * (h + 2));
    @memset(grid, 255);

    var zeros: std.ArrayList(u32) = .empty;
    var r: usize = 1;
    var c: usize = 1;
    for (input) |ch| {
        if (ch == '\r') continue;
        if (ch == '\n') {
            if (c > 1) {
                r += 1;
                c = 1;
            }
            continue;
        }
        const pos = r * stride + c;
        if (ch >= '0' and ch <= '9') {
            const val = ch - '0';
            grid[pos] = val;
            if (val == 0) {
                try zeros.append(alloc, @intCast(pos));
            }
        }
        c += 1;
    }

    return .{
        .stride = @intCast(stride),
        .grid = grid,
        .zeros = try zeros.toOwnedSlice(alloc),
    };
}

pub fn solve1(input: T) !usize {
    const grid = input.grid;
    const stride = input.stride;
    const seen = try alloc.alloc(u16, grid.len);
    @memset(seen, 0);

    var stack: [256]u32 = undefined;
    var gen: u16 = 0;
    var total: usize = 0;

    for (input.zeros) |z| {
        gen +%= 1;
        if (gen == 0) {
            @memset(seen, 0);
            gen = 1;
        }
        var sp: usize = 0;
        stack[sp] = z;
        sp += 1;
        seen[z] = gen;

        while (sp > 0) {
            sp -= 1;
            const pos = stack[sp];
            const h = grid[pos];
            if (h == 9) {
                total += 1;
                continue;
            }
            const next_h = h + 1;
            const dirs = [4]u32{ pos - stride, pos + stride, pos - 1, pos + 1 };
            for (dirs) |np| {
                if (grid[np] == next_h and seen[np] != gen) {
                    seen[np] = gen;
                    stack[sp] = np;
                    sp += 1;
                }
            }
        }
    }

    return total;
}

fn countWays(grid: []const u8, stride: u32, memo: []u32, pos: u32) u32 {
    const cached = memo[pos];
    if (cached != 0) return cached - 1;

    const h = grid[pos];
    if (h == 9) {
        memo[pos] = 2;
        return 1;
    }
    const next_h = h + 1;
    var ways: u32 = 0;
    const dirs = [4]u32{ pos - stride, pos + stride, pos - 1, pos + 1 };
    for (dirs) |np| {
        if (grid[np] == next_h) {
            ways += countWays(grid, stride, memo, np);
        }
    }
    memo[pos] = ways + 1;
    return ways;
}

pub fn solve2(input: T) !usize {
    const memo = try alloc.alloc(u32, input.grid.len);
    @memset(memo, 0);

    var total: usize = 0;
    for (input.zeros) |z| {
        total += countWays(input.grid, input.stride, memo, z);
    }
    return total;
}

test "example" {
    const input =
        \\89010123
        \\78121874
        \\87430965
        \\96549874
        \\45678903
        \\32019012
        \\01329801
        \\10456732
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(usize, 36), try solve1(parsed));
    try std.testing.expectEqual(@as(usize, 81), try solve2(parsed));
}
