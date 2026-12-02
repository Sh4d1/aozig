const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Machine = struct {
    ax: i64,
    ay: i64,
    bx: i64,
    by: i64,
    px: i64,
    py: i64,
};

const T = []Machine;

inline fn nextInt(input: []const u8, i: *usize) ?i64 {
    while (i.* < input.len) {
        const ch = input[i.*];
        if ((ch >= '0' and ch <= '9') or ch == '-') break;
        i.* += 1;
    }
    if (i.* >= input.len) return null;

    var neg = false;
    if (input[i.*] == '-') {
        neg = true;
        i.* += 1;
    }
    var val: i64 = 0;
    while (i.* < input.len) {
        const d = input[i.*] -% '0';
        if (d > 9) break;
        val = val * 10 + d;
        i.* += 1;
    }
    return if (neg) -val else val;
}

pub fn parse(input: []const u8) !T {
    var list: std.ArrayList(Machine) = .empty;
    var i: usize = 0;
    while (nextInt(input, &i)) |ax| {
        const ay = nextInt(input, &i) orelse return error.InvalidInput;
        const bx = nextInt(input, &i) orelse return error.InvalidInput;
        const by = nextInt(input, &i) orelse return error.InvalidInput;
        const px = nextInt(input, &i) orelse return error.InvalidInput;
        const py = nextInt(input, &i) orelse return error.InvalidInput;
        try list.append(alloc, .{
            .ax = ax,
            .ay = ay,
            .bx = bx,
            .by = by,
            .px = px,
            .py = py,
        });
    }
    return list.toOwnedSlice(alloc);
}

pub fn solve1(machines: T) !u64 {
    var tokens: u64 = 0;
    for (machines) |m| {
        const det = m.ax * m.by - m.ay * m.bx;
        if (det == 0) continue;
        const num_a = m.px * m.by - m.py * m.bx;
        const num_b = m.ax * m.py - m.ay * m.px;
        if (@rem(num_a, det) != 0 or @rem(num_b, det) != 0) continue;
        const a = @divExact(num_a, det);
        const b = @divExact(num_b, det);
        if (a >= 0 and b >= 0 and a <= 100 and b <= 100) {
            tokens += @intCast(3 * a + b);
        }
    }
    return tokens;
}

pub fn solve2(machines: T) !u64 {
    const offset: i64 = 10_000_000_000_000;
    var tokens: u64 = 0;
    for (machines) |m| {
        const px = m.px + offset;
        const py = m.py + offset;
        const det = m.ax * m.by - m.ay * m.bx;
        if (det == 0) continue;
        const num_a = px * m.by - py * m.bx;
        const num_b = m.ax * py - m.ay * px;
        if (@rem(num_a, det) != 0 or @rem(num_b, det) != 0) continue;
        const a = @divExact(num_a, det);
        const b = @divExact(num_b, det);
        if (a >= 0 and b >= 0) {
            tokens += @intCast(3 * a + b);
        }
    }
    return tokens;
}

test "example" {
    const input =
        \\Button A: X+94, Y+34
        \\Button B: X+22, Y+67
        \\Prize: X=8400, Y=5400
        \\
        \\Button A: X+26, Y+66
        \\Button B: X+67, Y+21
        \\Prize: X=12748, Y=12176
        \\
        \\Button A: X+17, Y+86
        \\Button B: X+84, Y+37
        \\Prize: X=7870, Y=6450
        \\
        \\Button A: X+69, Y+23
        \\Button B: X+27, Y+71
        \\Prize: X=18641, Y=10279
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(u64, 480), try solve1(parsed));
    try std.testing.expectEqual(@as(u64, 875318608908), try solve2(parsed));
}
