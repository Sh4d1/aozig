const std = @import("std");

pub var alloc: std.mem.Allocator = std.heap.page_allocator;

const Input = struct {
    locks: []const u32,
    keys: []const u32,
};

const T = Input;
const V8 = @Vector(8, u32);

pub fn parse(input: []const u8) !T {
    var locks: std.ArrayList(u32) = .empty;
    var keys: std.ArrayList(u32) = .empty;

    var i: usize = 0;
    while (i < input.len) {
        while (i < input.len and (input[i] == '\n' or input[i] == '\r')) : (i += 1) {}
        if (i >= input.len) break;

        const is_lock = input[i] == '#';

        // Skip row 0
        while (i < input.len and input[i] != '\n') : (i += 1) {}
        if (i < input.len and input[i] == '\n') i += 1;

        // Read rows 1..5 into 25-bit mask
        var mask: u32 = 0;
        for (0..5) |_| {
            for (0..5) |_| {
                mask = (mask << 1) | @intFromBool(input[i] == '#');
                i += 1;
            }
            while (i < input.len and (input[i] == '\r' or input[i] == '\n')) : (i += 1) {
                if (input[i] == '\n') {
                    i += 1;
                    break;
                }
            }
        }

        // Skip row 6
        while (i < input.len and input[i] != '\n') : (i += 1) {}
        if (i < input.len and input[i] == '\n') i += 1;

        if (is_lock) {
            try locks.append(alloc, mask);
        } else {
            try keys.append(alloc, mask);
        }
    }

    return .{
        .locks = try locks.toOwnedSlice(alloc),
        .keys = try keys.toOwnedSlice(alloc),
    };
}

pub fn solve1(data: T) !u64 {
    const locks = data.locks;
    const keys = data.keys;
    const zero: V8 = @splat(0);
    const one: V8 = @splat(1);

    var acc0: V8 = zero;
    var acc1: V8 = zero;
    var acc2: V8 = zero;
    var acc3: V8 = zero;

    var li: usize = 0;
    while (li + 4 <= locks.len) : (li += 4) {
        const l0: V8 = @splat(locks[li]);
        const l1: V8 = @splat(locks[li + 1]);
        const l2: V8 = @splat(locks[li + 2]);
        const l3: V8 = @splat(locks[li + 3]);

        var ki: usize = 0;
        while (ki + 8 <= keys.len) : (ki += 8) {
            const k: V8 = keys[ki..][0..8].*;
            acc0 += @select(u32, (l0 & k) == zero, one, zero);
            acc1 += @select(u32, (l1 & k) == zero, one, zero);
            acc2 += @select(u32, (l2 & k) == zero, one, zero);
            acc3 += @select(u32, (l3 & k) == zero, one, zero);
        }
    }

    var total: u64 = @reduce(.Add, acc0 + acc1 + acc2 + acc3);

    // Handle remaining keys for the 4-unrolled locks
    const key_tail_start = (keys.len / 8) * 8;
    const lock_tail_start = (locks.len / 4) * 4;
    for (locks[0..lock_tail_start]) |l| {
        for (keys[key_tail_start..]) |k| {
            if ((l & k) == 0) total += 1;
        }
    }

    // Handle remaining locks against all keys
    for (locks[lock_tail_start..]) |l| {
        const lv: V8 = @splat(l);
        var lacc: V8 = zero;
        var ki: usize = 0;
        while (ki + 8 <= keys.len) : (ki += 8) {
            const k: V8 = keys[ki..][0..8].*;
            lacc += @select(u32, (lv & k) == zero, one, zero);
        }
        total += @reduce(.Add, lacc);
        while (ki < keys.len) : (ki += 1) {
            if ((l & keys[ki]) == 0) total += 1;
        }
    }

    return total;
}

pub fn solve2(_: T) !u64 {
    return 0;
}

test "example" {
    const input =
        \\#####
        \\.####
        \\.####
        \\.####
        \\.#.#.
        \\.#...
        \\.....
        \\
        \\#####
        \\##.##
        \\.#.##
        \\...##
        \\...#.
        \\...#.
        \\.....
        \\
        \\.....
        \\#....
        \\#....
        \\#...#
        \\#.#.#
        \\#.###
        \\#####
        \\
        \\.....
        \\.....
        \\#.#..
        \\###..
        \\###.#
        \\###.#
        \\#####
        \\
        \\.....
        \\.....
        \\.....
        \\#....
        \\#.#..
        \\#.#.#
        \\#####
    ;
    const parsed = try parse(input);
    try std.testing.expectEqual(@as(u64, 3), try solve1(parsed));
    try std.testing.expectEqual(@as(u64, 0), try solve2(parsed));
}
