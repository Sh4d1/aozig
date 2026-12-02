const std = @import("std");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Input = struct {
    stride: u32,
    grid: []u8,
    buckets: [10][]u32,
};

const T = Input;

pub fn parse(input: []const u8) !T {
    const first_nl = std.mem.indexOfScalar(u8, input, '\n') orelse input.len;
    var w: usize = first_nl;
    while (w > 0 and input[w - 1] == '\r') : (w -= 1) {}
    if (w == 0) return error.InvalidInput;

    const line_stride: usize = if (first_nl < input.len) first_nl + 1 else w;

    var h: usize = 0;
    var regular = (first_nl == w);
    if (regular) {
        if (input.len % line_stride == 0) {
            h = input.len / line_stride;
        } else if ((input.len + 1) % line_stride == 0) {
            h = (input.len + 1) / line_stride;
        } else {
            regular = false;
        }
    }

    if (regular) {
        const stride: usize = w + 2;
        const n_cells = stride * (h + 2);
        const grid = try alloc.alloc(u8, n_cells);
        @memset(grid[0..stride], 255);
        @memset(grid[stride * (h + 1) .. n_cells], 255);

        const max_per_bucket = w * h;
        const buf = try alloc.alloc(u32, max_per_bucket * 10);
        var buckets: [10][]u32 = undefined;
        var lens: [10]usize = @splat(0);
        for (0..10) |d| {
            buckets[d] = buf[d * max_per_bucket ..][0..max_per_bucket];
        }

        var row_off: usize = 0;
        var grid_row: usize = stride;
        for (0..h) |_| {
            if (row_off + w < input.len and input[row_off + w] != '\n') {
                regular = false;
                break;
            }
            grid[grid_row] = 255;
            grid[grid_row + w + 1] = 255;
            const row = input[row_off..][0..w];
            for (row, 1..) |ch, c| {
                const pos: u32 = @intCast(grid_row + c);
                const d = ch -% '0';
                if (d <= 9) {
                    grid[pos] = d;
                    const l = lens[d];
                    buckets[d][l] = pos;
                    lens[d] = l + 1;
                } else {
                    grid[pos] = 255;
                }
            }
            row_off += line_stride;
            grid_row += stride;
        }

        if (regular) {
            for (0..10) |d| {
                buckets[d] = buckets[d][0..lens[d]];
            }
            return .{
                .stride = @intCast(stride),
                .grid = grid,
                .buckets = buckets,
            };
        }
    }

    // General fallback
    h = 0;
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

    const max_per_bucket = w * h;
    const buf = try alloc.alloc(u32, max_per_bucket * 10);
    var buckets: [10][]u32 = undefined;
    var lens: [10]usize = @splat(0);
    for (0..10) |d| {
        buckets[d] = buf[d * max_per_bucket ..][0..max_per_bucket];
    }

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
        const pos: u32 = @intCast(r * stride + c);
        const d = ch -% '0';
        if (d <= 9) {
            grid[pos] = d;
            const l = lens[d];
            buckets[d][l] = pos;
            lens[d] = l + 1;
        }
        c += 1;
    }

    for (0..10) |d| {
        buckets[d] = buckets[d][0..lens[d]];
    }

    return .{
        .stride = @intCast(stride),
        .grid = grid,
        .buckets = buckets,
    };
}

pub fn solve1(input: T) !usize {
    const n9 = input.buckets[9].len;
    if (n9 == 0 or input.buckets[0].len == 0) return 0;

    const grid = input.grid;
    const stride = input.stride;

    if (n9 <= 256) {
        const V4 = @Vector(4, u64);
        const reach = try alloc.alloc(V4, grid.len);
        const zero: V4 = @splat(0);

        for (input.buckets[9], 0..) |pos, idx| {
            var arr: [4]u64 = @splat(0);
            arr[idx >> 6] = @as(u64, 1) << @intCast(idx & 63);
            reach[pos] = arr;
        }

        var total: usize = 0;
        var h: u8 = 8;
        while (true) : (h -= 1) {
            const target = h + 1;
            for (input.buckets[h]) |pos| {
                var acc: V4 = zero;
                if (grid[pos - stride] == target) acc |= reach[pos - stride];
                if (grid[pos + stride] == target) acc |= reach[pos + stride];
                if (grid[pos - 1] == target) acc |= reach[pos - 1];
                if (grid[pos + 1] == target) acc |= reach[pos + 1];
                if (h == 0) {
                    const pc = @popCount(acc);
                    total += @as(usize, pc[0]) + pc[1] + pc[2] + pc[3];
                } else {
                    reach[pos] = acc;
                }
            }
            if (h == 0) break;
        }
        return total;
    }

    const seen = try alloc.alloc(u16, grid.len);
    @memset(seen, 0);

    var stack: [256]u32 = undefined;
    var gen: u16 = 0;
    var total: usize = 0;

    for (input.buckets[0]) |z| {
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

pub fn solve2(input: T) !usize {
    const n9 = input.buckets[9].len;
    if (n9 == 0 or input.buckets[0].len == 0) return 0;

    const grid = input.grid;
    const stride = input.stride;
    const ways = try alloc.alloc(u32, grid.len);

    for (input.buckets[9]) |pos| {
        ways[pos] = 1;
    }

    var total: usize = 0;
    var h: u8 = 8;
    while (true) : (h -= 1) {
        const target = h + 1;
        for (input.buckets[h]) |pos| {
            var w: u32 = 0;
            if (grid[pos - stride] == target) w += ways[pos - stride];
            if (grid[pos + stride] == target) w += ways[pos + stride];
            if (grid[pos - 1] == target) w += ways[pos - 1];
            if (grid[pos + 1] == target) w += ways[pos + 1];
            if (h == 0) {
                total += w;
            } else {
                ways[pos] = w;
            }
        }
        if (h == 0) break;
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
