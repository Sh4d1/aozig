const std = @import("std");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Input = struct {
    a: u64,
    b: u64,
    c: u64,
    prog: []u8,
};

const T = Input;

inline fn parseU64(input: []const u8, i: *usize) u64 {
    while (i.* < input.len and (input[i.*] < '0' or input[i.*] > '9')) : (i.* += 1) {}
    var v: u64 = 0;
    while (i.* < input.len) {
        const d = input[i.*] -% '0';
        if (d > 9) break;
        v = v * 10 + d;
        i.* += 1;
    }
    return v;
}

pub fn parse(input: []const u8) !T {
    var i: usize = 0;
    const a = parseU64(input, &i);
    const b = parseU64(input, &i);
    const c = parseU64(input, &i);

    var prog: std.ArrayList(u8) = .empty;
    while (i < input.len) {
        const ch = input[i];
        i += 1;
        if (ch >= '0' and ch <= '7') {
            try prog.append(alloc, ch - '0');
        }
    }

    return .{
        .a = a,
        .b = b,
        .c = c,
        .prog = try prog.toOwnedSlice(alloc),
    };
}

inline fn comboVal(op: u8, a: u64, b: u64, c: u64) u64 {
    return switch (op) {
        0...3 => op,
        4 => a,
        5 => b,
        6 => c,
        else => unreachable,
    };
}

fn runVM(prog: []const u8, init_a: u64, init_b: u64, init_c: u64, out_buf: []u8) usize {
    var a = init_a;
    var b = init_b;
    var c = init_c;
    var ip: usize = 0;
    var out_len: usize = 0;

    while (ip + 1 < prog.len) {
        const opcode = prog[ip];
        const operand = prog[ip + 1];
        switch (opcode) {
            0 => { // adv
                const sh = comboVal(operand, a, b, c);
                a = if (sh >= 64) 0 else a >> @intCast(sh);
                ip += 2;
            },
            1 => { // bxl
                b ^= operand;
                ip += 2;
            },
            2 => { // bst
                b = comboVal(operand, a, b, c) & 7;
                ip += 2;
            },
            3 => { // jnz
                if (a != 0) {
                    ip = operand;
                } else {
                    ip += 2;
                }
            },
            4 => { // bxc
                b ^= c;
                ip += 2;
            },
            5 => { // out
                out_buf[out_len] = @intCast(comboVal(operand, a, b, c) & 7);
                out_len += 1;
                ip += 2;
            },
            6 => { // bdv
                const sh = comboVal(operand, a, b, c);
                b = if (sh >= 64) 0 else a >> @intCast(sh);
                ip += 2;
            },
            7 => { // cdv
                const sh = comboVal(operand, a, b, c);
                c = if (sh >= 64) 0 else a >> @intCast(sh);
                ip += 2;
            },
            else => unreachable,
        }
    }
    return out_len;
}

pub fn solve1(p: T) ![]const u8 {
    var out_buf: [64]u8 = undefined;
    const len = runVM(p.prog, p.a, p.b, p.c, &out_buf);
    if (len == 0) return "";
    const str = try alloc.alloc(u8, len * 2 - 1);
    for (0..len) |k| {
        if (k > 0) str[k * 2 - 1] = ',';
        str[k * 2] = out_buf[k] + '0';
    }
    return str;
}

fn findQuine(prog: []const u8, init_b: u64, init_c: u64, idx: usize, cur_a: u64) ?u64 {
    const target_tail = prog[idx..];
    var out_buf: [64]u8 = undefined;

    for (0..8) |d| {
        const cand = (cur_a << 3) | @as(u64, @intCast(d));
        if (idx == 0 and cand == 0) continue;
        const len = runVM(prog, cand, init_b, init_c, &out_buf);
        if (len == target_tail.len and std.mem.eql(u8, out_buf[0..len], target_tail)) {
            if (idx == 0) return cand;
            if (findQuine(prog, init_b, init_c, idx - 1, cand)) |res| return res;
        }
    }
    return null;
}

pub fn solve2(p: T) !u64 {
    if (p.prog.len == 0) return 0;
    return findQuine(p.prog, p.b, p.c, p.prog.len - 1, 0) orelse error.NoSolution;
}

test "example" {
    const input1 =
        \\Register A: 729
        \\Register B: 0
        \\Register C: 0
        \\
        \\Program: 0,1,5,4,3,0
    ;
    const p1 = try parse(input1);
    try std.testing.expectEqualStrings("4,6,3,5,6,3,5,2,1,0", try solve1(p1));

    const input2 =
        \\Register A: 2024
        \\Register B: 0
        \\Register C: 0
        \\
        \\Program: 0,3,5,4,3,0
    ;
    const p2 = try parse(input2);
    try std.testing.expectEqual(@as(u64, 117440), try solve2(p2));
}
