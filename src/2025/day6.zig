const std = @import("std");
const aozig = @import("aozig");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const T = [][]const u8;

pub fn parse(input: []const u8) !T {
    var rows: std.ArrayList([]const u8) = .empty;
    var start: usize = 0;
    for (input, 0..) |c, i| {
        if (c == '\n') {
            if (i > start) try rows.append(alloc, input[start..i]);
            start = i + 1;
        }
    }
    if (start < input.len) try rows.append(alloc, input[start..]);
    return rows.toOwnedSlice(alloc);
}

pub fn solve1(input: T) !usize {
    const n_num_rows = input.len - 1;
    const ops_line = input[n_num_rows];
    var pos: [16]usize = @splat(0);
    var res: usize = 0;

    for (ops_line) |op| {
        if (op != '+' and op != '*') continue;
        var acc: usize = if (op == '+') 0 else 1;
        for (0..n_num_rows) |r| {
            const line = input[r];
            var p = pos[r];
            while (p < line.len and line[p] == ' ') : (p += 1) {}
            var v: usize = 0;
            while (p < line.len) {
                const d = line[p] -% '0';
                if (d > 9) break;
                v = v * 10 + d;
                p += 1;
            }
            pos[r] = p;
            if (op == '+') {
                acc += v;
            } else {
                acc *= v;
            }
        }
        res += acc;
    }

    return res;
}

pub fn solve2(input: T) !usize {
    const n_num_rows = input.len - 1;
    const ops_line = input[n_num_rows];

    var width: usize = 0;
    for (input) |line| {
        if (line.len > width) width = line.len;
    }

    var res: usize = 0;
    var sum: usize = 0;
    var prod: usize = 1;

    var col = width;
    while (col > 0) {
        col -= 1;
        var value: usize = 0;
        var has_digit = false;
        for (input[0..n_num_rows]) |line| {
            if (col < line.len) {
                const d = line[col] -% '0';
                if (d <= 9) {
                    has_digit = true;
                    value = value * 10 + d;
                }
            }
        }
        if (has_digit) {
            sum += value;
            prod *= value;
        }

        if (col < ops_line.len and ops_line[col] != ' ') {
            res += if (ops_line[col] == '+') sum else prod;
            sum = 0;
            prod = 1;
        }
    }

    return res;
}

test "example" {
    const input =
        \\123 328  51 64
        \\ 45 64  387 23
        \\  6 98  215 314
        \\*   +   *   +
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(usize, 4277556), try solve1(parsed));
    try std.testing.expectEqual(@as(usize, 3263827), try solve2(parsed));
}
